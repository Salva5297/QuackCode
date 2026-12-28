import Foundation
import XCTest
@testable import QuackCodeCore

/// Live checks against real harness binaries. They are skipped by default so
/// `swift test` stays fast and offline; `Docs/scripts/harness-test-env.sh`
/// installs every CLI into an isolated directory and sets
/// `QUACKCODE_LIVE_HARNESSES=1` to run them.
final class HarnessLiveTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private struct ProcessOutput {
        let status: Int32
        let stdout: Data
        let stderr: Data
        let timedOut: Bool

        var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
        var stderrText: String { String(decoding: stderr, as: UTF8.self) }
    }

    private final class DataBox: @unchecked Sendable {
        var value = Data()
    }

    private func requireLiveHarnesses() throws {
        guard ProcessInfo.processInfo.environment["QUACKCODE_LIVE_HARNESSES"] == "1" else {
            throw XCTSkip("Set QUACKCODE_LIVE_HARNESSES=1 or run Docs/scripts/harness-test-env.sh")
        }
    }

    private func findExecutable(_ command: String) -> String? {
        let pathList = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        for directory in pathList.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory))
                .appendingPathComponent(command)
                .path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private func makeTemporaryDirectory(_ prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    private func isolatedEnvironment() throws -> [String: String] {
        let home = try makeTemporaryDirectory("quackcode-harness-home")
        let fileManager = FileManager.default
        for relative in [".codex", ".claude", ".config", ".local/share", ".cache", ".gemini/antigravity-cli"] {
            try fileManager.createDirectory(
                at: home.appendingPathComponent(relative, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        environment["CODEX_HOME"] = home.appendingPathComponent(".codex", isDirectory: true).path
        environment["CLAUDE_CONFIG_DIR"] = home.appendingPathComponent(".claude", isDirectory: true).path
        environment["XDG_CONFIG_HOME"] = home.appendingPathComponent(".config", isDirectory: true).path
        environment["XDG_DATA_HOME"] = home.appendingPathComponent(".local/share", isDirectory: true).path
        environment["XDG_CACHE_HOME"] = home.appendingPathComponent(".cache", isDirectory: true).path
        return environment
    }

    private func runProcess(
        _ executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        stdin: Data? = nil,
        keepStdinOpenFor delay: TimeInterval = 0,
        timeout: TimeInterval = 30
    ) throws -> ProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let exitSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSemaphore.signal() }
        try process.run()

        let inputHandle = inputPipe.fileHandleForWriting
        if let stdin {
            try inputHandle.write(contentsOf: stdin)
        }
        if delay > 0 {
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                try? inputHandle.close()
            }
        } else {
            try? inputHandle.close()
        }

        let outputBox = DataBox()
        let errorBox = DataBox()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outputBox.value = outputPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errorBox.value = errorPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let waitResult = exitSemaphore.wait(timeout: .now() + timeout)
        let timedOut = waitResult == .timedOut
        if timedOut {
            process.terminate()
            _ = exitSemaphore.wait(timeout: .now() + 5)
        }
        _ = readGroup.wait(timeout: .now() + 5)
        let status = process.isRunning ? -1 : process.terminationStatus
        return ProcessOutput(
            status: status,
            stdout: outputBox.value,
            stderr: errorBox.value,
            timedOut: timedOut
        )
    }

    private func connection(
        for kind: HarnessKind,
        directory: URL
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Live",
            kind: kind,
            host: "127.0.0.1",
            port: 22,
            username: "live",
            directory: directory.path,
            command: kind.defaultCommand ?? ""
        )
    }

    // MARK: - 1. Installation

    func testEveryHarnessIsInstalledAndReportsItsVersion() throws {
        try requireLiveHarnesses()
        for kind in HarnessKind.cliKinds {
            let command = try XCTUnwrap(kind.defaultCommand, "Missing default command for \(kind)")
            let executable = try XCTUnwrap(
                findExecutable(command),
                "\(command) is not on PATH; run Docs/scripts/harness-test-env.sh install"
            )
            let output = try runProcess(executable, arguments: ["--version"], timeout: 20)
            XCTAssertFalse(output.timedOut, "\(command) --version timed out")
            XCTAssertEqual(output.status, 0, "\(command) --version failed: \(output.stderrText)")
            let version = (output.stdoutText + "\n" + output.stderrText)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertFalse(version.isEmpty, "\(command) --version produced no output")
        }
    }

    // MARK: - 2. Check script

    func testCheckScriptSucceedsForEveryInstalledHarness() throws {
        try requireLiveHarnesses()
        let projectDirectory = try makeTemporaryDirectory("quackcode-harness-project")
        for kind in HarnessKind.cliKinds {
            let command = try XCTUnwrap(kind.defaultCommand)
            _ = try XCTUnwrap(findExecutable(command), "\(command) is not installed")
            let script = HarnessCommandBuilder.check(
                kind: kind,
                command: command,
                directory: projectDirectory.path,
                nonce: nonce
            )
            let output = try runProcess(
                "/bin/sh",
                arguments: ["-c", script],
                environment: try isolatedEnvironment(),
                timeout: 20
            )
            XCTAssertFalse(output.timedOut, "check script timed out for \(command)")
            let parsed = HarnessCheckParser.parse(
                output: output.stdoutText,
                exitCode: Int(output.status),
                kind: kind
            )
            XCTAssertEqual(parsed.kind, kind)
            XCTAssertNil(parsed.failure, "\(command) check failed: \(parsed.failure?.message ?? "unknown") \(output.stderrText)")
            XCTAssertTrue(parsed.directoryExists, "\(command) check missed the directory")
            XCTAssertNotNil(parsed.executablePath, "\(command) check missed the executable")
            XCTAssertNotNil(parsed.version, "\(command) check missed the version")
            XCTAssertTrue(parsed.succeeded, "\(command) check did not succeed")
        }
    }

    // MARK: - 3. Server modes

    func testEveryHarnessAnswersItsServerModeHandshake() throws {
        try requireLiveHarnesses()
        let projectDirectory = try makeTemporaryDirectory("quackcode-harness-server")
        let environment = try isolatedEnvironment()

        for kind in HarnessKind.cliKinds {
            let connection = connection(for: kind, directory: projectDirectory)
            switch kind {
            case .claudeCode:
                try assertClaudeServerMode(connection: connection, environment: environment)
            case .codex:
                try assertCodexServerMode(connection: connection, environment: environment)
            case .antigravity, .openCode:
                try assertACPServerMode(connection: connection, environment: environment)
            case .localModel:
                XCTFail("Local model is not a CLI harness")
            }
        }
    }

    private func assertClaudeServerMode(
        connection: HarnessConnection,
        environment: [String: String]
    ) throws {
        let helpOutput = try runProcess(
            "/usr/bin/env",
            arguments: ["claude", "--help"],
            environment: environment,
            timeout: 20
        )
        XCTAssertFalse(helpOutput.timedOut, "claude --help timed out")
        let help = helpOutput.stdoutText + "\n" + helpOutput.stderrText
        for flag in ["--input-format", "--output-format", "--include-partial-messages"] {
            XCTAssertTrue(help.contains(flag), "claude --help is missing \(flag)")
        }

        let script = try XCTUnwrap(
            ClaudeInteractiveCommandBuilder.interactiveRun(
                connection: connection,
                resumeSessionID: nil,
                nonce: nonce
            ),
            "Claude interactive script could not be built"
        )
        let userMessage = ClaudeInteractiveInput.userMessage(prompt: "ping")
        let output = try runProcess(
            "/bin/sh",
            arguments: ["-c", script],
            environment: environment,
            stdin: userMessage,
            keepStdinOpenFor: 2.0,
            timeout: 45
        )
        XCTAssertFalse(output.timedOut, "claude interactive server mode timed out")
        var decoder = ClaudeStreamDecoder()
        var events: [HarnessStreamEvent] = []
        for line in output.stdoutText.components(separatedBy: .newlines) where line.hasPrefix("{") {
            events.append(contentsOf: decoder.consume(Data((line + "\n").utf8)))
        }
        events.append(contentsOf: decoder.finish(exitCode: Int(output.status)))
        XCTAssertTrue(
            events.contains { if case .sessionStarted(let sessionID, _) = $0 { return !sessionID.isEmpty }; return false },
            "claude interactive server mode did not emit a session/init event: \(output.stderrText)"
        )
    }

    private func assertCodexServerMode(
        connection: HarnessConnection,
        environment: [String: String]
    ) throws {
        let script = CodexHarnessCommandBuilder.appServer(connection: connection, nonce: nonce)
        var driver = CodexAppServerDriver(
            connection: connection,
            prompt: "ping",
            resumeSessionID: nil
        )
        let initialize = try XCTUnwrap(driver.start().first, "Codex app-server had no initialize request")
        let output = try runProcess(
            "/bin/sh",
            arguments: ["-c", script],
            environment: environment,
            stdin: initialize,
            keepStdinOpenFor: 2.0,
            timeout: 30
        )
        XCTAssertFalse(output.timedOut, "codex app-server timed out")
        var framer = CodexAppServerLineFramer()
        var messages = framer.consume(output.stdout)
        messages.append(contentsOf: framer.finish())
        let responses = messages.compactMap { message -> JSONValue? in
            if case .response(let id, let result) = message, id == .number(0) {
                return result
            }
            return nil
        }
        XCTAssertFalse(
            responses.isEmpty,
            "codex app-server did not answer initialize: \(output.stdoutText) \(output.stderrText)"
        )
        XCTAssertFalse(
            messages.contains { if case .error = $0 { return true }; return false },
            "codex app-server returned an error for initialize: \(output.stdoutText)"
        )
    }

    private func assertACPServerMode(
        connection: HarnessConnection,
        environment: [String: String]
    ) throws {
        let script: String
        switch connection.kind {
        case .antigravity:
            script = AntigravityHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
        case .openCode:
            script = OpenCodeHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
        default:
            XCTFail("Unexpected ACP kind \(connection.kind)")
            return
        }
        var driver = ACPClientDriver(
            connection: connection,
            prompt: "ping",
            resumeSessionID: nil
        )
        let initialize = try XCTUnwrap(driver.start().first, "ACP client had no initialize request")
        var input = initialize
        if input.last != 0x0A { input.append(0x0A) }
        input.append(ACPCodec.encodeRequest(
            id: .number(1),
            method: "session/new",
            params: .object([
                "cwd": .string(connection.directory),
                "mcpServers": .array([])
            ])
        ))
        let output = try runProcess(
            "/bin/sh",
            arguments: ["-c", script],
            environment: environment,
            stdin: input,
            keepStdinOpenFor: 2.5,
            timeout: 30
        )
        XCTAssertFalse(output.timedOut, "\(connection.kind) ACP server timed out")
        var framer = ACPLineFramer()
        var messages: [ACPMessage] = []
        for line in output.stdoutText.components(separatedBy: .newlines) where line.hasPrefix("{") {
            messages.append(contentsOf: framer.consume(Data((line + "\n").utf8)))
        }
        messages.append(contentsOf: framer.finish())
        let response = messages.compactMap { message -> JSONValue? in
            if case .response(let id, let result) = message, id == .number(0) {
                return result
            }
            return nil
        }.first
        XCTAssertNotNil(
            response,
            "\(connection.kind) ACP server did not answer initialize: \(output.stdoutText) \(output.stderrText)"
        )
        XCTAssertEqual(
            response?["protocolVersion"]?.intValue,
            1,
            "\(connection.kind) ACP server returned an unexpected protocol version: \(output.stdoutText)"
        )

        let sessionMessage = messages.first { message in
            switch message {
            case .response(let id, _), .error(let id, _, _, _):
                return id == .number(1)
            default:
                return false
            }
        }
        switch sessionMessage {
        case .response(_, let result):
            let sessionID = result["sessionId"]?.stringValue ?? ""
            XCTAssertFalse(
                sessionID.isEmpty,
                "\(connection.kind) ACP session/new returned no session id: \(output.stdoutText)"
            )
        case .error(_, _, let message, _):
            if connection.kind == .antigravity {
                XCTAssertTrue(
                    message.lowercased().contains("auth"),
                    "agy ACP session/new failed for a non-auth reason: \(message)"
                )
            } else {
                XCTFail("\(connection.kind) ACP session/new failed: \(message)")
            }
        default:
            XCTFail(
                "\(connection.kind) ACP server did not answer session/new: \(output.stdoutText) \(output.stderrText)"
            )
        }
    }

    // MARK: - 4. Configuration discovery scripts

    func testConfigDiscoveryScriptsRunForEveryInstalledHarness() throws {
        try requireLiveHarnesses()
        for kind in HarnessKind.cliKinds {
            let projectDirectory = try makeTemporaryDirectory("quackcode-harness-config")
            let instructions = "# Live harness\n\nConfiguration discovery test.\n"
            try instructions.write(
                to: projectDirectory.appendingPathComponent("AGENTS.md"),
                atomically: true,
                encoding: .utf8
            )
            var environment = try isolatedEnvironment()
            if kind == .openCode {
                let configRoot = try makeTemporaryDirectory("quackcode-xdg-config")
                let openCodeConfig = configRoot.appendingPathComponent("opencode", isDirectory: true)
                try FileManager.default.createDirectory(at: openCodeConfig, withIntermediateDirectories: true)
                try #"{"model":"openai/gpt-5-codex"}"#.write(
                    to: openCodeConfig.appendingPathComponent("opencode.json"),
                    atomically: true,
                    encoding: .utf8
                )
                environment["XDG_CONFIG_HOME"] = configRoot.path
            }
            let script: String
            switch kind {
            case .claudeCode:
                script = ClaudeHarnessCommandBuilder.config(directory: projectDirectory.path, nonce: nonce)
            case .codex:
                script = CodexHarnessCommandBuilder.config(directory: projectDirectory.path, nonce: nonce)
            case .antigravity:
                script = AntigravityHarnessCommandBuilder.config(directory: projectDirectory.path, nonce: nonce)
            case .openCode:
                script = OpenCodeHarnessCommandBuilder.config(directory: projectDirectory.path, nonce: nonce)
            case .localModel:
                XCTFail("Local model is not a CLI harness")
                continue
            }
            let output = try runProcess(
                "/bin/sh",
                arguments: ["-c", script],
                environment: environment,
                timeout: 20
            )
            XCTAssertFalse(output.timedOut, "\(kind) config script timed out")
            XCTAssertEqual(output.status, 0, "\(kind) config script failed: \(output.stderrText)")
            XCTAssertTrue(
                output.stdoutText.contains("__QC_DONE_\(nonce) 0"),
                "\(kind) config script did not print its sentinel: \(output.stderrText)"
            )
            let items: [HarnessConfigItem]
            switch kind {
            case .claudeCode:
                items = ClaudeConfigParser.inventory(output: output.stdoutText, nonce: nonce)
            case .codex:
                items = CodexConfigParser.inventory(output: output.stdoutText, nonce: nonce)
            case .antigravity:
                items = AntigravityConfigParser.inventory(output: output.stdoutText, nonce: nonce)
            case .openCode:
                items = OpenCodeConfigParser.inventory(output: output.stdoutText, nonce: nonce)
            case .localModel:
                items = []
            }
            XCTAssertTrue(
                items.contains { $0.name == "AGENTS.md" && $0.category == .instructions },
                "\(kind) config inventory did not report AGENTS.md: \(items.map(\.id))"
            )
            if kind == .openCode {
                XCTAssertTrue(
                    items.contains {
                        $0.category == .settings && $0.name == "model" && $0.detail == "openai/gpt-5-codex"
                    },
                    "OpenCode config did not read XDG_CONFIG_HOME: \(items.map(\.id))"
                )
            }
        }
    }
}
