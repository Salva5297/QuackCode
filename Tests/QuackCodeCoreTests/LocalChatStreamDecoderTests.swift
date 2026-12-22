import XCTest
@testable import QuackCodeCore

final class LocalChatStreamDecoderTests: XCTestCase {
    private func feedByteByByte(_ text: String) -> [LocalStreamEvent] {
        var decoder = LocalChatStreamDecoder()
        var events: [LocalStreamEvent] = []
        for byte in text.utf8 {
            events += decoder.consume(Data([byte]))
        }
        events += decoder.finish()
        return events
    }

    func testByteByByteFeedAcrossUTF8SplitsCRLFCommentsAndEventLines() {
        let sse = """
        : keepalive
        event: message
        data: {"choices":[{"index":0,"delta":{"content":"hola 👋"},"finish_reason":null}]}\r

        data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\r

        data: {"choices":[{"delta":{"content":"dos"}}]}\r

        data: [DONE]
        """
        let events = feedByteByByte(sse)
        XCTAssertEqual(events, [
            .delta("hola 👋"),
            .finish(reason: "stop"),
            .delta("dos"),
            .done
        ])
    }

    func testMultipleEventsInOneChunk() {
        let sse = """
        data: {"choices":[{"delta":{"content":"uno"}}]}

        data: {"choices":[{"delta":{"content":"dos"}}]}

        """
        var decoder = LocalChatStreamDecoder()
        let events = decoder.consume(Data(sse.utf8)) + decoder.finish()
        XCTAssertEqual(events, [.delta("uno"), .delta("dos")])
    }

    func testReasoningFieldsAndLlamaTimings() {
        let sse = """
        data: {"choices":[{"delta":{"reasoning":"pienso"}}]}

        data: {"choices":[{"delta":{"reasoning_content":" más"}}]}

        data: {"choices":[{"delta":{"content":"respuesta"}}]}

        data: {"timings":{"prompt_n":120,"prompt_per_second":315.8,"predicted_n":24,"predicted_per_second":28.4,"prompt_ms":380,"predicted_ms":845}}

        """
        var decoder = LocalChatStreamDecoder()
        let events = decoder.consume(Data(sse.utf8)) + decoder.finish()
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(events[0], .reasoningDelta("pienso"))
        XCTAssertEqual(events[1], .reasoningDelta(" más"))
        XCTAssertEqual(events[2], .delta("respuesta"))
        guard case .timings(let timings) = events[3] else {
            return XCTFail("Faltan timings")
        }
        XCTAssertEqual(timings.promptTokens, 120)
        XCTAssertEqual(timings.promptPerSecond, 315.8)
        XCTAssertEqual(timings.predictedTokens, 24)
        XCTAssertEqual(timings.predictedPerSecond, 28.4)
        XCTAssertEqual(timings.promptMilliseconds, 380)
        XCTAssertEqual(timings.predictedMilliseconds, 845)
    }

    func testDoneAndErrorObjects() {
        XCTAssertEqual(LocalChatStreamDecoder.decode(jsonData: Data("[DONE]".utf8)), [.done])
        XCTAssertEqual(
            LocalChatStreamDecoder.decode(jsonData: Data(#"{"error":{"message":"oom"}}"#.utf8)),
            [.error("oom")]
        )
        XCTAssertEqual(
            LocalChatStreamDecoder.decode(jsonData: Data(#"{"error":"boom"}"#.utf8)),
            [.error("boom")]
        )
        XCTAssertEqual(
            LocalChatStreamDecoder.decode(jsonData: Data(#"{"choices":[{"delta":{"content":"hola"}}]}"#.utf8)),
            [.delta("hola")]
        )
    }

    func testNonStreamJSONCompletionAndEmptyStream() {
        let body = Data("""
        {"choices":[{"message":{"content":"listo"},"finish_reason":"stop"}],"usage":{"prompt_tokens":10,"completion_tokens":5}}
        """.utf8)
        let events = LocalChatStreamDecoder.decode(jsonData: body)
        XCTAssertEqual(events, [.delta("listo"), .finish(reason: "stop"), .usage(promptTokens: 10, completionTokens: 5, totalTokens: nil)])
        XCTAssertEqual(LocalChatStreamDecoder.decode(jsonData: Data()), [])
        XCTAssertEqual(LocalChatStreamDecoder.decode(jsonData: Data("not json".utf8)), [])

        let sseText = Data("data: {\"choices\":[{\"delta\":{\"content\":\"hola\"}}]}\n\n".utf8)
        XCTAssertEqual(LocalChatStreamDecoder.decode(jsonData: sseText), [.delta("hola")])
    }

    func testNullFinishReasonDoesNotEmitFinish() {
        let sse = """
        data: {"choices":[{"delta":{"content":"a"},"finish_reason":null}]}

        data: {"choices":[{"delta":{"content":"b"},"finish_reason":null}]}

        data: {"choices":[{"delta":{},"finish_reason":"stop"}],"timings":{"predicted_n":2,"predicted_per_second":10}}

        data: {"choices":[],"usage":{"prompt_tokens":4,"completion_tokens":2,"total_tokens":6}}

        data: [DONE]

        """
        var decoder = LocalChatStreamDecoder()
        let events = decoder.consume(Data(sse.utf8)) + decoder.finish()
        let kinds = events.map { event -> String in
            switch event {
            case .delta: return "delta"
            case .finish: return "finish"
            case .timings: return "timings"
            case .usage: return "usage"
            case .done: return "done"
            default: return "other"
            }
        }
        XCTAssertEqual(kinds, ["delta", "delta", "finish", "timings", "usage", "done"])
        XCTAssertEqual(events.filter { if case .finish = $0 { return true } else { return false } }.count, 1)
    }
}
