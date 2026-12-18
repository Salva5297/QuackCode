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

/// How the terminal's shell is started on the server.
///
/// Three things had to be got right, and each one alone left a command
/// unreachable:
///
/// 1. **Which shell.** Left to itself the server starts *its own* `$SHELL`,
///    which is not always the account's. The account is read from the password
///    database instead, so the terminal is the shell the machine's own
///    terminal opens.
/// 2. **Both profiles.** A login shell (`-l`) reads `.bash_profile` /
///    `.zprofile` but bash's login shell does **not** read `~/.bashrc`, which
///    is where most `PATH` lines live; an interactive shell (`-i`) reads
///    `.bashrc` but not the login profile. Only running both, one after the
///    other, yields the `PATH` the machine's terminal has.
/// 3. **`$0` is not ours.** The server appends a `-l` of its own after the
///    arguments, so `$0` inside a `sh -c` script is `-l`, not the path it was
///    given. The script therefore never uses `$0`, and `id -u` is not relied on
///    either (`-u` is not accepted by every `id`).
enum PtyLaunch {
    /// `sh` is in every POSIX system; the account's shell is found from it.
    static let command = "/bin/sh"

    /// Finds the account's shell and hands the terminal to it: a login shell
    /// first (profile), then an interactive one (rc), which is what a terminal
    /// emulator does. `exec` replaces every step, so no wrapper is left in
    /// between and the shell keeps the terminal.
    static let bootstrap = """
    name="${USER:-}"
    if [ -z "$name" ] && command -v id >/dev/null 2>&1; then
    name="$(id -un 2>/dev/null)"
    fi
    shell=''
    if [ -n "$name" ] && command -v getent >/dev/null 2>&1; then
    shell="$(getent passwd "$name" 2>/dev/null | cut -d: -f7)"
    fi
    if [ -z "$shell" ] && command -v id >/dev/null 2>&1; then
    shell="$(id -P 2>/dev/null | awk -F: '{print $NF}')"
    fi
    if [ -z "$shell" ] || [ ! -x "$shell" ]; then
    shell="${SHELL:-/bin/sh}"
    fi
    exec "$shell" -l -c "exec \\"$shell\\" -i"
    """

    static var args: [String] { ["-l", "-c", bootstrap] }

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
