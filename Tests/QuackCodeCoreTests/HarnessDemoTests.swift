import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessDemoTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func collect(_ stream: AsyncThrowingStream<HarnessCommandEvent, Error>) async throws -> [HarnessCommandEvent] {
        var events: [HarnessCommandEvent] = []
        for try await event in stream {
            events.append(event)
        }
        return events
    }

    private func demoConnection() throws -> HarnessConnection {
        try XCTUnwrap(HarnessDemoFixtures.connection(kind: .claudeCode))
    }

    private func allFields(_ items: [HarnessConfigItem]) -> String {
        items.map { [$0.id, $0.name, $0.detail ?? "", $0.path ?? "", $0.scope ?? ""].joined(separator: " ") }
            .joined(separator: "\n")
    }

    // MARK: - 1. Demo config

    func testDemoClaudeConfigFixtureParsesWithoutSecrets() async throws {
        let script = ClaudeHarnessCommandBuilder.config(directory: "/demo", nonce: nonce)
        let request = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: script,
            nonce: nonce
        )
        let events = try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: request))
        XCTAssertEqual(events.count, 2)
        guard case .output(let data) = events[0] else {
            return XCTFail("Missing config output")
        }
        XCTAssertEqual(events[1], .exited(0))
        let output = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(output.contains("claude.json"))

        var items: [HarnessConfigItem] = []
        withLanguage(.english) {
            items = ClaudeConfigParser.inventory(output: output, nonce: nonce)
        }
        let hooks = items.filter { $0.category == .hooks }
        XCTAssertEqual(Set(hooks.map(\.name)), ["PreToolUse", "Stop"])
        XCTAssertEqual(hooks.count, 2)
        XCTAssertTrue(hooks.allSatisfy { $0.detail == "1 handler" })
        XCTAssertEqual(items.first { $0.category == .settings }?.detail, "claude-sonnet-4-5")
        let mcp = items.first { $0.category == .mcp }
        XCTAssertEqual(mcp?.name, "demo-tools")
        XCTAssertEqual(mcp?.detail, "stdio")
        let agent = items.first { $0.category == .agents }
        XCTAssertEqual(agent?.name, "reviewer")
        XCTAssertEqual(agent?.detail, "Reviews pull requests")
        XCTAssertTrue(items.contains { $0.category == .instructions && $0.name == "CLAUDE.md" })

        let fields = allFields(items)
        for token in ["SECRET", "TOKEN", "env", "headers"] {
            XCTAssertFalse(fields.contains(token), "Demo config leaked \(token)")
        }
    }

    // MARK: - 2. Demo sessions and read

    func testDemoClaudeSessionsAndReadUseSameParser() async throws {
        let sessionsScript = ClaudeHarnessCommandBuilder.sessions(nonce: nonce)
        let sessionsRequest = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: sessionsScript,
            nonce: nonce
        )
        let sessionsEvents = try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: sessionsRequest))
        XCTAssertEqual(sessionsEvents.count, 2)
        guard case .output(let sessionsData) = sessionsEvents[0] else {
            return XCTFail("Missing sessions output")
        }
        XCTAssertEqual(sessionsEvents[1], .exited(0))
        let sessionsOutput = String(decoding: sessionsData, as: UTF8.self)
        let summaries = ClaudeSessionParser.parseSummaries(output: sessionsOutput, nonce: nonce)
        XCTAssertEqual(summaries.count, 1)
        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.id, HarnessDemoFixtures.claudeSessionID)
        XCTAssertEqual(summary.title, "Revisa el login")
        XCTAssertEqual(summary.directory, "/demo")
        XCTAssertEqual(summary.updatedAt, ClaudeSessionParser.parseDate("2026-12-22T10:00:05.000Z"))
        XCTAssertEqual(summary.path, HarnessDemoFixtures.claudeSessionPath)
        XCTAssertEqual(ClaudeSessionParser.filter(summaries, directory: "/demo").map(\.id), [summary.id])

        let readScript = ClaudeHarnessCommandBuilder.readSession(path: try XCTUnwrap(summary.path), nonce: nonce)
        let readRequest = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: readScript,
            nonce: nonce
        )
        let readEvents = try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: readRequest))
        XCTAssertEqual(readEvents.count, 2)
        guard case .output(let readData) = readEvents[0] else {
            return XCTFail("Missing read output")
        }
        XCTAssertEqual(readEvents[1], .exited(0))
        let transcript = ClaudeSessionParser.parseTranscript(content: String(decoding: readData, as: UTF8.self))
        XCTAssertFalse(transcript.truncated)
        XCTAssertEqual(transcript.messages.map(\.role), [.user, .assistant, .tool, .assistant])
        XCTAssertEqual(transcript.messages.map(\.text), [
            "Revisa el login",
            "Voy a revisar.",
            "Read › src/login.ts",
            "Listo: el login usa tokens de sesión."
        ])
    }

    // MARK: - 3. Demo run stream

    func testDemoClaudeRunStreamUsesSameDecoderAndIsDeterministic() async throws {
        let connection = try demoConnection()
        let script = ClaudeHarnessCommandBuilder.run(prompt: "hola", connection: connection, resumeSessionID: nil, nonce: nonce)
        let request = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce,
            timeout: nil,
            streaming: true
        )

        func eventsForRun() async throws -> [HarnessCommandEvent] {
            try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: request))
        }
        let first = try await eventsForRun()
        let second = try await eventsForRun()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, 6)

        var decoder = ClaudeStreamDecoder()
        var decoded: [HarnessStreamEvent] = []
        var outputString = ""
        for event in first {
            switch event {
            case .output(let data):
                outputString += String(decoding: data, as: UTF8.self)
                decoded.append(contentsOf: decoder.consume(data))
            case .exited(let code):
                XCTAssertEqual(code, 0)
            case .missingSentinel:
                XCTFail("Unexpected missing sentinel")
            }
        }
        decoded.append(contentsOf: decoder.finish(exitCode: 0))
        XCTAssertEqual(decoded, [
            .sessionStarted(sessionID: HarnessDemoFixtures.claudeSessionID, model: HarnessDemoFixtures.claudeModel),
            .textDelta("Voy "),
            .textDelta("a revisar."),
            .usage(HarnessTokenUsage(input: 1200, output: 80)),
            .result(text: "Voy a revisar.", sessionID: HarnessDemoFixtures.claudeSessionID, isError: false)
        ])
        XCTAssertEqual(first.filter { if case .output = $0 { return true }; return false }.count, 5)
        XCTAssertTrue(outputString.hasSuffix("\n"))
        XCTAssertFalse(outputString.contains("AskUserQuestion"))
        XCTAssertFalse(outputString.contains("control_request"))
    }

    // MARK: - 4. Check behavior and first-line dispatch

    func testDemoTransportKeepsCheckBehaviorAndUnknownScriptFallback() async throws {
        for kind in HarnessKind.cliKinds {
            let command = kind.defaultCommand ?? "demo"
            let checkScript = HarnessCommandBuilder.check(
                kind: kind,
                command: command,
                directory: "/demo",
                nonce: nonce
            )
            for script in [checkScript, "ignored"] {
                let request = HarnessCommandRequest(
                    profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
                    script: script,
                    nonce: nonce
                )
                let events = try await collect(DemoHarnessTransport(kind: kind).run(request: request))
                XCTAssertEqual(
                    events,
                    [.output(Data("DIR_OK\nCMD /demo/\(command)\nVERSION demo\n".utf8)), .exited(0)]
                )
            }
        }

        let claudeRequest = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: "# qc:claude-config",
            nonce: nonce
        )
        let configEvents = try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: claudeRequest))
        guard case .output(let configData) = configEvents[0] else {
            return XCTFail("Missing config payload")
        }
        XCTAssertTrue(String(decoding: configData, as: UTF8.self).contains("CONFIG_FILE"))

        let fallbackScripts = [
            "# other\n# qc:claude-config\n",
            " # qc:claude-config",
            "# qc:claude-config-extra"
        ]
        for script in fallbackScripts {
            let request = HarnessCommandRequest(
                profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
                script: script,
                nonce: nonce
            )
            let events = try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: request))
            XCTAssertEqual(
                events,
                [.output(Data("DIR_OK\nCMD /demo/claude\nVERSION demo\n".utf8)), .exited(0)],
                "Script should fall back to check: \(script)"
            )
        }

        let nonClaudeRequest = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: "# qc:claude-config",
            nonce: nonce
        )
        let nonClaudeEvents = try await collect(DemoHarnessTransport(kind: .codex).run(request: nonClaudeRequest))
        XCTAssertEqual(
            nonClaudeEvents,
            [.output(Data("DIR_OK\nCMD /demo/codex\nVERSION demo\n".utf8)), .exited(0)]
        )

        let demo = try demoConnection()
        XCTAssertTrue(demo.isDemo)
        XCTAssertNil(demo.model)
        XCTAssertEqual(demo.directory, "/demo")
    }

    // MARK: - 5. Demo Codex config

    func testDemoCodexConfigFixtureParsesWithoutSecrets() async throws {
        let script = CodexHarnessCommandBuilder.config(directory: "/demo", nonce: nonce)
        let request = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: script,
            nonce: nonce
        )
        let events = try await collect(DemoHarnessTransport(kind: .codex).run(request: request))
        XCTAssertEqual(events.count, 2)
        guard case .output(let data) = events[0] else {
            return XCTFail("Missing Codex config output")
        }
        XCTAssertEqual(events[1], .exited(0))
        let output = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(output.contains("auth.json"))

        let items = CodexConfigParser.inventory(output: output, nonce: nonce)
        XCTAssertEqual(items.map(\.id), [
            "instructions:AGENTS.md",
            "settings:user:~/.codex/config.toml:approval_policy",
            "settings:user:~/.codex/config.toml:model",
            "settings:user:~/.codex/config.toml:model_provider",
            "settings:user:~/.codex/config.toml:sandbox_mode",
            "mcp:user:docs",
            "mcp:user:local"
        ])
        XCTAssertEqual(items.first { $0.category == .instructions }?.name, "AGENTS.md")
        XCTAssertEqual(items.first { $0.name == "approval_policy" }?.detail, "on-request")
        XCTAssertEqual(items.first { $0.name == "model" }?.detail, "gpt-5.2-codex")
        XCTAssertEqual(items.first { $0.name == "model_provider" }?.detail, "openai")
        XCTAssertEqual(items.first { $0.name == "sandbox_mode" }?.detail, "read-only")
        XCTAssertEqual(items.first { $0.id == "mcp:user:docs" }?.detail, "http")
        XCTAssertEqual(items.first { $0.id == "mcp:user:local" }?.detail, "stdio")

        let fields = allFields(items)
        for token in ["SECRET", "SECRET_ENV", "TOKEN", "env", "headers"] {
            XCTAssertFalse(fields.contains(token), "Demo Codex config leaked \(token)")
        }
    }

    // MARK: - 6. Demo Codex rollout

    func testDemoCodexRolloutUsesSameParser() async throws {
        let sessionsScript = CodexHarnessCommandBuilder.sessions(nonce: nonce)
        let sessionsRequest = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: sessionsScript,
            nonce: nonce
        )
        let sessionsEvents = try await collect(DemoHarnessTransport(kind: .codex).run(request: sessionsRequest))
        XCTAssertEqual(sessionsEvents.count, 2)
        guard case .output(let sessionsData) = sessionsEvents[0] else {
            return XCTFail("Missing Codex sessions output")
        }
        XCTAssertEqual(sessionsEvents[1], .exited(0))
        let sessionsOutput = String(decoding: sessionsData, as: UTF8.self)
        let summaries = CodexSessionParser.parseSummaries(output: sessionsOutput, nonce: nonce)
        XCTAssertEqual(summaries.count, 1)
        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.id, HarnessDemoFixtures.codexSessionID)
        XCTAssertEqual(summary.title, "Resume el repo")
        XCTAssertEqual(summary.directory, "/demo")
        XCTAssertEqual(summary.updatedAt, CodexSessionParser.parseDate("2026-12-22T10:00:05.500Z"))
        XCTAssertEqual(summary.path, HarnessDemoFixtures.codexSessionPath)
        XCTAssertEqual(CodexSessionParser.filter(summaries, directory: "/demo").map(\.id), [summary.id])

        let readScript = CodexHarnessCommandBuilder.readSession(path: try XCTUnwrap(summary.path), nonce: nonce)
        let readRequest = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: readScript,
            nonce: nonce
        )
        let readEvents = try await collect(DemoHarnessTransport(kind: .codex).run(request: readRequest))
        XCTAssertEqual(readEvents.count, 2)
        guard case .output(let readData) = readEvents[0] else {
            return XCTFail("Missing Codex read output")
        }
        XCTAssertEqual(readEvents[1], .exited(0))
        let transcript = CodexSessionParser.parseTranscript(content: String(decoding: readData, as: UTF8.self))
        XCTAssertFalse(transcript.truncated)
        XCTAssertEqual(transcript.messages.map(\.role), [.user, .assistant, .tool, .assistant])
        XCTAssertEqual(transcript.messages.map(\.text), [
            "Resume el repo",
            "Voy a mirar el README.",
            "shell › ls",
            "El repo tiene Sources y README."
        ])
        XCTAssertEqual(transcript.messages[2].kind, .tool(name: "shell", detail: "ls"))
    }

    // MARK: - 7. Demo Codex stream

    func testDemoCodexRunStreamUsesSameDecoderAndIsDeterministic() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .codex))
        let scriptResult = CodexHarnessCommandBuilder.run(
            prompt: "hola",
            connection: connection,
            resumeSessionID: nil,
            nonce: nonce
        )
        let script: String
        switch scriptResult {
        case .success(let value):
            script = value
        case .failure(let error):
            return XCTFail("Unexpected failure: \(error)")
        }
        let request = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce,
            timeout: nil,
            streaming: true
        )

        func eventsForRun() async throws -> [HarnessCommandEvent] {
            try await collect(DemoHarnessTransport(kind: .codex).run(request: request))
        }
        let first = try await eventsForRun()
        let second = try await eventsForRun()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, HarnessDemoFixtures.codexRunLines().count + 1)
        XCTAssertEqual(first.last, .exited(0))

        var decoder = CodexStreamDecoder()
        var decoded: [HarnessStreamEvent] = []
        var outputString = ""
        for event in first {
            switch event {
            case .output(let data):
                outputString += String(decoding: data, as: UTF8.self)
                decoded.append(contentsOf: decoder.consume(data))
            case .exited(let code):
                XCTAssertEqual(code, 0)
            case .missingSentinel:
                XCTFail("Unexpected missing sentinel")
            }
        }
        decoded.append(contentsOf: decoder.finish(exitCode: 0))
        XCTAssertEqual(decoded, [
            .sessionStarted(sessionID: HarnessDemoFixtures.codexSessionID, model: nil),
            .toolStarted(name: "command_execution", detail: "bash -lc ls"),
            .toolFinished(name: "command_execution", status: "completed (exit 0)"),
            .assistantText("El repo tiene un README."),
            .usage(HarnessTokenUsage(input: 24763, output: 122, cached: 24448, reasoning: 0)),
            .result(text: nil, sessionID: HarnessDemoFixtures.codexSessionID, isError: false)
        ])
        XCTAssertEqual(first.filter { if case .output = $0 { return true }; return false }.count, 6)
        XCTAssertTrue(outputString.hasSuffix("\n"))
        XCTAssertEqual(
            HarnessDemoFixtures.codexRunLines().filter { $0.contains("\"item_1\"") }.count,
            2
        )
    }

    // MARK: - 8. Demo Codex first-line dispatch

    func testDemoCodexFirstLineDispatchAndCheckFallback() async throws {
        for kind in HarnessKind.cliKinds {
            let command = kind.defaultCommand ?? "demo"
            let checkScript = HarnessCommandBuilder.check(
                kind: kind,
                command: command,
                directory: "/demo",
                nonce: nonce
            )
            for script in [checkScript, "ignored"] {
                let request = HarnessCommandRequest(
                    profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
                    script: script,
                    nonce: nonce
                )
                let events = try await collect(DemoHarnessTransport(kind: kind).run(request: request))
                XCTAssertEqual(
                    events,
                    [.output(Data("DIR_OK\nCMD /demo/\(command)\nVERSION demo\n".utf8)), .exited(0)]
                )
            }
        }

        func events(kind: HarnessKind, script: String) async throws -> [HarnessCommandEvent] {
            let request = HarnessCommandRequest(
                profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
                script: script,
                nonce: nonce
            )
            return try await collect(DemoHarnessTransport(kind: kind).run(request: request))
        }

        let configEvents = try await events(kind: .codex, script: "# qc:codex-config")
        XCTAssertEqual(configEvents.count, 2)
        guard case .output(let configData) = configEvents[0] else {
            return XCTFail("Missing Codex config payload")
        }
        let configOutput = String(decoding: configData, as: UTF8.self)
        XCTAssertTrue(configOutput.contains("CONFIG_FILE"))
        XCTAssertTrue(configOutput.contains("~/.codex/config.toml"))
        XCTAssertTrue(configOutput.contains("AGENTS.md"))

        let sessionsEvents = try await events(kind: .codex, script: "# qc:codex-sessions")
        guard case .output(let sessionsData) = sessionsEvents[0] else {
            return XCTFail("Missing Codex sessions payload")
        }
        let sessionsOutput = String(decoding: sessionsData, as: UTF8.self)
        XCTAssertTrue(sessionsOutput.contains("SESSION_PATH"))
        XCTAssertTrue(sessionsOutput.contains(HarnessDemoFixtures.codexSessionPath))

        let readEvents = try await events(kind: .codex, script: "# qc:codex-read")
        guard case .output(let readData) = readEvents[0] else {
            return XCTFail("Missing Codex read payload")
        }
        let readOutput = String(decoding: readData, as: UTF8.self)
        XCTAssertTrue(readOutput.contains("session_meta"))
        XCTAssertTrue(readOutput.contains("Resume el repo"))

        let runEvents = try await events(kind: .codex, script: "# qc:codex-run")
        XCTAssertEqual(runEvents.count, HarnessDemoFixtures.codexRunLines().count + 1)
        guard case .output(let runData) = runEvents[0] else {
            return XCTFail("Missing Codex run payload")
        }
        XCTAssertTrue(String(decoding: runData, as: UTF8.self).contains("thread.started"))

        let claudeConfigEvents = try await events(kind: .claudeCode, script: "# qc:claude-config")
        guard case .output(let claudeData) = claudeConfigEvents[0] else {
            return XCTFail("Missing Claude config payload")
        }
        XCTAssertTrue(String(decoding: claudeData, as: UTF8.self).contains("CONFIG_FILE"))

        let fallbackScripts = [
            "# other\n# qc:codex-config\n",
            " # qc:codex-config",
            "# qc:codex-config-extra"
        ]
        for script in fallbackScripts {
            let fallbackEvents = try await events(kind: .codex, script: script)
            XCTAssertEqual(
                fallbackEvents,
                [.output(Data("DIR_OK\nCMD /demo/codex\nVERSION demo\n".utf8)), .exited(0)],
                "Script should fall back to check: \(script)"
            )
        }
        let crossKind = try await events(kind: .claudeCode, script: "# qc:codex-config")
        XCTAssertEqual(
            crossKind,
            [.output(Data("DIR_OK\nCMD /demo/claude\nVERSION demo\n".utf8)), .exited(0)]
        )
        let crossKindCodex = try await events(kind: .codex, script: "# qc:claude-config")
        XCTAssertEqual(
            crossKindCodex,
            [.output(Data("DIR_OK\nCMD /demo/codex\nVERSION demo\n".utf8)), .exited(0)]
        )

        let demo = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .codex))
        XCTAssertTrue(demo.isDemo)
        XCTAssertEqual(demo.command, "codex")
        XCTAssertEqual(demo.directory, "/demo")
        XCTAssertNil(demo.model)
    }

    // MARK: - 9. Demo Antigravity config

    func testDemoAntigravityConfigFixtureParsesWithoutSecrets() async throws {
        let script = AntigravityHarnessCommandBuilder.config(directory: "/demo", nonce: nonce)
        let request = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: script,
            nonce: nonce
        )
        let events = try await collect(DemoHarnessTransport(kind: .antigravity).run(request: request))
        XCTAssertEqual(events.count, 2)
        guard case .output(let data) = events[0] else {
            return XCTFail("Missing Antigravity config output")
        }
        XCTAssertEqual(events[1], .exited(0))
        let output = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(output.contains("auth.json"))

        var items: [HarnessConfigItem] = []
        withLanguage(.english) {
            items = AntigravityConfigParser.inventory(output: output, nonce: nonce)
        }
        XCTAssertEqual(items.map(\.id), [
            "instructions:AGENTS.md",
            "hook:project:linter",
            "mcp:project:docs",
            "skill:project:.agents/skills/reviewer/SKILL.md"
        ])
        XCTAssertEqual(items.first { $0.id == "instructions:AGENTS.md" }?.detail, "instructions file present")
        XCTAssertEqual(items.first { $0.id == "hook:project:linter" }?.detail, "PostToolUse, PreToolUse · 2 handlers (command)")
        XCTAssertEqual(items.first { $0.id == "mcp:project:docs" }?.detail, "http · mcp.example.com")
        XCTAssertEqual(items.first { $0.id == "skill:project:.agents/skills/reviewer/SKILL.md" }?.name, "Reviewer")
        XCTAssertEqual(items.first { $0.id == "skill:project:.agents/skills/reviewer/SKILL.md" }?.detail, "Reviews code")

        let fields = allFields(items)
        for token in ["SECRET", "Bearer", "Authorization", "headers", "./scripts", "lint.sh", "check.sh", "mcp.example.com/mcp"] {
            XCTAssertFalse(fields.contains(token), "Demo Antigravity config leaked \(token)")
        }
    }

    // MARK: - 10. Demo Antigravity run stream

    func testDemoAntigravityRunStreamUsesSameDecoderAndIsDeterministic() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .antigravity))
        let scriptResult = AntigravityHarnessCommandBuilder.run(
            prompt: "hola",
            connection: connection,
            nonce: nonce
        )
        let script: String
        switch scriptResult {
        case .success(let value):
            script = value
        case .failure(let error):
            return XCTFail("Unexpected failure: \(error)")
        }
        XCTAssertTrue(script.hasPrefix("# qc:antigravity-run"))
        let request = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce
        )

        func eventsForRun() async throws -> [HarnessCommandEvent] {
            try await collect(DemoHarnessTransport(kind: .antigravity).run(request: request))
        }
        let first = try await eventsForRun()
        let second = try await eventsForRun()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, HarnessDemoFixtures.antigravityRunLines().count + 1)
        XCTAssertEqual(first.last, .exited(0))
        XCTAssertEqual(first.filter { if case .output = $0 { return true }; return false }.count, 5)

        var decoder = AntigravityStreamDecoder()
        var decoded: [HarnessStreamEvent] = []
        var outputString = ""
        for event in first {
            switch event {
            case .output(let data):
                outputString += String(decoding: data, as: UTF8.self)
                decoded.append(contentsOf: decoder.consume(data))
            case .exited(let code):
                XCTAssertEqual(code, 0)
            case .missingSentinel:
                XCTFail("Unexpected missing sentinel")
            }
        }
        decoded.append(contentsOf: decoder.finish(exitCode: 0))
        XCTAssertEqual(decoded, [
            .sessionStarted(sessionID: HarnessDemoFixtures.antigravityConversationID, model: nil),
            .textDelta("El repo"),
            .textDelta(" tiene README."),
            .usage(HarnessTokenUsage(input: 100, output: 8, cached: 0, reasoning: 0)),
            .result(text: nil, sessionID: HarnessDemoFixtures.antigravityConversationID, isError: false)
        ])
        XCTAssertTrue(outputString.hasSuffix("\n"))
    }

    // MARK: - 11. Demo Antigravity text fallback

    func testDemoAntigravityTextFallbackUsesSameDecoder() async throws {
        let request = HarnessCommandRequest(
            profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
            script: "# qc:antigravity-text-fallback",
            nonce: nonce
        )
        let events = try await collect(DemoHarnessTransport(kind: .antigravity).run(request: request))
        XCTAssertEqual(events, [
            .output(Data(HarnessDemoFixtures.antigravityTextFallback.utf8)),
            .exited(0)
        ])

        var decoder = AntigravityStreamDecoder()
        var decoded: [HarnessStreamEvent] = []
        for event in events {
            if case .output(let data) = event {
                decoded.append(contentsOf: decoder.consume(data))
            }
        }
        XCTAssertEqual(decoded, [])
        let finalEvents = decoder.finish(exitCode: 0)
        let fallback = "Respuesta de ejemplo de Antigravity."
        XCTAssertEqual(finalEvents, [
            .textDelta(fallback),
            .result(text: fallback, sessionID: nil, isError: false)
        ])

        var conversation = HarnessConversation(
            connectionID: UUID(uuidString: "EEEEEEEE-EEEE-4EEE-8EEE-EEEEEEEEEEEE")!,
            kind: .antigravity
        )
        var engine = HarnessChatEngine(conversation: conversation)
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: Date(timeIntervalSince1970: 1_000)))
        for event in finalEvents {
            engine.apply(event, now: Date(timeIntervalSince1970: 1_000))
        }
        XCTAssertTrue(engine.finish(exitCode: 0, now: Date(timeIntervalSince1970: 1_000)))
        XCTAssertEqual(engine.conversation.messages.filter { $0.role == .assistant }.map(\.text), [fallback])
        conversation = engine.conversation
        XCTAssertEqual(conversation.messages.count, 2)
    }

    // MARK: - 12. Demo Antigravity first-line dispatch

    func testDemoAntigravityFirstLineDispatchAndCheckFallback() async throws {
        for kind in HarnessKind.cliKinds {
            let command = kind.defaultCommand ?? "demo"
            let checkScript = HarnessCommandBuilder.check(
                kind: kind,
                command: command,
                directory: "/demo",
                nonce: nonce
            )
            for script in [checkScript, "ignored"] {
                let request = HarnessCommandRequest(
                    profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
                    script: script,
                    nonce: nonce
                )
                let events = try await collect(DemoHarnessTransport(kind: kind).run(request: request))
                XCTAssertEqual(
                    events,
                    [.output(Data("DIR_OK\nCMD /demo/\(command)\nVERSION demo\n".utf8)), .exited(0)]
                )
            }
        }

        func events(kind: HarnessKind, script: String) async throws -> [HarnessCommandEvent] {
            let request = HarnessCommandRequest(
                profile: SSHProfile(id: UUID(), host: "demo", port: 22, username: "demo"),
                script: script,
                nonce: nonce
            )
            return try await collect(DemoHarnessTransport(kind: kind).run(request: request))
        }

        let configEvents = try await events(kind: .antigravity, script: "# qc:antigravity-config")
        XCTAssertEqual(configEvents.count, 2)
        guard case .output(let configData) = configEvents[0] else {
            return XCTFail("Missing Antigravity config payload")
        }
        let configOutput = String(decoding: configData, as: UTF8.self)
        XCTAssertTrue(configOutput.contains("CONFIG_PRESENT"))
        XCTAssertTrue(configOutput.contains("CONFIG_FILE"))
        XCTAssertTrue(configOutput.contains(".agents/hooks.json"))

        let runEvents = try await events(kind: .antigravity, script: "# qc:antigravity-run")
        XCTAssertEqual(runEvents.count, HarnessDemoFixtures.antigravityRunLines().count + 1)
        guard case .output(let runData) = runEvents[0] else {
            return XCTFail("Missing Antigravity run payload")
        }
        XCTAssertTrue(String(decoding: runData, as: UTF8.self).contains("\"init\""))

        let textEvents = try await events(kind: .antigravity, script: "# qc:antigravity-text-fallback")
        XCTAssertEqual(textEvents, [
            .output(Data(HarnessDemoFixtures.antigravityTextFallback.utf8)),
            .exited(0)
        ])

        let fallbackScripts = [
            "# other\n# qc:antigravity-config\n",
            " # qc:antigravity-config",
            "# qc:antigravity-config-extra"
        ]
        for script in fallbackScripts {
            let fallbackEvents = try await events(kind: .antigravity, script: script)
            XCTAssertEqual(
                fallbackEvents,
                [.output(Data("DIR_OK\nCMD /demo/agy\nVERSION demo\n".utf8)), .exited(0)],
                "Script should fall back to check: \(script)"
            )
        }
        for kind in [HarnessKind.claudeCode, .codex] {
            let command = kind.defaultCommand ?? "demo"
            let crossKind = try await events(kind: kind, script: "# qc:antigravity-config")
            XCTAssertEqual(
                crossKind,
                [.output(Data("DIR_OK\nCMD /demo/\(command)\nVERSION demo\n".utf8)), .exited(0)]
            )
        }

        let demo = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .antigravity))
        XCTAssertTrue(demo.isDemo)
        XCTAssertEqual(demo.command, "agy")
        XCTAssertEqual(demo.directory, "/demo")
        XCTAssertNil(demo.model)
    }

    // MARK: - 9. Demo interactive Claude questions

    private func processRequest(connection: HarnessConnection) -> HarnessProcessRequest {
        let script = ClaudeInteractiveCommandBuilder.interactiveRun(
            connection: connection,
            resumeSessionID: nil,
            nonce: nonce
        )
        return HarnessProcessRequest(profile: connection.sshProfile, script: script, nonce: nonce)
    }

    private func decodedQuestionBatch(
        from events: [HarnessStreamEvent]
    ) -> HarnessQuestionBatch? {
        events.compactMap { event in
            if case .questionAsked(let batch) = event { return batch }
            return nil
        }.first
    }

    func testDemoClaudeInteractiveQuestionAnswerFlow() async throws {
        let connection = try demoConnection()
        let request = processRequest(connection: connection)

        func runFlow() async throws -> ([HarnessProcessEvent], [HarnessStreamEvent], String, HarnessTokenUsage?) {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: .claudeCode).start(request) { event in
                recorder.append(event)
            }
            XCTAssertTrue(recorder.events.isEmpty, "start must not emit events")
            try await handle.write(ClaudeInteractiveInput.userMessage(prompt: "Revisa el login"))
            var decoder = ClaudeStreamDecoder()
            var decoded: [HarnessStreamEvent] = []
            var consumed = 0
            func consumeNewOutputs() {
                let events = recorder.events
                guard consumed < events.count else { return }
                for event in events[consumed...] {
                    if case .output(let data) = event {
                        decoded.append(contentsOf: decoder.consume(data))
                    }
                }
                consumed = events.count
            }
            consumeNewOutputs()
            let batch = try XCTUnwrap(decodedQuestionBatch(from: decoded))
            XCTAssertEqual(batch.id, "claude:r7")
            XCTAssertEqual(batch.questions.map(\.header), ["Formato", "Secciones"])
            XCTAssertEqual(batch.questions[1].allowsMultiple, true)
            XCTAssertEqual(batch.questions[0].allowsOther, true)
            XCTAssertEqual(batch.questions[0].options.map(\.label), ["Resumen", "Detalle"])
            XCTAssertEqual(batch.questions[1].options.map(\.label), ["Introducción", "Conclusión"])
            XCTAssertEqual(recorder.events.count, 3)
            XCTAssertTrue(recorder.events.allSatisfy { if case .output = $0 { return true }; return false })
            let outputText = recorder.events.reduce(into: "") { result, event in
                if case .output(let data) = event {
                    result += String(decoding: data, as: UTF8.self)
                }
            }
            XCTAssertTrue(outputText.contains("\"tool_name\":\"AskUserQuestion\""))

            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: batch.questions[0].id, selectedOptionIDs: ["0"]),
                HarnessQuestionAnswer(questionID: batch.questions[1].id, selectedOptionIDs: ["0"], otherText: "Pruebas")
            ])
            try await handle.write(ClaudeQuestionCodec.encodeAllow(batch: batch, response: response))
            consumeNewOutputs()
            decoded.append(contentsOf: decoder.finish(exitCode: 0))
            let allOutput = recorder.events.reduce(into: Data()) { data, event in
                if case .output(let bytes) = event { data.append(bytes) }
            }
            return (recorder.events, decoded, String(decoding: allOutput, as: UTF8.self), decoder.lastUsage)
        }

        let first = try await runFlow()
        let second = try await runFlow()
        XCTAssertEqual(first.0, second.0)
        XCTAssertEqual(first.1, second.1)
        XCTAssertEqual(first.2, second.2)
        XCTAssertEqual(first.0.last, .exited(0))
        XCTAssertEqual(first.0.count, 6)
        XCTAssertEqual(first.1.count, 6)
        XCTAssertEqual(first.1[0], .sessionStarted(sessionID: HarnessDemoFixtures.claudeSessionID, model: HarnessDemoFixtures.claudeModel))
        XCTAssertEqual(first.1[1], .textDelta("Voy a revisar."))
        guard case .questionAsked(let batch) = first.1[2] else {
            return XCTFail("Missing questionAsked event")
        }
        XCTAssertEqual(batch.questions.count, 2)
        XCTAssertEqual(first.1[3], .assistantText("Voy a revisar. Respuestas: Resumen · Introducción, Pruebas"))
        XCTAssertEqual(first.1[4], .usage(HarnessTokenUsage(input: 1200, output: 80)))
        XCTAssertEqual(first.1[5], .result(
            text: "Voy a revisar. Respuestas: Resumen · Introducción, Pruebas",
            sessionID: HarnessDemoFixtures.claudeSessionID,
            isError: false
        ))
        XCTAssertEqual(first.3, HarnessTokenUsage(input: 1200, output: 80))
        XCTAssertEqual(first.1.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)
    }

    func testDemoClaudeInteractiveQuestionSkipFlow() async throws {
        let connection = try demoConnection()
        let request = processRequest(connection: connection)
        let recorder = DemoProcessCollector()
        let handle = DemoHarnessProcessTransport(kind: .claudeCode).start(request) { event in
            recorder.append(event)
        }
        try await handle.write(ClaudeInteractiveInput.userMessage(prompt: "Revisa el login"))
        var decoder = ClaudeStreamDecoder()
        var decoded: [HarnessStreamEvent] = []
        var consumed = 0
        func consumeNewOutputs() {
            let events = recorder.events
            guard consumed < events.count else { return }
            for event in events[consumed...] {
                if case .output(let data) = event {
                    decoded.append(contentsOf: decoder.consume(data))
                }
            }
            consumed = events.count
        }
        consumeNewOutputs()
        let batch = try XCTUnwrap(decodedQuestionBatch(from: decoded))
        try await handle.write(ClaudeQuestionCodec.encodeDeny(batch: batch))
        consumeNewOutputs()
        decoded.append(contentsOf: decoder.finish(exitCode: 0))
        XCTAssertEqual(recorder.events.last, .exited(0))
        XCTAssertEqual(decoded.count, 6)
        XCTAssertEqual(decoded[3], .assistantText("Voy a revisar. Pregunta omitida."))
        XCTAssertEqual(decoded[4], .usage(HarnessTokenUsage(input: 1200, output: 80)))
        XCTAssertEqual(decoded[5], .result(
            text: "Voy a revisar. Pregunta omitida.",
            sessionID: HarnessDemoFixtures.claudeSessionID,
            isError: false
        ))
        XCTAssertEqual(decoder.lastUsage, HarnessTokenUsage(input: 1200, output: 80))
        XCTAssertEqual(decoded.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)
    }

    func testDemoClaudeInteractiveTransportErrorsAndClose() async throws {
        let connection = try demoConnection()
        let validRequest = processRequest(connection: connection)

        for (kind, request) in [
            (HarnessKind.codex, validRequest),
            (.claudeCode, HarnessProcessRequest(
                profile: connection.sshProfile,
                script: "not interactive",
                nonce: nonce
            ))
        ] {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: kind).start(request) { event in
                recorder.append(event)
            }
            XCTAssertTrue(recorder.events.isEmpty, "start emits nothing for unsupported requests")
            do {
                try await handle.write(ClaudeInteractiveInput.userMessage(prompt: "x"))
                XCTFail("Expected unsupportedKind")
            } catch let error as HarnessRunError {
                XCTAssertEqual(error, .unsupportedKind)
            }
            XCTAssertEqual(recorder.events, [.failed(.unsupportedKind)])
            do {
                try await handle.write(Data("second".utf8))
                XCTFail("Expected unsupportedKind on later write")
            } catch let error as HarnessRunError {
                XCTAssertEqual(error, .unsupportedKind)
            }
            XCTAssertEqual(recorder.events, [.failed(.unsupportedKind)])
        }

        let malformedRecorder = DemoProcessCollector()
        let malformedHandle = DemoHarnessProcessTransport(kind: .claudeCode).start(validRequest) { event in
            malformedRecorder.append(event)
        }
        do {
            try await malformedHandle.write(Data("not json".utf8))
            XCTFail("Expected invalidChannel")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .invalidChannel)
        }
        XCTAssertEqual(malformedRecorder.events, [.failed(.invalidChannel)])
        do {
            try await malformedHandle.write(Data("later".utf8))
            XCTFail("Expected connectionClosed after malformed write")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
        }
        XCTAssertEqual(malformedRecorder.events, [.failed(.invalidChannel)])

        let responseRecorder = DemoProcessCollector()
        let responseHandle = DemoHarnessProcessTransport(kind: .claudeCode).start(validRequest) { event in
            responseRecorder.append(event)
        }
        try await responseHandle.write(ClaudeInteractiveInput.userMessage(prompt: "x"))
        let countBeforeMalformedResponse = responseRecorder.events.count
        do {
            try await responseHandle.write(Data("{}".utf8))
            XCTFail("Expected invalidChannel for malformed response")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .invalidChannel)
        }
        XCTAssertEqual(responseRecorder.events.count, countBeforeMalformedResponse + 1)
        XCTAssertEqual(responseRecorder.events.last, .failed(.invalidChannel))

        let completedRecorder = DemoProcessCollector()
        let completedHandle = DemoHarnessProcessTransport(kind: .claudeCode).start(validRequest) { event in
            completedRecorder.append(event)
        }
        try await completedHandle.write(ClaudeInteractiveInput.userMessage(prompt: "x"))
        var decoder = ClaudeStreamDecoder()
        var decoded: [HarnessStreamEvent] = []
        for event in completedRecorder.events {
            if case .output(let data) = event {
                decoded.append(contentsOf: decoder.consume(data))
            }
        }
        let batch = try XCTUnwrap(decodedQuestionBatch(from: decoded))
        try await completedHandle.write(ClaudeQuestionCodec.encodeDeny(batch: batch))
        XCTAssertEqual(completedRecorder.events.last, .exited(0))
        do {
            try await completedHandle.write(Data("after".utf8))
            XCTFail("Expected connectionClosed after exit")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
        }
        await completedHandle.close()
        XCTAssertEqual(completedRecorder.events.last, .exited(0))

        let closedRecorder = DemoProcessCollector()
        let closedHandle = DemoHarnessProcessTransport(kind: .claudeCode).start(validRequest) { event in
            closedRecorder.append(event)
        }
        await closedHandle.close()
        do {
            try await closedHandle.write(ClaudeInteractiveInput.userMessage(prompt: "x"))
            XCTFail("Expected connectionClosed after close")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
        }
        await closedHandle.close()
        XCTAssertTrue(closedRecorder.events.isEmpty)

        let oneShotRequest = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: ClaudeHarnessCommandBuilder.run(prompt: "hola", connection: connection, resumeSessionID: nil, nonce: nonce),
            nonce: nonce,
            timeout: nil,
            streaming: true
        )
        let oneShotEvents = try await collect(DemoHarnessTransport(kind: .claudeCode).run(request: oneShotRequest))
        XCTAssertEqual(oneShotEvents.last, .exited(0))
        XCTAssertFalse(oneShotEvents.isEmpty)
    }

    // MARK: - 10. Synchronous response settlement ordering (QA S8-E1)

    func testSynchronousSubmitAndSkipSettleBeforeTerminalExpiry() async throws {
        enum Mode { case submit, skip }
        let connection = try demoConnection()
        let request = processRequest(connection: connection)
        let epoch = Date(timeIntervalSince1970: 0)

        for mode in [Mode.submit, Mode.skip] {
            var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection.id, kind: .claudeCode))
            XCTAssertTrue(engine.beginTurn(prompt: "Revisa el login", now: epoch))
            let harness = SynchronousQuestionHarness(engine: engine, epoch: epoch)
            let handle = DemoHarnessProcessTransport(kind: .claudeCode).start(request) { event in
                harness.onEvent(event)
            }
            try await handle.write(ClaudeInteractiveInput.userMessage(prompt: "Revisa el login"))
            harness.consumeAccepted()
            XCTAssertTrue(harness.isInteractive)
            let firstBatch = try XCTUnwrap(harness.engine.pendingQuestionBatches.first)
            XCTAssertEqual(firstBatch.id, "claude:r7")
            XCTAssertEqual(firstBatch.questions.count, 2)
            XCTAssertEqual(firstBatch.questions.map(\.header), ["Formato", "Secciones"])

            let secondBatch = HarnessQuestionBatch(
                id: "claude:r8",
                source: .claudeControlRequest(requestID: "r8", originalInput: .object([:])),
                questions: [
                    HarnessQuestion(
                        id: "Extra",
                        header: "Extra",
                        question: "Extra",
                        options: [HarnessQuestionOption(id: "0", label: "Sí")],
                        allowsMultiple: false,
                        allowsOther: true,
                        isSecret: false,
                        isRequired: true
                    )
                ],
                createdAt: epoch
            )
            harness.engine.apply(.questionAsked(secondBatch), now: epoch)
            let promotedSecondID = "claude:r8"
            XCTAssertEqual(harness.engine.pendingQuestionBatches.map(\.id), ["claude:r7", promotedSecondID])

            let response: HarnessQuestionResponse
            let payload: Data
            switch mode {
            case .submit:
                response = HarnessQuestionResponse(batchID: firstBatch.id, answers: [
                    HarnessQuestionAnswer(questionID: firstBatch.questions[0].id, selectedOptionIDs: ["0"]),
                    HarnessQuestionAnswer(questionID: firstBatch.questions[1].id, selectedOptionIDs: ["0"], otherText: "Pruebas")
                ])
                payload = ClaudeQuestionCodec.encodeAllow(batch: firstBatch, response: response)
            case .skip:
                response = HarnessQuestionResponse(batchID: firstBatch.id, answers: [], isDeclined: true)
                payload = ClaudeQuestionCodec.encodeDeny(batch: firstBatch)
            }

            XCTAssertTrue(harness.coordinator.beginQuestionResponseWrite())
            harness.consumeAccepted()
            try await handle.write(payload)
            XCTAssertTrue(harness.accepted.isEmpty, "Events during the response write must be deferred")
            XCTAssertTrue(harness.coordinator.hasDeferredEvents)
            XCTAssertEqual(harness.engine.pendingQuestionBatches.map(\.id), ["claude:r7", promotedSecondID])

            XCTAssertEqual(harness.engine.settleCurrentQuestion(response: response, now: epoch)?.id, "claude:r7")
            XCTAssertEqual(harness.engine.pendingQuestionBatches.map(\.id), [promotedSecondID])
            XCTAssertTrue(harness.engine.isRunning, "Terminal event must not finalize before settlement")

            let deferred = harness.coordinator.endQuestionResponseWrite()
            XCTAssertFalse(deferred.isEmpty)
            harness.consume(deferred)
            XCTAssertTrue(harness.engine.pendingQuestionBatches.isEmpty)
            XCTAssertFalse(harness.engine.isRunning)
            XCTAssertNil(harness.engine.failure)
            XCTAssertEqual(harness.coordinator.phase, .finished)

            let answered = harness.engine.conversation.messages.filter {
                if case .questionAnswered = $0.kind { return true }
                return false
            }
            let skipped = harness.engine.conversation.messages.filter { $0.kind == .questionSkipped }
            let expired = harness.engine.conversation.messages.filter { $0.kind == .questionExpired }
            XCTAssertEqual(expired.count, 1, "Only the promoted queued batch expires at terminal finalization")
            switch mode {
            case .submit:
                XCTAssertEqual(answered.count, 1)
                XCTAssertTrue(skipped.isEmpty)
                XCTAssertEqual(answered.first?.kind, .questionAnswered(
                    header: "Formato",
                    summary: "Formato: Resumen · Secciones: Introducción, Pruebas",
                    isSecret: false
                ))
            case .skip:
                XCTAssertTrue(answered.isEmpty)
                XCTAssertEqual(skipped.count, 1)
            }
            let settledIndex = harness.engine.conversation.messages.firstIndex { message in
                switch mode {
                case .submit:
                    if case .questionAnswered = message.kind { return true }
                    return false
                case .skip:
                    return message.kind == .questionSkipped
                }
            }
            let expiredIndex = harness.engine.conversation.messages.firstIndex { $0.kind == .questionExpired }
            XCTAssertNotNil(settledIndex)
            XCTAssertNotNil(expiredIndex)
            if let settledIndex, let expiredIndex {
                XCTAssertLessThan(settledIndex, expiredIndex)
            }
            XCTAssertTrue(harness.engine.conversation.messages.contains { message in
                message.text.contains("Voy a revisar.")
            })
            await handle.close()
        }
    }

    // MARK: - 10. Demo Codex app-server flows

    private func codexProcessRequest(connection: HarnessConnection) -> HarnessProcessRequest {
        let script = CodexHarnessCommandBuilder.appServer(connection: connection, nonce: nonce)
        return HarnessProcessRequest(profile: connection.sshProfile, script: script, nonce: nonce)
    }

    private func runCodexDemoFlow(
        prompt: String = "Revisa el repo",
        response: ((HarnessQuestionBatch) -> Data)? = nil
    ) async throws -> (
        processEvents: [HarnessProcessEvent],
        streamEvents: [HarnessStreamEvent],
        outputText: String,
        driver: CodexAppServerDriver
    ) {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .codex))
        let request = codexProcessRequest(connection: connection)
        let recorder = DemoProcessCollector()
        let handle = DemoHarnessProcessTransport(kind: .codex).start(request) { event in
            recorder.append(event)
        }
        XCTAssertTrue(recorder.events.isEmpty, "start must not emit events")
        var driver = CodexAppServerDriver(
            connection: connection,
            prompt: prompt,
            resumeSessionID: nil
        )
        var streamEvents: [HarnessStreamEvent] = []
        var outputCursor = 0

        func consumePending() async throws {
            while outputCursor < recorder.events.count {
                let event = recorder.events[outputCursor]
                outputCursor += 1
                guard case .output(let data) = event else { continue }
                let step = driver.consume(data)
                streamEvents.append(contentsOf: step.events)
                for line in step.writes {
                    try await handle.write(line)
                }
            }
        }

        let initialize = try XCTUnwrap(driver.start().first)
        try await handle.write(initialize)
        try await consumePending()

        if let response, let batch = decodedQuestionBatch(from: streamEvents) {
            try await handle.write(response(batch))
            try await consumePending()
        }

        let outputText = recorder.events.reduce(into: "") { result, event in
            if case .output(let data) = event {
                result += String(decoding: data, as: UTF8.self)
            }
        }
        await handle.close()
        return (recorder.events, streamEvents, outputText, driver)
    }

    func testDemoCodexAppServerQuestionAnswerFlow() async throws {
        var seenBatch: HarnessQuestionBatch?
        let flow = try await runCodexDemoFlow { batch in
            seenBatch = batch
            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
                HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
            ])
            return CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
        }
        let batch = try XCTUnwrap(seenBatch)
        XCTAssertEqual(batch.id, "codex:req_9")
        guard case .codexServerRequest(let rawID, let threadID, let turnID, let itemID) = batch.source else {
            return XCTFail("Expected codex server request source")
        }
        XCTAssertEqual(rawID, .string("req_9"))
        XCTAssertEqual(threadID, "thr_1")
        XCTAssertEqual(turnID, "turn_1")
        XCTAssertEqual(itemID, "item_2")
        XCTAssertEqual(batch.questions.map(\.header), ["Rama", "Clave"])
        XCTAssertEqual(batch.questions[0].options.map(\.label), ["main", "feat/x"])
        XCTAssertEqual(batch.questions[0].options.map(\.description), ["Rama principal", "Rama de trabajo"])
        XCTAssertFalse(batch.questions[0].allowsOther)
        XCTAssertTrue(batch.questions[1].allowsOther)
        XCTAssertTrue(batch.questions[1].isSecret)

        let final = "Voy a revisar. Respuestas: main · ••••"
        XCTAssertEqual(flow.driver.phase, .finished)
        XCTAssertEqual(flow.driver.threadID, "thr_1")
        XCTAssertEqual(flow.driver.turnID, "turn_1")
        XCTAssertEqual(flow.driver.sawTurnStarted, true)
        XCTAssertEqual(flow.processEvents.last, .exited(0))
        XCTAssertTrue(flow.outputText.contains(final))
        XCTAssertFalse(flow.outputText.contains("abc-123"))
        XCTAssertTrue(flow.streamEvents.contains(.sessionStarted(sessionID: "thr_1", model: nil)))
        XCTAssertTrue(flow.streamEvents.contains(.toolStarted(name: "command_execution", detail: "bash -lc ls")))
        XCTAssertTrue(flow.streamEvents.contains(.toolFinished(name: "command_execution", status: "completed (exit 0)")))
        XCTAssertEqual(flow.streamEvents.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(flow.streamEvents.filter { if case .assistantText = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(flow.streamEvents.filter { if case .result = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(flow.streamEvents.filter { $0 == .textDelta(final) }.count, 1)
        XCTAssertTrue(flow.streamEvents.contains(.questionCancelled(requestID: "req_9")))
        XCTAssertTrue(flow.streamEvents.contains(.result(text: nil, sessionID: "thr_1", isError: false)))

        let second = try await runCodexDemoFlow { batch in
            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
                HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
            ])
            return CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
        }
        XCTAssertEqual(flow.processEvents, second.processEvents)
        XCTAssertEqual(flow.streamEvents, second.streamEvents)
        XCTAssertEqual(flow.outputText, second.outputText)
    }

    func testDemoCodexAppServerQuestionSkipFlow() async throws {
        let flow = try await runCodexDemoFlow { batch in
            return CodexQuestionCodec.encodeSkip(batch: batch)
        }
        let final = "Voy a revisar. Pregunta omitida."
        XCTAssertEqual(flow.driver.phase, .finished)
        XCTAssertEqual(flow.processEvents.last, .exited(0))
        XCTAssertTrue(flow.outputText.contains(final))
        XCTAssertFalse(flow.outputText.contains("abc-123"))
        XCTAssertEqual(flow.streamEvents.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(flow.streamEvents.filter { if case .assistantText = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(flow.streamEvents.filter { if case .result = $0 { return true }; return false }.count, 1)
        XCTAssertTrue(flow.streamEvents.contains(.assistantText(final)))
        XCTAssertTrue(flow.streamEvents.contains(.result(text: nil, sessionID: "thr_1", isError: false)))

        let second = try await runCodexDemoFlow { batch in
            return CodexQuestionCodec.encodeSkip(batch: batch)
        }
        XCTAssertEqual(flow.processEvents, second.processEvents)
        XCTAssertEqual(flow.streamEvents, second.streamEvents)
        XCTAssertEqual(flow.outputText, second.outputText)
    }

    func testDemoCodexAppServerApprovalAutoDeclineFlow() async throws {
        let flow = try await runCodexDemoFlow(prompt: "demo: approval")
        let notice = L(HarnessQuestionCopy.permissionDeniedNoticeES, HarnessQuestionCopy.permissionDeniedNoticeEN)
        XCTAssertEqual(flow.driver.phase, .finished)
        XCTAssertEqual(flow.processEvents.last, .exited(0))
        XCTAssertFalse(flow.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertTrue(flow.streamEvents.contains(.notice(notice)))
        XCTAssertTrue(flow.outputText.contains("Aprobación denegada."))
        XCTAssertTrue(flow.outputText.contains("serverRequest"))
        XCTAssertTrue(flow.outputText.contains("\"requestId\":\"req_10\""))
        XCTAssertTrue(flow.streamEvents.contains(.questionCancelled(requestID: "req_10")))
        XCTAssertTrue(flow.streamEvents.contains(.result(text: nil, sessionID: "thr_1", isError: false)))

        let second = try await runCodexDemoFlow(prompt: "demo: approval")
        XCTAssertEqual(flow.processEvents, second.processEvents)
        XCTAssertEqual(flow.streamEvents, second.streamEvents)
        XCTAssertEqual(flow.outputText, second.outputText)
    }

    func testDemoCodexAppServerInitializationFailureFallbackFixture() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .codex))
        let request = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: "# qc:codex-app-server-fallback",
            nonce: nonce
        )

        func runFixture() async throws -> ([HarnessProcessEvent], CodexAppServerStep) {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: .codex).start(request) { event in
                recorder.append(event)
            }
            XCTAssertTrue(recorder.events.isEmpty)
            var driver = CodexAppServerDriver(connection: connection, prompt: "Revisa el repo", resumeSessionID: nil)
            let initialize = try XCTUnwrap(driver.start().first)
            try await handle.write(initialize)
            XCTAssertEqual(recorder.events.count, 2)
            guard case .output(let data) = recorder.events[0] else {
                XCTFail("Expected init error output")
                return ([], CodexAppServerStep())
            }
            XCTAssertEqual(recorder.events[1], .exited(1))
            let step = driver.consume(data)
            XCTAssertEqual(driver.phase, .finished)
            XCTAssertFalse(driver.sawTurnStarted)
            XCTAssertTrue(CodexAppServerFallback.shouldUseExec(
                sawTurnStarted: driver.sawTurnStarted,
                cancelled: false,
                askedQuestion: false,
                alreadyFellBack: false
            ))
            XCTAssertFalse(step.events.contains { if case .questionAsked = $0 { return true }; return false })
            do {
                try await handle.write(Data("after".utf8))
                XCTFail("Expected connectionClosed after fallback fixture")
            } catch let error as HarnessRunError {
                XCTAssertEqual(error, .connectionClosed)
            }
            await handle.close()
            return (recorder.events, step)
        }

        let first = try await runFixture()
        let second = try await runFixture()
        XCTAssertEqual(first.0, second.0)
        XCTAssertEqual(first.1, second.1)
        XCTAssertEqual(first.1.terminal, .failed("initialize: Method not found"))
        XCTAssertEqual(first.1.events, [.failed("initialize: Method not found")])
    }

    // MARK: - 11. Demo Antigravity ACP flows

    private struct AntigravityACPDemoFlow {
        let processEvents: [HarnessProcessEvent]
        let streamEvents: [HarnessStreamEvent]
        let outputText: String
        let writtenLines: [Data]
        let terminal: ACPTerminal?
        let driver: ACPClientDriver
        let prompt: String
    }

    private func runAntigravityACPDemoFlow(
        prompt: String = "Revisa el proyecto",
        script: String? = nil,
        response: ((HarnessQuestionBatch) -> Data)? = nil
    ) async throws -> AntigravityACPDemoFlow {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .antigravity))
        let acpScript = script ?? AntigravityHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
        let request = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: acpScript,
            nonce: nonce
        )
        let epoch = Date(timeIntervalSince1970: 0)
        let recorder = DemoProcessCollector()
        let handle = DemoHarnessProcessTransport(kind: .antigravity).start(request) { event in
            recorder.append(event)
        }
        XCTAssertTrue(recorder.events.isEmpty, "start must not emit events")
        var driver = ACPClientDriver(connection: connection, prompt: prompt, resumeSessionID: nil)
        var streamEvents: [HarnessStreamEvent] = []
        var writtenLines: [Data] = []
        var outputCursor = 0
        var terminal: ACPTerminal?
        var responded = false

        func pump() async throws {
            while outputCursor < recorder.events.count {
                let event = recorder.events[outputCursor]
                outputCursor += 1
                guard case .output(let data) = event else { continue }
                let step = driver.consume(data, now: epoch)
                streamEvents.append(contentsOf: step.events)
                if let stepTerminal = step.terminal {
                    terminal = stepTerminal
                }
                if let response, !responded {
                    if case .questionAsked(let batch) = step.events.first(where: {
                        if case .questionAsked = $0 { return true }
                        return false
                    }) {
                        responded = true
                        let line = response(batch)
                        writtenLines.append(line)
                        try await handle.write(line)
                    }
                }
                for line in step.writes {
                    writtenLines.append(line)
                    try await handle.write(line)
                }
            }
        }

        let initialize = try XCTUnwrap(driver.start().first)
        writtenLines.append(initialize)
        try await handle.write(initialize)
        try await pump()

        let outputText = recorder.events.reduce(into: "") { result, event in
            if case .output(let data) = event {
                result += String(decoding: data, as: UTF8.self)
            }
        }
        await handle.close()
        return AntigravityACPDemoFlow(
            processEvents: recorder.events,
            streamEvents: streamEvents,
            outputText: outputText,
            writtenLines: writtenLines,
            terminal: terminal,
            driver: driver,
            prompt: prompt
        )
    }

    private func parsedLine(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A)
        XCTAssertNotEqual(data.dropLast().last, 0x0A)
        return try XCTUnwrap(JSONValue.parse(data))
    }

    private func parsedLines(_ lines: [Data]) -> [JSONValue] {
        lines.compactMap { data in
            XCTAssertTrue(data.last == 0x0A)
            XCTAssertNotEqual(data.dropLast().last, 0x0A)
            return JSONValue.parse(data)
        }
    }

    func testDemoAntigravityACPQuestionAnswerAndSkipFlow() async throws {
        let answer = try await runAntigravityACPDemoFlow { batch in
            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"]),
                HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: ["0"]),
                HarnessQuestionAnswer(questionID: "notes", otherText: " Solo iOS ")
            ])
            return ACPQuestionCodec.encodeResponse(batch: batch, response: response)
        }
        let batch = try XCTUnwrap(answer.streamEvents.compactMap { event -> HarnessQuestionBatch? in
            if case .questionAsked(let batch) = event { return batch }
            return nil
        }.first)
        XCTAssertEqual(batch.id, "acp:43")
        XCTAssertEqual(batch.source.requestID, "43")
        guard case .acpElicitation(let rawID, let sessionID, let toolCallID, let message, _) = batch.source else {
            return XCTFail("Expected ACP elicitation source")
        }
        XCTAssertEqual(rawID, .number(43))
        XCTAssertEqual(sessionID, "sess_1")
        XCTAssertNil(toolCallID)
        XCTAssertEqual(message, "Configura el release")
        XCTAssertEqual(batch.message, "Configura el release")
        XCTAssertEqual(batch.questions.map(\.id), ["channels", "notes", "strategy"])
        XCTAssertEqual(batch.questions[0].options.map(\.label), ["TestFlight", "App Store"])
        XCTAssertTrue(batch.questions[0].allowsMultiple)
        XCTAssertTrue(batch.questions[1].allowsOther)
        XCTAssertTrue(batch.questions[2].isRequired)

        let final = "Voy a revisar. Respuestas recibidas."
        XCTAssertEqual(answer.driver.phase, .finished)
        XCTAssertEqual(answer.driver.sessionID, "sess_1")
        XCTAssertTrue(answer.driver.sawPromptSent)
        XCTAssertEqual(answer.terminal, .completed)
        XCTAssertEqual(answer.processEvents.last, .exited(0))
        XCTAssertTrue(answer.outputText.contains(final))
        XCTAssertFalse(answer.outputText.contains("Solo iOS"))
        XCTAssertTrue(answer.streamEvents.contains(.sessionStarted(sessionID: "sess_1", model: nil)))
        XCTAssertTrue(answer.streamEvents.contains(.textDelta("Necesito dos datos.")))
        XCTAssertTrue(answer.streamEvents.contains(.toolStarted(name: "execute", detail: "bash -lc ls")))
        XCTAssertTrue(answer.streamEvents.contains(.toolFinished(name: "execute", status: "completed")))
        XCTAssertEqual(answer.streamEvents.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(answer.streamEvents.filter { if case .result = $0 { return true }; return false }.count, 1)
        XCTAssertTrue(answer.streamEvents.contains(.textDelta(final)))
        XCTAssertTrue(answer.streamEvents.contains(.result(text: nil, sessionID: "sess_1", isError: false)))
        let writtenValues = parsedLines(answer.writtenLines)
        XCTAssertEqual(writtenValues.count, answer.writtenLines.count)
        XCTAssertTrue(writtenValues.contains { $0["method"] == .string("session/prompt") })
        XCTAssertTrue(writtenValues.contains { $0["result"]?["action"] == .string("accept") })
        let promptValue = try XCTUnwrap(writtenValues.first { $0["method"] == .string("session/prompt") })
        XCTAssertEqual(promptValue["params"]?["sessionId"], .string("sess_1"))
        XCTAssertEqual(promptValue["params"]?["prompt"]?.arrayValue?.first?["text"], .string("Revisa el proyecto"))

        let skip = try await runAntigravityACPDemoFlow { batch in
            ACPQuestionCodec.encodeDecline(batch: batch)
        }
        let skipFinal = "Voy a revisar. Pregunta omitida."
        XCTAssertEqual(skip.driver.phase, .finished)
        XCTAssertEqual(skip.terminal, .completed)
        XCTAssertEqual(skip.processEvents.last, .exited(0))
        XCTAssertTrue(skip.outputText.contains(skipFinal))
        XCTAssertEqual(skip.streamEvents.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(skip.streamEvents.filter { if case .result = $0 { return true }; return false }.count, 1)
        XCTAssertTrue(skip.streamEvents.contains(.textDelta(skipFinal)))
        XCTAssertTrue(skip.streamEvents.contains(.result(text: nil, sessionID: "sess_1", isError: false)))
        let skipValues = parsedLines(skip.writtenLines)
        XCTAssertTrue(skipValues.contains { $0["result"]?["action"] == .string("decline") })
        XCTAssertFalse(skipValues.contains { $0["result"]?["action"] == .string("accept") })

        let answerAgain = try await runAntigravityACPDemoFlow { batch in
            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"]),
                HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: ["0"]),
                HarnessQuestionAnswer(questionID: "notes", otherText: " Solo iOS ")
            ])
            return ACPQuestionCodec.encodeResponse(batch: batch, response: response)
        }
        XCTAssertEqual(answer.processEvents, answerAgain.processEvents)
        XCTAssertEqual(answer.streamEvents, answerAgain.streamEvents)
        XCTAssertEqual(answer.outputText, answerAgain.outputText)
        XCTAssertEqual(parsedLines(answer.writtenLines), parsedLines(answerAgain.writtenLines))
    }

    func testDemoAntigravityACPPermissionAutoRejectFlow() async throws {
        let permission = try await runAntigravityACPDemoFlow(prompt: "demo: permission")
        let notice = L(ACPClientCopy.permissionAutoRejectedES, ACPClientCopy.permissionAutoRejectedEN)
        let final = "Voy a revisar. Aprobación rechazada."
        XCTAssertEqual(permission.driver.phase, .finished)
        XCTAssertEqual(permission.terminal, .completed)
        XCTAssertEqual(permission.processEvents.last, .exited(0))
        XCTAssertFalse(permission.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertTrue(permission.streamEvents.contains(.notice(notice)))
        XCTAssertTrue(permission.outputText.contains(final))
        XCTAssertTrue(permission.streamEvents.contains(.textDelta(final)))
        XCTAssertTrue(permission.streamEvents.contains(.result(text: nil, sessionID: "sess_1", isError: false)))

        let permissionResponse = try XCTUnwrap(permission.writtenLines.first { line in
            guard let value = JSONValue.parse(line) else { return false }
            return value["id"] == .number(44) && value["result"] != nil
        })
        XCTAssertEqual(try parsedLine(permissionResponse), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(44),
            "result": .object([
                "outcome": .object([
                    "outcome": .string("selected"),
                    "optionId": .string("reject-once")
                ])
            ])
        ]))
        let writtenText = permission.writtenLines.map { String(decoding: $0, as: UTF8.self) }.joined()
        XCTAssertFalse(writtenText.contains("allow-once"))

        let again = try await runAntigravityACPDemoFlow(prompt: "demo: permission")
        XCTAssertEqual(permission.processEvents, again.processEvents)
        XCTAssertEqual(permission.streamEvents, again.streamEvents)
        XCTAssertEqual(permission.outputText, again.outputText)
        XCTAssertEqual(parsedLines(permission.writtenLines), parsedLines(again.writtenLines))
    }

    func testDemoAntigravityACPUnsupportedSchemaAndURLModeFlow() async throws {
        let unsupported = try await runAntigravityACPDemoFlow(prompt: "demo: unsupported")
        let unsupportedFinal = "Voy a revisar. Formulario no compatible."
        XCTAssertEqual(unsupported.driver.phase, .finished)
        XCTAssertEqual(unsupported.terminal, .completed)
        XCTAssertEqual(unsupported.processEvents.last, .exited(0))
        XCTAssertFalse(unsupported.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertTrue(unsupported.streamEvents.contains(.notice(L(
            ACPClientCopy.unsupportedSchemaES,
            ACPClientCopy.unsupportedSchemaEN
        ))))
        XCTAssertTrue(unsupported.outputText.contains(unsupportedFinal))
        XCTAssertTrue(unsupported.streamEvents.contains(.textDelta(unsupportedFinal)))
        XCTAssertTrue(unsupported.streamEvents.contains(.result(text: nil, sessionID: "sess_1", isError: false)))
        let unsupportedWrite = try XCTUnwrap(unsupported.writtenLines.first { line in
            guard let value = JSONValue.parse(line) else { return false }
            return value["id"] == .string("req_u")
        })
        XCTAssertEqual(unsupportedWrite.last, 0x0A)
        let unsupportedValue = try XCTUnwrap(JSONValue.parse(unsupportedWrite))
        XCTAssertEqual(unsupportedValue["result"]?["action"], .string("decline"))

        let url = try await runAntigravityACPDemoFlow(prompt: "demo: url")
        let urlFinal = "Voy a revisar. Solicitud URL rechazada."
        XCTAssertEqual(url.driver.phase, .finished)
        XCTAssertEqual(url.terminal, .completed)
        XCTAssertEqual(url.processEvents.last, .exited(0))
        XCTAssertFalse(url.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertTrue(url.streamEvents.contains(.notice(L(ACPClientCopy.urlModeES, ACPClientCopy.urlModeEN))))
        XCTAssertTrue(url.outputText.contains(urlFinal))
        XCTAssertTrue(url.streamEvents.contains(.textDelta(urlFinal)))
        XCTAssertTrue(url.streamEvents.contains(.result(text: nil, sessionID: "sess_1", isError: false)))
        let urlWrite = try XCTUnwrap(url.writtenLines.first { line in
            guard let value = JSONValue.parse(line) else { return false }
            return value["id"] == .string("req_url")
        })
        let urlValue = try XCTUnwrap(JSONValue.parse(urlWrite))
        XCTAssertEqual(urlValue["error"]?["code"], .number(-32602))
        XCTAssertEqual(urlValue["error"]?["message"], .string("Invalid params"))

        let again = try await runAntigravityACPDemoFlow(prompt: "demo: unsupported")
        XCTAssertEqual(unsupported.processEvents, again.processEvents)
        XCTAssertEqual(unsupported.streamEvents, again.streamEvents)
        XCTAssertEqual(unsupported.outputText, again.outputText)
        XCTAssertEqual(parsedLines(unsupported.writtenLines), parsedLines(again.writtenLines))
    }

    func testDemoAntigravityACPAuthRequiredAndStartupFailureFallbackFlow() async throws {
        let auth = try await runAntigravityACPDemoFlow(script: "# qc:antigravity-acp-auth-required")
        let authMessage = L(ACPClientCopy.authRequiredES, ACPClientCopy.authRequiredEN)
        XCTAssertEqual(auth.driver.phase, .finished)
        XCTAssertEqual(auth.terminal, .failed(.authRequired(authMessage)))
        XCTAssertEqual(auth.streamEvents, [.notice(authMessage), .failed(authMessage)])
        XCTAssertTrue(auth.outputText.contains("{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32000,\"message\":\"auth_required\"}}"))
        XCTAssertFalse(auth.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertFalse(auth.outputText.contains("session/prompt"))
        let authRequest = try XCTUnwrap(auth.writtenLines.first { line in
            guard let value = JSONValue.parse(line) else { return false }
            return value["method"] == .string("session/new")
        })
        XCTAssertEqual(try parsedLine(authRequest)["id"], .number(1))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: auth.driver.sawPromptSent,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false,
            failure: .authRequired(authMessage)
        ))
        let authConnection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .antigravity))
        let authHandle = DemoHarnessProcessTransport(kind: .antigravity).start(HarnessProcessRequest(
            profile: authConnection.sshProfile,
            script: "# qc:antigravity-acp-auth-required",
            nonce: nonce
        )) { _ in }
        var authDriver = ACPClientDriver(connection: authConnection, prompt: "Revisa", resumeSessionID: nil)
        _ = authDriver.start()
        try await authHandle.write(ACPCodec.encodeRequest(id: .number(0), method: "initialize", params: .object([:])))
        try await authHandle.write(ACPCodec.encodeRequest(
            id: .number(1),
            method: "session/new",
            params: .object(["cwd": .string("/demo"), "mcpServers": .array([])])
        ))
        do {
            try await authHandle.write(Data("after".utf8))
            XCTFail("Expected connectionClosed after auth_required")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
        }
        await authHandle.close()

        let unavailable = try await runAntigravityACPDemoFlow(script: "# qc:antigravity-acp-unavailable")
        XCTAssertEqual(unavailable.driver.phase, .finished)
        XCTAssertEqual(unavailable.terminal, .failed(.startup("initialize: Method not found")))
        XCTAssertEqual(unavailable.streamEvents, [.failed("initialize: Method not found")])
        XCTAssertTrue(unavailable.processEvents.contains(.exited(1)))
        XCTAssertFalse(unavailable.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertEqual(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: unavailable.driver.sawPromptSent,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false,
            failure: .startup("initialize: Method not found")
        ), true)
        let unavailableHandle = DemoHarnessProcessTransport(kind: .antigravity).start(HarnessProcessRequest(
            profile: authConnection.sshProfile,
            script: "# qc:antigravity-acp-unavailable",
            nonce: nonce
        )) { _ in }
        do {
            try await unavailableHandle.write(ACPCodec.encodeRequest(id: .number(0), method: "initialize", params: .object([:])))
            try await unavailableHandle.write(Data("after".utf8))
            XCTFail("Expected connectionClosed after unavailable fixture")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
        }
        await unavailableHandle.close()

        let again = try await runAntigravityACPDemoFlow(script: "# qc:antigravity-acp-auth-required")
        XCTAssertEqual(auth.processEvents, again.processEvents)
        XCTAssertEqual(auth.streamEvents, again.streamEvents)
        XCTAssertEqual(auth.outputText, again.outputText)
        XCTAssertEqual(parsedLines(auth.writtenLines), parsedLines(again.writtenLines))
    }


    // MARK: - Sprint 11 demo completion notifications

    private let demoCompletionConversationID = UUID(uuidString: "FA000000-0000-4000-8000-000000000011")!

    private func demoCompletionGate(_ kind: CompletionSourceKind) -> CompletionNotificationGate {
        CompletionNotificationGate(source: .harness(
            conversationID: demoCompletionConversationID,
            kind: kind
        ))
    }

    func testDemoClaudeCompletionNotificationOnlyAtFullCompletion() async throws {
        let connection = try demoConnection()
        let request = processRequest(connection: connection)
        let key = CompletionTurnKey.claude(
            conversationID: demoCompletionConversationID,
            nonce: nonce
        )

        func runQuestionFlow(answer: Bool) async throws -> (
            process: [HarnessProcessEvent],
            stream: [HarnessStreamEvent],
            completion: [CompletionSourceEvent],
            decisions: [CompletionNotificationDecision]
        ) {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: .claudeCode).start(request) { event in
                recorder.append(event)
            }
            try await handle.write(ClaudeInteractiveInput.userMessage(prompt: "Revisa el login"))
            var decoder = ClaudeStreamDecoder()
            var streamEvents: [HarnessStreamEvent] = []
            var completionEvents: [CompletionSourceEvent] = []
            var decisions: [CompletionNotificationDecision] = []
            var gate = demoCompletionGate(.claudeCode)
            _ = gate.apply(.mainRunStarted(turnKey: key))
            var cursor = 0
            func pump() {
                while cursor < recorder.events.count {
                    let event = recorder.events[cursor]
                    cursor += 1
                    guard case .output(let data) = event else { continue }
                    streamEvents.append(contentsOf: decoder.consume(data))
                    let drained = decoder.drainCompletionEvents()
                    completionEvents.append(contentsOf: drained)
                    for completionEvent in drained {
                        decisions.append(gate.apply(completionEvent.signal(turnKey: key)))
                    }
                }
            }
            pump()
            XCTAssertFalse(decisions.contains { $0.shouldNotify })
            let batch = try XCTUnwrap(decodedQuestionBatch(from: streamEvents))
            if answer {
                let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                    HarnessQuestionAnswer(questionID: batch.questions[0].id, selectedOptionIDs: ["0"]),
                    HarnessQuestionAnswer(questionID: batch.questions[1].id, selectedOptionIDs: ["0"], otherText: "Pruebas")
                ])
                try await handle.write(ClaudeQuestionCodec.encodeAllow(batch: batch, response: response))
            } else {
                try await handle.write(ClaudeQuestionCodec.encodeDeny(batch: batch))
            }
            decisions.append(gate.apply(.questionSettled(turnKey: key, batchID: batch.id)))
            pump()
            streamEvents.append(contentsOf: decoder.finish(exitCode: 0))
            let finalDrained = decoder.drainCompletionEvents()
            completionEvents.append(contentsOf: finalDrained)
            for completionEvent in finalDrained {
                decisions.append(gate.apply(completionEvent.signal(turnKey: key)))
            }
            await handle.close()
            XCTAssertTrue(gate.notifiedTurnKeys == [key])
            return (recorder.events, streamEvents, completionEvents, decisions)
        }

        let answer = try await runQuestionFlow(answer: true)
        let answerAgain = try await runQuestionFlow(answer: true)
        XCTAssertEqual(answer.process, answerAgain.process)
        XCTAssertEqual(answer.stream, answerAgain.stream)
        XCTAssertEqual(answer.completion, answerAgain.completion)
        XCTAssertEqual(answer.decisions, answerAgain.decisions)
        XCTAssertEqual(answer.decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(answer.decisions.last?.shouldNotify, true)
        XCTAssertTrue(answer.completion.contains(.questionAsked(batchID: "claude:r7")))
        XCTAssertEqual(answer.process.last, .exited(0))

        let skip = try await runQuestionFlow(answer: false)
        let skipAgain = try await runQuestionFlow(answer: false)
        XCTAssertEqual(skip.process, skipAgain.process)
        XCTAssertEqual(skip.stream, skipAgain.stream)
        XCTAssertEqual(skip.completion, skipAgain.completion)
        XCTAssertEqual(skip.decisions, skipAgain.decisions)
        XCTAssertEqual(skip.decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(skip.decisions.last?.shouldNotify, true)
        let firstQuestionIndex = skip.decisions.firstIndex { $0.suppression == .pendingQuestion }
        let finalIndex = skip.decisions.lastIndex { $0.shouldNotify }
        XCTAssertNotNil(firstQuestionIndex)
        XCTAssertNotNil(finalIndex)
        if let firstQuestionIndex, let finalIndex {
            XCTAssertLessThan(firstQuestionIndex, finalIndex)
        }

        func runUnfinished(exitCode: Int?, cancelled: Bool) async throws -> [CompletionNotificationDecision] {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: .claudeCode).start(request) { event in
                recorder.append(event)
            }
            try await handle.write(ClaudeInteractiveInput.userMessage(prompt: "Revisa el login"))
            var decoder = ClaudeStreamDecoder()
            var gate = demoCompletionGate(.claudeCode)
            _ = gate.apply(.mainRunStarted(turnKey: key))
            var decisions: [CompletionNotificationDecision] = []
            var cursor = 0
            func pump() {
                while cursor < recorder.events.count {
                    let event = recorder.events[cursor]
                    cursor += 1
                    guard case .output(let data) = event else { continue }
                    _ = decoder.consume(data)
                    for completionEvent in decoder.drainCompletionEvents() {
                        decisions.append(gate.apply(completionEvent.signal(turnKey: key)))
                    }
                }
            }
            pump()
            _ = decoder.finish(exitCode: exitCode, cancelled: cancelled)
            for completionEvent in decoder.drainCompletionEvents() {
                decisions.append(gate.apply(completionEvent.signal(turnKey: key)))
            }
            await handle.close()
            XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
            XCTAssertFalse(gate.hasPendingWork)
            return decisions
        }

        let failed = try await runUnfinished(exitCode: 1, cancelled: false)
        XCTAssertFalse(failed.contains { $0.shouldNotify })
        XCTAssertTrue(failed.contains { $0.suppression == .notCompleted })
        let stopped = try await runUnfinished(exitCode: nil, cancelled: true)
        XCTAssertFalse(stopped.contains { $0.shouldNotify })
        XCTAssertTrue(stopped.contains { $0.suppression == .notCompleted })
    }

    func testDemoCodexCompletionNotificationOnlyAtFullCompletion() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .codex))
        let request = codexProcessRequest(connection: connection)
        let key = CompletionTurnKey.codex(
            conversationID: demoCompletionConversationID,
            threadID: HarnessDemoFixtures.codexAppServerThreadID,
            turnID: HarnessDemoFixtures.codexAppServerTurnID
        )

        func runQuestionFlow(answer: Bool) async throws -> (
            process: [HarnessProcessEvent],
            stream: [HarnessStreamEvent],
            completion: [CompletionSourceEvent],
            decisions: [CompletionNotificationDecision]
        ) {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: .codex).start(request) { event in
                recorder.append(event)
            }
            var driver = CodexAppServerDriver(
                connection: connection,
                prompt: "Revisa el repo",
                resumeSessionID: nil
            )
            var streamEvents: [HarnessStreamEvent] = []
            var completionEvents: [CompletionSourceEvent] = []
            var decisions: [CompletionNotificationDecision] = []
            var gate = demoCompletionGate(.codex)
            _ = gate.apply(.mainRunStarted(turnKey: key))
            var cursor = 0
            var responded = false
            func pump() async throws {
                while cursor < recorder.events.count {
                    let event = recorder.events[cursor]
                    cursor += 1
                    guard case .output(let data) = event else { continue }
                    let step = driver.consume(data)
                    streamEvents.append(contentsOf: step.events)
                    let drained = driver.drainCompletionEvents()
                    completionEvents.append(contentsOf: drained)
                    for completionEvent in drained {
                        decisions.append(gate.apply(completionEvent.signal(turnKey: key)))
                    }
                    if !responded, let batch = decodedQuestionBatch(from: step.events) {
                        responded = true
                        let line: Data
                        if answer {
                            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                                HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
                                HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
                            ])
                            line = CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
                        } else {
                            line = CodexQuestionCodec.encodeSkip(batch: batch)
                        }
                        decisions.append(gate.apply(.questionSettled(turnKey: key, batchID: batch.id)))
                        try await handle.write(line)
                    }
                    for line in step.writes {
                        try await handle.write(line)
                    }
                }
            }
            let initialize = try XCTUnwrap(driver.start().first)
            try await handle.write(initialize)
            try await pump()
            await handle.close()
            XCTAssertTrue(gate.notifiedTurnKeys == [key])
            return (recorder.events, streamEvents, completionEvents, decisions)
        }

        for answer in [true, false] {
            let first = try await runQuestionFlow(answer: answer)
            let second = try await runQuestionFlow(answer: answer)
            XCTAssertEqual(first.process, second.process)
            XCTAssertEqual(first.stream, second.stream)
            XCTAssertEqual(first.completion, second.completion)
            XCTAssertEqual(first.decisions, second.decisions)
            XCTAssertEqual(first.decisions.filter(\.shouldNotify).count, 1)
            XCTAssertEqual(first.decisions.last?.shouldNotify, true)
            XCTAssertTrue(first.completion.contains(.questionAsked(batchID: "codex:req_9")))
            XCTAssertEqual(first.process.last, .exited(0))
            let askedIndex = first.decisions.firstIndex { $0.suppression == .pendingQuestion }
            let finalIndex = first.decisions.lastIndex { $0.shouldNotify }
            XCTAssertNotNil(askedIndex)
            XCTAssertNotNil(finalIndex)
            if let askedIndex, let finalIndex {
                XCTAssertLessThan(askedIndex, finalIndex)
            }
        }

        // Stop/cancel while the demo question is pending never notifies.
        let stopRecorder = DemoProcessCollector()
        let stopHandle = DemoHarnessProcessTransport(kind: .codex).start(request) { event in
            stopRecorder.append(event)
        }
        var stopDriver = CodexAppServerDriver(connection: connection, prompt: "Revisa el repo", resumeSessionID: nil)
        var stopGate = demoCompletionGate(.codex)
        _ = stopGate.apply(.mainRunStarted(turnKey: key))
        var stopDecisions: [CompletionNotificationDecision] = []
        var stopCursor = 0
        var stopQuestionAsked = false
        func pumpStop() async throws {
            while stopCursor < stopRecorder.events.count {
                let event = stopRecorder.events[stopCursor]
                stopCursor += 1
                guard case .output(let data) = event else { continue }
                let step = stopDriver.consume(data)
                for completionEvent in stopDriver.drainCompletionEvents() {
                    stopDecisions.append(stopGate.apply(completionEvent.signal(turnKey: key)))
                }
                if step.events.contains(where: {
                    if case .questionAsked = $0 { return true }
                    return false
                }) {
                    stopQuestionAsked = true
                }
                for line in step.writes {
                    try await stopHandle.write(line)
                }
            }
        }
        try await stopHandle.write(try XCTUnwrap(stopDriver.start().first))
        try await pumpStop()
        XCTAssertTrue(stopQuestionAsked)
        XCTAssertNotNil(stopDriver.interrupt())
        for completionEvent in stopDriver.drainCompletionEvents() {
            stopDecisions.append(stopGate.apply(completionEvent.signal(turnKey: key)))
        }
        await stopHandle.close()
        XCTAssertTrue(stopGate.notifiedTurnKeys.isEmpty)
        XCTAssertFalse(stopGate.hasPendingWork)
        XCTAssertFalse(stopDecisions.contains { $0.shouldNotify })
        XCTAssertTrue(stopDecisions.contains { $0.suppression == .notCompleted })

        // Failure marker from the demo fixture (malformed response) never notifies.
        let failRecorder = DemoProcessCollector()
        let failHandle = DemoHarnessProcessTransport(kind: .codex).start(request) { event in
            failRecorder.append(event)
        }
        var failDriver = CodexAppServerDriver(connection: connection, prompt: "Revisa el repo", resumeSessionID: nil)
        var failGate = demoCompletionGate(.codex)
        _ = failGate.apply(.mainRunStarted(turnKey: key))
        var failDecisions: [CompletionNotificationDecision] = []
        var failCursor = 0
        var failQuestionAsked = false
        func pumpFail() async throws {
            while failCursor < failRecorder.events.count {
                let event = failRecorder.events[failCursor]
                failCursor += 1
                guard case .output(let data) = event else { continue }
                let step = failDriver.consume(data)
                for completionEvent in failDriver.drainCompletionEvents() {
                    failDecisions.append(failGate.apply(completionEvent.signal(turnKey: key)))
                }
                if step.events.contains(where: {
                    if case .questionAsked = $0 { return true }
                    return false
                }) {
                    failQuestionAsked = true
                }
                for line in step.writes {
                    try await failHandle.write(line)
                }
            }
        }
        try await failHandle.write(try XCTUnwrap(failDriver.start().first))
        try await pumpFail()
        XCTAssertTrue(failQuestionAsked)
        do {
            try await failHandle.write(Data("{}".utf8))
            XCTFail("Expected invalid channel failure from demo fixture")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .invalidChannel)
        }
        XCTAssertTrue(failRecorder.events.contains(.failed(.invalidChannel)))
        failDecisions.append(failGate.apply(.mainFailed(turnKey: key)))
        for completionEvent in failDriver.drainCompletionEvents() {
            failDecisions.append(failGate.apply(completionEvent.signal(turnKey: key)))
        }
        await failHandle.close()
        XCTAssertTrue(failGate.notifiedTurnKeys.isEmpty)
        XCTAssertFalse(failGate.hasPendingWork)
        XCTAssertFalse(failDecisions.contains { $0.shouldNotify })
    }

    func testDemoAntigravityCompletionNotificationOnlyAtFullCompletion() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .antigravity))
        let script = AntigravityHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
        let request = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce
        )
        let epoch = Date(timeIntervalSince1970: 0)
        let key = CompletionTurnKey.antigravityACP(
            conversationID: demoCompletionConversationID,
            sessionID: "sess_1",
            promptID: 1
        )

        func runFlow(
            prompt: String,
            answer: Bool?
        ) async throws -> (
            process: [HarnessProcessEvent],
            stream: [HarnessStreamEvent],
            completion: [CompletionSourceEvent],
            decisions: [CompletionNotificationDecision],
            terminal: ACPTerminal?
        ) {
            let recorder = DemoProcessCollector()
            let handle = DemoHarnessProcessTransport(kind: .antigravity).start(request) { event in
                recorder.append(event)
            }
            var driver = ACPClientDriver(connection: connection, prompt: prompt, resumeSessionID: nil)
            var streamEvents: [HarnessStreamEvent] = []
            var completionEvents: [CompletionSourceEvent] = []
            var decisions: [CompletionNotificationDecision] = []
            var gate = demoCompletionGate(.antigravity)
            _ = gate.apply(.mainRunStarted(turnKey: key))
            var cursor = 0
            var responded = false
            var terminal: ACPTerminal?
            func pump() async throws {
                while cursor < recorder.events.count {
                    let event = recorder.events[cursor]
                    cursor += 1
                    guard case .output(let data) = event else { continue }
                    let step = driver.consume(data, now: epoch)
                    streamEvents.append(contentsOf: step.events)
                    if let stepTerminal = step.terminal {
                        terminal = stepTerminal
                    }
                    let drained = driver.drainCompletionEvents()
                    completionEvents.append(contentsOf: drained)
                    for completionEvent in drained {
                        decisions.append(gate.apply(completionEvent.signal(turnKey: key)))
                    }
                    if let answer, !responded,
                       let batch = step.events.compactMap({ event -> HarnessQuestionBatch? in
                           if case .questionAsked(let batch) = event { return batch }
                           return nil
                       }).first {
                        responded = true
                        let line: Data
                        if answer {
                            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                                HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"]),
                                HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: ["0"]),
                                HarnessQuestionAnswer(questionID: "notes", otherText: " Solo iOS ")
                            ])
                            line = ACPQuestionCodec.encodeResponse(batch: batch, response: response)
                        } else {
                            line = ACPQuestionCodec.encodeDecline(batch: batch)
                        }
                        decisions.append(gate.apply(.questionSettled(turnKey: key, batchID: batch.id)))
                        try await handle.write(line)
                    }
                    for line in step.writes {
                        try await handle.write(line)
                    }
                }
            }
            let initialize = try XCTUnwrap(driver.start().first)
            try await handle.write(initialize)
            try await pump()
            await handle.close()
            return (recorder.events, streamEvents, completionEvents, decisions, terminal)
        }

        for answer in [true, false] {
            let first = try await runFlow(prompt: "Revisa el proyecto", answer: answer)
            let second = try await runFlow(prompt: "Revisa el proyecto", answer: answer)
            XCTAssertEqual(first.process, second.process)
            XCTAssertEqual(first.stream, second.stream)
            XCTAssertEqual(first.completion, second.completion)
            XCTAssertEqual(first.decisions, second.decisions)
            XCTAssertEqual(first.terminal, .completed)
            XCTAssertEqual(first.process.last, .exited(0))
            XCTAssertEqual(first.decisions.filter(\.shouldNotify).count, 1)
            XCTAssertEqual(first.decisions.last?.shouldNotify, true)
            XCTAssertTrue(first.completion.contains(.questionAsked(batchID: "acp:43")))
            XCTAssertTrue(first.completion.contains(.parentWoke))
            let askedIndex = first.decisions.firstIndex { $0.suppression == .pendingQuestion }
            let finalIndex = first.decisions.lastIndex { $0.shouldNotify }
            XCTAssertNotNil(askedIndex)
            XCTAssertNotNil(finalIndex)
            if let askedIndex, let finalIndex {
                XCTAssertLessThan(askedIndex, finalIndex)
            }
        }

        // Permission auto-reject: permission events never notify; final end_turn does once.
        let permission = try await runFlow(prompt: "demo: permission", answer: nil)
        XCTAssertEqual(permission.terminal, .completed)
        XCTAssertEqual(permission.decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(permission.decisions.last?.shouldNotify, true)
        XCTAssertTrue(permission.completion.contains(.permissionRequested(id: "44")))
        XCTAssertTrue(permission.completion.contains(.permissionResolved(id: "44")))
        XCTAssertTrue(permission.completion.contains(.mainFinalCompleted(
            outcome: .completed,
            finalAnswerSettled: true
        )))
        XCTAssertFalse(permission.decisions.dropLast().contains { $0.shouldNotify })
        let permissionAgain = try await runFlow(prompt: "demo: permission", answer: nil)
        XCTAssertEqual(permission.process, permissionAgain.process)
        XCTAssertEqual(permission.stream, permissionAgain.stream)
        XCTAssertEqual(permission.completion, permissionAgain.completion)
        XCTAssertEqual(permission.decisions, permissionAgain.decisions)

        // Stop/cancel before the prompt response never notifies.
        let cancelRecorder = DemoProcessCollector()
        let cancelHandle = DemoHarnessProcessTransport(kind: .antigravity).start(request) { event in
            cancelRecorder.append(event)
        }
        var cancelDriver = ACPClientDriver(connection: connection, prompt: "Revisa el proyecto", resumeSessionID: nil)
        var cancelGate = demoCompletionGate(.antigravity)
        _ = cancelGate.apply(.mainRunStarted(turnKey: key))
        var cancelDecisions: [CompletionNotificationDecision] = []
        var cancelCursor = 0
        func pumpCancel() async throws {
            while cancelCursor < cancelRecorder.events.count {
                let event = cancelRecorder.events[cancelCursor]
                cancelCursor += 1
                guard case .output(let data) = event else { continue }
                let step = cancelDriver.consume(data, now: epoch)
                for completionEvent in cancelDriver.drainCompletionEvents() {
                    cancelDecisions.append(cancelGate.apply(completionEvent.signal(turnKey: key)))
                }
                for line in step.writes {
                    try await cancelHandle.write(line)
                }
            }
        }
        try await cancelHandle.write(try XCTUnwrap(cancelDriver.start().first))
        try await pumpCancel()
        XCTAssertTrue(cancelDriver.sawPromptSent)
        XCTAssertNotNil(cancelDriver.cancel())
        for completionEvent in cancelDriver.drainCompletionEvents() {
            cancelDecisions.append(cancelGate.apply(completionEvent.signal(turnKey: key)))
        }
        await cancelHandle.close()
        XCTAssertTrue(cancelGate.notifiedTurnKeys.isEmpty)
        XCTAssertFalse(cancelGate.hasPendingWork)
        XCTAssertFalse(cancelDecisions.contains { $0.shouldNotify })
        XCTAssertTrue(cancelDecisions.contains { $0.suppression == .notCompleted })

        // Startup failure (auth_required) never notifies.
        let authConnection = connection
        let authScript = "# qc:antigravity-acp-auth-required"
        let authRequest = HarnessProcessRequest(
            profile: authConnection.sshProfile,
            script: authScript,
            nonce: nonce
        )
        let authRecorder = DemoProcessCollector()
        let authHandle = DemoHarnessProcessTransport(kind: .antigravity).start(authRequest) { event in
            authRecorder.append(event)
        }
        var authDriver = ACPClientDriver(connection: authConnection, prompt: "Revisa", resumeSessionID: nil)
        var authGate = demoCompletionGate(.antigravity)
        _ = authGate.apply(.mainRunStarted(turnKey: key))
        var authDecisions: [CompletionNotificationDecision] = []
        var authCursor = 0
        var authTerminal: ACPTerminal?
        func pumpAuth() async throws {
            while authCursor < authRecorder.events.count {
                let event = authRecorder.events[authCursor]
                authCursor += 1
                guard case .output(let data) = event else { continue }
                let step = authDriver.consume(data, now: epoch)
                if let stepTerminal = step.terminal {
                    authTerminal = stepTerminal
                }
                for completionEvent in authDriver.drainCompletionEvents() {
                    authDecisions.append(authGate.apply(completionEvent.signal(turnKey: key)))
                }
                for line in step.writes {
                    try await authHandle.write(line)
                }
            }
        }
        try await authHandle.write(try XCTUnwrap(authDriver.start().first))
        try await pumpAuth()
        await authHandle.close()
        if case .failed = authTerminal {} else {
            XCTFail("Expected auth startup failure")
        }
        XCTAssertTrue(authGate.notifiedTurnKeys.isEmpty)
        XCTAssertFalse(authGate.hasPendingWork)
        XCTAssertFalse(authDecisions.contains { $0.shouldNotify })
        XCTAssertTrue(authDecisions.contains { $0.suppression == .notCompleted })
    }

}

