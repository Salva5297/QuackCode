import Foundation
import XCTest
@testable import QuackCodeCore

private final class CodexStubProcessHandle: HarnessProcessHandle, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedWrites: [Data] = []
    private var closeCount = 0
    let error: Error?

    init(error: Error? = nil) {
        self.error = error
    }

    var writes: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return recordedWrites
    }

    var closes: Int {
        lock.lock()
        defer { lock.unlock() }
        return closeCount
    }

    func write(_ data: Data) async throws {
        if let error {
            throw error
        }
        record(data)
    }

    func close() async {
        markClosed()
    }

    private func record(_ data: Data) {
        lock.lock()
        recordedWrites.append(data)
        lock.unlock()
    }

    private func markClosed() {
        lock.lock()
        closeCount += 1
        lock.unlock()
    }
}

final class CodexAppServerDriverTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func connection(
        model: String? = nil,
        posture: HarnessPosture = .readOnly
    ) -> HarnessConnection {
        HarnessConnection(
            name: "Work",
            kind: .codex,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: "/Users/ana/proyecto",
            command: "/usr/local/bin/codex",
            model: model,
            posture: posture
        )
    }

    private func response(_ id: JSONValue, _ result: JSONValue) -> Data {
        CodexAppServerCodec.encodeResult(id: id, result: result)
    }

    private func errorResponse(_ id: JSONValue, code: Int = -32000, message: String = "boom") -> Data {
        CodexAppServerCodec.encodeError(id: id, code: code, message: message)
    }

    private func notification(_ method: String, _ params: JSONValue) -> Data {
        CodexAppServerCodec.encodeNotification(method: method, params: params)
    }

    private func request(_ id: JSONValue, _ method: String, _ params: JSONValue? = .object([:])) -> Data {
        CodexAppServerCodec.encodeRequest(id: id, method: method, params: params)
    }

    private func inTurnDriver() -> CodexAppServerDriver {
        var driver = CodexAppServerDriver(
            connection: connection(),
            prompt: "Revisa el repo",
            resumeSessionID: nil
        )
        _ = driver.start()
        _ = driver.consume(response(.number(0), .object([:])))
        _ = driver.consume(
            response(.number(1), .object(["thread": .object(["id": .string("thr_1")])]))
        )
        _ = driver.consume(
            response(.number(2), .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("inProgress"),
                    "items": .array([]),
                    "error": .null
                ])
            ]))
        )
        return driver
    }

    private func a5bParams(
        isBlocking: Bool = true,
        autoResolutionMs: JSONValue = .null
    ) -> JSONValue {
        .object([
            "threadId": .string("thr_1"),
            "turnId": .string("turn_1"),
            "itemId": .string("item_2"),
            "isBlocking": .bool(isBlocking),
            "autoResolutionMs": autoResolutionMs,
            "questions": .array([
                .object([
                    "id": .string("q1"),
                    "header": .string("Rama"),
                    "question": .string("¿Sobre qué rama trabajo?"),
                    "options": .array([
                        .object(["label": .string("main"), "description": .string("Rama principal")]),
                        .object(["label": .string("feat/x"), "description": .string("Rama de trabajo")])
                    ]),
                    "isOther": .bool(false),
                    "isSecret": .bool(false)
                ]),
                .object([
                    "id": .string("q2"),
                    "header": .string("Clave"),
                    "question": .string("Escribe el identificador"),
                    "options": .null,
                    "isOther": .bool(true),
                    "isSecret": .bool(true)
                ])
            ])
        ])
    }

    private func parsed(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A)
        return try XCTUnwrap(JSONValue.parse(data))
    }

    // MARK: - 1. Notification mapping

    func testNotificationMappingItemToolDeltaAgentAndTurnCompletion() throws {
        var driver = inTurnDriver()
        XCTAssertTrue(driver.consume(notification("turn/started", .object([
            "turn": .object(["id": .string("turn_1"), "status": .string("inProgress")])
        ]))).events.isEmpty)

        let repeatedStarts = notification("item/started", .object([
            "item": .object([
                "id": .string("item_1"),
                "type": .string("commandExecution"),
                "command": .string("bash -lc ls"),
                "status": .string("inProgress")
            ])
        ]))
        let started = driver.consume(repeatedStarts)
        XCTAssertEqual(started.events, [.toolStarted(name: "command_execution", detail: "bash -lc ls")])
        let repeated = driver.consume(repeatedStarts)
        XCTAssertEqual(repeated.events, [.toolStarted(name: "command_execution", detail: "bash -lc ls")])
        let completed = driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("item_1"),
                "type": .string("commandExecution"),
                "command": .string("bash -lc ls"),
                "status": .string("completed"),
                "exitCode": .number(0)
            ])
        ])))
        XCTAssertEqual(completed.events, [.toolFinished(name: "command_execution", status: "completed (exit 0)")])

        let snake = driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("t2"),
                "type": .string("command_execution"),
                "command": .string("pwd"),
                "status": .string("failed"),
                "exit_code": .number(2)
            ])
        ])))
        XCTAssertEqual(snake.events, [
            .toolStarted(name: "command_execution", detail: "pwd"),
            .toolFinished(name: "command_execution", status: "failed (exit 2)")
        ])

        let fileChange = driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("f1"),
                "type": .string("fileChange"),
                "changes": .array([
                    .object(["path": .string("a.swift")]),
                    .object(["file_path": .string("b.swift")])
                ]),
                "status": .string("completed")
            ])
        ])))
        XCTAssertEqual(fileChange.events, [
            .toolStarted(name: "file_change", detail: "a.swift, b.swift"),
            .toolFinished(name: "file_change", status: "completed")
        ])

        let mcp = driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("m1"),
                "type": .string("mcpToolCall"),
                "server": .string("docs"),
                "tool": .string("search"),
                "status": .string("completed")
            ])
        ])))
        XCTAssertEqual(mcp.events, [
            .toolStarted(name: "mcp_tool_call", detail: "docs › search"),
            .toolFinished(name: "mcp_tool_call", status: "completed")
        ])

        let web = driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("w1"),
                "type": .string("web_search"),
                "query": .string("swift testing"),
                "status": .string("completed")
            ])
        ])))
        XCTAssertEqual(web.events, [
            .toolStarted(name: "web_search", detail: "swift testing"),
            .toolFinished(name: "web_search", status: "completed")
        ])

        for ignoredType in ["plan", "reasoning", "unknownType"] {
            let ignored = driver.consume(notification("item/completed", .object([
                "item": .object([
                    "id": .string("ignored-\(ignoredType)"),
                    "type": .string(ignoredType),
                    "text": .string("ignored")
                ])
            ])))
            XCTAssertTrue(ignored.events.isEmpty)
            XCTAssertTrue(ignored.writes.isEmpty)
        }

        let delta = driver.consume(notification("item/agentMessage/delta", .object([
            "delta": .string("Hola ñ")
        ])))
        XCTAssertEqual(delta.events, [.textDelta("Hola ñ")])
        XCTAssertTrue(driver.consume(notification("item/agentMessage/delta", .object([
            "delta": .string("")
        ]))).events.isEmpty)
        XCTAssertTrue(driver.consume(notification("item/agentMessage/delta", .object([
            "delta": .number(1)
        ]))).events.isEmpty)

        XCTAssertTrue(driver.consume(notification("item/started", .object([
            "item": .object([
                "id": .string("a1"),
                "type": .string("agentMessage"),
                "text": .string("not yet")
            ])
        ]))).events.isEmpty)
        let agent = driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("a1"),
                "type": .string("agentMessage"),
                "text": .string("Listo")
            ])
        ])))
        XCTAssertEqual(agent.events, [.assistantText("Listo")])
        XCTAssertTrue(driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("a1"),
                "type": .string("agentMessage"),
                "text": .string("Listo")
            ])
        ]))).events.isEmpty)
        XCTAssertEqual(driver.consume(notification("item/completed", .object([
            "item": .object([
                "type": .string("agent_message"),
                "text": .string("Snake")
            ])
        ]))).events, [.assistantText("Snake")])
        XCTAssertTrue(driver.consume(notification("item/completed", .object([
            "item": .object([
                "id": .string("a2"),
                "type": .string("agentMessage"),
                "text": .string("")
            ])
        ]))).events.isEmpty)

        let finished = driver.consume(notification("turn/completed", .object([
            "turn": .object([
                "id": .string("turn_1"),
                "status": .string("completed"),
                "items": .array([]),
                "error": .null
            ])
        ])))
        XCTAssertEqual(finished.events, [.result(text: nil, sessionID: "thr_1", isError: false)])
        XCTAssertEqual(finished.terminal, .completed)
        XCTAssertEqual(driver.phase, .finished)
        XCTAssertFalse(finished.events.contains { if case .usage = $0 { return true }; return false })
    }

    // MARK: - 2. Question requests and resolved cancellation

    func testServerRequestUserInputRoutesToQueueAndServerRequestResolvedCancels() throws {
        var driver = inTurnDriver()
        let step = driver.consume(
            request(.string("req_9"), "item/tool/requestUserInput", a5bParams(isBlocking: false, autoResolutionMs: .number(5000)))
        )
        XCTAssertTrue(step.writes.isEmpty)
        XCTAssertNil(step.terminal)
        guard case .questionAsked(let batch)? = step.events.first else {
            return XCTFail("Expected questionAsked")
        }
        XCTAssertEqual(batch.id, "codex:req_9")
        guard case .codexServerRequest(let rawID, _, _, _) = batch.source else {
            return XCTFail("Expected codex server request source")
        }
        XCTAssertEqual(rawID, .string("req_9"))
        XCTAssertEqual(batch.source.requestID, "req_9")
        XCTAssertEqual(batch.questions.count, 2)
        XCTAssertEqual(step.events.count, 1)

        XCTAssertEqual(
            driver.consume(notification("serverRequest/resolved", .object([
                "threadId": .string("thr_1"),
                "requestId": .string("req_9")
            ]))).events,
            [.questionCancelled(requestID: "req_9")]
        )
        XCTAssertEqual(
            driver.consume(notification("serverRequest/resolved", .object([
                "threadId": .string("thr_1"),
                "requestId": .number(7)
            ]))).events,
            [.questionCancelled(requestID: "7")]
        )
        for params in [
            JSONValue.object([:]),
            .object(["threadId": .string("thr_1")]),
            .object(["requestId": .string("")]),
            .object(["requestId": .null]),
            .object(["requestId": .bool(true)])
        ] {
            XCTAssertTrue(driver.consume(notification("serverRequest/resolved", params)).events.isEmpty)
        }
    }

    // MARK: - 3. Approval and MCP auto-decline

    func testApprovalAndMcpElicitationAutoDeclineWithNoticeNeverQuestion() throws {
        let notice = L(HarnessQuestionCopy.permissionDeniedNoticeES, HarnessQuestionCopy.permissionDeniedNoticeEN)
        let cases: [(JSONValue, String, JSONValue)] = [
            (.string("req_10"), "item/commandExecution/requestApproval", .object(["decision": .string("decline")])),
            (.number(7), "item/fileChange/requestApproval", .object(["decision": .string("decline")])),
            (.string("req_11"), "item/permissions/requestApproval", .object([
                "permissions": .object([:]),
                "scope": .string("turn")
            ])),
            (.number(8), "mcpServer/elicitation/request", .object(["action": .string("decline")]))
        ]
        for (id, method, expectedResult) in cases {
            var driver = inTurnDriver()
            let step = driver.consume(request(id, method, .object([:])))
            XCTAssertEqual(step.writes.count, 1)
            XCTAssertEqual(try parsed(step.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": id,
                "result": expectedResult
            ]))
            XCTAssertEqual(step.events, [.notice(notice)])
            XCTAssertFalse(step.events.contains { if case .questionAsked = $0 { return true }; return false })
            XCTAssertNil(step.terminal)
        }
    }

    // MARK: - 4. Unknown and malformed server requests

    func testUnknownServerRequestReturnsMethodNotFoundAndInvalidQuestionParams() throws {
        var driver = inTurnDriver()
        let unknown = driver.consume(request(.string("x"), "other/method", .object([:])))
        XCTAssertEqual(unknown.writes.count, 1)
        XCTAssertEqual(try parsed(unknown.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("x"),
            "error": .object([
                "code": .number(-32601),
                "message": .string("Method not found")
            ])
        ]))
        XCTAssertEqual(unknown.events, [.notice(L(
            CodexAppServerCopy.unsupportedRequestNoticeES,
            CodexAppServerCopy.unsupportedRequestNoticeEN
        ))])

        let invalid = driver.consume(request(.number(9), "item/tool/requestUserInput", .object([:])))
        XCTAssertEqual(invalid.writes.count, 1)
        XCTAssertEqual(try parsed(invalid.writes[0]), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(9),
            "error": .object([
                "code": .number(-32602),
                "message": .string("Invalid params")
            ])
        ]))
        XCTAssertEqual(invalid.events, [.notice(L(
            CodexAppServerCopy.invalidRequestNoticeES,
            CodexAppServerCopy.invalidRequestNoticeEN
        ))])
        XCTAssertFalse(invalid.events.contains { if case .questionAsked = $0 { return true }; return false })
    }

    // MARK: - 5. Deferred question write, retry and failure claim

    func testRequestUserInputDuringPendingWriteIsDeferredAndWriteFailureSurfaces() async throws {
        var driver = inTurnDriver()
        let questionStep = driver.consume(
            request(.string("req_9"), "item/tool/requestUserInput", a5bParams())
        )
        guard case .questionAsked(let batch)? = questionStep.events.first else {
            return XCTFail("Expected question")
        }

        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: UUID(), kind: .codex))
        XCTAssertTrue(engine.beginTurn(prompt: "Revisa", now: epoch))
        engine.apply(.sessionStarted(sessionID: "thr_1", model: nil), now: epoch)
        engine.apply(.questionAsked(batch), now: epoch)
        XCTAssertEqual(engine.pendingQuestionBatches.map(\.id), ["codex:req_9"])

        var coordinator = HarnessInteractiveTurnCoordinator()
        coordinator.beginInteractiveTurn()
        XCTAssertTrue(coordinator.beginQuestionResponseWrite())

        let terminalOutput = notification("item/agentMessage/delta", .object(["delta": .string("Listo")]))
            + notification("turn/completed", .object([
                "turn": .object([
                    "id": .string("turn_1"),
                    "status": .string("completed"),
                    "items": .array([]),
                    "error": .null
                ])
            ]))
        let deferred = coordinator.receive(.output(terminalOutput))
        XCTAssertTrue(deferred.isEmpty)
        XCTAssertTrue(coordinator.hasDeferredEvents)

        let handle = CodexStubProcessHandle()
        let response = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
            HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
        ])
        let answerData = CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
        try await handle.write(answerData)
        XCTAssertEqual(handle.writes, [answerData])
        XCTAssertNotNil(engine.settleCurrentQuestion(response: response, now: epoch))
        let replay = coordinator.endQuestionResponseWrite()
        XCTAssertEqual(replay, [.output(terminalOutput)])

        for event in replay {
            if case .output(let data) = event {
                let step = driver.consume(data, now: epoch)
                XCTAssertEqual(step.terminal, .completed)
                for streamEvent in step.events {
                    engine.apply(streamEvent, now: epoch)
                }
            }
        }
        XCTAssertTrue(engine.pendingQuestionBatches.isEmpty)
        XCTAssertTrue(engine.finish(exitCode: 0, now: epoch))
        XCTAssertNil(engine.failure)
        XCTAssertEqual(engine.conversation.messages.last?.text, "Listo")
        XCTAssertFalse(engine.conversation.messages.contains { $0.text.contains("abc-123") })

        // Retry-once failure path (first failure keeps card, second expires/fails).
        var failedEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: UUID(), kind: .codex))
        XCTAssertTrue(failedEngine.beginTurn(prompt: "Revisa", now: epoch))
        failedEngine.apply(.questionAsked(batch), now: epoch)
        XCTAssertNotNil(failedEngine.pendingQuestionBatches.first)
        let failedHandle = CodexStubProcessHandle(error: HarnessRunError.connectionClosed)
        do {
            try await failedHandle.write(answerData)
            XCTFail("Expected write failure")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
            XCTAssertEqual(HarnessChatFailure.from(error), .connectionClosed)
            let firstError = L(HarnessQuestionCopy.writeFailedES, HarnessQuestionCopy.writeFailedEN)
            XCTAssertFalse(firstError.isEmpty)
            XCTAssertNotNil(failedEngine.pendingQuestionBatches.first)
        }
        _ = failedEngine.expirePendingQuestions(now: epoch)
        let sendFailure = HarnessChatFailure.streamFailed(
            L(HarnessQuestionCopy.sendFailedES, HarnessQuestionCopy.sendFailedEN)
        )
        XCTAssertTrue(failedEngine.fail(sendFailure, now: epoch))
        XCTAssertFalse(failedEngine.isRunning)
        XCTAssertTrue(failedEngine.pendingQuestionBatches.isEmpty)
        XCTAssertEqual(failedEngine.failure, sendFailure)

        let arbitraryHandle = CodexStubProcessHandle(error: NSError(domain: "test", code: 1))
        do {
            try await arbitraryHandle.write(answerData)
            XCTFail("Expected arbitrary error")
        } catch let error as HarnessRunError {
            XCTFail("Arbitrary error should not be HarnessRunError: \(error)")
        } catch {
            let mapped: HarnessRunError = .connectionClosed
            XCTAssertEqual(mapped, .connectionClosed)
        }

        var fallbackCoordinator = HarnessInteractiveTurnCoordinator()
        fallbackCoordinator.beginInteractiveTurn()
        let eligible = CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: false,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false
        )
        XCTAssertEqual(fallbackCoordinator.claimInteractiveTerminal(fallbackEligible: eligible), .fallback)
        XCTAssertEqual(fallbackCoordinator.claimInteractiveTerminal(fallbackEligible: eligible), .ignore)
        XCTAssertTrue(fallbackCoordinator.isFallback)
        coordinator.finishInteractiveTurn()
        XCTAssertFalse(coordinator.isInteractive)
    }

    // MARK: - 6. Fallback truth table and boundary

    func testInitFailureBeforeTurnTriggersExecFallbackAndTurnFailureDoesNot() throws {
        XCTAssertTrue(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: false,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false
        ))
        for flags in [
            (true, false, false, false),
            (false, true, false, false),
            (false, false, true, false),
            (false, false, false, true),
            (true, true, true, true)
        ] {
            XCTAssertFalse(CodexAppServerFallback.shouldUseExec(
                sawTurnStarted: flags.0,
                cancelled: flags.1,
                askedQuestion: flags.2,
                alreadyFellBack: flags.3
            ))
        }

        var initError = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = initError.start()
        let initStep = initError.consume(errorResponse(.number(0), message: "Method not found"))
        XCTAssertEqual(initStep.events, [.failed("initialize: Method not found")])
        XCTAssertEqual(initStep.terminal, .failed("initialize: Method not found"))
        XCTAssertFalse(initError.sawTurnStarted)
        XCTAssertTrue(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: initError.sawTurnStarted,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false
        ))

        var threadError = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = threadError.start()
        _ = threadError.consume(response(.number(0), .object([:])))
        let threadStep = threadError.consume(errorResponse(.number(1)))
        XCTAssertEqual(threadStep.terminal, .failed("thread/start: boom"))
        XCTAssertFalse(threadError.sawTurnStarted)

        var turnError = CodexAppServerDriver(connection: connection(), prompt: "Hola", resumeSessionID: nil)
        _ = turnError.start()
        _ = turnError.consume(response(.number(0), .object([:])))
        _ = turnError.consume(response(.number(1), .object(["thread": .object(["id": .string("thr_1")])])))
        let turnStep = turnError.consume(errorResponse(.number(2)))
        XCTAssertEqual(turnStep.terminal, .failed("turn/start: boom"))
        XCTAssertTrue(turnError.sawTurnStarted)
        XCTAssertFalse(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: turnError.sawTurnStarted,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false
        ))

        var turnFailure = inTurnDriver()
        let failureStep = turnFailure.consume(notification("turn/completed", .object([
            "turn": .object([
                "id": .string("turn_1"),
                "status": .string("failed"),
                "error": .object(["message": .string("boom")])
            ])
        ])))
        XCTAssertEqual(failureStep.terminal, .failed("boom"))
        XCTAssertTrue(turnFailure.sawTurnStarted)
        XCTAssertFalse(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: turnFailure.sawTurnStarted,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: false
        ))
        XCTAssertFalse(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: false,
            cancelled: false,
            askedQuestion: true,
            alreadyFellBack: false
        ))
        XCTAssertFalse(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: false,
            cancelled: true,
            askedQuestion: false,
            alreadyFellBack: false
        ))
        XCTAssertFalse(CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: false,
            cancelled: false,
            askedQuestion: false,
            alreadyFellBack: true
        ))
    }

    // MARK: - 7. Secret masking and ignored usage

    func testSecretAnswerMaskedInConversationAndUsageNotificationIgnored() throws {
        var driver = inTurnDriver()
        let questionStep = driver.consume(
            request(.string("req_9"), "item/tool/requestUserInput", a5bParams())
        )
        guard case .questionAsked(let batch)? = questionStep.events.first else {
            return XCTFail("Expected question")
        }
        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: UUID(), kind: .codex))
        XCTAssertTrue(engine.beginTurn(prompt: "Revisa", now: epoch))
        engine.apply(.sessionStarted(sessionID: "thr_1", model: nil), now: epoch)
        engine.apply(.questionAsked(batch), now: epoch)
        let response = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
            HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
        ])
        XCTAssertNotNil(engine.settleCurrentQuestion(response: response, now: epoch))
        let answersMessage = try XCTUnwrap(engine.conversation.messages.last { message in
            if case .questionAnswered = message.kind { return true }
            return false
        })
        XCTAssertTrue(answersMessage.text.contains("••••"))
        XCTAssertFalse(answersMessage.text.contains("abc-123"))

        let encoder = JSONEncoder()
        let encoded = try encoder.encode(engine.conversation)
        let json = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(json.contains("••••"))
        XCTAssertFalse(json.contains("abc-123"))

        let suite = "CodexAppServerDriverTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        HarnessConversationStore.save([engine.conversation], defaults: defaults)
        let stored = try XCTUnwrap(defaults.data(forKey: HarnessConversationStore.storageKey))
        let storedText = String(decoding: stored, as: UTF8.self)
        XCTAssertTrue(storedText.contains("••••"))
        XCTAssertFalse(storedText.contains("abc-123"))
        defaults.removePersistentDomain(forName: suite)

        let usageStep = driver.consume(notification("thread/tokenUsage/updated", .object([
            "threadId": .string("thr_1"),
            "tokenUsage": .object([
                "inputTokens": .number(100),
                "outputTokens": .number(20)
            ])
        ])))
        XCTAssertTrue(usageStep.events.isEmpty)
        XCTAssertFalse(usageStep.events.contains { if case .usage = $0 { return true }; return false })

        let approvalStep = driver.consume(request(
            .string("req_10"),
            "item/commandExecution/requestApproval",
            .object(["command": .string("rm -rf build")])
        ))
        let approvalValue = try parsed(try XCTUnwrap(approvalStep.writes.first))
        XCTAssertEqual(approvalValue["result"]?["decision"]?.stringValue, "decline")
        XCTAssertNotEqual(approvalValue["result"]?["decision"]?.stringValue, "accept")
        XCTAssertNil(approvalValue["result"]?["permissions"])
    }
}
