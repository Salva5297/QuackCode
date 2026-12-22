#if canImport(Darwin)
import Darwin
import Foundation
import XCTest
@testable import QuackCodeCore

/// Exercises the real `PtyLaunch.bootstrap` with `/bin/sh`, real `bash` and
/// `zsh`, a temporary `HOME` and fake `getent`/`id` in `PATH`, so no password
/// entry or profile of the Mac is touched.
final class TerminalLaunchTests: XCTestCase {
    private let account = "tester"

    func testTerminalLaunchUsesPasswdShellAndHomeInsteadOfServerEnvironment() throws {
        let root = try makeRoot()
        let home = root.appendingPathComponent("Home", isDirectory: true)
        let oldHome = root.appendingPathComponent("OldHome", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        let log = root.appendingPathComponent("events.log")
        try makeDirectory(home)
        try makeDirectory(oldHome)
        try makeDirectory(bin)

        try writeProfile(".zshenv", in: home, content: "echo zshenv >> \(quote(log.path))\n")
        // `getent` is the first source and wins over `id -P`; the inherited
        // `USER` and `SHELL` are deliberately those of another account.
        try writeGetent(in: bin, shell: "/bin/zsh", home: home.path)
        try writeID(in: bin, shell: "/bin/bash", home: home.path)

        let result = try runBootstrap(
            bin: bin,
            home: oldHome,
            environment: ["SHELL": "/bin/bash", "USER": "wrong-user", "LOGNAME": "wrong-user"],
            probe: """
            printf 'RESULT_ZSH=%s\\n' "${ZSH_VERSION:+set}"
            printf 'RESULT_BASH=%s\\n' "${BASH_VERSION:+set}"
            printf 'RESULT_HOME=%s\\n' "$HOME"
            """
        )
        assertSucceeded(result)

        XCTAssertEqual(result.value("RESULT_ZSH"), "set", "the password shell wins over $SHELL")
        XCTAssertEqual(result.value("RESULT_BASH"), "")
        XCTAssertEqual(result.value("RESULT_HOME"), home.path, "the account's home is exported")
        XCTAssertEqual(logLines(log), ["zshenv"])
    }

    func testTerminalLaunchFallsBackToIDPasswdEntryWithoutGetent() throws {
        let root = try makeRoot()
        let home = root.appendingPathComponent("Home", isDirectory: true)
        let oldHome = root.appendingPathComponent("OldHome", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        try makeDirectory(home)
        try makeDirectory(oldHome)
        try makeDirectory(bin)

        // No `getent` in `bin`: `id -P` is the fallback, with macOS's longer
        // entry where home is the second-to-last field and shell the last.
        try writeID(in: bin, shell: "/bin/bash", home: home.path)

        let result = try runBootstrap(
            bin: bin,
            home: oldHome,
            environment: ["SHELL": "/bin/zsh", "USER": "wrong-user", "LOGNAME": "wrong-user"],
            probe: """
            printf 'RESULT_ZSH=%s\\n' "${ZSH_VERSION:+set}"
            printf 'RESULT_BASH=%s\\n' "${BASH_VERSION:+set}"
            printf 'RESULT_HOME=%s\\n' "$HOME"
            """
        )
        assertSucceeded(result)

        XCTAssertEqual(result.value("RESULT_BASH"), "set", "id -P supplies the account shell")
        XCTAssertEqual(result.value("RESULT_ZSH"), "")
        XCTAssertEqual(result.value("RESULT_HOME"), home.path)
    }

    func testTerminalLaunchLoadsBashProfileAndBashrcWithPathsContainingSpaces() throws {
        let root = try makeRoot()
        let home = root.appendingPathComponent("Home With Spaces", isDirectory: true)
        let oldHome = root.appendingPathComponent("Old Home", isDirectory: true)
        let bin = root.appendingPathComponent("Bin With Spaces", isDirectory: true)
        let shells = root.appendingPathComponent("Shell With Spaces", isDirectory: true)
        let log = root.appendingPathComponent("events with spaces.log")
        let profileBin = home.appendingPathComponent("profile-bin", isDirectory: true)
        let rcBin = home.appendingPathComponent("rc-bin", isDirectory: true)
        try makeDirectory(home)
        try makeDirectory(oldHome)
        try makeDirectory(bin)
        try makeDirectory(shells)
        try makeDirectory(profileBin)
        try makeDirectory(rcBin)

        let bash = shells.appendingPathComponent("bash")
        try FileManager.default.createSymbolicLink(at: bash, withDestinationURL: URL(fileURLWithPath: "/bin/bash"))

        try writeProfile(".bash_profile", in: home, content: """
        echo bash_profile >> \(quote(log.path))
        export FROM_BASH_PROFILE=1
        export PATH=\(quote(profileBin.path)):"$PATH"
        """)
        try writeProfile(".bashrc", in: home, content: """
        echo bashrc >> \(quote(log.path))
        export FROM_BASHRC=1
        alias testalias='echo alias-ok'
        export PATH=\(quote(rcBin.path)):"$PATH"
        """)

        try writeScript("#!/bin/sh\nexit 0\n", to: profileBin.appendingPathComponent("profile-tool"))
        try writeScript("#!/bin/sh\nexit 0\n", to: rcBin.appendingPathComponent("rc-tool"))
        try writeGetent(in: bin, shell: bash.path, home: home.path)
        try writeID(in: bin, shell: bash.path, home: home.path)

        let result = try runBootstrap(
            bin: bin,
            home: oldHome,
            environment: ["SHELL": "/bin/zsh", "USER": "wrong-user", "LOGNAME": "wrong-user"],
            probe: """
            printf 'RESULT_ZSH=%s\\n' "${ZSH_VERSION:+set}"
            printf 'RESULT_BASH=%s\\n' "${BASH_VERSION:+set}"
            printf 'RESULT_HOME=%s\\n' "$HOME"
            printf 'RESULT_PROFILE=%s\\n' "${FROM_BASH_PROFILE:-0}"
            printf 'RESULT_RC=%s\\n' "${FROM_BASHRC:-0}"
            printf 'RESULT_PROFILE_TOOL=%s\\n' "$(command -v profile-tool)"
            printf 'RESULT_RC_TOOL=%s\\n' "$(command -v rc-tool)"
            printf 'RESULT_ALIAS=%s\\n' "$(alias testalias 2>/dev/null)"
            """
        )
        assertSucceeded(result)

        XCTAssertEqual(result.value("RESULT_BASH"), "set", "the bash path with spaces is launched")
        XCTAssertEqual(result.value("RESULT_ZSH"), "")
        XCTAssertEqual(result.value("RESULT_HOME"), home.path)
        XCTAssertEqual(result.value("RESULT_PROFILE"), "1", ".bash_profile is read")
        XCTAssertEqual(result.value("RESULT_RC"), "1", ".bashrc is read")
        XCTAssertEqual(result.value("RESULT_PROFILE_TOOL"), profileBin.appendingPathComponent("profile-tool").path)
        XCTAssertEqual(result.value("RESULT_RC_TOOL"), rcBin.appendingPathComponent("rc-tool").path)
        XCTAssertTrue(result.value("RESULT_ALIAS")?.contains("alias-ok") == true)
        XCTAssertEqual(logLines(log), ["bash_profile", "bashrc"])
    }

    func testTerminalLaunchLoadsZshProfilesOnceAndInOrder() throws {
        let root = try makeRoot()
        let home = root.appendingPathComponent("Home With Spaces", isDirectory: true)
        let oldHome = root.appendingPathComponent("Old Home", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        let log = root.appendingPathComponent("events with spaces.log")
        try makeDirectory(home)
        try makeDirectory(oldHome)
        try makeDirectory(bin)

        for name in [".zshenv", ".zprofile", ".zshrc", ".zlogin"] {
            let marker = name.dropFirst()
            try writeProfile(name, in: home, content: "echo \(marker) >> \(quote(log.path))\n")
        }
        try writeGetent(in: bin, shell: "/bin/zsh", home: home.path)
        try writeID(in: bin, shell: "/bin/zsh", home: home.path)

        let result = try runBootstrap(
            bin: bin,
            home: oldHome,
            environment: ["SHELL": "/bin/bash", "USER": "wrong-user", "LOGNAME": "wrong-user"],
            probe: """
            printf 'RESULT_ZSH=%s\\n' "${ZSH_VERSION:+set}"
            printf 'RESULT_HOME=%s\\n' "$HOME"
            """
        )
        assertSucceeded(result)

        XCTAssertEqual(result.value("RESULT_ZSH"), "set")
        XCTAssertEqual(result.value("RESULT_HOME"), home.path)
        XCTAssertEqual(
            logLines(log),
            ["zshenv", "zprofile", "zshrc", "zlogin"],
            "a single zsh launch reads each profile once, in order"
        )
    }

    func testTerminalLaunchFallsBackToDSClWhenGetentAndIDReturnNothing() throws {
        let root = try makeRoot()
        let home = root.appendingPathComponent("Home", isDirectory: true)
        let oldHome = root.appendingPathComponent("OldHome", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        try makeDirectory(home)
        try makeDirectory(oldHome)
        try makeDirectory(bin)

        // `getent` and `id -P` exist but know nothing; on macOS `dscl` gives
        // the shell and home as `Attribute: value` lines.
        try writeScript("#!/bin/sh\nexit 0\n", to: bin.appendingPathComponent("getent"))
        try writeScript("""
        #!/bin/sh
        case "$1" in
        -un) printf '%s\\n' \(quote(account)) ;;
        -P) exit 0 ;;
        esac
        """, to: bin.appendingPathComponent("id"))
        try writeDSCl(in: bin, shell: "/bin/zsh", home: home.path)

        let result = try runBootstrap(
            bin: bin,
            home: oldHome,
            environment: ["SHELL": "/bin/bash", "USER": "wrong-user", "LOGNAME": "wrong-user"],
            probe: """
            printf 'RESULT_ZSH=%s\\n' "${ZSH_VERSION:+set}"
            printf 'RESULT_BASH=%s\\n' "${BASH_VERSION:+set}"
            printf 'RESULT_HOME=%s\\n' "$HOME"
            """
        )
        assertSucceeded(result)

        XCTAssertEqual(result.value("RESULT_ZSH"), "set", "dscl supplies the account shell")
        XCTAssertEqual(result.value("RESULT_BASH"), "")
        XCTAssertEqual(result.value("RESULT_HOME"), home.path, "dscl supplies the account home")
    }

    func testTerminalLaunchUsesServerUserOnlyWhenIDIsMissing() throws {
        let root = try makeRoot()
        let fallback = "fallback-user"
        let home = root.appendingPathComponent("Home", isDirectory: true)
        let oldHome = root.appendingPathComponent("OldHome", isDirectory: true)
        let bin = root.appendingPathComponent("bin", isDirectory: true)
        try makeDirectory(home)
        try makeDirectory(oldHome)
        try makeDirectory(bin)

        // There is no `id` in `bin`; `$USER` is the only way to find the name.
        try writeGetent(in: bin, account: fallback, shell: "/bin/zsh", home: home.path)

        let result = try runBootstrap(
            bin: bin,
            home: oldHome,
            environment: ["USER": fallback, "LOGNAME": fallback, "SHELL": "/bin/bash"],
            probe: """
            printf 'RESULT_ZSH=%s\\n' "${ZSH_VERSION:+set}"
            printf 'RESULT_HOME=%s\\n' "$HOME"
            """
        )
        assertSucceeded(result)

        XCTAssertEqual(result.value("RESULT_ZSH"), "set")
        XCTAssertEqual(result.value("RESULT_HOME"), home.path)
    }

    func testTerminalDiagnosticCommandCoversTheEnvironment() {
        let command = PtyLaunch.diagnosticCommand
        for token in [
            "hostname", "whoami",
            "echo \"SHELL=$SHELL\"", "echo \"HOME=$HOME\"", "echo \"PATH=$PATH\"",
            "type strata", "command -v strata", "echo \"TERM=$TERM\""
        ] {
            XCTAssertTrue(command.contains(token), "missing \(token)")
        }
    }

    // MARK: - Harness

    private struct LaunchResult {
        let output: String
        let error: String
        let status: Int32
        let timedOut: Bool

        func value(_ key: String) -> String? {
            let prefix = key + "="
            let line = output
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .first { $0.hasPrefix(prefix) }
            guard let line else { return nil }
            return String(line.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func assertSucceeded(
        _ result: LaunchResult,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(
            result.timedOut,
            "the bootstrap hung\nstderr: \(result.error)",
            file: file,
            line: line
        )
        XCTAssertEqual(
            result.status,
            0,
            "the bootstrap failed\nstdout: \(result.output)\nstderr: \(result.error)",
            file: file,
            line: line
        )
    }

    private func runBootstrap(
        bin: URL,
        home: URL,
        environment overrides: [String: String],
        probe: String
    ) throws -> LaunchResult {
        let root = bin.deletingLastPathComponent()
        let commandsURL = root.appendingPathComponent("commands-\(UUID().uuidString).txt")
        try (probe + "\nexit\n").write(to: commandsURL, atomically: true, encoding: .utf8)

        let input = try FileHandle(forReadingFrom: commandsURL)
        let outputPipe = Pipe()
        let errorPipe = Pipe()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // `-l` is what the server starts; the trailing `-l` is the one it
        // appends after the arguments, so `$0` is `-l` inside the script.
        // The wrapper sets `PATH` after `/etc/profile` has reordered it,
        // which keeps the fake `id`/`getent` first.
        process.arguments = [
            "-l", "-c",
            "PATH=\(quote(bin.path))\nexport PATH\n" + PtyLaunch.bootstrap,
            "-l"
        ]

        var environment: [String: String] = [
            "HOME": home.path,
            "SHELL": "/bin/sh",
            "USER": "wrong-user",
            "LOGNAME": "wrong-user",
            "TERM": "xterm-256color",
            "LANG": "C.UTF-8",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"
        ]
        for (key, value) in overrides {
            environment[key] = value
        }
        process.environment = environment
        process.standardInput = input
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        try? input.close()

        let finished = exited.wait(timeout: .now() + 15) == .success
        var timedOut = !finished
        if !finished {
            process.terminate()
            if exited.wait(timeout: .now() + 3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 2)
                timedOut = true
            }
        }

        let output = String(
            decoding: outputPipe.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        )
        let error = String(
            decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        )
        return LaunchResult(
            output: output,
            error: error,
            status: process.terminationStatus,
            timedOut: timedOut
        )
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuackCodeTerminalLaunch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        return root
    }

    private func makeDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func writeProfile(_ name: String, in home: URL, content: String) throws {
        let text = content.hasSuffix("\n") ? content : content + "\n"
        try text.write(to: home.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private func writeScript(_ content: String, to url: URL) throws {
        try content.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path
        )
    }

    private func writeDSCl(in bin: URL, shell: String, home: String) throws {
        let script = """
        #!/bin/sh
        if [ "$1" = "." ] && [ "$2" = "-read" ] && [ "$3" = \(quote("/Users/\(account)")) ]; then
        case "$4" in
        UserShell) printf 'UserShell: %s\\n' \(quote(shell)) ;;
        NFSHomeDirectory) printf 'NFSHomeDirectory: %s\\n' \(quote(home)) ;;
        esac
        fi
        """
        try writeScript(script, to: bin.appendingPathComponent("dscl"))
    }

    private func writeGetent(
        in bin: URL,
        account: String? = nil,
        shell: String,
        home: String
    ) throws {
        let name = account ?? self.account
        let entry = "\(name):x:501:20:Tester:\(home):\(shell)"
        let script = """
        #!/bin/sh
        if [ "$1" = "passwd" ] && [ "$2" = \(quote(name)) ]; then
        printf '%s\\n' \(quote(entry))
        fi
        """
        try writeScript(script, to: bin.appendingPathComponent("getent"))
    }

    private func writeID(in bin: URL, shell: String, home: String) throws {
        let entry = "\(account):********:501:20::0:0:Tester:\(home):\(shell)"
        let script = """
        #!/bin/sh
        case "$1" in
        -un) printf '%s\\n' \(quote(account)) ;;
        -P) printf '%s\\n' \(quote(entry)) ;;
        *) if [ -x /usr/bin/id ]; then exec /usr/bin/id "$@"; fi ;;
        esac
        """
        try writeScript(script, to: bin.appendingPathComponent("id"))
    }

    private func logLines(_ url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map(String.init)
    }

    private func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
#endif
