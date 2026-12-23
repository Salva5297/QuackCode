import Foundation
import XCTest
@testable import QuackCodeCore

final class CodexStreamDecoderTests: XCTestCase {
    private let sessionID = "44444444-4444-4444-8444-444444444444"
    private let fixedDate = Date(timeIntervalSince1970: 1_000)

    private func jsonLine(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func lines(_ objects: [[String: Any]]) -> String {
        objects.map(jsonLine).joined(separator: "\n") + "\n"
    }

    private func fixtureObjects() -> [[String: Any]] {
        [
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "turn.started"],
            [
                "type": "item.started",
                "item": [
                    "id": "item_1",
                    "type": "command_execution",
                    "command": "bash -lc ls"
                ]
            ],
            [
                "type": "item.completed",
                "item": [
                    "id": "item_1",
                    "type": "command_execution",
                    "command": "bash -lc ls",
                    "status": "completed",
                    "exit_code": 0
                ]
            ],
            [
                "type": "item.completed",
                "item": [
                    "id": "item_2",
                    "type": "agent_message",
                    "text": "El repo tiene un README."
                ]
            ],
            [
                "type": "turn.completed",
                "usage": [
                    "input_tokens": 24763,
                    "output_tokens": 122,
                    "cached_input_tokens": 24448,
                    "reasoning_output_tokens": 0
                ]
            ]
        ]
    }

    private func fixtureEvents() -> [HarnessStreamEvent] {
        [
            .sessionStarted(sessionID: sessionID, model: nil),
            .toolStarted(name: "command_execution", detail: "bash -lc ls"),
            .toolFinished(name: "command_execution", status: "completed (exit 0)"),
            .assistantText("El repo tiene un README."),
            .usage(HarnessTokenUsage(input: 24763, output: 122, cached: 24448, reasoning: 0)),
            .result(text: nil, sessionID: sessionID, isError: false)
        ]
    }

    // MARK: - 1. Fixture sequence

    func testFixtureEventSequence() {
        let text = lines(fixtureObjects())
        var decoder = CodexStreamDecoder()
        let events = decoder.consume(Data(text.utf8))
        XCTAssertEqual(events, fixtureEvents())
        XCTAssertEqual(decoder.sessionID, sessionID)
        XCTAssertTrue(decoder.sawTurnCompleted)
        XCTAssertEqual(decoder.malformedLineCount, 0)
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        XCTAssertTrue(decoder.isFinished)
    }

    // MARK: - 2. Chunk splits and buffered final lines

