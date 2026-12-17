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
/// Left to itself, the server starts *its own* `$SHELL`, which is not always
/// the account's: a server started from a bash context (`SHELL=/bin/bash`, a
/// launch agent, a service) opened a bash whose profiles know nothing of the
/// commands in the zsh ones, and `strata` answered «bash: strata: command not
/// found» although the machine's own terminal ran it.
///
/// The PTY is therefore started with a small POSIX `sh` that looks the account
/// up in the password database and hands the terminal to its real login shell,
/// interactive, which is what the machine's own terminal does: the same shell,
/// the same profiles and the same `PATH`.
enum PtyLaunch {
    /// `sh` is in every POSIX system; the account's shell is found from it.
    static let command = "/bin/sh"

    /// Login (`-l`) and interactive (`-i`): a login shell reads the profile and
    /// an interactive one reads the rc file (`.zshrc`, `.bashrc`), which is
    /// where the user's `PATH` usually ends up. `exec` replaces `sh`, so the
    /// terminal is the shell itself, with no wrapper in between.
    static let bootstrap = """
    shell=''
    if command -v getent >/dev/null 2>&1; then
    shell="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f7)"
    fi
    if [ -z "$shell" ] || [ ! -x "$shell" ]; then
    shell="$(id -P 2>/dev/null | awk -F: '{print $NF}')"
    fi
    if [ -z "$shell" ] || [ ! -x "$shell" ]; then
    shell="${SHELL:-/bin/sh}"
    fi
    exec "$shell" -l -i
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
