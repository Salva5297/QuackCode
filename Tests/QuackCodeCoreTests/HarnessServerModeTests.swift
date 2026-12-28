import Foundation
import XCTest
@testable import QuackCodeCore

/// Checks that every CLI service the app drives (Claude Code, Codex,
/// Antigravity and OpenCode) can be verified and addressed through its
/// persistent server mode, and that OpenCode also works as a CLI harness
/// next to the other three.
final class HarnessServerModeTests: XCTestCase {
    private let nonce = "0123456789abcdef"
    private let epoch = Date(timeIntervalSince1970: 0)

    private func connection(
        kind: HarnessKind,
        command: String? = nil,
        model: String? = nil,
        posture: HarnessPosture = .readOnly
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Work",
            kind: kind,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: "/Users/ana/proyecto",
            command: command ?? kind.defaultCommand ?? "missing",
            model: model,
            posture: posture
        )
    }

    private func collect(_ stream: AsyncThrowingStream<HarnessCommandEvent, Error>) async throws -> [HarnessCommandEvent] {
        var events: [HarnessCommandEvent] = []
        for try await event in stream {
            events.append(event)
        }
        return events
    }

    // MARK: - 1. Services and server modes

    func testEveryCLIServiceIsCheckableAndDeclaresItsServerMode() throws {
        let expectedModes: [(HarnessKind, String, [HarnessServerMode])] = [
            (.claudeCode, "claude", [.streamJSON]),
            (.codex, "codex", [.appServer]),
            (.antigravity, "agy", [.acp]),
            (.openCode, "opencode", [.acp, .http])
        ]
        XCTAssertEqual(HarnessKind.cliKinds, expectedModes.map(\.0))

        for (kind, command, modes) in expectedModes {
            XCTAssertTrue(kind.isCLIKind)
            XCTAssertEqual(kind.defaultCommand, command)
            XCTAssertEqual(kind.serverModes, modes)
            XCTAssertEqual(kind.serverMode, modes.first)
            XCTAssertNotNil(kind.capabilities)

            let script = HarnessCommandBuilder.check(
                kind: kind,
                command: command,
                directory: "/tmp/project",
                nonce: nonce
            )
            for token in ["cd '/tmp/project'", "command -v '\(command)'", "'\(command)' --version", "VERSION", "__QC_DONE_\(nonce)"] {
                XCTAssertTrue(script.contains(token), "\(kind) check is missing \(token)")
            }

            let parsed = HarnessCheckParser.parse(
                output: "DIR_OK\nCMD /usr/local/bin/\(command)\nVERSION 1.2.3\n",
                exitCode: 0,
                kind: kind
            )
            XCTAssertEqual(parsed.kind, kind)
            XCTAssertEqual(parsed.executablePath, "/usr/local/bin/\(command)")
            XCTAssertEqual(parsed.version, "1.2.3")
            XCTAssertNil(parsed.failure)
            XCTAssertTrue(parsed.succeeded)

            let missing = HarnessCheckParser.parse(
                output: "DIR_OK\nCMD\nVERSION\n",
                exitCode: 0,
                kind: kind
            )
            XCTAssertEqual(missing.failure, .commandNotFound)

            guard case .success(let validated) = HarnessConnection.validate(
                name: "Work",
                kind: kind,
                host: "mac.local",
                port: 22,
                username: "ana",
                directory: "/tmp/project",
                command: command,
                model: nil
            ) else {
                return XCTFail("\(kind) should validate over SSH")
            }
            XCTAssertEqual(validated.kind, kind)
            XCTAssertEqual(validated.command, command)
            XCTAssertEqual(validated.serverMode, modes.first)
        }
    }

    func testServerModeCommandBuildersUseTheDeclaredProtocols() throws {
        let claude = connection(kind: .claudeCode)
        let interactive = try XCTUnwrap(
            ClaudeInteractiveCommandBuilder.interactiveRun(
                connection: claude,
                resumeSessionID: nil,
                nonce: nonce
            )
        )
        XCTAssertTrue(interactive.contains("--input-format stream-json"))
        XCTAssertTrue(interactive.contains("--output-format stream-json"))
        XCTAssertTrue(interactive.contains("--include-partial-messages"))

        let codex = connection(kind: .codex)
        let appServer = CodexHarnessCommandBuilder.appServer(connection: codex, nonce: nonce)
        XCTAssertTrue(appServer.contains("app-server"))
        XCTAssertTrue(appServer.contains("__QC_DONE_\(nonce)"))

        let antigravity = connection(kind: .antigravity)
        let antigravityACP = AntigravityHarnessCommandBuilder.acp(connection: antigravity, nonce: nonce)
        XCTAssertTrue(antigravityACP.contains("'agy' acp"))
        XCTAssertTrue(antigravityACP.contains("__QC_DONE_\(nonce)"))

        let openCode = connection(kind: .openCode)
        let openCodeACP = OpenCodeHarnessCommandBuilder.acp(connection: openCode, nonce: nonce)
        XCTAssertEqual(
            openCodeACP,
            [
                "# qc:opencode-acp",
                "cd '/Users/ana/proyecto' && 'opencode' acp; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
            ].joined(separator: "\n")
        )
        XCTAssertTrue(openCodeACP.contains("'opencode' acp"))

        XCTAssertEqual(ACPModePolicy.modeID(kind: .openCode, posture: .readOnly), "plan")
        XCTAssertEqual(ACPModePolicy.modeID(kind: .openCode, posture: .workspaceWrite), "build")
        XCTAssertEqual(ACPModePolicy.modeID(kind: .antigravity, posture: .readOnly), "plan")
        XCTAssertEqual(ACPModePolicy.modeID(kind: .antigravity, posture: .workspaceWrite), "accept-edits")

        // The HTTP server stays the OpenCode modality for the Servers section.
        XCTAssertTrue(HarnessKind.openCode.serverModes.contains(.http))
        XCTAssertNil(HarnessServerMode.http.subcommand)
        XCTAssertEqual(HarnessServerMode.acp.subcommand, "acp")
        XCTAssertEqual(HarnessServerMode.appServer.subcommand, "app-server")
        XCTAssertNil(HarnessServerMode.streamJSON.subcommand)
    }

    // MARK: - 2. OpenCode ACP server mode

    private final class EventRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [HarnessProcessEvent] = []

        var events: [HarnessProcessEvent] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }

        func append(_ event: HarnessProcessEvent) {
            lock.lock()
            storage.append(event)
            lock.unlock()
        }
    }

    private struct ACPDemoFlow {
        let streamEvents: [HarnessStreamEvent]
        let completionEvents: [CompletionSourceEvent]
        let terminal: ACPTerminal?
        let driver: ACPClientDriver
        let outputText: String
    }

    private func runOpenCodeACPDemoFlow(
        prompt: String = "Revisa el proyecto",
        script: String? = nil,
        posture: HarnessPosture = .readOnly,
        response: ((HarnessQuestionBatch) -> Data)? = nil
    ) async throws -> ACPDemoFlow {
        var connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .openCode))
        connection.posture = posture
        let acpScript = script ?? OpenCodeHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
        let request = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: acpScript,
            nonce: nonce
        )
        let recorder = EventRecorder()
        let handle = DemoHarnessProcessTransport(kind: .openCode).start(request) { event in
            recorder.append(event)
        }
        XCTAssertTrue(recorder.events.isEmpty, "start must not emit events")

        var driver = ACPClientDriver(connection: connection, prompt: prompt, resumeSessionID: nil)
        var streamEvents: [HarnessStreamEvent] = []
        var completionEvents: [CompletionSourceEvent] = []
        var cursor = 0
        var terminal: ACPTerminal?
        var responded = false

        func pump() async throws {
            while cursor < recorder.events.count {
                let event = recorder.events[cursor]
                cursor += 1
                guard case .output(let data) = event else { continue }
                let step = driver.consume(data, now: epoch)
                streamEvents.append(contentsOf: step.events)
                completionEvents.append(contentsOf: driver.drainCompletionEvents())
                if let stepTerminal = step.terminal {
                    terminal = stepTerminal
                }
                if let response, !responded,
                   let batch = step.events.compactMap({ event -> HarnessQuestionBatch? in
                       if case .questionAsked(let batch) = event { return batch }
                       return nil
                   }).first
                {
                    responded = true
                    try await handle.write(response(batch))
                }
                for line in step.writes {
                    try await handle.write(line)
                }
            }
        }

        let initialize = try XCTUnwrap(driver.start().first)
        try await handle.write(initialize)
        try await pump()

        let outputText = recorder.events.reduce(into: "") { result, event in
            if case .output(let data) = event {
                result += String(decoding: data, as: UTF8.self)
            }
        }
        await handle.close()
        return ACPDemoFlow(
            streamEvents: streamEvents,
            completionEvents: completionEvents,
            terminal: terminal,
            driver: driver,
            outputText: outputText
        )
    }

    func testOpenCodeACPHandshakeQuestionAnswerAndCompletion() async throws {
        let flow = try await runOpenCodeACPDemoFlow { batch in
            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"])
            ])
            return ACPQuestionCodec.encodeResponse(batch: batch, response: response)
        }
        XCTAssertEqual(flow.terminal, .completed)
        XCTAssertEqual(flow.driver.phase, .finished)
        XCTAssertEqual(flow.driver.sessionID, "sess_1")
        XCTAssertTrue(flow.driver.sawPromptSent)
        XCTAssertEqual(flow.driver.malformedLineCount, 0)
        XCTAssertTrue(flow.streamEvents.contains { if case .sessionStarted(let id, _) = $0 { return id == "sess_1" }; return false })
        XCTAssertTrue(flow.streamEvents.contains { if case .textDelta = $0 { return true }; return false })
        XCTAssertTrue(flow.streamEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertTrue(flow.streamEvents.contains { if case .result(_, let id, let isError) = $0 { return id == "sess_1" && !isError }; return false })
        XCTAssertTrue(flow.completionEvents.contains(.mainRunStarted))
        XCTAssertTrue(flow.completionEvents.contains(.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)))
        XCTAssertTrue(flow.outputText.contains("\"name\":\"opencode\""))
        XCTAssertTrue(flow.outputText.contains("\"method\":\"elicitation"))
    }

    func testOpenCodeACPDemoWorkspaceWriteUsesBuildMode() async throws {
        let flow = try await runOpenCodeACPDemoFlow(posture: .workspaceWrite) { batch in
            let response = HarnessQuestionResponse(batchID: batch.id, answers: [
                HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["0"])
            ])
            return ACPQuestionCodec.encodeResponse(batch: batch, response: response)
        }
        XCTAssertEqual(flow.terminal, .completed)
        XCTAssertTrue(flow.driver.sawPromptSent)
        XCTAssertFalse(flow.streamEvents.contains { event in
            if case .notice(let text) = event {
                return text == ACPClientCopy.modeUnsupportedES || text == ACPClientCopy.modeUnsupportedEN
            }
            return false
        })
    }

    func testOpenCodeACPWorkspaceWriteDriverSendsBuildMode() throws {
        let workspace = connection(kind: .openCode, posture: .workspaceWrite)
        var driver = ACPClientDriver(connection: workspace, prompt: "hola", resumeSessionID: nil)
        _ = driver.start()
        _ = driver.consume(ACPCodec.encodeResult(
            id: .number(0),
            result: .object([
                "protocolVersion": .number(1),
                "agentCapabilities": .object(["loadSession": .bool(false)]),
                "authMethods": .array([])
            ])
        ))
        let sessionStep = driver.consume(ACPCodec.encodeResult(
            id: .number(1),
            result: .object(["sessionId": .string("ses_oc")])
        ))
        XCTAssertEqual(sessionStep.writes.count, 1)
        let request = try XCTUnwrap(JSONValue.parse(sessionStep.writes[0]))
        XCTAssertEqual(request["method"], .string("session/set_mode"))
        XCTAssertEqual(request["params"]?["modeId"], .string("build"))
    }

    func testOpenCodeACPFallsBackToHeadlessWhenServerModeUnavailable() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .openCode))
        let script = [
            "# qc:opencode-acp-unavailable",
            "cd \(ShellQuote.single(connection.directory)) && \(ShellQuote.single(connection.command)) acp; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ].joined(separator: "\n")
        let flow = try await runOpenCodeACPDemoFlow(script: script)
        XCTAssertEqual(flow.terminal, .failed(.startup("initialize: Method not found")))
        XCTAssertFalse(flow.driver.sawPromptSent)
        XCTAssertTrue(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false,
            failure: .startup("initialize: Method not found")
        ))
    }

    // MARK: - 3. OpenCode configuration and headless fallback

    func testOpenCodeConfigScriptParserAndNoSecrets() {
        let script = OpenCodeHarnessCommandBuilder.config(directory: "/demo", nonce: nonce)
        for token in [
            "# qc:opencode-config",
            "opencode.json",
            "opencode.jsonc",
            "~/.config/opencode/opencode.json",
            "XDG_CONFIG_HOME",
            "AGENTS.md",
            ".agents/skills",
            "__QC_DONE_\(nonce)"
        ] {
            XCTAssertTrue(script.contains(token), "OpenCode config script missing \(token)")
        }

        let output = HarnessDemoFixtures.openCodeConfigOutput(nonce: nonce)
        let bundle = OpenCodeConfigParser.parseRecords(output: output, nonce: nonce)
        XCTAssertEqual(bundle.records.count, 2)
        XCTAssertEqual(bundle.presentInstructions, ["AGENTS.md"])

        var items: [HarnessConfigItem] = []
        withLanguage(.english) {
            items = OpenCodeConfigParser.inventory(output: output, nonce: nonce)
        }
        XCTAssertEqual(items.map(\.id), [
            "instructions:AGENTS.md",
            "settings:project:opencode.json:model",
            "mcp:project:docs",
            "mcp:project:local",
            "skill:project:.agents/skills/reviewer/SKILL.md"
        ])
        XCTAssertEqual(items.first { $0.id == "instructions:AGENTS.md" }?.detail, "instructions file present")
        XCTAssertEqual(items.first { $0.id == "settings:project:opencode.json:model" }?.detail, "anthropic/claude-sonnet-4-5")
        XCTAssertEqual(items.first { $0.id == "mcp:project:docs" }?.detail, "http · mcp.example.com")
        XCTAssertEqual(items.first { $0.id == "mcp:project:local" }?.detail, "stdio")
        XCTAssertEqual(items.first { $0.id == "skill:project:.agents/skills/reviewer/SKILL.md" }?.name, "reviewer")
        XCTAssertEqual(items.first { $0.id == "skill:project:.agents/skills/reviewer/SKILL.md" }?.detail, "Reviews pull requests")

        let fields = items.map { [$0.id, $0.name, $0.detail ?? "", $0.path ?? "", $0.scope ?? ""].joined(separator: " ") }
            .joined(separator: "\n")
        for secret in ["SECRET", "TOKEN", "Bearer", "Authorization", "headers", "environment"] {
            XCTAssertFalse(fields.contains(secret), "OpenCode config leaked \(secret)")
        }

        let unreadable = OpenCodeConfigParser.parseConfig("{broken", label: "opencode.json", scope: "project")
        XCTAssertEqual(unreadable.count, 1)
        XCTAssertEqual(unreadable.first?.category, .settings)
        XCTAssertNil(unreadable.first?.detail)

        let jsonc = """
        {
          // Comentario de línea
          "model": "openai/gpt-5-codex", // comentario al final
          /* bloque
             de comentario */
          "mcp": {
            "docs": { "type": "remote", "url": "https://mcp.example.com/mcp", },
          },
        }
        """
        let jsoncItems = OpenCodeConfigParser.parseConfig(jsonc, label: "opencode.jsonc", scope: "project")
        XCTAssertTrue(jsoncItems.contains { $0.name == "model" && $0.detail == "openai/gpt-5-codex" })
        XCTAssertTrue(jsoncItems.contains { $0.name == "docs" && $0.detail == "http · mcp.example.com" })
    }

    func testOpenCodeRunScriptQuotingModelAndInjection() throws {
        let prompt = "revisa 'esto'; rm -rf / && $(id)"
        let withModel = connection(kind: .openCode, command: "/usr/local/bin/opencode", model: "anthropic/claude-sonnet-4-5")
        let script: String
        switch OpenCodeHarnessCommandBuilder.run(prompt: prompt, connection: withModel, nonce: nonce) {
        case .success(let value):
            script = value
        case .failure(let error):
            return XCTFail("Unexpected failure: \(error)")
        }
        XCTAssertEqual(
            script,
            [
                "# qc:opencode-run",
                "cd '/Users/ana/proyecto' && '/usr/local/bin/opencode' run --format json --model 'anthropic/claude-sonnet-4-5' 'revisa '\\''esto'\\''; rm -rf / && $(id)'",
                "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
            ].joined(separator: "\n")
        )
        for forbidden in [
            "--dangerously-skip-permissions", "--yolo", "--trust", "--full-auto",
            "--approve-for-me", "--danger-full-access", "--continue", "--sandbox"
        ] {
            XCTAssertFalse(script.contains(forbidden), "OpenCode run script contains \(forbidden)")
        }

        let noModel = connection(kind: .openCode, command: "opencode", model: "   ")
        guard case .success(let noModelScript) = OpenCodeHarnessCommandBuilder.run(
            prompt: "hola",
            connection: noModel,
            nonce: nonce
        ) else {
            return XCTFail("Expected success")
        }
        XCTAssertEqual(
            noModelScript,
            [
                "# qc:opencode-run",
                "cd '/Users/ana/proyecto' && 'opencode' run --format json 'hola'",
                "printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
            ].joined(separator: "\n")
        )

        for prompt in ["--format json", "  --model evil", "-c", "--dangerously-skip-permissions"] {
            XCTAssertEqual(OpenCodeHarnessCommandBuilder.validatePrompt(prompt), .promptStartsWithDash)
            guard case .failure(let error) = OpenCodeHarnessCommandBuilder.run(
                prompt: prompt,
                connection: noModel,
                nonce: nonce
            ) else {
                return XCTFail("Flag-shaped prompt was accepted: \(prompt)")
            }
            XCTAssertEqual(error, .promptStartsWithDash)
        }
        XCTAssertNil(OpenCodeHarnessCommandBuilder.validatePrompt("revisa --format"))
    }

    func testOpenCodeRunDecoderStructuredPlainErrorAndCancel() {
        var decoder = OpenCodeStreamDecoder()
        var events: [HarnessStreamEvent] = []
        for line in HarnessDemoFixtures.openCodeRunLines() {
            events.append(contentsOf: decoder.consume(Data((line + "\n").utf8)))
        }
        events.append(contentsOf: decoder.finish(exitCode: 0))
        XCTAssertEqual(decoder.malformedLineCount, 0)
        XCTAssertTrue(decoder.sawResult)
        XCTAssertEqual(decoder.sessionID, HarnessDemoFixtures.openCodeSessionID)
        let expected: [HarnessStreamEvent] = [
            .sessionStarted(sessionID: HarnessDemoFixtures.openCodeSessionID, model: nil),
            .textDelta("Voy "),
            .textDelta("a revisar."),
            .toolStarted(name: "bash", detail: "bash -lc ls"),
            .toolFinished(name: "bash", status: "completed"),
            .usage(HarnessTokenUsage(input: 100, output: 8, cached: 0, reasoning: 0)),
            .result(text: nil, sessionID: HarnessDemoFixtures.openCodeSessionID, isError: false)
        ]
        XCTAssertEqual(events, expected)
        XCTAssertEqual(
            decoder.drainCompletionEvents(),
            [
                .mainRunStarted,
                .mainIntermediateTaskEnded,
                .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
            ]
        )

        var engine = HarnessChatEngine(conversation: HarnessConversation(
            connectionID: UUID(),
            kind: .openCode
        ))
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: epoch))
        for event in events {
            engine.apply(event, now: epoch)
        }
        XCTAssertTrue(engine.finish(exitCode: 0, now: epoch))
        XCTAssertNil(engine.failure)
        XCTAssertEqual(engine.conversation.nativeSessionID, HarnessDemoFixtures.openCodeSessionID)
        XCTAssertEqual(engine.conversation.messages.filter { $0.role == .assistant }.map(\.text), ["Voy a revisar."])
        XCTAssertEqual(engine.conversation.messages.filter { $0.role == .tool }.map(\.text), ["bash › bash -lc ls"])

        var plain = OpenCodeStreamDecoder()
        XCTAssertTrue(plain.consume(Data("Hola desde OpenCode\n".utf8)).isEmpty)
        XCTAssertEqual(
            plain.finish(exitCode: 0),
            [.textDelta("Hola desde OpenCode"), .result(text: "Hola desde OpenCode", sessionID: nil, isError: false)]
        )
        XCTAssertEqual(
            plain.drainCompletionEvents(),
            [.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)]
        )

        var malformed = OpenCodeStreamDecoder()
        XCTAssertTrue(malformed.consume(Data("{broken\n".utf8)).isEmpty)
        XCTAssertEqual(malformed.malformedLineCount, 1)
        XCTAssertEqual(malformed.finish(exitCode: 0), [.failed("malformed")])
        XCTAssertEqual(malformed.drainCompletionEvents(), [.mainFailed])

        var failed = OpenCodeStreamDecoder()
        XCTAssertEqual(
            failed.consume(Data("{\"type\":\"error\",\"error\":{\"data\":{\"message\":\"boom\"}}}\n".utf8)),
            [.failed("boom")]
        )
        XCTAssertEqual(failed.finish(exitCode: 0), [])
        XCTAssertEqual(failed.drainCompletionEvents(), [.mainFailed])

        var nonZero = OpenCodeStreamDecoder()
        XCTAssertEqual(
            nonZero.finish(exitCode: 2),
            [.failed("exit(2)")]
        )
        XCTAssertEqual(nonZero.drainCompletionEvents(), [.mainFailed])

        var cancelled = OpenCodeStreamDecoder()
        XCTAssertEqual(cancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])
        XCTAssertEqual(cancelled.drainCompletionEvents(), [.mainCancelled])

        var empty = OpenCodeStreamDecoder()
        XCTAssertEqual(empty.finish(exitCode: 0), [.failed("empty-output")])
        XCTAssertEqual(empty.drainCompletionEvents(), [.mainFailed])
    }

    func testOpenCodeV2RunDecoderHandlesActualEventShape() {
        let lines = [
            #"{"type":"step_start","timestamp":1798467937241,"sessionID":"ses_live","part":{"type":"step-start"}}"#,
            #"{"type":"text","timestamp":1798467938364,"sessionID":"ses_live","part":{"type":"text","text":"Hola"}}"#,
            #"{"type":"step_finish","timestamp":1798467938366,"sessionID":"ses_live","part":{"type":"step-finish","reason":"stop","cost":0,"tokens":{"input":5672,"output":64,"reasoning":32,"cache":{"read":3328,"write":0}}}}"#
        ]
        var decoder = OpenCodeStreamDecoder()
        var events: [HarnessStreamEvent] = []
        for line in lines {
            events.append(contentsOf: decoder.consume(Data((line + "\n").utf8)))
        }
        events.append(contentsOf: decoder.finish(exitCode: 0))
        XCTAssertEqual(events, [
            .sessionStarted(sessionID: "ses_live", model: nil),
            .textDelta("Hola"),
            .usage(HarnessTokenUsage(input: 5672, output: 64, cached: 3328, reasoning: 32)),
            .result(text: nil, sessionID: "ses_live", isError: false)
        ])
        XCTAssertEqual(
            decoder.drainCompletionEvents(),
            [
                .mainRunStarted,
                .mainIntermediateTaskEnded,
                .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
            ]
        )
    }

    func testOpenCodeDemoTransportRunAndFallbackThroughDecoderBox() async throws {
        let connection = try XCTUnwrap(HarnessDemoFixtures.connection(kind: .openCode))
        guard case .success(let runScript) = OpenCodeHarnessCommandBuilder.run(
            prompt: "hola",
            connection: connection,
            nonce: nonce
        ) else {
            return XCTFail("Expected run script")
        }
        let runRequest = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: runScript,
            nonce: nonce,
            timeout: nil,
            streaming: true
        )
        let runEvents = try await collect(DemoHarnessTransport(kind: .openCode).run(request: runRequest))
        XCTAssertEqual(runEvents.last, .exited(0))
        var decoderBox = HarnessStreamDecoderBox.openCode(OpenCodeStreamDecoder())
        var decoded: [HarnessStreamEvent] = []
        for event in runEvents {
            if case .output(let data) = event {
                decoded.append(contentsOf: decoderBox.consume(data))
            }
        }
        decoded.append(contentsOf: decoderBox.finish(exitCode: 0))
        XCTAssertTrue(decoded.contains(.textDelta("Voy ")))
        XCTAssertTrue(decoded.contains(.toolStarted(name: "bash", detail: "bash -lc ls")))
        XCTAssertTrue(decoded.contains(.result(text: nil, sessionID: HarnessDemoFixtures.openCodeSessionID, isError: false)))
        XCTAssertEqual(
            decoderBox.drainCompletionEvents(),
            [
                .mainRunStarted,
                .mainIntermediateTaskEnded,
                .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
            ]
        )

        let fallbackRequest = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: "# qc:opencode-text-fallback",
            nonce: nonce
        )
        let fallbackEvents = try await collect(DemoHarnessTransport(kind: .openCode).run(request: fallbackRequest))
        XCTAssertEqual(fallbackEvents, [
            .output(Data(HarnessDemoFixtures.openCodeTextFallback.utf8)),
            .exited(0)
        ])
        var fallbackBox = HarnessStreamDecoderBox.openCode(OpenCodeStreamDecoder())
        var fallbackDecoded: [HarnessStreamEvent] = []
        for event in fallbackEvents {
            if case .output(let data) = event {
                fallbackDecoded.append(contentsOf: fallbackBox.consume(data))
            }
        }
        fallbackDecoded.append(contentsOf: fallbackBox.finish(exitCode: 0))
        let text = "Respuesta de ejemplo de OpenCode."
        XCTAssertEqual(fallbackDecoded, [
            .textDelta(text),
            .result(text: text, sessionID: nil, isError: false)
        ])
    }

    // MARK: - 4. Harness notifications for the OpenCode CLI

    func testOpenCodeHarnessTurnKeysAndCompletionGate() {
        let conversationID = UUID(uuidString: "00000000-0000-4000-8000-0000000000E1")!
        XCTAssertEqual(
            CompletionSourceKind(harnessKind: .openCode),
            .openCode
        )
        let source = CompletionSource.harness(
            conversationID: conversationID,
            kind: CompletionSourceKind(harnessKind: .openCode)
        )
        XCTAssertEqual(source.key, "harness-\(conversationID.uuidString)")
        XCTAssertEqual(source.notificationKey, "harness-\(conversationID.uuidString)")

        let acpKey = CompletionTurnKey.openCodeHarnessACP(
            conversationID: conversationID,
            sessionID: "sess_1",
            promptID: 3
        )
        XCTAssertEqual(acpKey, "opencodeHarness:\(conversationID.uuidString):sess_1:3")
        XCTAssertEqual(
            CompletionTurnKey.openCodeHarnessHeadless(conversationID: conversationID, nonce: nonce),
            "opencodeHarness:\(conversationID.uuidString):\(nonce)"
        )

        var gate = CompletionNotificationGate(source: source)
        _ = gate.apply(.mainRunStarted(turnKey: acpKey))
        let intermediate = gate.apply(.mainIntermediateTaskEnded(turnKey: acpKey))
        XCTAssertFalse(intermediate.shouldNotify)
        let final = gate.apply(.mainFinalCompleted(
            turnKey: acpKey,
            outcome: .completed,
            finalAnswerSettled: true
        ))
        XCTAssertTrue(final.shouldNotify)
        XCTAssertEqual(final.source, source)
        XCTAssertEqual(gate.notifiedTurnKeys, [acpKey])
    }
}