private final class SynchronousQuestionHarness: @unchecked Sendable {
    var engine: HarnessChatEngine
    var coordinator = HarnessInteractiveTurnCoordinator()
    var decoder = ClaudeStreamDecoder()
    var sawInit = false
    var askedQuestion = false
    var accepted: [HarnessProcessEvent] = []
    let epoch: Date

    init(engine: HarnessChatEngine, epoch: Date) {
        self.engine = engine
        self.epoch = epoch
        coordinator.beginInteractiveTurn()
    }

    var isInteractive: Bool { coordinator.isInteractive }

    func onEvent(_ event: HarnessProcessEvent) {
        let events = coordinator.receive(event)
        accepted.append(contentsOf: events)
    }

    func consumeAccepted() {
        let events = accepted
        accepted.removeAll()
        consume(events)
    }

    func consume(_ events: [HarnessProcessEvent]) {
        for event in events {
            switch event {
            case .output(let data):
                for streamEvent in decoder.consume(data) {
                    if case .sessionStarted = streamEvent { sawInit = true }
                    if case .questionAsked = streamEvent { askedQuestion = true }
                    engine.apply(streamEvent, now: epoch)
                }
            case .exited(let code):
                let eligible = ClaudeInteractiveFallback.shouldUseOneShot(
                    sawInit: sawInit,
                    exitCode: code,
                    failed: false,
                    cancelled: false,
                    askedQuestion: askedQuestion,
                    alreadyFellBack: false
                )
                XCTAssertEqual(coordinator.claimInteractiveTerminal(fallbackEligible: eligible), .finalize)
                XCTAssertTrue(engine.finish(exitCode: code, now: epoch))
            case .missingSentinel:
                XCTFail("Unexpected missingSentinel")
            case .failed(let error):
                XCTFail("Unexpected failed event: \(error)")
            }
        }
    }
}

private final class DemoProcessCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [HarnessProcessEvent] = []

    func append(_ event: HarnessProcessEvent) {
        lock.lock()
        storage.append(event)
        lock.unlock()
    }

    var events: [HarnessProcessEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }


}