    func testChunkSplitsCRLFAndBufferedFinalLine() {
        let text = lines(fixtureObjects())
        var byteByByte = CodexStreamDecoder()
        var byteEvents: [HarnessStreamEvent] = []
        for byte in text.utf8 {
            byteEvents.append(contentsOf: byteByByte.consume(Data([byte])))
        }
        byteEvents.append(contentsOf: byteByByte.finish(exitCode: 0))
        XCTAssertEqual(byteEvents, fixtureEvents())

        let crlf = text.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n   \r\n"
        var split = CodexStreamDecoder()
        var splitEvents: [HarnessStreamEvent] = []
        let data = Data(crlf.utf8)
        var offset = 0
        let chunkSize = 7
        while offset < data.count {
            let end = min(offset + chunkSize, data.count)
            splitEvents.append(contentsOf: split.consume(data.subdata(in: offset..<end)))
            offset = end
        }
        splitEvents.append(contentsOf: split.finish(exitCode: 0))
        XCTAssertEqual(splitEvents, fixtureEvents())

        let unicodeLine = jsonLine([
            "type": "item.completed",
            "item": ["type": "agent_message", "text": "Hola ñ 😀"]
        ]) + "\n"
        var unicodeDecoder = CodexStreamDecoder()
        var unicodeEvents: [HarnessStreamEvent] = []
        for byte in unicodeLine.utf8 {
            unicodeEvents.append(contentsOf: unicodeDecoder.consume(Data([byte])))
        }
        XCTAssertEqual(unicodeEvents, [.assistantText("Hola ñ 😀")])

        let turnCompleted = jsonLine([
            "type": "turn.completed",
            "usage": ["input_tokens": 5, "output_tokens": 2]
        ])
        var trailingTurn = CodexStreamDecoder()
        let leading = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "turn.started"]
        ])
        XCTAssertEqual(trailingTurn.consume(Data(leading.utf8)), [.sessionStarted(sessionID: sessionID, model: nil)])
        XCTAssertEqual(trailingTurn.consume(Data(turnCompleted.utf8)), [])
        XCTAssertEqual(
            trailingTurn.finish(exitCode: 0),
            [
                .usage(HarnessTokenUsage(input: 5, output: 2)),
                .result(text: nil, sessionID: sessionID, isError: false)
            ]
        )
        XCTAssertEqual(trailingTurn.consume(Data(leading.utf8)), [])
        XCTAssertEqual(trailingTurn.finish(exitCode: 0), [])

        let agentOnly = jsonLine([
            "type": "item.completed",
            "item": ["type": "agent_message", "text": "último"]
        ])
        var trailingAgent = CodexStreamDecoder()
        _ = trailingAgent.consume(Data(lines([["type": "thread.started", "thread_id": sessionID]]).utf8))
        XCTAssertEqual(trailingAgent.consume(Data(agentOnly.utf8)), [])
        XCTAssertEqual(
            trailingAgent.finish(exitCode: 0),
            [.assistantText("último"), .failed("missing-result")]
        )

        var trailingMalformed = CodexStreamDecoder()
        _ = trailingMalformed.consume(Data(lines([["type": "thread.started", "thread_id": sessionID]]).utf8))
        XCTAssertEqual(trailingMalformed.consume(Data("not json".utf8)), [])
        XCTAssertEqual(trailingMalformed.finish(exitCode: 0), [.failed("missing-result")])
        XCTAssertEqual(trailingMalformed.malformedLineCount, 1)
    }

    // MARK: - 3. Malformed, unknown, reasoning and turn.started

    func testMalformedUnknownReasoningAndTurnStarted() {
        let input = [
            "not json",
            "[1,2]",
            "42",
            "\"text\"",
            jsonLine(["type": "turn.started"]),
            jsonLine(["type": "item.started", "item": ["type": "reasoning", "text": "think"]]),
            jsonLine(["type": "item.completed", "item": ["type": "reasoning", "text": "think"]]),
            jsonLine(["type": "item.started", "item": ["type": "plan", "text": "plan"]]),
            jsonLine(["type": "item.completed", "item": ["type": "plan", "text": "plan"]]),
            jsonLine(["type": "item.started", "item": ["type": "agent_message", "text": "not yet"]]),
            jsonLine(["type": "item.completed", "item": ["type": "agent_message", "text": ""]]),
            jsonLine(["type": "unknown_type", "payload": ["x": 1]]),
            jsonLine(["type": "turn.completed", "usage": ["output_tokens": 1]])
        ].joined(separator: "\n") + "\n"
        var decoder = CodexStreamDecoder()
        let events = decoder.consume(Data(input.utf8))
        XCTAssertEqual(
            events,
            [
                .usage(HarnessTokenUsage(output: 1)),
                .result(text: nil, sessionID: nil, isError: false)
            ]
        )
        XCTAssertEqual(decoder.malformedLineCount, 1)
        XCTAssertTrue(decoder.sawTurnCompleted)
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
    }

    // MARK: - 4. Tools and multiple agent messages

    func testToolsAgentMessagesAndSummaries() throws {
        let toolStatuses = [
            jsonLine([
                "type": "item.started",
                "item": ["id": "t1", "type": "command_execution", "command": "ls"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": [
                    "id": "t1", "type": "command_execution", "command": "ls",
                    "status": "failed", "exit_code": 2
                ]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "t2", "type": "command_execution", "command": "pwd", "status": "completed"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "t3", "type": "command_execution", "command": "echo hi"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "t4", "type": "command_execution", "command": "date", "exit_code": 0]
            ])
        ].joined(separator: "\n") + "\n"
        var statusDecoder = CodexStreamDecoder()
        let statusEvents = statusDecoder.consume(Data(toolStatuses.utf8))
        XCTAssertEqual(statusEvents, [
            .toolStarted(name: "command_execution", detail: "ls"),
            .toolFinished(name: "command_execution", status: "failed (exit 2)"),
            .toolStarted(name: "command_execution", detail: "pwd"),
            .toolFinished(name: "command_execution", status: "completed"),
            .toolStarted(name: "command_execution", detail: "echo hi"),
            .toolFinished(name: "command_execution", status: "completed"),
            .toolStarted(name: "command_execution", detail: "date"),
            .toolFinished(name: "command_execution", status: "completed (exit 0)")
        ])

        let repeatedStarted = [
            jsonLine([
                "type": "item.started",
                "item": ["id": "item_1", "type": "command_execution", "command": "ls"]
            ]),
            jsonLine([
                "type": "item.started",
                "item": ["id": "item_1", "type": "command_execution", "command": "ls"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": [
                    "id": "item_1", "type": "command_execution", "command": "ls",
                    "status": "completed", "exit_code": 0
                ]
            ])
        ].joined(separator: "\n") + "\n"
        var repeatedDecoder = CodexStreamDecoder()
        XCTAssertEqual(repeatedDecoder.consume(Data(repeatedStarted.utf8)), [
            .toolStarted(name: "command_execution", detail: "ls"),
            .toolStarted(name: "command_execution", detail: "ls"),
            .toolFinished(name: "command_execution", status: "completed (exit 0)")
        ])

        let summaryInput = [
            jsonLine([
                "type": "item.completed",
                "item": [
                    "id": "f1", "type": "file_change",
                    "changes": [["path": "a.swift"], ["file_path": "b.swift"]],
                    "status": "completed"
                ]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "m1", "type": "mcp_tool_call", "server": "docs", "tool": "search", "status": "completed"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "m2", "type": "mcp_tool_call", "server": "docs", "status": "completed"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "m3", "type": "mcp_tool_call", "name": "search", "status": "completed"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "w1", "type": "web_search", "query": "swift testing", "status": "completed"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "m4", "type": "mcp_tool_call", "status": "completed"]
            ])
        ].joined(separator: "\n") + "\n"
        var summaryDecoder = CodexStreamDecoder()
        let summaryEvents = summaryDecoder.consume(Data(summaryInput.utf8))
        XCTAssertEqual(summaryEvents, [
            .toolStarted(name: "file_change", detail: "a.swift, b.swift"),
            .toolFinished(name: "file_change", status: "completed"),
            .toolStarted(name: "mcp_tool_call", detail: "docs › search"),
            .toolFinished(name: "mcp_tool_call", status: "completed"),
            .toolStarted(name: "mcp_tool_call", detail: "docs"),
            .toolFinished(name: "mcp_tool_call", status: "completed"),
            .toolStarted(name: "mcp_tool_call", detail: "search"),
            .toolFinished(name: "mcp_tool_call", status: "completed"),
            .toolStarted(name: "web_search", detail: "swift testing"),
            .toolFinished(name: "web_search", status: "completed"),
            .toolStarted(name: "mcp_tool_call", detail: nil),
            .toolFinished(name: "mcp_tool_call", status: "completed")
        ])

        let multipleAgent = [
            jsonLine([
                "type": "item.completed",
                "item": ["id": "a1", "type": "agent_message", "text": "first"]
            ]),
            jsonLine([
                "type": "item.completed",
                "item": ["id": "a2", "type": "agent_message", "text": "second"]
            ])
        ].joined(separator: "\n") + "\n"
        var agentDecoder = CodexStreamDecoder()
        let agentEvents = agentDecoder.consume(Data(multipleAgent.utf8))
        XCTAssertEqual(agentEvents, [.assistantText("first"), .assistantText("second")])

        var conversation = HarnessConversation(
            connectionID: UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!,
            kind: .codex
        )
        var engine = HarnessChatEngine(conversation: conversation)
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: fixedDate))
        engine.apply(.sessionStarted(sessionID: "thread-1", model: nil), now: fixedDate)
        for event in agentEvents {
            engine.apply(event, now: fixedDate)
        }
        engine.apply(.result(text: nil, sessionID: "thread-1", isError: false), now: fixedDate)
        XCTAssertTrue(engine.finish(exitCode: 0, now: fixedDate))
        let assistantTexts = engine.conversation.messages
            .filter { $0.role == .assistant }
            .map(\.text)
        XCTAssertEqual(assistantTexts, ["second"])
        XCTAssertEqual(engine.conversation.nativeSessionID, "thread-1")
        conversation = engine.conversation
        XCTAssertEqual(conversation.messages.first?.text, "hola")
    }

    // MARK: - 5. Errors and missing completion

    func testErrorsTurnFailedErrorNonZeroMissingTurnCompleted() {
        var failedDecoder = CodexStreamDecoder()
        XCTAssertEqual(
            failedDecoder.consume(Data((jsonLine(["type": "turn.failed", "error": ["message": "boom"]]) + "\n").utf8)),
            [.failed("boom")]
        )
        XCTAssertEqual(failedDecoder.finish(exitCode: 0), [])

        var bareFailed = CodexStreamDecoder()
        XCTAssertEqual(
            bareFailed.consume(Data((jsonLine(["type": "turn.failed"]) + "\n").utf8)),
            [.failed("turn.failed")]
        )
        XCTAssertEqual(bareFailed.finish(exitCode: 0), [])

        var errorDecoder = CodexStreamDecoder()
        XCTAssertEqual(
            errorDecoder.consume(Data((jsonLine(["type": "error", "message": "oops"]) + "\n").utf8)),
            [.failed("oops")]
        )
        XCTAssertEqual(errorDecoder.finish(exitCode: 0), [])

        var bareError = CodexStreamDecoder()
        XCTAssertEqual(
            bareError.consume(Data((jsonLine(["type": "error"]) + "\n").utf8)),
            [.failed("error")]
        )

        let completedText = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "turn.completed"]
        ])
        var nonZero = CodexStreamDecoder()
        XCTAssertEqual(nonZero.consume(Data(completedText.utf8)), [
            .sessionStarted(sessionID: sessionID, model: nil),
            .result(text: nil, sessionID: sessionID, isError: false)
        ])
        XCTAssertEqual(nonZero.finish(exitCode: 1), [.failed("exit(1)")])

        let missingResultText = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "item.completed", "item": ["type": "agent_message", "text": "hola"]]
        ])
        var missingResult = CodexStreamDecoder()
        _ = missingResult.consume(Data(missingResultText.utf8))
        XCTAssertEqual(missingResult.finish(exitCode: 0), [.failed("missing-result")])

        var emptyDecoder = CodexStreamDecoder()
        XCTAssertEqual(emptyDecoder.finish(exitCode: 0), [.failed("empty-stream")])

        var whitespaceDecoder = CodexStreamDecoder()
        XCTAssertEqual(whitespaceDecoder.consume(Data("  \n\r\n  ".utf8)), [])
        XCTAssertEqual(whitespaceDecoder.finish(exitCode: 0), [.failed("empty-stream")])

        var malformedOnly = CodexStreamDecoder()
        XCTAssertEqual(malformedOnly.consume(Data("not json\n".utf8)), [])
        XCTAssertEqual(malformedOnly.malformedLineCount, 1)
        XCTAssertEqual(malformedOnly.finish(exitCode: 0), [.failed("empty-stream")])

        let threadStart = [
            jsonLine(["type": "thread.started"]),
            jsonLine(["type": "thread.started", "thread_id": "t2"]),
            jsonLine(["type": "thread.started", "thread_id": "t3"])
        ].joined(separator: "\n") + "\n"
        var threadDecoder = CodexStreamDecoder()
        XCTAssertEqual(
            threadDecoder.consume(Data(threadStart.utf8)),
            [.sessionStarted(sessionID: "t2", model: nil)]
        )
        XCTAssertEqual(threadDecoder.sessionID, "t2")
    }

    // MARK: - 6. Repeated finish and cancellation

    func testRepeatedFinishAndCancelled() {
        let text = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "turn.completed"]
        ])
        var decoder = CodexStreamDecoder()
        XCTAssertEqual(decoder.consume(Data(text.utf8)), [
            .sessionStarted(sessionID: sessionID, model: nil),
            .result(text: nil, sessionID: sessionID, isError: false)
        ])
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        XCTAssertEqual(decoder.consume(Data(text.utf8)), [])

        var cancelled = CodexStreamDecoder()
        _ = cancelled.consume(Data(lines([["type": "thread.started", "thread_id": sessionID]]).utf8))
        XCTAssertEqual(cancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])

        var cancelledNonZero = CodexStreamDecoder()
        _ = cancelledNonZero.consume(Data(lines([["type": "thread.started", "thread_id": sessionID]]).utf8))
        XCTAssertEqual(cancelledNonZero.finish(exitCode: 2, cancelled: true), [.failed("cancelled")])

        var duplicateTurn = CodexStreamDecoder()
        let duplicate = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "turn.completed"],
            ["type": "turn.completed"]
        ])
        XCTAssertEqual(duplicateTurn.consume(Data(duplicate.utf8)), [
            .sessionStarted(sessionID: sessionID, model: nil),
            .result(text: nil, sessionID: sessionID, isError: false)
        ])
        XCTAssertEqual(duplicateTurn.finish(exitCode: 0), [])

        var noUsage = CodexStreamDecoder()
        _ = noUsage.consume(Data(lines([["type": "turn.completed"]]).utf8))
        XCTAssertEqual(noUsage.finish(exitCode: 0), [])
        XCTAssertTrue(noUsage.sawTurnCompleted)
    }

    // MARK: - 7. Partial stream, trailing completion and cancellation

    func testPartialStreamAfterCancellationAndTrailingCompletion() {
        let usage: [String: Any] = ["input_tokens": 7, "output_tokens": 3]
        let trailingTurn = jsonLine(["type": "turn.completed", "usage": usage])
        let partialLines = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "item.started", "item": ["id": "item_1", "type": "command_execution", "command": "ls"]],
            [
                "type": "item.completed",
                "item": ["id": "item_1", "type": "command_execution", "command": "ls", "status": "completed"]
            ],
            ["type": "item.completed", "item": ["type": "agent_message", "text": "listo"]]
        ])

        var cancelled = CodexStreamDecoder()
        let consumed = cancelled.consume(Data(partialLines.utf8))
        XCTAssertEqual(consumed.count, 4)
        XCTAssertEqual(cancelled.consume(Data(trailingTurn.utf8)), [])
        XCTAssertEqual(
            cancelled.finish(exitCode: nil, cancelled: true),
            [
                .usage(HarnessTokenUsage(input: 7, output: 3)),
                .result(text: nil, sessionID: sessionID, isError: false),
                .failed("cancelled")
            ]
        )

        var nonZeroTrailing = CodexStreamDecoder()
        _ = nonZeroTrailing.consume(Data(partialLines.utf8))
        XCTAssertEqual(nonZeroTrailing.consume(Data(trailingTurn.utf8)), [])
        XCTAssertEqual(
            nonZeroTrailing.finish(exitCode: 2),
            [
                .usage(HarnessTokenUsage(input: 7, output: 3)),
                .result(text: nil, sessionID: sessionID, isError: false),
                .failed("exit(2)")
            ]
        )

        let trailingAgent = jsonLine([
            "type": "item.completed",
            "item": ["type": "agent_message", "text": "parcial"]
        ])
        var agentDecoder = CodexStreamDecoder()
        _ = agentDecoder.consume(Data(lines([["type": "thread.started", "thread_id": sessionID]]).utf8))
        XCTAssertEqual(agentDecoder.consume(Data(trailingAgent.utf8)), [])
        XCTAssertEqual(
            agentDecoder.finish(exitCode: nil, cancelled: false),
            [.assistantText("parcial"), .failed("missing-result")]
        )

        var finished = CodexStreamDecoder()
        let complete = partialLines + trailingTurn + "\n"
        _ = finished.consume(Data(complete.utf8))
        XCTAssertEqual(finished.finish(exitCode: nil, cancelled: false), [])

        var cancelledPrecedence = CodexStreamDecoder()
        _ = cancelledPrecedence.consume(Data(lines([["type": "thread.started", "thread_id": sessionID]]).utf8))
        XCTAssertEqual(cancelledPrecedence.finish(exitCode: 2, cancelled: true), [.failed("cancelled")])
    }

    // MARK: - Sprint 11 nil-exit and collab regressions

    func testCompletionSignalsCompletedTurnNilExitIsFailure() {
        let text = lines(fixtureObjects())
        var decoder = CodexStreamDecoder()
        _ = decoder.consume(Data(text.utf8))
        // Legacy returned stream events stay empty for a complete turn and a
        // nil exit (fallback .missingSentinel), but completion must be failed.
        XCTAssertEqual(decoder.finish(exitCode: nil), [])
        let events = decoder.drainCompletionEvents()
        XCTAssertEqual(events.last, .mainFailed)
        XCTAssertFalse(events.contains(.parentWoke))
        XCTAssertFalse(events.contains(.mainFinalCompleted(
            outcome: .completed,
            finalAnswerSettled: true
        )))
        let key = CompletionTurnKey.codexExec(
            conversationID: UUID(uuidString: "DD000000-0000-4000-8000-000000000011")!,
            nonce: "nil-exit"
        )
        var gate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "DD000000-0000-4000-8000-000000000011")!,
            kind: .codex
        ))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        var decisions: [CompletionNotificationDecision] = []
        for event in events {
            decisions.append(gate.apply(event.signal(turnKey: key)))
        }
        XCTAssertTrue(gate.notifiedTurnKeys.isEmpty)
        XCTAssertFalse(decisions.contains { $0.shouldNotify })
        XCTAssertEqual(decisions.last?.suppression, .notCompleted)
        XCTAssertEqual(gate.terminalTurnKey, key)

        var cancelled = CodexStreamDecoder()
        _ = cancelled.consume(Data(text.utf8))
        XCTAssertEqual(cancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])
        XCTAssertEqual(cancelled.drainCompletionEvents().last, .mainCancelled)

        var success = CodexStreamDecoder()
        _ = success.consume(Data(text.utf8))
        XCTAssertEqual(success.finish(exitCode: 0), [])
        let successEvents = success.drainCompletionEvents()
        XCTAssertEqual(successEvents.suffix(2), [
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
    }

    func testCompletionSignalsCollabStartedCompletedExactSequence() {
        let text = lines([
            ["type": "thread.started", "thread_id": sessionID],
            ["type": "turn.started"],
            ["type": "item.started", "item": ["id": "c1", "type": "collab_tool_call"]],
            ["type": "item.completed", "item": ["id": "c1", "type": "collab_tool_call"]],
            ["type": "item.completed", "item": ["id": "m1", "type": "agent_message", "text": "Listo."]],
            ["type": "turn.completed"]
        ])
        var decoder = CodexStreamDecoder()
        _ = decoder.consume(Data(text.utf8))
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        let events = decoder.drainCompletionEvents()
        XCTAssertEqual(events, [
            .mainRunStarted,
            .mainIntermediateTaskEnded,
            .subagentStarted(id: "c1"),
            .subagentFinished(id: "c1"),
            .stepOrToolCompleted(id: "m1"),
            .mainIntermediateTaskEnded,
            .parentWoke,
            .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)
        ])
        let key = CompletionTurnKey.codexExec(
            conversationID: UUID(uuidString: "DD000000-0000-4000-8000-000000000012")!,
            nonce: "collab"
        )
        var gate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "DD000000-0000-4000-8000-000000000012")!,
            kind: .codex
        ))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        for event in events {
            _ = gate.apply(event.signal(turnKey: key))
        }
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
        XCTAssertFalse(gate.hasPendingWork)
    }

}
