import Foundation
import XCTest
@testable import QuackCodeCore

final class AntigravityACPDriverTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func makeConnection(posture: HarnessPosture = .readOnly) -> HarnessConnection {
        HarnessConnection(
            name: "Antigravity",
            kind: .antigravity,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: "/Users/ana/proyecto",
            command: "/usr/local/bin/agy",
            model: nil,
            posture: posture
        )
    }

    private func parsedLine(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A)
        XCTAssertNotEqual(data.dropLast().last, 0x0A)
        return try XCTUnwrap(JSONValue.parse(data))
    }

    private func responseLine(id: JSONValue, result: JSONValue) -> Data {
        ACPCodec.encodeResult(id: id, result: result)
    }

    private func errorLine(id: JSONValue, code: Int, message: String, data: JSONValue? = nil) throws -> Data {
        var error: [String: JSONValue] = [
            "code": .number(Double(code)),
            "message": .string(message)
        ]
        if let data {
            error["data"] = data
        }
        let value: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object(error)
        ])
        return try JSONEncoder().encode(value) + Data([0x0A])
    }

    private func notificationLine(method: String, params: JSONValue) -> Data {
        ACPCodec.encodeNotification(method: method, params: params)
    }

    private func requestLine(id: JSONValue, method: String, params: JSONValue) -> Data {
        ACPCodec.encodeRequest(id: id, method: method, params: params)
    }

    private func initResult(loadSession: Bool = false) -> JSONValue {
        .object([
            "protocolVersion": .number(1),
            "agentCapabilities": .object(["loadSession": .bool(loadSession)]),
            "agentInfo": .object(["name": .string("antigravity"), "version": .string("1.5.18")]),
            "authMethods": .array([])
        ])
    }

    private func makeInPromptDriver(prompt: String = "Revisa el proyecto") throws -> ACPClientDriver {
        var driver = ACPClientDriver(connection: makeConnection(), prompt: prompt, resumeSessionID: nil)
        _ = driver.start()
        _ = driver.consume(responseLine(id: .number(0), result: initResult()))
        _ = driver.consume(responseLine(id: .number(1), result: .object(["sessionId": .string("sess_1")])))
        _ = driver.consume(responseLine(id: .number(2), result: .object([:])))
        XCTAssertEqual(driver.phase, .inPrompt)
        return driver
    }

    private func update(_ value: JSONValue) -> Data {
        notificationLine(
            method: "session/update",
            params: .object([
                "sessionId": .string("sess_1"),
                "update": value
            ])
        )
    }

    private func a7Params(message: String = "Configura el release") -> JSONValue {
        .object([
            "sessionId": .string("sess_1"),
            "mode": .string("form"),
            "message": .string(message),
            "requestedSchema": .object([
                "type": .string("object"),
                "properties": .object([
                    "strategy": .object([
                        "type": .string("string"),
                        "title": .string("Estrategia"),
                        "description": .string("Cómo publicar"),
                        "enum": .array([.string("conservative"), .string("balanced"), .string("aggressive")])
                    ]),
                    "channels": .object([
                        "type": .string("array"),
                        "title": .string("Canales"),
                        "description": .string("Puedes elegir varios"),
                        "items": .object([
                            "type": .string("string"),
                            "enum": .array([.string("TestFlight"), .string("App Store")])
                        ])
                    ]),
                    "notes": .object([
                        "type": .string("string"),
                        "title": .string("Notas"),
                        "description": .string("Detalles opcionales")
                    ])
                ]),
                "required": .array([.string("strategy")])
            ])
        ])
    }

    // MARK: - 1. session/update mapping

    func testSessionUpdateMappingTextChunksToolCallsUsageAndIgnoredTypes() throws {
        var driver = ACPClientDriver(connection: makeConnection(), prompt: "hola", resumeSessionID: nil)
        _ = driver.start()
        _ = driver.consume(responseLine(id: .number(0), result: initResult()))
        _ = driver.consume(responseLine(id: .number(1), result: .object(["sessionId": .string("sess_1")])))
        let early = driver.consume(update(.object([
            "sessionUpdate": .string("agent_message_chunk"),
            "content": .object(["type": .string("text"), "text": .string("antes")])
        ])))
        XCTAssertTrue(early.events.isEmpty)
        _ = driver.consume(responseLine(id: .number(2), result: .object([:])))
        XCTAssertEqual(driver.phase, .inPrompt)

        var step = driver.consume(update(.object([
            "sessionUpdate": .string("agent_message_chunk"),
            "content": .object(["type": .string("text"), "text": .string("Hola")])
        ])))
        XCTAssertEqual(step.events, [.textDelta("Hola")])

        step = driver.consume(update(.object([
            "sessionUpdate": .string("agent_message_chunk"),
            "content": .array([
                .object(["type": .string("text"), "text": .string("A")]),
                .object(["type": .string("image"), "data": .string("x")]),
                .object(["type": .string("text"), "text": .string("")]),
                .object(["type": .string("text"), "text": .string("B")])
            ])
        ])))
        XCTAssertEqual(step.events, [.textDelta("A"), .textDelta("B")])

        step = driver.consume(update(.object([
            "sessionUpdate": .string("agent_message_chunk"),
            "content": .string("Directo")
        ])))
        XCTAssertEqual(step.events, [.textDelta("Directo")])

        step = driver.consume(update(.object([
            "sessionUpdate": .string("agent_thought_chunk"),
            "content": .object(["type": .string("text"), "text": .string("pensamiento")])
        ])))
        XCTAssertTrue(step.events.isEmpty)

        step = driver.consume(update(.object([
            "sessionUpdate": .string("tool_call"),
            "toolCallId": .string("call_1"),
            "kind": .string("  execute  "),
            "title": .string("  bash -lc ls  "),
            "rawInput": .object(["command": .string("bash -lc ls")])
        ])))
        XCTAssertEqual(step.events, [.toolStarted(name: "execute", detail: "bash -lc ls")])

        step = driver.consume(update(.object([
            "sessionUpdate": .string("tool_call"),
            "kind": .string("execute"),
            "rawInput": .object(["command": .array([.string("bash"), .string("-lc"), .string("ls")])])
        ])))
        XCTAssertEqual(step.events, [.toolStarted(name: "execute", detail: "bash -lc ls")])

        for (status, expected) in [
            ("completed", HarnessStreamEvent.toolFinished(name: "execute", status: "completed")),
            ("failed", .toolFinished(name: "execute", status: "failed")),
            ("cancelled", .toolFinished(name: "execute", status: "cancelled")),
            ("canceled", .toolFinished(name: "execute", status: "canceled")),
            ("in_progress", .toolStarted(name: "execute", detail: "trabajo")),
            ("pending", .toolStarted(name: "execute", detail: "trabajo"))
        ] {
            step = driver.consume(update(.object([
                "sessionUpdate": .string("tool_call_update"),
                "kind": .string("execute"),
                "title": .string("trabajo"),
                "status": .string(status)
            ])))
            XCTAssertEqual(step.events, [expected], "status \(status)")
        }

        step = driver.consume(update(.object([
            "sessionUpdate": .string("tool_call_update"),
            "kind": .string("execute"),
            "title": .string("trabajo")
        ])))
        XCTAssertEqual(step.events, [.toolFinished(name: "execute", status: "completed")])

        let longTitle = String(repeating: "x", count: 100)
        step = driver.consume(update(.object([
            "sessionUpdate": .string("tool_call"),
            "kind": .string("execute"),
            "title": .string(longTitle)
        ])))
        XCTAssertEqual(step.events, [.toolStarted(
            name: "execute",
            detail: String(repeating: "x", count: 79) + "…"
        )])

        for ignoredUpdate in [
            JSONValue.object(["sessionUpdate": .string("plan"), "entries": .array([])]),
            .object(["sessionUpdate": .string("current_mode_update"), "mode": .string("plan")]),
            .object(["sessionUpdate": .string("config_option_update")]),
            .object(["sessionUpdate": .string("available_commands_update")]),
            .object(["sessionUpdate": .string("session_info_update")]),
            .object(["sessionUpdate": .string("subagent_update")]),
            .object(["sessionUpdate": .string("unknown_update")])
        ] {
            step = driver.consume(update(ignoredUpdate))
            XCTAssertTrue(step.events.isEmpty, "expected ignored update \(ignoredUpdate)")
        }

        step = driver.consume(update(.object([
            "sessionUpdate": .string("usage_update"),
            "usage": .object([
                "input_tokens": .number(10),
                "output_tokens": .number(2),
                "cached_input_tokens": .number(3),
                "reasoning_tokens": .number(4)
            ])
        ])))
        XCTAssertEqual(step.events, [.usage(HarnessTokenUsage(input: 10, output: 2, cached: 3, reasoning: 4))])

        step = driver.consume(update(.object([
            "sessionUpdate": .string("usage_update"),
            "inputTokens": .number(11),
            "outputTokens": .number(5),
            "cache_read_tokens": .number(4),
            "thinking_tokens": .number(2)
        ])))
        XCTAssertEqual(step.events, [.usage(HarnessTokenUsage(input: 11, output: 5, cached: 4, reasoning: 2))])

        step = driver.consume(update(.object([
            "sessionUpdate": .string("usage_update"),
            "usage": .object(["other": .number(1)])
        ])))
        XCTAssertTrue(step.events.isEmpty)
    }

    // MARK: - 2. Permission auto-reject

    func testServerRequestPermissionAutoRejectPrefersRejectAndCancelledFallback() throws {
        try withLanguage(.spanish) {
            let notice = ACPClientCopy.permissionAutoRejectedES
            let params: ([[String: JSONValue]]) -> JSONValue = { options in
                .object([
                    "sessionId": .string("sess_1"),
                    "toolCall": .object(["toolCallId": .string("call_1")]),
                    "options": .array(options.map { .object($0) })
                ])
            }
            func option(_ optionID: String?, _ kind: String) -> [String: JSONValue] {
                var value: [String: JSONValue] = ["kind": .string(kind), "name": .string(kind)]
                if let optionID {
                    value["optionId"] = .string(optionID)
                }
                return value
            }

            var driver = try makeInPromptDriver()
            var step = driver.consume(requestLine(
                id: .number(44),
                method: "session/request_permission",
                params: params([
                    option("allow-once", "allow_once"),
                    option("reject-once", "reject_once")
                ])
            ))
            XCTAssertEqual(step.events, [.notice(notice)])
            XCTAssertEqual(step.writes.count, 1)
            XCTAssertEqual(try parsedLine(step.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": .number(44),
                "result": .object([
                    "outcome": .object([
                        "outcome": .string("selected"),
                        "optionId": .string("reject-once")
                    ])
                ])
            ]))
            XCTAssertFalse(step.events.contains { if case .questionAsked = $0 { return true }; return false })

            step = driver.consume(requestLine(
                id: .string("perm_always"),
                method: "session/request_permission",
                params: params([option("reject-always", "reject_always")])
            ))
            XCTAssertEqual(try parsedLine(step.writes[0])["id"], .string("perm_always"))
            XCTAssertEqual(try parsedLine(step.writes[0])["result"]?["outcome"]?["optionId"], .string("reject-always"))

            step = driver.consume(requestLine(
                id: .number(45),
                method: "session/request_permission",
                params: params([
                    option("reject-always", "reject_always"),
                    option("reject-once", "reject_once")
                ])
            ))
            XCTAssertEqual(try parsedLine(step.writes[0])["result"]?["outcome"]?["optionId"], .string("reject-once"))

            step = driver.consume(requestLine(
                id: .number(46),
                method: "session/request_permission",
                params: params([
                    option("", "reject_once"),
                    option("reject-second", "reject_once")
                ])
            ))
            XCTAssertEqual(try parsedLine(step.writes[0])["result"]?["outcome"]?["optionId"], .string("reject-second"))

            step = driver.consume(requestLine(
                id: .number(47),
                method: "session/request_permission",
                params: params([
                    option(nil, "reject_once"),
                    option("only-always", "reject_always")
                ])
            ))
            XCTAssertEqual(try parsedLine(step.writes[0])["result"]?["outcome"]?["optionId"], .string("only-always"))

            for paramsValue in [
                JSONValue.object(["options": .array([.object(["optionId": .string("allow"), "kind": .string("allow_once")])])]),
                .object(["options": .array([])]),
                .object(["options": .string("bad")]),
                .object([:])
            ] {
                step = driver.consume(requestLine(
                    id: .number(48),
                    method: "session/request_permission",
                    params: paramsValue
                ))
                XCTAssertEqual(step.events, [.notice(notice)])
                XCTAssertEqual(try parsedLine(step.writes[0]), .object([
                    "jsonrpc": .string("2.0"),
                    "id": .number(48),
                    "result": .object(["outcome": .object(["outcome": .string("cancelled")])])
                ]))
                XCTAssertFalse(step.events.contains { if case .questionAsked = $0 { return true }; return false })
            }

            let text = String(decoding: step.writes[0], as: UTF8.self)
            XCTAssertFalse(text.contains("allow"))
        }
    }

    // MARK: - 3. Cancel race, unknown requests, elicitation/complete

    func testServerRequestPermissionCancelRaceAndUnknownRequestMethodNotFound() throws {
        try withLanguage(.spanish) {
            let notice = ACPClientCopy.permissionAutoRejectedES
            var driver = try makeInPromptDriver()
            XCTAssertNotNil(driver.cancel())
            let race = driver.consume(requestLine(
                id: .string("race"),
                method: "session/request_permission",
                params: .object([
                    "options": .array([
                        .object(["optionId": .string("allow"), "kind": .string("allow_once")]),
                        .object(["optionId": .string("reject"), "kind": .string("reject_once")])
                    ])
                ])
            ))
            XCTAssertEqual(race.events, [.notice(notice)])
            XCTAssertEqual(try parsedLine(race.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": .string("race"),
                "result": .object(["outcome": .object(["outcome": .string("cancelled")])])
            ]))
            let afterCancel = driver.consume(update(.object([
                "sessionUpdate": .string("agent_message_chunk"),
                "content": .string("ignored")
            ])))
            XCTAssertTrue(afterCancel.events.isEmpty)
            XCTAssertTrue(afterCancel.writes.isEmpty)

            var inPrompt = try makeInPromptDriver()
            for (id, method) in [
                (JSONValue.number(7), "fs/read_text_file"),
                (.string("t1"), "terminal/create")
            ] {
                let step = inPrompt.consume(requestLine(id: id, method: method, params: .object([:])))
                XCTAssertTrue(step.events.isEmpty)
                XCTAssertEqual(step.writes.count, 1)
                XCTAssertEqual(try parsedLine(step.writes[0]), .object([
                    "jsonrpc": .string("2.0"),
                    "id": id,
                    "error": .object([
                        "code": .number(-32601),
                        "message": .string("Method not found")
                    ])
                ]))
            }

            let completedRequest = inPrompt.consume(requestLine(
                id: .number(9),
                method: "elicitation/complete",
                params: .object([:])
            ))
            XCTAssertTrue(completedRequest.events.isEmpty)
            XCTAssertTrue(completedRequest.writes.isEmpty)
            let completedNotification = inPrompt.consume(notificationLine(
                method: "elicitation/complete",
                params: .object([:])
            ))
            XCTAssertTrue(completedNotification.events.isEmpty)
            XCTAssertTrue(completedNotification.writes.isEmpty)
            let unknownNotification = inPrompt.consume(notificationLine(
                method: "foo/bar",
                params: .object([:])
            ))
            XCTAssertTrue(unknownNotification.events.isEmpty)
            XCTAssertTrue(unknownNotification.writes.isEmpty)

            var idle = ACPClientDriver(connection: makeConnection(), prompt: "hola", resumeSessionID: nil)
            let idleRequest = idle.consume(requestLine(id: .number(1), method: "fs/read_text_file", params: .object([:])))
            XCTAssertTrue(idleRequest.events.isEmpty)
            XCTAssertTrue(idleRequest.writes.isEmpty)
        }
    }

    // MARK: - 4. Elicitation routing

    func testElicitationRequestRoutesQuestionAndUnsupportedOrURLReplies() throws {
        try withLanguage(.spanish) {
            var driver = try makeInPromptDriver()
            let questionStep = driver.consume(requestLine(
                id: .number(43),
                method: "elicitation/create",
                params: a7Params()
            ))
            XCTAssertEqual(questionStep.events.count, 1)
            guard case .questionAsked(let batch) = questionStep.events[0] else {
                return XCTFail("Expected questionAsked")
            }
            XCTAssertEqual(batch.id, "acp:43")
            XCTAssertEqual(batch.questions.map(\.id), ["channels", "notes", "strategy"])
            XCTAssertTrue(questionStep.writes.isEmpty)
            XCTAssertNil(questionStep.terminal)

            let unsupportedStep = driver.consume(requestLine(
                id: .string("req_u"),
                method: "elicitation/create",
                params: .object([
                    "sessionId": .string("sess_1"),
                    "mode": .string("form"),
                    "message": .string("Formulario no compatible"),
                    "requestedSchema": .object([
                        "type": .string("object"),
                        "properties": .object(["cfg": .object(["type": .string("object")])])
                    ])
                ])
            ))
            XCTAssertEqual(unsupportedStep.events, [.notice(ACPClientCopy.unsupportedSchemaES)])
            XCTAssertEqual(unsupportedStep.writes.count, 1)
            XCTAssertEqual(try parsedLine(unsupportedStep.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": .string("req_u"),
                "result": .object(["action": .string("decline")])
            ]))
            XCTAssertFalse(unsupportedStep.events.contains { if case .questionAsked = $0 { return true }; return false })

            let urlStep = driver.consume(requestLine(
                id: .string("req_url"),
                method: "elicitation/create",
                params: .object([
                    "sessionId": .string("sess_1"),
                    "mode": .string("url"),
                    "message": .string("Configura el release"),
                    "requestedSchema": .object(["type": .string("object"), "properties": .object([:])])
                ])
            ))
            XCTAssertEqual(urlStep.events, [.notice(ACPClientCopy.urlModeES)])
            XCTAssertEqual(urlStep.writes.count, 1)
            XCTAssertEqual(try parsedLine(urlStep.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": .string("req_url"),
                "error": .object([
                    "code": .number(-32602),
                    "message": .string("Invalid params")
                ])
            ]))
            XCTAssertFalse(urlStep.events.contains { if case .questionAsked = $0 { return true }; return false })

            let badParamsStep = driver.consume(requestLine(
                id: .string("bad"),
                method: "elicitation/create",
                params: .string("nope")
            ))
            XCTAssertEqual(badParamsStep.events, [.notice(ACPClientCopy.invalidRequestES)])
            XCTAssertEqual(try parsedLine(badParamsStep.writes[0])["error"]?["code"], .number(-32602))
            XCTAssertFalse(badParamsStep.events.contains { if case .questionAsked = $0 { return true }; return false })

            let permissionStep = driver.consume(requestLine(
                id: .number(44),
                method: "session/request_permission",
                params: .object([
                    "options": .array([
                        .object(["optionId": .string("reject"), "kind": .string("reject_once")])
                    ])
                ])
            ))
            XCTAssertFalse(permissionStep.events.contains { if case .questionAsked = $0 { return true }; return false })
        }
    }

    // MARK: - 5. Prompt stop reasons and errors

    func testPromptStopReasonEndTurnCancelledRefusalAndError() throws {
        try withLanguage(.spanish) {
            var driver = try makeInPromptDriver()
            var step = driver.consume(responseLine(
                id: .number(3),
                result: .object(["stopReason": .string("end_turn")])
            ))
            XCTAssertEqual(step.events, [.result(text: nil, sessionID: "sess_1", isError: false)])
            XCTAssertEqual(step.terminal, .completed)
            XCTAssertEqual(driver.phase, .finished)
            let afterTerminal = driver.consume(update(.object([
                "sessionUpdate": .string("agent_message_chunk"),
                "content": .string("ignored")
            ])))
            XCTAssertTrue(afterTerminal.events.isEmpty)
            XCTAssertTrue(afterTerminal.writes.isEmpty)
            XCTAssertNil(afterTerminal.terminal)

            var cancelled = try makeInPromptDriver()
            step = cancelled.consume(responseLine(
                id: .number(3),
                result: .object(["stopReason": .string("cancelled")])
            ))
            XCTAssertTrue(step.events.isEmpty)
            XCTAssertEqual(step.terminal, .cancelled)
            XCTAssertEqual(cancelled.phase, .finished)

            var refusal = try makeInPromptDriver()
            step = refusal.consume(responseLine(
                id: .number(3),
                result: .object(["stopReason": .string("refusal")])
            ))
            XCTAssertEqual(step.events, [.failed(ACPClientCopy.refusalES)])
            XCTAssertEqual(step.terminal, .failed(.prompt(ACPClientCopy.refusalES)))
            XCTAssertEqual(refusal.phase, .finished)

            for result in [JSONValue.object([:]), .object(["stopReason": .string("weird")])] {
                var unknown = try makeInPromptDriver()
                step = unknown.consume(responseLine(id: .number(3), result: result))
                XCTAssertEqual(step.events, [.failed(ACPClientCopy.unknownStopES)])
                XCTAssertEqual(step.terminal, .failed(.prompt(ACPClientCopy.unknownStopES)))
                XCTAssertEqual(unknown.phase, .finished)
            }

            for (message, detail) in [("falló", "falló"), ("", "prompt error")] {
                var errorDriver = try makeInPromptDriver()
                step = errorDriver.consume(try errorLine(id: .number(3), code: -32000, message: message))
                XCTAssertEqual(step.events, [.failed(detail)])
                XCTAssertEqual(step.terminal, .failed(.prompt(detail)))
                XCTAssertEqual(errorDriver.phase, .finished)
            }
        }
    }

    // MARK: - 6. Deferred ordering, write mapping, fallback table, secret masking

    func testDeferredQuestionWriteCoordinatorAndWriteFailureRouting() async throws {
        var driver = try makeInPromptDriver()
        var coordinator = HarnessInteractiveTurnCoordinator()
        coordinator.beginInteractiveTurn()

        let questionData = requestLine(id: .number(43), method: "elicitation/create", params: a7Params())
        let acceptedQuestion = coordinator.receive(.output(questionData))
        XCTAssertEqual(acceptedQuestion.count, 1)
        var questionStep = ACPStep()
        for event in acceptedQuestion {
            if case .output(let data) = event {
                questionStep = driver.consume(data, now: epoch)
            }
        }
        XCTAssertEqual(questionStep.events.count, 1)
        guard case .questionAsked(let batch) = questionStep.events[0] else {
            return XCTFail("Expected questionAsked before write")
        }

        XCTAssertTrue(coordinator.beginQuestionResponseWrite())
        let deferredUpdate = update(.object([
            "sessionUpdate": .string("agent_message_chunk"),
            "content": .object(["type": .string("text"), "text": .string("después")])
        ]))
        let deferredPrompt = responseLine(id: .number(3), result: .object(["stopReason": .string("end_turn")]))
        XCTAssertTrue(coordinator.receive(.output(deferredUpdate)).isEmpty)
        XCTAssertTrue(coordinator.receive(.output(deferredPrompt)).isEmpty)
        XCTAssertTrue(coordinator.hasDeferredEvents)

        var queue = HarnessQuestionQueue()
        XCTAssertTrue(queue.enqueue(batch))
        let response = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"]),
            HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: ["0"]),
            HarnessQuestionAnswer(questionID: "notes", otherText: "Solo iOS")
        ])
        let answerLine = ACPQuestionCodec.encodeResponse(batch: batch, response: response)
        XCTAssertFalse(answerLine.isEmpty)
        XCTAssertEqual(queue.settle(response)?.id, batch.id)
        XCTAssertTrue(queue.isEmpty)

        let deferred = coordinator.endQuestionResponseWrite()
        XCTAssertEqual(deferred.count, 2)
        var replayEvents: [HarnessStreamEvent] = []
        var replayTerminal: ACPTerminal?
        for event in deferred {
            if case .output(let data) = event {
                let step = driver.consume(data, now: epoch)
                replayEvents.append(contentsOf: step.events)
                if let terminal = step.terminal {
                    replayTerminal = terminal
                }
            }
        }
        XCTAssertEqual(replayEvents, [
            .textDelta("después"),
            .result(text: nil, sessionID: "sess_1", isError: false)
        ])
        XCTAssertEqual(replayTerminal, .completed)
        XCTAssertEqual(coordinator.claimInteractiveTerminal(fallbackEligible: false), .finalize)
        XCTAssertEqual(coordinator.claimInteractiveTerminal(fallbackEligible: false), .ignore)

        var finalCoordinator = HarnessInteractiveTurnCoordinator()
        finalCoordinator.beginInteractiveTurn()
        XCTAssertEqual(finalCoordinator.claimInteractiveTerminal(fallbackEligible: false), .finalize)
        XCTAssertEqual(finalCoordinator.claimInteractiveTerminal(fallbackEligible: true), .ignore)
        var fallbackCoordinator = HarnessInteractiveTurnCoordinator()
        fallbackCoordinator.beginInteractiveTurn()
        XCTAssertEqual(fallbackCoordinator.claimInteractiveTerminal(fallbackEligible: true), .fallback)
        XCTAssertEqual(fallbackCoordinator.claimInteractiveTerminal(fallbackEligible: true), .ignore)

        let writeCases: [(Error, HarnessRunError)] = [
            (HarnessRunError.commandFailed(3), .commandFailed(3)),
            (CancellationError(), .cancelled),
            (NSError(domain: "stub", code: 1), .connectionClosed)
        ]
        for (thrown, expected) in writeCases {
            let handle: HarnessProcessHandle = StubACPWriteHandle(thrown: thrown)
            do {
                try await handle.write(Data("x".utf8))
                XCTFail("Expected stub write to throw")
            } catch {
                XCTAssertEqual(ACPWriteError.map(error), expected)
            }
            await handle.close()
        }

        XCTAssertTrue(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: nil
        ))
        XCTAssertTrue(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .startup("x")
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: true, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: nil
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: true, askedQuestion: false, alreadyFellBack: false, failure: .startup("x")
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: true, alreadyFellBack: false, failure: .startup("x")
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: true, failure: .startup("x")
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .protocolMismatch("x")
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .authRequired("x")
        ))
        XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: false, cancelled: false, askedQuestion: false, alreadyFellBack: false, failure: .prompt("x")
        ))

        let secretOutcome = ACPQuestionCodec.parseElicitation(
            id: .number(99),
            params: .object([
                "mode": .string("form"),
                "requestedSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "secret": .object([
                            "type": .string("string"),
                            "title": .string("Clave"),
                            "format": .string("password")
                        ])
                    ])
                ])
            ]),
            now: epoch
        )
        guard case .question(let secretBatch) = secretOutcome else {
            return XCTFail("Expected secret question")
        }
        var engine = HarnessChatEngine(conversation: HarnessConversation(
            connectionID: UUID(),
            kind: .antigravity
        ))
        XCTAssertTrue(engine.beginTurn(prompt: "Revisa", now: epoch))
        engine.apply(.questionAsked(secretBatch), now: epoch)
        let secretResponse = HarnessQuestionResponse(batchID: secretBatch.id, answers: [
            HarnessQuestionAnswer(questionID: "secret", otherText: "raw-secret-value")
        ])
        XCTAssertNotNil(engine.settleCurrentQuestion(response: secretResponse, now: epoch))
        let defaults = Fixture.defaults(function: #function)
        HarnessConversationStore.save([engine.conversation], defaults: defaults)
        let stored = try XCTUnwrap(defaults.data(forKey: HarnessConversationStore.storageKey))
        let storedText = String(decoding: stored, as: UTF8.self)
        XCTAssertTrue(storedText.contains("••••"))
        XCTAssertFalse(storedText.contains("raw-secret-value"))
        XCTAssertFalse(engine.conversation.messages.contains { $0.text.contains("raw-secret-value") })
    }

    // MARK: - 7. Startup fallback boundary and permission safety

    func testStartupFallbackBoundaryLoadFallbackAndPermissionSafety() throws {
        try withLanguage(.spanish) {
            let conn = makeConnection()

            var initError = ACPClientDriver(connection: conn, prompt: "hola", resumeSessionID: nil)
            _ = initError.start()
            var step = initError.consume(try errorLine(id: .number(0), code: -32601, message: "Method not found"))
            XCTAssertEqual(step.events, [.failed("initialize: Method not found")])
            XCTAssertEqual(step.terminal, .failed(.startup("initialize: Method not found")))
            XCTAssertTrue(ACPStartupFallback.shouldUseHeadless(
                sawPromptSent: initError.sawPromptSent,
                cancelled: false,
                askedQuestion: false,
                alreadyFellBack: false,
                failure: .startup("initialize: Method not found")
            ))

            var sessionError = ACPClientDriver(connection: conn, prompt: "hola", resumeSessionID: nil)
            _ = sessionError.start()
            _ = sessionError.consume(responseLine(id: .number(0), result: initResult()))
            step = sessionError.consume(try errorLine(id: .number(1), code: -32000, message: "nope"))
            XCTAssertEqual(step.events, [.failed("session/new: nope")])
            XCTAssertEqual(step.terminal, .failed(.startup("session/new: nope")))
            XCTAssertTrue(ACPStartupFallback.shouldUseHeadless(
                sawPromptSent: sessionError.sawPromptSent,
                cancelled: false,
                askedQuestion: false,
                alreadyFellBack: false,
                failure: .startup("session/new: nope")
            ))

            var mismatch = ACPClientDriver(connection: conn, prompt: "hola", resumeSessionID: nil)
            _ = mismatch.start()
            step = mismatch.consume(responseLine(id: .number(0), result: .object([
                "protocolVersion": .number(2),
                "agentCapabilities": .object(["loadSession": .bool(false)])
            ])))
            let mismatchMessage = ACPClientCopy.protocolMismatchES
            XCTAssertEqual(step.terminal, .failed(.protocolMismatch(mismatchMessage)))
            XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
                sawPromptSent: mismatch.sawPromptSent,
                cancelled: false,
                askedQuestion: false,
                alreadyFellBack: false,
                failure: .protocolMismatch(mismatchMessage)
            ))

            var auth = ACPClientDriver(connection: conn, prompt: "hola", resumeSessionID: nil)
            _ = auth.start()
            _ = auth.consume(responseLine(id: .number(0), result: initResult()))
            step = auth.consume(try errorLine(id: .number(1), code: -32000, message: "auth_required"))
            let authMessage = ACPClientCopy.authRequiredES
            XCTAssertEqual(step.terminal, .failed(.authRequired(authMessage)))
            XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
                sawPromptSent: auth.sawPromptSent,
                cancelled: false,
                askedQuestion: false,
                alreadyFellBack: false,
                failure: .authRequired(authMessage)
            ))

            var loadFailure = ACPClientDriver(connection: conn, prompt: "hola", resumeSessionID: "saved_1")
            _ = loadFailure.start()
            let loadInit = loadFailure.consume(responseLine(id: .number(0), result: initResult(loadSession: true)))
            XCTAssertEqual(try parsedLine(loadInit.writes[0])["method"], .string("session/load"))
            let loadError = loadFailure.consume(try errorLine(id: .number(1), code: -32600, message: "load failed"))
            XCTAssertEqual(loadError.events, [.notice(ACPClientCopy.sessionNotRestoredES)])
            XCTAssertEqual(try parsedLine(loadError.writes[0])["id"], .number(2))
            XCTAssertEqual(try parsedLine(loadError.writes[0])["method"], .string("session/new"))
            let loadNew = loadFailure.consume(responseLine(id: .number(2), result: .object(["sessionId": .string("sess_new")])))
            XCTAssertEqual(loadNew.events, [.sessionStarted(sessionID: "sess_new", model: nil)])
            XCTAssertEqual(try parsedLine(loadNew.writes[0])["id"], .number(3))
            XCTAssertEqual(try parsedLine(loadNew.writes[0])["method"], .string("session/set_mode"))

            var promptFailure = try makeInPromptDriver()
            step = promptFailure.consume(try errorLine(id: .number(3), code: -32000, message: "boom"))
            XCTAssertEqual(step.events, [.failed("boom")])
            XCTAssertEqual(step.terminal, .failed(.prompt("boom")))
            XCTAssertTrue(promptFailure.sawPromptSent)
            XCTAssertFalse(ACPStartupFallback.shouldUseHeadless(
                sawPromptSent: promptFailure.sawPromptSent,
                cancelled: false,
                askedQuestion: false,
                alreadyFellBack: false,
                failure: .prompt("boom")
            ))

            var permission = try makeInPromptDriver()
            step = permission.consume(requestLine(
                id: .number(44),
                method: "session/request_permission",
                params: .object([
                    "options": .array([
                        .object(["optionId": .string("allow-once"), "kind": .string("allow_once")]),
                        .object(["optionId": .string("reject-once"), "kind": .string("reject_once")])
                    ])
                ])
            ))
            XCTAssertEqual(try parsedLine(step.writes[0])["result"]?["outcome"]?["optionId"], .string("reject-once"))
            XCTAssertFalse(String(decoding: step.writes[0], as: UTF8.self).contains("allow-once"))
            XCTAssertNotNil(permission.cancel())
            step = permission.consume(requestLine(
                id: .number(45),
                method: "session/request_permission",
                params: .object([
                    "options": .array([
                        .object(["optionId": .string("reject-once"), "kind": .string("reject_once")])
                    ])
                ])
            ))
            XCTAssertEqual(try parsedLine(step.writes[0]), .object([
                "jsonrpc": .string("2.0"),
                "id": .number(45),
                "result": .object(["outcome": .object(["outcome": .string("cancelled")])])
            ]))
        }
    }
}

private final class StubACPWriteHandle: HarnessProcessHandle, @unchecked Sendable {
    private let thrown: Error

    init(thrown: Error) {
        self.thrown = thrown
    }

    func write(_ data: Data) async throws {
        throw thrown
    }

    func close() async {}
}
