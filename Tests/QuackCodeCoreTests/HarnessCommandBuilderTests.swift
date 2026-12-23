import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessCommandBuilderTests: XCTestCase {
    private func collect(
        _ stream: AsyncThrowingStream<HarnessCommandEvent, Error>
    ) async throws -> [HarnessCommandEvent] {
        var events: [HarnessCommandEvent] = []
        for try await event in stream {
            events.append(event)
        }
        return events
    }

    // MARK: - 1. Script quoting

    func testCheckScriptQuotesEveryUserValue() {
        let directory = "/tmp/a b'c;$(id)"
        let command = "claude"
        let nonce = "0123456789abcdef"
        let script = HarnessCommandBuilder.check(
            kind: .claudeCode,
            command: command,
            directory: directory,
            nonce: nonce
        )
        let lines = script.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 8)

        let quotedDirectory = ShellQuote.single(directory)
        let quotedCommand = ShellQuote.single(command)
        XCTAssertEqual(
            lines[0],
            "cd \(quotedDirectory) >/dev/null 2>&1 && printf 'DIR_OK\\n' || printf 'DIR_MISSING\\n'"
        )
        XCTAssertEqual(
            lines[1],
            "CMD_PATH=$(command -v \(quotedCommand) 2>/dev/null || true)"
        )
        XCTAssertEqual(
            lines[2],
            "if [ -n \"$CMD_PATH\" ]; then printf 'CMD %s\\n' \"$CMD_PATH\"; else printf 'CMD\\n'; fi"
        )
        XCTAssertEqual(
            lines[3],
            "VERSION_OUTPUT=$(\(quotedCommand) --version 2>&1)"
        )
        XCTAssertEqual(lines[4], "VERSION_STATUS=$?")
        XCTAssertEqual(
            lines[5],
            "VERSION_LINE=$(printf '%s\\n' \"$VERSION_OUTPUT\" | head -n 1)"
        )
        XCTAssertEqual(lines[6], "printf 'VERSION %s\\n' \"$VERSION_LINE\"")
        XCTAssertEqual(
            lines[7],
            "printf '\\n__QC_DONE_\(nonce) %d\\n' \"$VERSION_STATUS\""
        )

        XCTAssertTrue(script.contains(quotedDirectory))
        XCTAssertTrue(script.contains(quotedCommand))
        XCTAssertFalse(script.contains("cd /tmp/a b'c;$(id)"))
        XCTAssertFalse(script.contains("cd /tmp/a b'c;"))
    }

    // MARK: - 2. Marker always prints

    func testCheckScriptPrintsMarkerOnEveryPath() {
        let nonce = "fedcba9876543210"
        let script = HarnessCommandBuilder.check(
            kind: .codex,
            command: "codex",
            directory: "/demo",
            nonce: nonce
        )
        let lines = script.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 8)
        XCTAssertEqual(lines.last, "printf '\\n__QC_DONE_\(nonce) %d\\n' \"$VERSION_STATUS\"")
        for marker in [
            "DIR_OK", "DIR_MISSING", "CMD", "VERSION", "command -v",
            "--version", "2>&1", "head -n 1", "VERSION_STATUS"
        ] {
            XCTAssertTrue(script.contains(marker), "Missing \(marker) in check script")
        }
        XCTAssertFalse(script.contains("exit "))

        // Kind does not alter the shell check for the same command/directory/nonce.
        let otherKind = HarnessCommandBuilder.check(
            kind: .claudeCode,
            command: "codex",
            directory: "/demo",
            nonce: nonce
        )
        XCTAssertEqual(script, otherKind)
    }

    // MARK: - 3. Check parser fixtures

    func testCheckParserParsesSuccessAndFailures() {
        let success = HarnessCheckParser.parse(
            output: "DIR_OK\nCMD /usr/local/bin/claude\nVERSION 1.2.3\n",
            exitCode: 0,
            kind: .claudeCode
        )
        XCTAssertEqual(
            success,
            HarnessCheckResult(
                kind: .claudeCode,
                executablePath: "/usr/local/bin/claude",
                version: "1.2.3",
                directoryExists: true,
                configFound: false,
                failure: nil
            )
        )
        XCTAssertTrue(success.succeeded)

        let missingDirectory = HarnessCheckParser.parse(
            output: "DIR_MISSING\nCMD /usr/local/bin/claude\nVERSION 1\n",
            exitCode: 0,
            kind: .claudeCode
        )
        XCTAssertFalse(missingDirectory.directoryExists)
        XCTAssertEqual(missingDirectory.executablePath, "/usr/local/bin/claude")
        XCTAssertEqual(missingDirectory.version, "1")
        XCTAssertEqual(missingDirectory.failure, .directoryMissing)
        XCTAssertFalse(missingDirectory.succeeded)

        let missingCommand = HarnessCheckParser.parse(
            output: "DIR_OK\nCMD\nVERSION\n",
            exitCode: 0,
            kind: .codex
        )
        XCTAssertTrue(missingCommand.directoryExists)
        XCTAssertNil(missingCommand.executablePath)
        XCTAssertNil(missingCommand.version)
        XCTAssertEqual(missingCommand.failure, .commandNotFound)
        XCTAssertFalse(missingCommand.succeeded)

        let failed = HarnessCheckParser.parse(
            output: "DIR_OK\nCMD /usr/local/bin/claude\nVERSION error line\n",
            exitCode: 1,
            kind: .antigravity
        )
        XCTAssertTrue(failed.directoryExists)
        XCTAssertEqual(failed.executablePath, "/usr/local/bin/claude")
        XCTAssertEqual(failed.version, "error line")
        XCTAssertEqual(
            failed.failure,
            .executionFailed(exitCode: 1, line: "error line")
        )
        XCTAssertFalse(failed.succeeded)

        let missingVersion = HarnessCheckParser.parse(
            output: "DIR_OK\nCMD /usr/local/bin/claude\n",
            exitCode: 0,
            kind: .claudeCode
        )
        XCTAssertNil(missingVersion.version)
        XCTAssertEqual(
            missingVersion.failure,
            .executionFailed(exitCode: 0, line: nil)
        )
        XCTAssertFalse(missingVersion.succeeded)

        let noisy = HarnessCheckParser.parse(
            output: "noise\r\n  DIR_OK  \r\nCMD /bin/claude\r\nunknown line\r\nVERSION 9.9\r\n__QC_DONE_0123456789abcdef 0\r\n",
            exitCode: 0,
            kind: .claudeCode
        )
        XCTAssertEqual(noisy.executablePath, "/bin/claude")
        XCTAssertEqual(noisy.version, "9.9")
        XCTAssertNil(noisy.failure)
        XCTAssertTrue(noisy.succeeded)
        XCTAssertFalse(noisy.configFound)
    }

    // MARK: - 4. Demo check

    func testDemoCheckTransportAndFixtureResults() async throws {
        let expectedCommands: [(HarnessKind, String)] = [
            (.claudeCode, "claude"),
            (.codex, "codex"),
            (.antigravity, "agy")
        ]
        for (kind, command) in expectedCommands {
            let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: kind))
            let request = HarnessCommandRequest(
                profile: connection.sshProfile,
                script: "ignored",
                nonce: "0123456789abcdef",
                password: "",
                timeout: nil
            )
            let events = try await collect(DemoHarnessTransport(kind: kind).run(request: request))
            let payload = "DIR_OK\nCMD /demo/\(command)\nVERSION demo\n"
            XCTAssertEqual(
                events,
                [.output(Data(payload.utf8)), .exited(0)],
                "Unexpected demo events for \(kind)"
            )
            let parsed = HarnessCheckParser.parse(
                output: payload,
                exitCode: 0,
                kind: kind
            )
            XCTAssertEqual(parsed, HarnessDemoFixtures.checkResult(kind: kind))
            XCTAssertEqual(parsed.version, "demo")
            XCTAssertEqual(parsed.executablePath, "/demo/\(command)")
            XCTAssertTrue(parsed.directoryExists)
            XCTAssertFalse(parsed.configFound)
            XCTAssertNil(parsed.failure)
            XCTAssertEqual(parsed.kind, kind)
        }
    }
}
