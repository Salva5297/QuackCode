import Foundation
import XCTest
@testable import QuackCodeCore

final class ClaudeStreamDecoderTests: XCTestCase {
    private let sessionID = "22222222-2222-4222-8222-222222222222"
    private let model = "claude-sonnet-4-5"

    private func jsonLine(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func fixtureLines() -> [String] {
        [
            jsonLine([
                "type": "system", "subtype": "init", "session_id": sessionID, "model": model
            ]),
            jsonLine([
                "type": "stream_event", "session_id": sessionID,
                "event": [
                    "type": "content_block_delta", "index": 0,
                    "delta": ["type": "text_delta", "text": "Voy "]
                ]
            ]),
            jsonLine([
                "type": "stream_event", "session_id": sessionID,
                "event": [
                    "type": "content_block_delta", "index": 0,
                    "delta": ["type": "text_delta", "text": "a revisar."]
                ]
            ]),
            jsonLine([
                "type": "assistant", "session_id": sessionID,
                "message": [
                    "role": "assistant",
                    "content": [["type": "text", "text": "Voy a revisar."]]
                ]
            ]),
            jsonLine([
                "type": "result", "subtype": "success", "is_error": false,
                "result": "Voy a revisar.", "session_id": sessionID,
                "usage": ["input_tokens": 1200, "output_tokens": 80]
            ])
        ]
    }

    private func expectedFixtureEvents() -> [HarnessStreamEvent] {
        [
            .sessionStarted(sessionID: sessionID, model: model),
            .textDelta("Voy "),
            .textDelta("a revisar."),
            .usage(HarnessTokenUsage(input: 1200, output: 80)),
            .result(text: "Voy a revisar.", sessionID: sessionID, isError: false)
        ]
    }

    private var fixtureInput: String {
        fixtureLines().joined(separator: "\n") + "\n"
    }

    // MARK: - 1. Fixture sequence and dedupe

    func testFixtureEventSequenceAndDedupe() {
        var decoder = ClaudeStreamDecoder()
        let events = decoder.consume(Data(fixtureInput.utf8))
        XCTAssertEqual(events, expectedFixtureEvents())
        XCTAssertFalse(events.contains { if case .assistantText = $0 { return true }; return false })
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        XCTAssertEqual(decoder.sessionID, sessionID)
        XCTAssertEqual(decoder.lastUsage, HarnessTokenUsage(input: 1200, output: 80))
        XCTAssertTrue(decoder.sawResult)
    }

    // MARK: - 2. Chunk splits, CRLF and buffered final line

    func testByteByByteChunkSplitsAndCRLF() {
        var byteByByte = ClaudeStreamDecoder()
        var events: [HarnessStreamEvent] = []
        let bytes = Array(fixtureInput.utf8)
        for byte in bytes {
            events.append(contentsOf: byteByByte.consume(Data([byte])))
        }
        XCTAssertEqual(events, expectedFixtureEvents())
        XCTAssertEqual(byteByByte.finish(exitCode: 0), [])

        let crlfInput = fixtureInput
            .replacingOccurrences(of: "\n", with: "\r\n")
            .replacingOccurrences(of: "\r\r\n", with: "\r\n")
            + "\r\n"
        var crlf = ClaudeStreamDecoder()
        XCTAssertEqual(crlf.consume(Data(crlfInput.utf8)), expectedFixtureEvents())
        XCTAssertEqual(crlf.finish(exitCode: 0), [])

        let utf8Line = jsonLine([
            "type": "stream_event", "session_id": sessionID,
            "event": [
                "type": "content_block_delta", "index": 0,
                "delta": ["type": "text_delta", "text": "ñandú 🦆"]
            ]
        ]) + "\n"
        var split = ClaudeStreamDecoder()
        var splitEvents: [HarnessStreamEvent] = []
        for byte in Array(utf8Line.utf8) {
            splitEvents.append(contentsOf: split.consume(Data([byte])))
        }
        XCTAssertEqual(splitEvents, [.textDelta("ñandú 🦆")])

        let resultOnly = jsonLine([
            "type": "result", "subtype": "success", "is_error": false,
            "result": "Trailing", "session_id": sessionID,
            "usage": ["input_tokens": 9, "output_tokens": 4]
        ])
        var trailing = ClaudeStreamDecoder()
        XCTAssertTrue(trailing.consume(Data(resultOnly.utf8)).isEmpty)
        XCTAssertEqual(
            trailing.finish(exitCode: 0),
            [
                .usage(HarnessTokenUsage(input: 9, output: 4)),
                .result(text: "Trailing", sessionID: sessionID, isError: false)
            ]
        )
        XCTAssertTrue(trailing.sawResult)
        XCTAssertEqual(trailing.lastUsage, HarnessTokenUsage(input: 9, output: 4))

        let assistantLine = jsonLine([
            "type": "assistant", "session_id": sessionID,
            "message": ["role": "assistant", "content": [["type": "text", "text": "Parcial"]]]
        ])
        var trailingAssistant = ClaudeStreamDecoder()
        XCTAssertTrue(trailingAssistant.consume(Data(assistantLine.utf8)).isEmpty)
        XCTAssertEqual(
            trailingAssistant.finish(exitCode: 0),
            [.assistantText("Parcial"), .failed("missing-result")]
        )

        var trailingMalformed = ClaudeStreamDecoder()
        XCTAssertTrue(trailingMalformed.consume(Data("{not json".utf8)).isEmpty)
        XCTAssertEqual(trailingMalformed.finish(exitCode: 0), [.failed("empty-stream")])
        XCTAssertEqual(trailingMalformed.malformedLineCount, 1)

        var trailingWhitespace = ClaudeStreamDecoder()
        XCTAssertTrue(trailingWhitespace.consume(Data("   ".utf8)).isEmpty)
        XCTAssertEqual(trailingWhitespace.finish(exitCode: 0), [.failed("empty-stream")])
        XCTAssertEqual(trailingWhitespace.malformedLineCount, 0)
        XCTAssertEqual(trailingWhitespace.consume(Data("x\n".utf8)), [])
    }

    // MARK: - 3. Malformed and ignored records

    func testMalformedUnknownAndControlRecordsIgnored() {
        let input = [
            "{bad json",
            "\"just a string\"",
            "[1, 2, 3]",
            jsonLine(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "content": "ok"]]]]),
            jsonLine(["type": "control_response", "response": ["subtype": "success"]]),
            jsonLine(["type": "control_cancel_request"]),
            jsonLine(["type": "control_request", "request_id": "r1", "request": ["subtype": "unknown_subtype"]]),
            jsonLine(["type": "control_request", "request_id": "r2", "request": ["subtype": "can_use_tool"]]),
            jsonLine(["type": "system", "subtype": "other"]),
            jsonLine(["type": "unknown_record"])
        ].joined(separator: "\n") + "\n"
        var decoder = ClaudeStreamDecoder()
        XCTAssertTrue(decoder.consume(Data(input.utf8)).isEmpty)
        XCTAssertEqual(decoder.malformedLineCount, 1)
        XCTAssertEqual(decoder.finish(exitCode: 0), [.failed("empty-stream")])

        let unknownBlocks = jsonLine([
            "type": "assistant", "session_id": sessionID,
            "message": [
                "role": "assistant",
                "content": [
                    ["type": "thinking", "thinking": "hidden"],
                    ["type": "unknown", "value": 1]
                ]
            ]
        ]) + "\n"
        var blocks = ClaudeStreamDecoder()
        XCTAssertTrue(blocks.consume(Data(unknownBlocks.utf8)).isEmpty)
    }

    // MARK: - 4. Tools, usage and init slot

    func testToolEventsUsageAndAssistantUsage() {
        let noDeltas = [
            jsonLine([
                "type": "assistant", "session_id": sessionID,
                "message": [
                    "role": "assistant",
                    "content": [
                        ["type": "text", "text": "Let me check."],
                        ["type": "tool_use", "name": "Read", "input": ["file_path": "src/login.ts"]]
                    ],
                    "usage": ["input_tokens": 11, "output_tokens": 3]
                ]
            ])
        ].joined(separator: "\n") + "\n"
        var first = ClaudeStreamDecoder()
        XCTAssertEqual(
            first.consume(Data(noDeltas.utf8)),
            [
                .usage(HarnessTokenUsage(input: 11, output: 3)),
                .assistantText("Let me check."),
                .toolStarted(name: "Read", detail: "src/login.ts")
            ]
        )
        XCTAssertEqual(first.lastUsage, HarnessTokenUsage(input: 11, output: 3))

        let toolOnly = jsonLine([
            "type": "assistant",
            "message": [
                "role": "assistant",
                "content": [["type": "tool_use", "name": "Bash", "input": ["command": "ls"]]]
            ]
        ]) + "\n"
        var second = ClaudeStreamDecoder()
        XCTAssertEqual(second.consume(Data(toolOnly.utf8)), [.toolStarted(name: "Bash", detail: "ls")])

        let emptyTool = jsonLine([
            "type": "assistant",
            "message": ["role": "assistant", "content": [["type": "tool_use", "name": "", "input": ["command": "x"]]]]
        ]) + "\n"
        var third = ClaudeStreamDecoder()
        XCTAssertTrue(third.consume(Data(emptyTool.utf8)).isEmpty)

        let nonTextDelta = jsonLine([
            "type": "stream_event",
            "event": ["type": "content_block_delta", "delta": ["type": "input_json_delta", "partial_json": "{}"]]
        ]) + "\n"
        var fourth = ClaudeStreamDecoder()
        XCTAssertTrue(fourth.consume(Data(nonTextDelta.utf8)).isEmpty)

        let deltasAndBlocks = [
            jsonLine([
                "type": "stream_event",
                "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "Same"]]
            ]),
            jsonLine([
                "type": "assistant",
                "message": [
                    "role": "assistant",
                    "content": [
                        ["type": "text", "text": "Same"],
                        ["type": "text", "text": "Different"]
                    ]
                ]
            ]),
            jsonLine([
                "type": "stream_event",
                "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "Next"]]
            ]),
            jsonLine([
                "type": "assistant",
                "message": [
                    "role": "assistant",
                    "content": [["type": "tool_use", "name": "Read", "input": ["file_path": "a"]]]
                ]
            ]),
            jsonLine([
                "type": "stream_event",
                "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "Fresh"]]
            ]),
            jsonLine([
                "type": "assistant",
                "message": ["role": "assistant", "content": [["type": "text", "text": "Fresh"]]]
            ])
        ].joined(separator: "\n") + "\n"
        var fifth = ClaudeStreamDecoder()
        XCTAssertEqual(
            fifth.consume(Data(deltasAndBlocks.utf8)),
            [
                .textDelta("Same"),
                .assistantText("Different"),
                .textDelta("Next"),
                .toolStarted(name: "Read", detail: "a"),
                .textDelta("Fresh")
            ]
        )

        let missingID = [
            jsonLine(["type": "system", "subtype": "init", "model": "m"]),
            jsonLine(["type": "system", "subtype": "init", "session_id": "", "model": "m"]),
            jsonLine(["type": "system", "subtype": "init", "session_id": "s1", "model": "m2"]),
            jsonLine(["type": "system", "subtype": "init", "session_id": "s2", "model": "m3"])
        ].joined(separator: "\n") + "\n"
        var initDecoder = ClaudeStreamDecoder()
        XCTAssertEqual(initDecoder.consume(Data(missingID.utf8)), [.sessionStarted(sessionID: "s1", model: "m2")])
        XCTAssertEqual(initDecoder.sessionID, "s1")

        let fallbackID = [
            jsonLine(["type": "system", "subtype": "init", "sessionId": "legacy", "model": "m"])
        ].joined(separator: "\n") + "\n"
        var legacy = ClaudeStreamDecoder()
        XCTAssertEqual(legacy.consume(Data(fallbackID.utf8)), [.sessionStarted(sessionID: "legacy", model: "m")])
    }

    // MARK: - 5. Errors, exit codes and empty streams

    func testErrorResultNonZeroExitAndEmptyStream() {
        let errorResult = jsonLine([
            "type": "result", "subtype": "success", "is_error": true, "result": "boom", "session_id": sessionID
        ]) + "\n"
        var first = ClaudeStreamDecoder()
        XCTAssertEqual(
            first.consume(Data(errorResult.utf8)),
            [.result(text: "boom", sessionID: sessionID, isError: true)]
        )
        XCTAssertEqual(first.finish(exitCode: 0), [])

        let subtypeError = jsonLine([
            "type": "result", "subtype": "error_max_turns", "result": "limit"
        ]) + "\n"
        var second = ClaudeStreamDecoder()
        XCTAssertEqual(
            second.consume(Data(subtypeError.utf8)),
            [.result(text: "limit", sessionID: nil, isError: true)]
        )

        let success = jsonLine([
            "type": "result", "subtype": "success", "is_error": false
        ]) + "\n"
        var third = ClaudeStreamDecoder()
        XCTAssertEqual(third.consume(Data(success.utf8)), [.result(text: nil, sessionID: nil, isError: false)])

        let initLine = jsonLine(["type": "system", "subtype": "init", "session_id": "current", "model": "m"]) + "\n"
        let resultNoSession = jsonLine(["type": "result", "subtype": "success", "is_error": false, "result": "ok"]) + "\n"
        var fourth = ClaudeStreamDecoder()
        XCTAssertEqual(fourth.consume(Data((initLine + resultNoSession).utf8)), [
            .sessionStarted(sessionID: "current", model: "m"),
            .result(text: "ok", sessionID: "current", isError: false)
        ])

        var nonZero = ClaudeStreamDecoder()
        XCTAssertEqual(
            nonZero.consume(Data(fixtureInput.utf8)),
            expectedFixtureEvents()
        )
        XCTAssertEqual(nonZero.finish(exitCode: 1), [.failed("exit(1)")])

        var empty = ClaudeStreamDecoder()
        XCTAssertTrue(empty.consume(Data("\n  \n".utf8)).isEmpty)
        XCTAssertEqual(empty.finish(exitCode: 0), [.failed("empty-stream")])

        var malformedOnly = ClaudeStreamDecoder()
        XCTAssertTrue(malformedOnly.consume(Data("{bad\n".utf8)).isEmpty)
        XCTAssertEqual(malformedOnly.finish(exitCode: 0), [.failed("empty-stream")])

        var textOnly = ClaudeStreamDecoder()
        _ = textOnly.consume(Data(jsonLine([
            "type": "stream_event",
            "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "hello"]]
        ]).utf8 + Data("\n".utf8)))
        XCTAssertEqual(textOnly.finish(exitCode: 0), [.failed("missing-result")])
    }

    // MARK: - 6. Missing result and repeated finish

    func testMissingResultAndRepeatedFinish() {
        let initLine = jsonLine(["type": "system", "subtype": "init", "session_id": "s1", "model": "m"]) + "\n"
        let deltaLine = jsonLine([
            "type": "stream_event",
            "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "Hi"]]
        ]) + "\n"

        var first = ClaudeStreamDecoder()
        XCTAssertEqual(first.consume(Data((initLine + deltaLine).utf8)), [
            .sessionStarted(sessionID: "s1", model: "m"),
            .textDelta("Hi")
        ])
        XCTAssertEqual(first.finish(exitCode: 0), [.failed("missing-result")])
        XCTAssertEqual(first.finish(exitCode: 0), [])

        var initOnly = ClaudeStreamDecoder()
        XCTAssertEqual(initOnly.consume(Data(initLine.utf8)), [.sessionStarted(sessionID: "s1", model: "m")])
        XCTAssertEqual(initOnly.finish(exitCode: 0), [.failed("missing-result")])

        var cancelled = ClaudeStreamDecoder()
        _ = cancelled.consume(Data((initLine + deltaLine).utf8))
        XCTAssertEqual(cancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])
        XCTAssertTrue(cancelled.isFinished)
        XCTAssertEqual(cancelled.consume(Data(deltaLine.utf8)), [])
        XCTAssertEqual(cancelled.finish(exitCode: 0), [])

        let assistantLine = jsonLine([
            "type": "assistant",
            "message": ["role": "assistant", "content": [["type": "text", "text": "Parcial"]]]
        ])
        var trailingAssistant = ClaudeStreamDecoder()
        XCTAssertTrue(trailingAssistant.consume(Data(assistantLine.utf8)).isEmpty)
        XCTAssertEqual(
            trailingAssistant.finish(exitCode: 0),
            [.assistantText("Parcial"), .failed("missing-result")]
        )

        let resultLine = jsonLine([
            "type": "result", "subtype": "success", "is_error": false, "result": "Done", "session_id": "s1"
        ])
        var trailingResult = ClaudeStreamDecoder()
        XCTAssertTrue(trailingResult.consume(Data(resultLine.utf8)).isEmpty)
        XCTAssertEqual(
            trailingResult.finish(exitCode: 0),
            [.result(text: "Done", sessionID: "s1", isError: false)]
        )
        XCTAssertTrue(trailingResult.sawResult)
    }

    // MARK: - 7. Cancellation and partial stream

    func testPartialStreamAfterCancellationHasNoSuccess() {
        let initLine = jsonLine(["type": "system", "subtype": "init", "session_id": "s1", "model": "m"]) + "\n"
        let deltaLine = jsonLine([
            "type": "stream_event",
            "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": "Parcial"]]
        ]) + "\n"
        let assistantLine = jsonLine([
            "type": "assistant",
            "message": ["role": "assistant", "content": [["type": "text", "text": "Parcial"]]]
        ]) + "\n"
        let trailingResult = jsonLine([
            "type": "result", "subtype": "success", "is_error": false,
            "result": "Parcial", "session_id": "s1"
        ])
        var first = ClaudeStreamDecoder()
        _ = first.consume(Data((initLine + deltaLine + assistantLine).utf8))
        XCTAssertTrue(first.consume(Data(trailingResult.utf8)).isEmpty)
        XCTAssertEqual(
            first.finish(exitCode: nil, cancelled: true),
            [
                .result(text: "Parcial", sessionID: "s1", isError: false),
                .failed("cancelled")
            ]
        )
        XCTAssertTrue(first.isFinished)
        XCTAssertEqual(first.consume(Data("x\n".utf8)), [])

        let assistantPartial = jsonLine([
            "type": "assistant",
            "message": ["role": "assistant", "content": [["type": "text", "text": "Partial"]]]
        ])
        var second = ClaudeStreamDecoder()
        XCTAssertTrue(second.consume(Data(assistantPartial.utf8)).isEmpty)
        XCTAssertEqual(
            second.finish(exitCode: nil, cancelled: false),
            [.assistantText("Partial"), .failed("missing-result")]
        )

        let completeResult = jsonLine([
            "type": "result", "subtype": "success", "is_error": false, "result": "Done", "session_id": "s1"
        ]) + "\n"
        var third = ClaudeStreamDecoder()
        _ = third.consume(Data(completeResult.utf8))
        XCTAssertEqual(third.finish(exitCode: nil, cancelled: false), [])

        var fourth = ClaudeStreamDecoder()
        XCTAssertTrue(fourth.consume(Data(trailingResult.utf8)).isEmpty)
        XCTAssertEqual(
            fourth.finish(exitCode: 2),
            [
                .result(text: "Parcial", sessionID: "s1", isError: false),
                .failed("exit(2)")
            ]
        )

        var fifth = ClaudeStreamDecoder()
        XCTAssertTrue(fifth.consume(Data(trailingResult.utf8)).isEmpty)
        XCTAssertEqual(
            fifth.finish(exitCode: 2, cancelled: true),
            [
                .result(text: "Parcial", sessionID: "s1", isError: false),
                .failed("cancelled")
            ]
        )
    }

    // MARK: - 8. Control request questions, auto-deny and cancellation

    private func askQuestionLine() -> String {
        jsonLine([
            "type": "control_request", "request_id": "r7",
            "request": [
                "subtype": "can_use_tool",
                "tool_name": "AskUserQuestion",
                "input": [
                    "questions": [
                        [
                            "question": "¿Qué formato de salida prefieres?",
                            "header": "Formato",
                            "multiSelect": false,
                            "options": [
                                ["label": "Resumen", "description": "Solo los puntos clave"],
                                ["label": "Detalle", "description": "Explicación completa"]
                            ]
                        ],
                        [
                            "question": "¿Qué secciones incluyo?",
                            "header": "Secciones",
                            "multiSelect": true,
                            "options": [
                                ["label": "Introducción", "description": "Contexto"],
                                ["label": "Conclusión", "description": "Siguientes pasos"]
                            ]
                        ]
                    ]
                ]
            ]
        ])
    }

    func testControlRequestAskUserQuestionEmitsQuestionAsked() {
        var decoder = ClaudeStreamDecoder()
        let input = [
            jsonLine(["type": "system", "subtype": "init", "session_id": sessionID, "model": model]),
            jsonLine(["type": "stream_event", "session_id": sessionID, "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "Voy a revisar."]]]),
            askQuestionLine(),
            jsonLine(["type": "result", "subtype": "success", "is_error": false, "result": "Voy a revisar.", "session_id": sessionID])
        ].joined(separator: "\n") + "\n"
        let events = decoder.consume(Data(input.utf8))
        XCTAssertTrue(events.contains(.sessionStarted(sessionID: sessionID, model: model)))
        XCTAssertTrue(events.contains(.textDelta("Voy a revisar.")))
        let questionBatch: HarnessQuestionBatch? = events.compactMap { event in
            if case .questionAsked(let batch) = event { return batch }
            return nil
        }.first
        let batch = questionBatch
        XCTAssertEqual(batch?.id, "claude:r7")
        XCTAssertEqual(batch?.questions.count, 2)
        XCTAssertEqual(batch?.questions.first?.header, "Formato")
        XCTAssertEqual(batch?.questions.first?.question, "¿Qué formato de salida prefieres?")
        XCTAssertEqual(batch?.questions.last?.allowsMultiple, true)
        XCTAssertEqual(batch?.source.requestID, "r7")
        XCTAssertTrue(decoder.sawInit)
        XCTAssertTrue(decoder.drainPendingControlWrites().isEmpty)
        XCTAssertTrue(events.contains(.result(text: "Voy a revisar.", sessionID: sessionID, isError: false)))

        // Fresh decoders for each split variant.
        let line = askQuestionLine() + "\n"
        for chunkSize in [1, 7] {
            var splitDecoder = ClaudeStreamDecoder()
            var splitEvents: [HarnessStreamEvent] = []
            let bytes = Array(line.utf8)
            var offset = 0
            while offset < bytes.count {
                let end = min(offset + chunkSize, bytes.count)
                splitEvents.append(contentsOf: splitDecoder.consume(Data(bytes[offset..<end])))
                offset = end
            }
            XCTAssertTrue(splitEvents.contains { if case .questionAsked(let value) = $0 { return value == batch }; return false })
        }
        var crlf = ClaudeStreamDecoder()
        let crlfEvents = crlf.consume(Data((askQuestionLine() + "\r\n").utf8))
        XCTAssertTrue(crlfEvents.contains { if case .questionAsked(let value) = $0 { return value == batch }; return false })

        var unknownTool = ClaudeStreamDecoder()
        let otherTool = jsonLine(["type": "control_request", "request_id": "r8", "request": ["subtype": "can_use_tool", "tool_name": "Bash"]]) + "\n"
        let otherEvents = unknownTool.consume(Data(otherTool.utf8))
        XCTAssertFalse(otherEvents.contains { if case .questionAsked = $0 { return true }; return false })
    }

    func testControlCancelAndNonQuestionAutoDenyNotice() {
        var cancelDecoder = ClaudeStreamDecoder()
        let cancelLine = jsonLine(["type": "control_cancel_request", "request_id": "r7"]) + "\n"
        XCTAssertEqual(cancelDecoder.consume(Data(cancelLine.utf8)), [.questionCancelled(requestID: "r7")])

        var autoDenyDecoder = ClaudeStreamDecoder()
        let bashLine = jsonLine([
            "type": "control_request", "request_id": "r8",
            "request": ["subtype": "can_use_tool", "tool_name": "Bash"]
        ]) + "\n"
        let events = autoDenyDecoder.consume(Data(bashLine.utf8))
        XCTAssertEqual(events.count, 1)
        if case .notice(let text) = events[0] {
            XCTAssertEqual(text, L(HarnessQuestionCopy.permissionDeniedNoticeES, HarnessQuestionCopy.permissionDeniedNoticeEN))
        } else {
            XCTFail("Expected auto-deny notice")
        }
        let writes = autoDenyDecoder.drainPendingControlWrites()
        XCTAssertEqual(writes.count, 1)
        let expected = ClaudeQuestionCodec.encodeAutoDeny(requestID: "r8")
        XCTAssertEqual(writes.first?.last, 0x0A)
        XCTAssertEqual(writes.first.flatMap { JSONValue.parse($0) }, JSONValue.parse(expected))
        XCTAssertTrue(autoDenyDecoder.drainPendingControlWrites().isEmpty)

        var malformedQuestionDecoder = ClaudeStreamDecoder()
        let malformedQuestion = jsonLine([
            "type": "control_request", "request_id": "r9",
            "request": ["subtype": "can_use_tool", "tool_name": "AskUserQuestion", "input": [String: Any]()]
        ]) + "\n"
        XCTAssertTrue(malformedQuestionDecoder.consume(Data(malformedQuestion.utf8)).isEmpty)
        XCTAssertTrue(malformedQuestionDecoder.drainPendingControlWrites().isEmpty)
        XCTAssertFalse(malformedQuestionDecoder.sawInit)
        XCTAssertEqual(malformedQuestionDecoder.finish(exitCode: 0), [.failed("empty-stream")])
    }

    func testControlRequestsChunkSplitsMalformedAndExistingBehavior() {
        let ask = askQuestionLine() + "\n"
        for chunkSize in [1, 7] {
            var decoder = ClaudeStreamDecoder()
            var events: [HarnessStreamEvent] = []
            let bytes = Array(ask.utf8)
            var offset = 0
            while offset < bytes.count {
                let end = min(offset + chunkSize, bytes.count)
                events.append(contentsOf: decoder.consume(Data(bytes[offset..<end])))
                offset = end
            }
            let questionCount = events.filter { if case .questionAsked = $0 { return true }; return false }.count
            XCTAssertEqual(questionCount, 1, "Chunk size \(chunkSize)")
        }
        var crlfDecoder = ClaudeStreamDecoder()
        let crlfEvents = crlfDecoder.consume(Data((askQuestionLine() + "\r\n").utf8))
        XCTAssertEqual(crlfEvents.filter { if case .questionAsked = $0 { return true }; return false }.count, 1)

        var malformedDecoder = ClaudeStreamDecoder()
        let malformedControl = "{\"type\":\"control_request\",\"request_id\":\"r7\",\"request\":{bad}}\n"
        XCTAssertTrue(malformedDecoder.consume(Data(malformedControl.utf8)).isEmpty)
        XCTAssertEqual(malformedDecoder.malformedLineCount, 1)

        var ignoredDecoder = ClaudeStreamDecoder()
        let ignoredLines = [
            jsonLine(["type": "control_request", "request_id": "r1", "request": ["subtype": "unknown"]]),
            jsonLine(["type": "control_cancel_request"]),
            jsonLine(["type": "system", "subtype": "init", "session_id": sessionID, "model": model]),
            jsonLine(["type": "stream_event", "session_id": sessionID, "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "Hola"]]]),
            jsonLine(["type": "assistant", "session_id": sessionID, "message": ["role": "assistant", "content": [["type": "text", "text": "Hola"]]]]),
            jsonLine(["type": "result", "subtype": "success", "is_error": false, "result": "Hola", "session_id": sessionID, "usage": ["input_tokens": 12, "output_tokens": 3]])
        ].joined(separator: "\n") + "\n"
        let events = ignoredDecoder.consume(Data(ignoredLines.utf8))
        XCTAssertEqual(events, [
            .sessionStarted(sessionID: sessionID, model: model),
            .textDelta("Hola"),
            .usage(HarnessTokenUsage(input: 12, output: 3)),
            .result(text: "Hola", sessionID: sessionID, isError: false)
        ])
        XCTAssertEqual(ignoredDecoder.finish(exitCode: 0), [])
        XCTAssertEqual(ignoredDecoder.consume(Data(ignoredLines.utf8)), [])
        XCTAssertEqual(ignoredDecoder.finish(exitCode: 0), [])

        var trailingDecoder = ClaudeStreamDecoder()
        XCTAssertTrue(trailingDecoder.consume(Data(askQuestionLine().utf8)).isEmpty)
        let trailingEvents = trailingDecoder.finish(exitCode: 0)
        XCTAssertTrue(trailingEvents.contains { if case .questionAsked = $0 { return true }; return false })
        XCTAssertTrue(trailingEvents.contains(.failed("missing-result")))
    }

    // MARK: - Sprint 11 completion signals

    private func askQuestionJSONLine() -> String {
        jsonLine([
            "type": "control_request",
            "request_id": "r1",
            "request": [
                "subtype": "can_use_tool",
                "tool_name": "AskUserQuestion",
                "input": [
                    "questions": [
                        [
                            "question": "¿Formato?",
                            "header": "Formato",
                            "options": [
                                ["label": "Resumen", "description": "Breve"],
                                ["label": "Detalle", "description": "Completo"]
                            ],
                            "multiSelect": false
                        ]
                    ]
                ]
            ]
        ])
    }

    func testCompletionSignalsSuccessResultQuestionSubagentAndIntermediate() throws {
        let subagentAssistant = jsonLine([
            "type": "assistant",
            "parent_tool_use_id": "toolu_sub",
            "session_id": sessionID,
            "message": ["role": "assistant", "content": [["type": "text", "text": "subagent done"]]]
        ])
        let permissionLine = jsonLine([
            "type": "control_request",
            "request_id": "perm1",
            "request": [
                "subtype": "can_use_tool",
                "tool_name": "Bash",
                "input": ["command": "ls"]
            ]
        ])
        let cancelLine = jsonLine([
            "type": "control_cancel_request",
            "request_id": "r1"
        ])
        let topAssistant = jsonLine([
            "type": "assistant",
            "parent_tool_use_id": NSNull(),
            "session_id": sessionID,
            "message": [
                "role": "assistant",
                "content": [
                    ["type": "text", "text": "Hecho."],
                    ["type": "tool_use", "id": "toolu_1", "name": "Read", "input": ["file_path": "a"]]
                ]
            ]
        ])
        let resultLine = jsonLine([
            "type": "result",
            "subtype": "success",
            "is_error": false,
            "result": "Hecho.",
            "session_id": sessionID
        ])
        let lines = [
            jsonLine(["type": "system", "subtype": "init", "session_id": sessionID, "model": model]),
            jsonLine([
                "type": "stream_event",
                "session_id": sessionID,
                "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "Hola"]]
            ]),
            subagentAssistant,
            askQuestionJSONLine(),
            cancelLine,
            permissionLine,
            topAssistant,
            resultLine
        ]
        var decoder = ClaudeStreamDecoder()
        _ = decoder.consume(Data((lines.joined(separator: "\n") + "\n").utf8))
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        let events = decoder.drainCompletionEvents()
        XCTAssertTrue(events.contains(.mainRunStarted))
        XCTAssertTrue(events.contains(.mainIntermediateTaskEnded))
        XCTAssertTrue(events.contains(.subagentStarted(id: "toolu_sub")))
        XCTAssertTrue(events.contains(.subagentFinished(id: "toolu_sub")))
        XCTAssertTrue(events.contains(.questionAsked(batchID: "claude:r1")))
        XCTAssertTrue(events.contains(.questionSettled(batchID: "claude:r1")))
        XCTAssertTrue(events.contains(.permissionRequested(id: "perm1")))
        XCTAssertTrue(events.contains(.permissionResolved(id: "perm1")))
        XCTAssertTrue(events.contains(.parentWoke))
        XCTAssertTrue(events.contains(.stepOrToolCompleted(id: "toolu_1")))
        XCTAssertEqual(events.last, .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true))

        let key = "claude:11111111-1111-4111-8111-111111111111:nonce"
        var gate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!,
            kind: .claudeCode
        ))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        var decisions: [CompletionNotificationDecision] = []
        for event in events {
            decisions.append(gate.apply(event.signal(turnKey: key)))
        }
        XCTAssertEqual(decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(decisions.last?.shouldNotify, true)

        // Interactive question answered then top-level success result notifies once.
        var answerDecoder = ClaudeStreamDecoder()
        _ = answerDecoder.consume(Data((jsonLine(["type": "system", "subtype": "init", "session_id": sessionID, "model": model]) + "\n" + askQuestionJSONLine() + "\n").utf8))
        var answerGate = CompletionNotificationGate(source: .openCode(sessionID: "ses_claude"))
        let answerKey = "claude:22222222-2222-4222-8222-222222222222:nonce2"
        _ = answerGate.apply(.mainRunStarted(turnKey: answerKey))
        var questionAsked = false
        for event in answerDecoder.drainCompletionEvents() {
            let decision = answerGate.apply(event.signal(turnKey: answerKey))
            if case .questionAsked = event { questionAsked = true }
            XCTAssertFalse(decision.shouldNotify)
        }
        XCTAssertTrue(questionAsked)
        let settled = answerGate.apply(.questionSettled(turnKey: answerKey, batchID: "claude:r1"))
        XCTAssertFalse(settled.shouldNotify)
        _ = answerDecoder.consume(Data((resultLine + "\n").utf8))
        XCTAssertEqual(answerDecoder.finish(exitCode: 0), [])
        var answerDecisions: [CompletionNotificationDecision] = []
        for event in answerDecoder.drainCompletionEvents() {
            answerDecisions.append(answerGate.apply(event.signal(turnKey: answerKey)))
        }
        XCTAssertEqual(answerDecisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(answerGate.notifiedTurnKeys, [answerKey])
    }

    func testCompletionSignalsErrorResultNonZeroExitCancelAndFallback() {
        let initLine = jsonLine(["type": "system", "subtype": "init", "session_id": sessionID, "model": model])
        let successResult = jsonLine([
            "type": "result", "subtype": "success", "is_error": false,
            "result": "Hecho.", "session_id": sessionID
        ])
        let errorResult = jsonLine([
            "type": "result", "subtype": "error_during_execution", "is_error": true,
            "result": "Falló", "session_id": sessionID
        ])

        var errorDecoder = ClaudeStreamDecoder()
        _ = errorDecoder.consume(Data((initLine + "\n" + errorResult + "\n").utf8))
        _ = errorDecoder.finish(exitCode: 0)
        let errorEvents = errorDecoder.drainCompletionEvents()
        XCTAssertEqual(errorEvents.last, .mainFailed)
        XCTAssertFalse(errorEvents.contains(.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)))

        var nonZero = ClaudeStreamDecoder()
        _ = nonZero.consume(Data((initLine + "\n" + successResult + "\n").utf8))
        let nonZeroStream = nonZero.finish(exitCode: 1)
        XCTAssertTrue(nonZeroStream.contains(.failed("exit(1)")))
        XCTAssertEqual(nonZero.drainCompletionEvents().last, .mainFailed)

        var cancelled = ClaudeStreamDecoder()
        _ = cancelled.consume(Data((initLine + "\n" + successResult + "\n").utf8))
        XCTAssertEqual(cancelled.finish(exitCode: 0, cancelled: true), [.failed("cancelled")])
        XCTAssertEqual(cancelled.drainCompletionEvents().last, .mainCancelled)

        var fallback = ClaudeStreamDecoder()
        _ = fallback.consume(Data((initLine + "\n" + successResult + "\n").utf8))
        XCTAssertEqual(fallback.finish(exitCode: 0), [])
        let fallbackEvents = fallback.drainCompletionEvents()
        XCTAssertEqual(fallbackEvents.last, .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true))
        let key = "claude:33333333-3333-4333-8333-333333333333:nonce3"
        var gate = CompletionNotificationGate(source: .openCode(sessionID: "ses_fallback"))
        _ = gate.apply(.mainRunStarted(turnKey: key))
        for event in fallbackEvents {
            _ = gate.apply(event.signal(turnKey: key))
        }
        XCTAssertEqual(gate.notifiedTurnKeys, [key])

        var missing = ClaudeStreamDecoder()
        _ = missing.consume(Data((initLine + "\n").utf8))
        _ = missing.finish(exitCode: 0)
        XCTAssertEqual(missing.drainCompletionEvents().last, .mainFailed)

        var subagentResult = ClaudeStreamDecoder()
        let subResult = jsonLine([
            "type": "result", "parent_tool_use_id": "toolu_sub",
            "subtype": "success", "is_error": false, "session_id": sessionID
        ])
        _ = subagentResult.consume(Data((initLine + "\n" + subResult + "\n").utf8))
        _ = subagentResult.finish(exitCode: 0)
        let subEvents = subagentResult.drainCompletionEvents()
        XCTAssertFalse(subEvents.contains(.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)))
        XCTAssertEqual(subEvents.last, .mainFailed)
        XCTAssertTrue(subEvents.contains(.subagentStarted(id: "toolu_sub")))
    }


    func testCompletionSignalsMissingSentinelNilExitIsFailure() {
        let initLine = jsonLine([
            "type": "system", "subtype": "init",
            "session_id": sessionID, "model": model
        ])
        let resultLine = jsonLine([
            "type": "result", "subtype": "success", "is_error": false,
            "result": "Hecho.", "session_id": sessionID
        ])
        var decoder = ClaudeStreamDecoder()
        _ = decoder.consume(Data((initLine + "\n" + resultLine + "\n").utf8))
        // A fallback .missingSentinel calls finish(exitCode: nil) and still
        // returns no legacy failure event for a complete result.
        XCTAssertEqual(decoder.finish(exitCode: nil), [])
        let events = decoder.drainCompletionEvents()
        XCTAssertEqual(events.last, .mainFailed)
        XCTAssertFalse(events.contains(.mainFinalCompleted(
            outcome: .completed,
            finalAnswerSettled: true
        )))
        let key = CompletionTurnKey.claude(
            conversationID: UUID(uuidString: "CC000000-0000-4000-8000-000000000011")!,
            nonce: "nil-exit"
        )
        var gate = CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "CC000000-0000-4000-8000-000000000011")!,
            kind: .claudeCode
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

        var cancelled = ClaudeStreamDecoder()
        _ = cancelled.consume(Data((initLine + "\n" + resultLine + "\n").utf8))
        XCTAssertEqual(cancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])
        XCTAssertEqual(cancelled.drainCompletionEvents().last, .mainCancelled)
    }

}
