import Foundation

struct PtyInfo: Hashable {
    var id: String
    var title: String
    var cwd: String
    var status: String
    var exitCode: Int?

    var isRunning: Bool { status == "running" }

    static func parse(_ value: JSONValue) -> PtyInfo? {
        guard let id = value["id"]?.stringValue else { return nil }
        return PtyInfo(
            id: id,
            title: value["title"]?.stringValue ?? "Terminal",
            cwd: value["cwd"]?.stringValue ?? "",
            status: value["status"]?.stringValue ?? "running",
            exitCode: value["exitCode"]?.intValue
        )
    }

    static func parseList(_ json: JSONValue) -> [PtyInfo] {
        let values = json["data"]?.arrayValue ?? json.arrayValue ?? []
        return values.compactMap { parse($0) }
    }
}

/// Which endpoint the terminal comes from. OpenCode 2.2 has two: `POST /api/pty`
/// (the classic one) and `POST /api/experimental/session/{id}/terminal`, which
/// is the truly interactive one and the only one that works in 2.2. They are
/// told apart by the prefix the server puts on persistent identifiers.
enum TerminalBackend: Equatable {
    case classic
    case persistent

    var isPersistent: Bool { self == .persistent }

    static func detect(ptyID: String) -> TerminalBackend {
        ptyID.hasPrefix("pty_persistent") ? .persistent : .classic
    }
}

extension PtyInfo {
    var backend: TerminalBackend {
        TerminalBackend.detect(ptyID: id)
    }
}

extension TerminalBackend {
    /// HTTP status of a PTY lookup that means the process no longer exists.
    /// The persistent server deletes its PTY when it ends (404, or 400 on some
    /// versions); the classic one answers 404 or 410. Other errors are
    /// connectivity problems and are retried.
    func lookupFailureMeansExit(_ status: Int) -> Bool {
        switch self {
        case .persistent:
            return status == 404 || status == 400
        case .classic:
            return status == 404 || status == 410
        }
    }
}

/// How the terminal's shell is started on the server.
///
/// Left to itself the server starts *its own* `$SHELL` and inherits its own
/// `USER` and `HOME`, which are not always the account's: a server started
/// from bash (`SHELL=/bin/bash`, a launch agent, a service, a container)
/// opened a bash whose profiles know nothing of the zsh ones, and a command
/// installed in the zsh `PATH` answered «bash: strata: command not found»
/// although the machine's own terminal ran it.
///
/// The PTY is therefore started with a small POSIX `sh` that:
///
/// 1. Finds the account running the server from its effective user (`id -un`,
///    `$USER` only when `id` is missing), not from an inherited `$USER` that a
///    service may have set to another account.
/// 2. Reads that account's shell and home from the password database
///    (`getent passwd`, then `id -P`, then macOS `dscl`) and exports the
///    account's home when the inherited `HOME` points elsewhere and the real
///    one exists, so the shell reads the account's own profiles.
/// 3. Hands the terminal to its real shell as the machine's own terminal
///    does: zsh and the other shells with `-l -i` once (a single launch, so
///    `.zshenv` is read once and `.zprofile`, `.zshrc` and `.zlogin` keep
///    their order), and bash with `-l -c 'exec bash -i'` because bash's
///    login shell never reads `~/.bashrc`: both `.bash_profile` and
///    `.bashrc` contribute, in that order.
///
/// The server appends a `-l` of its own after the arguments, so `$0` inside
/// the `sh -c` script is `-l`: the script never reads `$0`. Paths are quoted
/// for folders with spaces, nothing is hardcoded to `/bin/zsh` or
/// `/usr/bin/bash`, and the environment is inherited from the server.
enum PtyLaunch {
    /// `sh` is in every POSIX system; the account's shell is found from it.
    static let command = "/bin/sh"

    static let bootstrap = """
    name=''
    if command -v id >/dev/null 2>&1; then
    name="$(id -un 2>/dev/null)"
    fi
    if [ -z "$name" ]; then
    name="${USER:-}"
    fi
    shell=''
    home=''
    if [ -n "$name" ] && command -v getent >/dev/null 2>&1; then
    entry="$(getent passwd "$name" 2>/dev/null)"
    if [ -n "$entry" ]; then
    shell="${entry##*:}"
    home="${entry%:*}"
    home="${home##*:}"
    fi
    fi
    if [ -z "$shell" ] || [ -z "$home" ]; then
    if command -v id >/dev/null 2>&1; then
    if [ -n "$name" ]; then
    entry="$(id -P "$name" 2>/dev/null)"
    else
    entry="$(id -P 2>/dev/null)"
    fi
    if [ -z "$entry" ]; then
    entry="$(id -P 2>/dev/null)"
    fi
    if [ -n "$entry" ]; then
    if [ -z "$shell" ]; then
    shell="${entry##*:}"
    fi
    if [ -z "$home" ]; then
    home="${entry%:*}"
    home="${home##*:}"
    fi
    fi
    fi
    fi
    if [ -z "$shell" ] && command -v dscl >/dev/null 2>&1 && [ -n "$name" ]; then
    shell="$(dscl . -read "/Users/$name" UserShell 2>/dev/null)"
    shell="${shell#UserShell: }"
    fi
    if [ -z "$home" ] && command -v dscl >/dev/null 2>&1 && [ -n "$name" ]; then
    home="$(dscl . -read "/Users/$name" NFSHomeDirectory 2>/dev/null)"
    home="${home#NFSHomeDirectory: }"
    fi
    if [ -n "$home" ] && [ "$home" != "$HOME" ] && [ -d "$home" ]; then
    HOME="$home"
    export HOME
    fi
    if [ -z "$shell" ] || [ ! -x "$shell" ]; then
    shell="${SHELL:-/bin/sh}"
    fi
    if [ ! -x "$shell" ]; then
    shell=/bin/sh
    fi
    case "${shell##*/}" in
    bash)
    exec "$shell" -l -c "exec \\"$shell\\" -i"
    ;;
    *)
    exec "$shell" -l -i
    ;;
    esac
    """

    static var args: [String] { ["-l", "-c", bootstrap] }

    /// Command to compare the app's terminal with the machine's own terminal:
    /// who and where it runs, the shell, the home and the `PATH` it reads, and
    /// whether a command such as `strata` resolves.
    static let diagnosticCommand = """
    hostname; whoami; echo "SHELL=$SHELL"; echo "HOME=$HOME"; echo "PATH=$PATH"
    type strata; command -v strata; echo "TERM=$TERM"
    """

    /// Body of `POST /api/pty` and of
    /// `POST /api/experimental/session/{id}/terminal`. The environment is left
    /// empty on purpose: the shell inherits the server's, which is the
    /// environment the agent's commands run in.
    static func payload(directory: String, title: String, environment: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "command": command,
            "args": args,
            "title": title
        ]
        if environment {
            body["env"] = [String: String]()
        }

        let dir = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !dir.isEmpty {
            body["cwd"] = dir
        }
        return body
    }
}
