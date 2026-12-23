import Foundation
import XCTest
@testable import QuackCodeCore

final class AntigravityStreamDecoderTests: XCTestCase {
    private let sessionID = "9ec58bfd-4d67-4f5e-83a5-9d907e9c6b1f"
    private let fixedDate = Date(timeIntervalSince1970: 1_000)

    private func jsonLine(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func fixtureLines() -> [String] {
        [
            #"{"event":"init","conversation_id":"9ec58bfd-4d67-4f5e-83a5-9d907e9c6b1f","init":{"cwd":"/Users/ana/proyecto","tools":["ask_permission","run_command","write_to_file"],"permission_mode":"request-review"}}"#,
            #"{"event":"step_update","step_update":{"conversation_id":"9ec58bfd-4d67-4f5e-83a5-9d907e9c6b1f","step_index":0,"state":"DONE","step_type":"user_input"}}"#,
            #"{"event":"step_update","step_update":{"conversation_id":"9ec58bfd-4d67-4f5e-83a5-9d907e9c6b1f","step_index":2,"state":"ACTIVE","step_type":"agent_response","text_delta":"El repo"}}"#,
            #"{"event":"step_update","step_update":{"conversation_id":"9ec58bfd-4d67-4f5e-83a5-9d907e9c6b1f","step_index":2,"state":"DONE","step_type":"agent_response","text_delta":" tiene README.","usage":{"input_tokens":100,"output_tokens":8,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":108}}}"#,
            #"{"event":"result","result":{"conversation_id":"9ec58bfd-4d67-4f5e-83a5-9d907e9c6b1f","status":"SUCCESS","response":"El repo tiene README.","duration_seconds":1.4,"num_turns":1,"usage":{"input_tokens":100,"output_tokens":8,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":108}}}"#
        ]
    }

    private func fixtureEvents() -> [HarnessStreamEvent] {
        [
            .sessionStarted(sessionID: sessionID, model: nil),
            .textDelta("El repo"),
            .textDelta(" tiene README."),
            .usage(HarnessTokenUsage(input: 100, output: 8, cached: 0, reasoning: 0)),
            .result(text: nil, sessionID: sessionID, isError: false)
        ]
    }

    // MARK: - 1. Fixture sequence

    func testFixtureEventSequence() {
        let text = fixtureLines().joined(separator: "\n") + "\n"
        var decoder = AntigravityStreamDecoder()
        let events = decoder.consume(Data(text.utf8))
        XCTAssertEqual(events, fixtureEvents())
        XCTAssertEqual(decoder.sessionID, sessionID)
        XCTAssertEqual(decoder.tools, ["ask_permission", "run_command", "write_to_file"])
        XCTAssertEqual(decoder.permissionMode, "request-review")
        XCTAssertTrue(decoder.sawResult)
        XCTAssertEqual(decoder.malformedLineCount, 0)
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        XCTAssertTrue(decoder.isFinished)

        var conversation = HarnessConversation(
            connectionID: UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!,
            kind: .antigravity
        )
        var engine = HarnessChatEngine(conversation: conversation)
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: fixedDate))
        for event in events {
            engine.apply(event, now: fixedDate)
        }
        XCTAssertTrue(engine.finish(exitCode: 0, now: fixedDate))
        let assistant = engine.conversation.messages.filter { $0.role == .assistant }
        XCTAssertEqual(assistant.count, 1)
        XCTAssertEqual(assistant.first?.text, "El repo tiene README.")
        XCTAssertEqual(assistant.first?.kind, .text)
        XCTAssertEqual(assistant.first?.usage, HarnessTokenUsage(input: 100, output: 8, cached: 0, reasoning: 0))
        XCTAssertEqual(engine.conversation.nativeSessionID, sessionID)
        XCTAssertEqual(engine.conversation.messages.first?.text, "hola")
        conversation = engine.conversation
        XCTAssertEqual(conversation.messages.count, 2)
    }

    // MARK: - 2. Chunk splits and buffered final lines

    func testChunkSplitsCRLFAndBufferedFinalLine() {
        let text = fixtureLines().joined(separator: "\n") + "\n"

        var byteByByte = AntigravityStreamDecoder()
        var byteEvents: [HarnessStreamEvent] = []
        for byte in text.utf8 {
            byteEvents.append(contentsOf: byteByByte.consume(Data([byte])))
        }
        byteEvents.append(contentsOf: byteByByte.finish(exitCode: 0))
        XCTAssertEqual(byteEvents, fixtureEvents())

        let crlf = text.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n   \r\n"
        var split = AntigravityStreamDecoder()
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

        let unicodeLine = #"{"event":"step_update","step_update":{"state":"ACTIVE","step_type":"agent_response","text_delta":"Hola ñ 😀"}}"# + "\n"
        var unicodeDecoder = AntigravityStreamDecoder()
        var unicodeEvents: [HarnessStreamEvent] = []
        for byte in unicodeLine.utf8 {
            unicodeEvents.append(contentsOf: unicodeDecoder.consume(Data([byte])))
        }
        XCTAssertEqual(unicodeEvents, [.textDelta("Hola ñ 😀")])

        let resultLine = #"{"event":"result","result":{"conversation_id":"g-result","status":"SUCCESS","response":""}}"#
        var trailingResult = AntigravityStreamDecoder()
        XCTAssertEqual(trailingResult.consume(Data(resultLine.utf8)), [])
        XCTAssertEqual(
            trailingResult.finish(exitCode: 0),
            [
                .sessionStarted(sessionID: "g-result", model: nil),
                .result(text: nil, sessionID: "g-result", isError: false)
            ]
        )
        XCTAssertEqual(trailingResult.consume(Data(resultLine.utf8)), [])
        XCTAssertEqual(trailingResult.finish(exitCode: 0), [])

        let stepLine = #"{"event":"step_update","step_update":{"state":"DONE","step_type":"agent_response","text_delta":"parcial"}}"#
        var trailingStep = AntigravityStreamDecoder()
        XCTAssertEqual(trailingStep.consume(Data(stepLine.utf8)), [])
        XCTAssertEqual(
            trailingStep.finish(exitCode: 0),
            [.textDelta("parcial"), .failed("missing-result")]
        )
    }

    // MARK: - 3. Malformed, unknown and ask_question notice

    func testMalformedUnknownAndAskQuestionNotice() {
        var decoder = AntigravityStreamDecoder()
        let input = [
            #"{"broken"#,
            "[]",
            "42",
            "\"x\"",
            #"{"event":"mystery"}"#,
            #"{"event":"step_update","step_update":{"step_type":"user_input","state":"DONE"}}"#,
            #"{"event":"step_update","step_update":{"step_type":"agent_response","state":"WAITING","text_delta":"ignored"}}"#,
            #"{"event":"step_update","step_update":{"step_type":"other","state":"DONE","text_delta":"ignored"}}"#
        ].joined(separator: "\n") + "\n"
        let events = decoder.consume(Data(input.utf8))
        XCTAssertEqual(events, [])
        XCTAssertEqual(decoder.malformedLineCount, 4)

        withLanguage(.english) {
            let initLine = #"{"event":"init","conversation_id":"g1","init":{"tools":["ask_question"],"permission_mode":"request-review"}}"# + "\n"
            var initDecoder = AntigravityStreamDecoder()
            XCTAssertEqual(
                initDecoder.consume(Data(initLine.utf8)),
                [
                    .sessionStarted(sessionID: "g1", model: nil),
                    .notice(AntigravityHarness.headlessQuestionNoticeEN)
                ]
            )
            let followUp = #"{"event":"step_update","step_update":{"step_type":"ask_question"}}"# + "\n"
            XCTAssertEqual(initDecoder.consume(Data(followUp.utf8)), [])

            let stepCases = [
                #"{"event":"step_update","step_update":{"step_type":"ask_question"}}"#,
                #"{"event":"step_update","step_update":{"step_type":"tool_call","tool_name":"ask_question"}}"#,
                #"{"event":"step_update","step_update":{"step_type":"tool_call","name":"ask_question"}}"#
            ]
            for line in stepCases {
                var stepDecoder = AntigravityStreamDecoder()
                XCTAssertEqual(
                    stepDecoder.consume(Data((line + "\n").utf8)),
                    [.notice(AntigravityHarness.headlessQuestionNoticeEN)],
                    "Expected one notice for \(line)"
                )
            }

            let topLevelOnly = #"{"event":"step_update","tool_name":"ask_question","step_update":{"step_type":"user_input"}}"# + "\n"
            var topDecoder = AntigravityStreamDecoder()
            XCTAssertEqual(topDecoder.consume(Data(topLevelOnly.utf8)), [])

            let noAskTools = fixtureLines()[0] + "\n"
            var noAskDecoder = AntigravityStreamDecoder()
            XCTAssertEqual(
                noAskDecoder.consume(Data(noAskTools.utf8)),
                [.sessionStarted(sessionID: sessionID, model: nil)]
            )

            var conversation = HarnessConversation(
                connectionID: UUID(uuidString: "BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB")!,
                kind: .antigravity
            )
            var engine = HarnessChatEngine(conversation: conversation)
            XCTAssertTrue(engine.beginTurn(prompt: "hola", now: fixedDate))
            engine.apply(.textDelta("parcial"), now: fixedDate)
            engine.apply(.notice("nota"), now: fixedDate)
            XCTAssertEqual(engine.conversation.messages.map(\.text), ["hola", "parcial", "nota"])
            XCTAssertEqual(engine.conversation.messages.last?.kind, .notice("nota"))
            XCTAssertEqual(engine.conversation.messages.last?.role, .assistant)
            conversation = engine.conversation
            XCTAssertEqual(conversation.messages.count, 3)
        }
    }

    // MARK: - 4. Dedupe, usage and success variants

    func testDedupeResultUsageAndSuccessVariants() {
        let initLine = #"{"event":"init","conversation_id":"g2","init":{}}"# + "\n"
        let deltaLine = #"{"event":"step_update","step_update":{"state":"ACTIVE","step_type":"agent_response","text_delta":"hola"}}"# + "\n"
        let resultLine = #"{"event":"result","result":{"conversation_id":"g2","status":"SUCCESS","response":"hola"}}"# + "\n"

        var sameText = AntigravityStreamDecoder()
        XCTAssertEqual(sameText.consume(Data((initLine + deltaLine).utf8)), [
            .sessionStarted(sessionID: "g2", model: nil),
            .textDelta("hola")
        ])
        XCTAssertEqual(sameText.consume(Data(resultLine.utf8)), [
            .result(text: nil, sessionID: "g2", isError: false)
        ])

        let differingLine = #"{"event":"result","result":{"conversation_id":"g2","status":"SUCCESS","response":"hola final"}}"# + "\n"
        var differing = AntigravityStreamDecoder()
        _ = differing.consume(Data((initLine + deltaLine).utf8))
        XCTAssertEqual(differing.consume(Data(differingLine.utf8)), [
            .assistantText("hola final"),
            .result(text: nil, sessionID: "g2", isError: false)
        ])

        var engineConversation = HarnessConversation(
            connectionID: UUID(uuidString: "CCCCCCCC-CCCC-4CCC-8CCC-CCCCCCCCCCCC")!,
            kind: .antigravity
        )
        var engine = HarnessChatEngine(conversation: engineConversation)
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: fixedDate))
        engine.apply(.sessionStarted(sessionID: "g2", model: nil), now: fixedDate)
        engine.apply(.textDelta("hola"), now: fixedDate)
        engine.apply(.assistantText("hola final"), now: fixedDate)
        engine.apply(.result(text: nil, sessionID: "g2", isError: false), now: fixedDate)
        XCTAssertTrue(engine.finish(exitCode: 0, now: fixedDate))
        XCTAssertEqual(engine.conversation.messages.filter { $0.role == .assistant }.map(\.text), ["hola final"])
        engineConversation = engine.conversation
        XCTAssertEqual(engineConversation.messages.count, 2)

        let noDeltaResult = #"{"event":"result","result":{"status":"SUCCESS","response":"solo","usage":{"input_tokens":"7","output_tokens":2}}}"# + "\n"
        var fallbackDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(fallbackDecoder.consume(Data(noDeltaResult.utf8)), [
            .assistantText("solo"),
            .usage(HarnessTokenUsage(input: 7, output: 2)),
            .result(text: nil, sessionID: nil, isError: false)
        ])

        let emptyResponseResult = #"{"event":"result","result":{"conversation_id":"g2","status":"SUCCESS","response":""}}"# + "\n"
        var keepStreamed = AntigravityStreamDecoder()
        _ = keepStreamed.consume(Data((initLine + deltaLine).utf8))
        XCTAssertEqual(keepStreamed.consume(Data(emptyResponseResult.utf8)), [
            .result(text: nil, sessionID: "g2", isError: false)
        ])

        let stepUsage = #"{"event":"step_update","step_update":{"state":"DONE","step_type":"agent_response","text_delta":"x","usage":{"input_tokens":10,"output_tokens":5,"cache_read_tokens":2,"thinking_tokens":1}}}"# + "\n"
        let resultWithUsage = #"{"event":"result","result":{"conversation_id":"g3","status":"SUCCESS","response":"x","usage":{"input_tokens":99,"output_tokens":99}}}"# + "\n"
        var stepWins = AntigravityStreamDecoder()
        let stepEvents = stepWins.consume(Data(stepUsage.utf8))
        XCTAssertEqual(stepEvents, [
            .textDelta("x"),
            .usage(HarnessTokenUsage(input: 10, output: 5, cached: 2, reasoning: 1))
        ])
        let resultEvents = stepWins.consume(Data(resultWithUsage.utf8))
        XCTAssertEqual(resultEvents, [
            .sessionStarted(sessionID: "g3", model: nil),
            .result(text: nil, sessionID: "g3", isError: false)
        ])
        XCTAssertFalse(resultEvents.contains { if case .usage = $0 { return true }; return false })

        let activeUsage = #"{"event":"step_update","step_update":{"state":"ACTIVE","step_type":"agent_response","text_delta":"a","usage":{"input_tokens":5}}}"# + "\n"
        var activeDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(activeDecoder.consume(Data(activeUsage.utf8)), [.textDelta("a")])

        let doneNoText = #"{"event":"step_update","step_update":{"state":"DONE","step_type":"agent_response","usage":{"output_tokens":3}}}"# + "\n"
        var doneDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(doneDecoder.consume(Data(doneNoText.utf8)), [
            .usage(HarnessTokenUsage(output: 3))
        ])

        let duplicateResult = #"{"event":"result","result":{"conversation_id":"g4","status":"SUCCESS","response":""}}"# + "\n"
        var duplicateDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(duplicateDecoder.consume(Data(duplicateResult.utf8)), [
            .sessionStarted(sessionID: "g4", model: nil),
            .result(text: nil, sessionID: "g4", isError: false)
        ])
        XCTAssertEqual(duplicateDecoder.consume(Data(duplicateResult.utf8)), [])
    }

    // MARK: - 5. Plain-text fallback

    func testTextFallbackPlainOutput() {
        var singleLine = AntigravityStreamDecoder()
        XCTAssertEqual(singleLine.consume(Data("Hola mundo\n".utf8)), [])
        XCTAssertEqual(singleLine.finish(exitCode: 0), [
            .textDelta("Hola mundo"),
            .result(text: "Hola mundo", sessionID: nil, isError: false)
        ])

        var noNewline = AntigravityStreamDecoder()
        XCTAssertEqual(noNewline.consume(Data("Hola".utf8)), [])
        XCTAssertEqual(noNewline.finish(exitCode: nil), [
            .textDelta("Hola"),
            .result(text: "Hola", sessionID: nil, isError: false)
        ])

        var multiLine = AntigravityStreamDecoder()
        XCTAssertEqual(multiLine.consume(Data("linea 1\n\nlinea 2\n".utf8)), [])
        XCTAssertEqual(multiLine.finish(exitCode: 0), [
            .textDelta("linea 1\n\nlinea 2"),
            .result(text: "linea 1\n\nlinea 2", sessionID: nil, isError: false)
        ])

        var byteSplit = AntigravityStreamDecoder()
        var splitEvents: [HarnessStreamEvent] = []
        for byte in "Hola mundo\n".utf8 {
            splitEvents.append(contentsOf: byteSplit.consume(Data([byte])))
        }
        XCTAssertEqual(splitEvents, [])
        XCTAssertEqual(byteSplit.finish(exitCode: 0), [
            .textDelta("Hola mundo"),
            .result(text: "Hola mundo", sessionID: nil, isError: false)
        ])

        var engineConversation = HarnessConversation(
            connectionID: UUID(uuidString: "DDDDDDDD-DDDD-4DDD-8DDD-DDDDDDDDDDDD")!,
            kind: .antigravity
        )
        var engine = HarnessChatEngine(conversation: engineConversation)
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: fixedDate))
        var engineDecoder = AntigravityStreamDecoder()
        let events = engineDecoder.consume(Data("Respuesta plana\n".utf8)) + engineDecoder.finish(exitCode: 0)
        for event in events {
            engine.apply(event, now: fixedDate)
        }
        XCTAssertTrue(engine.finish(exitCode: 0, now: fixedDate))
        XCTAssertEqual(engine.conversation.messages.filter { $0.role == .assistant }.map(\.text), ["Respuesta plana"])
        engineConversation = engine.conversation
        XCTAssertEqual(engineConversation.messages.count, 2)

        var whitespace = AntigravityStreamDecoder()
        XCTAssertEqual(whitespace.consume(Data("  \n\t\n".utf8)), [])
        XCTAssertEqual(whitespace.finish(exitCode: 0), [.failed("empty-output")])

        var plainNonZero = AntigravityStreamDecoder()
        XCTAssertEqual(plainNonZero.consume(Data("Hola\n".utf8)), [])
        XCTAssertEqual(plainNonZero.finish(exitCode: 2), [.failed("exit(2)")])

        var plainCancelled = AntigravityStreamDecoder()
        XCTAssertEqual(plainCancelled.consume(Data("Hola\n".utf8)), [])
        XCTAssertEqual(plainCancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])

        let initLine = #"{"event":"init","conversation_id":"g5","init":{}}"# + "\n"
        let resultLine = #"{"event":"result","result":{"conversation_id":"g5","status":"SUCCESS","response":""}}"# + "\n"
        var mixed = AntigravityStreamDecoder()
        XCTAssertEqual(mixed.consume(Data("hola\n".utf8)), [])
        XCTAssertEqual(mixed.consume(Data(initLine.utf8)), [.sessionStarted(sessionID: "g5", model: nil)])
        XCTAssertEqual(mixed.consume(Data(resultLine.utf8)), [.result(text: nil, sessionID: "g5", isError: false)])
        XCTAssertEqual(mixed.finish(exitCode: 0), [])

        var jsonMalformed = AntigravityStreamDecoder()
        XCTAssertEqual(jsonMalformed.consume(Data("{\"event\":\"bad\"\n".utf8)), [])
        XCTAssertEqual(jsonMalformed.finish(exitCode: 0), [.failed("malformed")])
    }

    // MARK: - 6. Malformed-only, unknown-only and missing result

    func testMalformedOnlyUnknownOnlyAndMissingResult() {
        var malformedOnly = AntigravityStreamDecoder()
        XCTAssertEqual(malformedOnly.consume(Data("{broken\n{\"event\":\"init\"\n".utf8)), [])
        XCTAssertEqual(malformedOnly.malformedLineCount, 2)
        XCTAssertEqual(malformedOnly.finish(exitCode: 0), [.failed("malformed")])

        var unknownOnly = AntigravityStreamDecoder()
        XCTAssertEqual(unknownOnly.consume(Data((#"{"event":"mystery"}"# + "\n").utf8)), [])
        XCTAssertEqual(unknownOnly.finish(exitCode: 0), [.failed("missing-result")])

        var initOnly = AntigravityStreamDecoder()
        XCTAssertEqual(
            initOnly.consume(Data((#"{"event":"init","conversation_id":"g6","init":{}}"# + "\n").utf8)),
            [.sessionStarted(sessionID: "g6", model: nil)]
        )
        XCTAssertEqual(initOnly.finish(exitCode: 0), [.failed("missing-result")])

        var stepOnly = AntigravityStreamDecoder()
        XCTAssertEqual(
            stepOnly.consume(Data((#"{"event":"step_update","step_update":{"state":"DONE","step_type":"agent_response","text_delta":"x"}}"# + "\n").utf8)),
            [.textDelta("x")]
        )
        XCTAssertEqual(stepOnly.finish(exitCode: 0), [.failed("missing-result")])

        var empty = AntigravityStreamDecoder()
        XCTAssertEqual(empty.finish(exitCode: 0), [.failed("empty-output")])

        var whitespace = AntigravityStreamDecoder()
        XCTAssertEqual(whitespace.consume(Data("   \n".utf8)), [])
        XCTAssertEqual(whitespace.finish(exitCode: 0), [.failed("empty-output")])

        var interleaved = AntigravityStreamDecoder()
        let input = [
            "{\"broken",
            #"{"event":"init","conversation_id":"g7","init":{}}"#,
            #"{"event":"result","result":{"conversation_id":"g7","status":"SUCCESS","response":""}}"#
        ].joined(separator: "\n") + "\n"
        XCTAssertEqual(interleaved.consume(Data(input.utf8)), [
            .sessionStarted(sessionID: "g7", model: nil),
            .result(text: nil, sessionID: "g7", isError: false)
        ])
        XCTAssertEqual(interleaved.malformedLineCount, 1)
        XCTAssertEqual(interleaved.finish(exitCode: 0), [])

        var trailingMalformed = AntigravityStreamDecoder()
        let leading = #"{"event":"init","conversation_id":"g8","init":{}}"# + "\n"
        XCTAssertEqual(trailingMalformed.consume(Data(leading.utf8)), [.sessionStarted(sessionID: "g8", model: nil)])
        XCTAssertEqual(trailingMalformed.consume(Data("{\"bad".utf8)), [])
        XCTAssertEqual(trailingMalformed.finish(exitCode: 0), [.failed("missing-result")])
        XCTAssertEqual(trailingMalformed.malformedLineCount, 1)
    }

    // MARK: - 7. Error envelope, non-zero exit and cancellation

    func testErrorEnvelopeNonZeroExitAndCancellation() {
        let errorEnvelope = #"{"event":"result","result":{"conversation_id":"","status":"ERROR","response":"","error":"authentication required"}}"# + "\n"
        var errorDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(errorDecoder.consume(Data(errorEnvelope.utf8)), [.failed("authentication required")])
        XCTAssertTrue(errorDecoder.sawResult)
        XCTAssertEqual(errorDecoder.finish(exitCode: 0), [])

        var statusOnly = AntigravityStreamDecoder()
        XCTAssertEqual(
            statusOnly.consume(Data((#"{"event":"result","result":{"status":"ERROR"}}"# + "\n").utf8)),
            [.failed("status ERROR")]
        )

        var emptyResult = AntigravityStreamDecoder()
        XCTAssertEqual(
            emptyResult.consume(Data((#"{"event":"result","result":{}}"# + "\n").utf8)),
            [.failed("error")]
        )

        let longError = String(repeating: "a", count: 250) + "\n  b"
        let longLine = jsonLine(["event": "result", "result": ["status": "ERROR", "error": longError]]) + "\n"
        var longDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(longDecoder.consume(Data(longLine.utf8)), [.failed(String(repeating: "a", count: 200))])

        let collapsedLine = jsonLine(["event": "result", "result": ["status": "ERROR", "error": "  boom\n  bad  "]]) + "\n"
        var collapsedDecoder = AntigravityStreamDecoder()
        XCTAssertEqual(collapsedDecoder.consume(Data(collapsedLine.utf8)), [.failed("boom bad")])

        let successLine = #"{"event":"result","result":{"conversation_id":"g9","status":"SUCCESS","response":""}}"# + "\n"
        var nonZero = AntigravityStreamDecoder()
        XCTAssertEqual(nonZero.consume(Data(successLine.utf8)), [
            .sessionStarted(sessionID: "g9", model: nil),
            .result(text: nil, sessionID: "g9", isError: false)
        ])
        XCTAssertEqual(nonZero.finish(exitCode: 1), [.failed("exit(1)")])

        var cancelledTrailing = AntigravityStreamDecoder()
        let initLine = #"{"event":"init","conversation_id":"g10","init":{}}"# + "\n"
        XCTAssertEqual(cancelledTrailing.consume(Data(initLine.utf8)), [.sessionStarted(sessionID: "g10", model: nil)])
        let trailingStep = #"{"event":"step_update","step_update":{"state":"ACTIVE","step_type":"agent_response","text_delta":"parcial"}}"#
        XCTAssertEqual(cancelledTrailing.consume(Data(trailingStep.utf8)), [])
        XCTAssertEqual(
            cancelledTrailing.finish(exitCode: nil, cancelled: true),
            [.textDelta("parcial"), .failed("cancelled")]
        )

        var cancelledPrecedence = AntigravityStreamDecoder()
        _ = cancelledPrecedence.consume(Data(initLine.utf8))
        XCTAssertEqual(cancelledPrecedence.finish(exitCode: 2, cancelled: true), [.failed("cancelled")])

        var trailingResultCancel = AntigravityStreamDecoder()
        XCTAssertEqual(
            trailingResultCancel.consume(Data((#"{"event":"init","conversation_id":"g-cancel","init":{}}"# + "\n").utf8)),
            [.sessionStarted(sessionID: "g-cancel", model: nil)]
        )
        let bufferedResult = #"{"event":"result","result":{"conversation_id":"g-cancel","status":"SUCCESS","response":"ok","usage":{"input_tokens":4,"output_tokens":2}}}"#
        XCTAssertEqual(trailingResultCancel.consume(Data(bufferedResult.utf8)), [])
        XCTAssertEqual(
            trailingResultCancel.finish(exitCode: nil, cancelled: true),
            [
                .assistantText("ok"),
                .usage(HarnessTokenUsage(input: 4, output: 2)),
                .result(text: nil, sessionID: "g-cancel", isError: false),
                .failed("cancelled")
            ]
        )

        func failureAfter(_ event: HarnessStreamEvent, exitCode: Int = 0) -> HarnessChatFailure? {
            var local = HarnessChatEngine(conversation: HarnessConversation(connectionID: UUID(), kind: .antigravity))
            _ = local.beginTurn(prompt: "p", now: fixedDate)
            local.apply(event, now: fixedDate)
            _ = local.finish(exitCode: exitCode, now: fixedDate)
            return local.failure
        }
        XCTAssertEqual(failureAfter(.failed("empty-output")), .emptyOutput)
        XCTAssertEqual(failureAfter(.failed("malformed")), .malformed)
        XCTAssertEqual(failureAfter(.failed("authentication required")), .streamFailed("authentication required"))
        XCTAssertEqual(HarnessChatFailure.emptyOutput.persistenceCode, "emptyOutput")
        XCTAssertEqual(HarnessChatFailure.malformed.persistenceCode, "malformed")
        withLanguage(.spanish) {
            XCTAssertEqual(HarnessChatFailure.emptyOutput.message, "El arnés no devolvió salida.")
            XCTAssertEqual(HarnessChatFailure.malformed.message, "La salida del arnés no se pudo leer.")
        }
        withLanguage(.english) {
            XCTAssertEqual(HarnessChatFailure.emptyOutput.message, "The harness returned no output.")
            XCTAssertEqual(HarnessChatFailure.malformed.message, "The harness output could not be parsed.")
        }
    }

    // MARK: - 8. Sprint 11 completion signals

    private func antigravityHarnessKey(_ nonce: String) -> String {
        CompletionTurnKey.antigravityHeadless(
            conversationID: UUID(uuidString: "EEEEEEEE-EEEE-4EEE-8EEE-EEEEEEEEEEEE")!,
            nonce: nonce
        )
    }

    private func harnessGate() -> CompletionNotificationGate {
        CompletionNotificationGate(source: .harness(
            conversationID: UUID(uuidString: "EEEEEEEE-EEEE-4EEE-8EEE-EEEEEEEEEEEE")!,
            kind: .antigravity
        ))
    }

    func testCompletionSignalsHeadlessSuccessStepUpdateErrorAndNonZero() {
        let text = fixtureLines().joined(separator: "\n") + "\n"
        var decoder = AntigravityStreamDecoder()
        _ = decoder.consume(Data(text.utf8))
        XCTAssertEqual(decoder.finish(exitCode: 0), [])
        let events = decoder.drainCompletionEvents()
        XCTAssertEqual(events.first, .mainRunStarted)
        XCTAssertTrue(events.contains(.mainIntermediateTaskEnded))
        XCTAssertEqual(events.last, .mainFinalCompleted(outcome: .completed, finalAnswerSettled: true))
        XCTAssertFalse(events.contains(.mainFailed))

        let key = antigravityHarnessKey("plain-ok")
        var gate = harnessGate()
        _ = gate.apply(.mainRunStarted(turnKey: key))
        var decisions: [CompletionNotificationDecision] = []
        for event in events {
            decisions.append(gate.apply(event.signal(turnKey: key)))
        }
        XCTAssertEqual(decisions.filter(\.shouldNotify).count, 1)
        XCTAssertEqual(decisions.last?.shouldNotify, true)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
        XCTAssertTrue(decoder.drainCompletionEvents().isEmpty)

        let initLine = #"{"event":"init","conversation_id":"g2","init":{}}"# + "\n"
        let stepLine = #"{"event":"step_update","step_update":{"state":"ACTIVE","step_type":"agent_response","text_delta":"hola"}}"# + "\n"
        let successLine = #"{"event":"result","result":{"conversation_id":"g2","status":"SUCCESS","response":"hola"}}"# + "\n"
        let errorLine = #"{"event":"result","result":{"conversation_id":"g2","status":"ERROR","error":"boom"}}"# + "\n"
        let refusedLine = #"{"event":"result","result":{"conversation_id":"g2","status":"REFUSED","response":"no"}}"# + "\n"

        func noNotify(_ events: [CompletionSourceEvent], _ label: String, file: StaticString = #filePath, line: UInt = #line) {
            var localGate = harnessGate()
            let localKey = antigravityHarnessKey(label)
            _ = localGate.apply(.mainRunStarted(turnKey: localKey))
            for event in events {
                let decision = localGate.apply(event.signal(turnKey: localKey))
                XCTAssertFalse(decision.shouldNotify, label, file: file, line: line)
            }
            XCTAssertTrue(localGate.notifiedTurnKeys.isEmpty, label, file: file, line: line)
            XCTAssertFalse(localGate.hasPendingWork, label, file: file, line: line)
        }

        var errorDecoder = AntigravityStreamDecoder()
        _ = errorDecoder.consume(Data((initLine + stepLine + errorLine).utf8))
        _ = errorDecoder.finish(exitCode: 0)
        let errorEvents = errorDecoder.drainCompletionEvents()
        XCTAssertEqual(errorEvents.last, .mainFailed)
        XCTAssertFalse(errorEvents.contains(.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)))
        noNotify(errorEvents, "error")

        var refusalDecoder = AntigravityStreamDecoder()
        _ = refusalDecoder.consume(Data((initLine + refusedLine).utf8))
        _ = refusalDecoder.finish(exitCode: 0)
        let refusalEvents = refusalDecoder.drainCompletionEvents()
        XCTAssertEqual(refusalEvents.last, .mainFailed)
        noNotify(refusalEvents, "refusal")

        var stepErrorDecoder = AntigravityStreamDecoder()
        let stepError = #"{"event":"step_update","step_update":{"state":"ERROR","step_type":"agent_response"}}"# + "\n"
        _ = stepErrorDecoder.consume(Data((initLine + stepError + successLine).utf8))
        _ = stepErrorDecoder.finish(exitCode: 0)
        let stepErrorEvents = stepErrorDecoder.drainCompletionEvents()
        XCTAssertEqual(stepErrorEvents.last, .mainFailed)
        noNotify(stepErrorEvents, "step-error")

        for code in [1, 2] {
            var nonZero = AntigravityStreamDecoder()
            _ = nonZero.consume(Data((initLine + stepLine + successLine).utf8))
            _ = nonZero.finish(exitCode: code)
            let events = nonZero.drainCompletionEvents()
            XCTAssertEqual(events.last, .mainFailed)
            noNotify(events, "exit-\(code)")
        }

        var missing = AntigravityStreamDecoder()
        _ = missing.consume(Data((initLine + stepLine).utf8))
        _ = missing.finish(exitCode: 0)
        let missingEvents = missing.drainCompletionEvents()
        XCTAssertEqual(missingEvents.last, .mainFailed)
        noNotify(missingEvents, "missing")

        var cancelled = AntigravityStreamDecoder()
        _ = cancelled.consume(Data((initLine + stepLine + successLine).utf8))
        _ = cancelled.finish(exitCode: nil, cancelled: true)
        let cancelledEvents = cancelled.drainCompletionEvents()
        XCTAssertEqual(cancelledEvents.last, .mainCancelled)
        noNotify(cancelledEvents, "cancelled")
    }

    func testCompletionSignalsPlainTextFallbackEmptyAndExitZero() {
        let key = antigravityHarnessKey("plain-success")
        var gate = harnessGate()
        _ = gate.apply(.mainRunStarted(turnKey: key))

        var plain = AntigravityStreamDecoder()
        XCTAssertEqual(plain.consume(Data("Hola mundo\n".utf8)), [])
        XCTAssertEqual(plain.finish(exitCode: 0), [
            .textDelta("Hola mundo"),
            .result(text: "Hola mundo", sessionID: nil, isError: false)
        ])
        let plainEvents = plain.drainCompletionEvents()
        XCTAssertEqual(plainEvents, [.mainFinalCompleted(outcome: .completed, finalAnswerSettled: true)])
        XCTAssertFalse(plainEvents.contains(.mainRunStarted))
        let decision = plainEvents.reduce(Optional<CompletionNotificationDecision>.none) { _, event in
            gate.apply(event.signal(turnKey: key))
        }
        XCTAssertEqual(decision?.shouldNotify, true)
        XCTAssertEqual(gate.notifiedTurnKeys, [key])
        XCTAssertFalse(gate.hasPendingWork)

        func noNotify(_ events: [CompletionSourceEvent], _ label: String, file: StaticString = #filePath, line: UInt = #line) {
            var localGate = harnessGate()
            let localKey = antigravityHarnessKey(label)
            _ = localGate.apply(.mainRunStarted(turnKey: localKey))
            for event in events {
                let decision = localGate.apply(event.signal(turnKey: localKey))
                XCTAssertFalse(decision.shouldNotify, label, file: file, line: line)
            }
            XCTAssertTrue(localGate.notifiedTurnKeys.isEmpty, label, file: file, line: line)
            XCTAssertFalse(localGate.hasPendingWork, label, file: file, line: line)
        }

        var whitespace = AntigravityStreamDecoder()
        XCTAssertEqual(whitespace.consume(Data("  \n\t\n".utf8)), [])
        XCTAssertEqual(whitespace.finish(exitCode: 0), [.failed("empty-output")])
        let whitespaceEvents = whitespace.drainCompletionEvents()
        XCTAssertEqual(whitespaceEvents, [.mainFailed])
        noNotify(whitespaceEvents, "empty")

        var empty = AntigravityStreamDecoder()
        XCTAssertEqual(empty.finish(exitCode: 0), [.failed("empty-output")])
        let emptyEvents = empty.drainCompletionEvents()
        XCTAssertEqual(emptyEvents, [.mainFailed])
        noNotify(emptyEvents, "no-output")

        var nonZero = AntigravityStreamDecoder()
        XCTAssertEqual(nonZero.consume(Data("Hola\n".utf8)), [])
        XCTAssertEqual(nonZero.finish(exitCode: 2), [.failed("exit(2)")])
        let nonZeroEvents = nonZero.drainCompletionEvents()
        XCTAssertEqual(nonZeroEvents, [.mainFailed])
        noNotify(nonZeroEvents, "plain-nonzero")

        var cancelled = AntigravityStreamDecoder()
        XCTAssertEqual(cancelled.consume(Data("Hola\n".utf8)), [])
        XCTAssertEqual(cancelled.finish(exitCode: nil, cancelled: true), [.failed("cancelled")])
        let cancelledEvents = cancelled.drainCompletionEvents()
        XCTAssertEqual(cancelledEvents, [.mainCancelled])
        noNotify(cancelledEvents, "plain-cancel")

        var malformed = AntigravityStreamDecoder()
        XCTAssertEqual(malformed.consume(Data("{\"event\":\"bad\"\n".utf8)), [])
        XCTAssertEqual(malformed.finish(exitCode: 0), [.failed("malformed")])
        let malformedEvents = malformed.drainCompletionEvents()
        XCTAssertEqual(malformedEvents, [.mainFailed])
        noNotify(malformedEvents, "malformed")

        var unknownOnly = AntigravityStreamDecoder()
        XCTAssertEqual(unknownOnly.consume(Data(#"{"event":"mystery"}"#.utf8)), [])
        XCTAssertEqual(unknownOnly.finish(exitCode: 0), [.failed("missing-result")])
        let unknownEvents = unknownOnly.drainCompletionEvents()
        XCTAssertEqual(unknownEvents, [.mainFailed])
        noNotify(unknownEvents, "unknown")
    }

}
