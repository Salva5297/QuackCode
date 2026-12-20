import XCTest
@testable import QuackCodeCore

/// The `text/event-stream` parser: events end with an empty line, so the parser
/// has to keep those lines. `bytes.lines` dropped them and, with it, no event
/// was ever delivered to the app.
final class SSEParserTests: XCTestCase {
    private func parse(_ text: String, chunk: Int? = nil) -> [SSEMessage] {
        var parser = SSEParser()
        var messages: [SSEMessage] = []
        let bytes = Array(text.utf8)

        func feed(_ slice: ArraySlice<UInt8>) {
            for byte in slice {
                if let message = parser.consume(byte) {
                    messages.append(message)
                }
            }
        }

        if let chunk, chunk > 0 {
            var index = 0
            while index < bytes.count {
                let end = min(bytes.count, index + chunk)
                feed(bytes[index..<end])
                index = end
            }
        } else {
            feed(bytes[...])
        }

        if let last = parser.finish() {
            messages.append(last)
        }
        return messages
    }

    func testEventsAreDelimitedByBlankLines() {
        let messages = parse("""
        data: {"type":"session.text.delta","data":{"text":"hola"}}

        data: {"type":"session.idle"}

        """)

        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(
            messages.first?.data,
            #"{"type":"session.text.delta","data":{"text":"hola"}}"#
        )
        XCTAssertEqual(messages.last?.data, #"{"type":"session.idle"}"#)
    }

    func testEventsSurviveEveryChunkSize() {
        let text = """
        data: {"type":"session.text.delta","data":{"text":"uno"}}

        data: {"type":"session.text.delta","data":{"text":"dos"}}

        """

        for chunk in [1, 2, 3, 7, 16, 64] {
            let messages = parse(text, chunk: chunk)
            XCTAssertEqual(messages.count, 2, "con trozos de \(chunk) bytes")
            XCTAssertTrue(messages[0].data.contains("uno"))
            XCTAssertTrue(messages[1].data.contains("dos"))
        }
    }

    func testCRLFAndCarriageReturnLineEndings() {
        let crlf = parse("data: primero\r\n\r\ndata: segundo\r\n\r\n")
        XCTAssertEqual(crlf.map(\.data), ["primero", "segundo"])

        let cr = parse("data: primero\r\rdata: segundo\r\r")
        XCTAssertEqual(cr.map(\.data), ["primero", "segundo"])
    }

    func testCommentsFieldsAndMultilineData() {
        let messages = parse("""
        : keepalive
        event: session.text.delta
        id: 42
        retry: 1000
        data: uno
        data: dos

        """)

        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages.first?.event, "session.text.delta")
        XCTAssertEqual(messages.first?.data, "uno\ndos")
        XCTAssertEqual(messages.first?.id, "42")
    }

    func testUTF8CharacterSplitAcrossChunks() {
        let text = """
        data: {"type":"session.text.delta","data":{"text":"hola 👋, mundo"}}

        """

        let messages = parse(text, chunk: 1)
        XCTAssertEqual(messages.count, 1)
        XCTAssertTrue(messages.first?.data.contains("hola 👋, mundo") ?? false)
    }

    func testFinalEventWithoutBlankLineIsStillFlushed() {
        let messages = parse(#"data: {"type":"session.idle"}"#)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages.first?.data, #"{"type":"session.idle"}"#)
    }

    func testEventNameIsUsedWhenThePayloadHasNoType() {
        let message = SSEMessage(
            event: "session.text.delta",
            data: #"{"data":{"sessionID":"s","text":"hola"}}"#,
            id: nil
        )

        let event = ServerEvent(sse: message)
        XCTAssertEqual(event?.type, "session.text.delta")
        XCTAssertEqual(event?.sessionID, "s")
    }

    func testPayloadTypeWinsOverTheEventName() {
        let message = SSEMessage(
            event: "message",
            data: #"{"type":"session.idle","data":{"sessionID":"s"}}"#,
            id: nil
        )

        XCTAssertEqual(ServerEvent(sse: message)?.type, "session.idle")
        XCTAssertNil(ServerEvent(sse: SSEMessage(event: nil, data: "nada", id: nil)))
    }
}

final class LiveStreamTests: XCTestCase {
    private func apply(
        _ json: String,
        _ activity: inout AgentActivity,
        _ parts: inout [LivePart]
    ) {
        guard let event = ServerEvent(json: json) else {
            return XCTFail("evento inválido: \(json)")
        }
        AgentActivityReducer.apply(event, to: &activity, parts: &parts)
    }

    /// The message identifier arrives with the text deltas: it is kept so the
    /// live answer is drawn with the server message's id even before `/message`
    /// carries it.
    func testTextDeltaCapturesTheMessageID() {
        var activity = AgentActivity()
        var parts: [LivePart] = []

        apply(
            #"{"type":"session.text.delta","data":{"sessionID":"s","messageID":"m1","text":"hola"}}"#,
            &activity,
            &parts
        )

        XCTAssertEqual(activity.messageID, "m1")
        XCTAssertEqual(parts.first?.text, "hola")

        let merged = ChatOverlay.merge(
            [],
            live: parts,
            active: true,
            messageID: activity.messageID
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.id, "m1")
        XCTAssertEqual(merged.first?.answer, "hola")
    }

    func testExecutionStartedTakesTheMessageIDOfTheEvent() {
        var activity = AgentActivity()
        var parts: [LivePart] = []

        apply(
            #"{"type":"session.execution.started","data":{"sessionID":"s","messageID":"m2"}}"#,
            &activity,
            &parts
        )

        XCTAssertEqual(activity.messageID, "m2")
    }

    func testWorkingThreadStartsPollingAgain() {
        let working = ChatMessageParser.messages(from: [
            Fixture.json(#"{"id":"u","type":"user","text":"hazlo","time":{"created":1}}"#),
            Fixture.json("""
            {"id":"a","type":"assistant","time":{"created":2},"content":[
              {"id":"t1","type":"text","text":"voy"}
            ]}
            """)
        ])
        XCTAssertTrue(ChatRunState.isWorking(working))
        XCTAssertFalse(ChatRunState.isFinished(working))

        let finished = ChatMessageParser.messages(from: [
            Fixture.json(#"{"id":"u","type":"user","text":"hazlo","time":{"created":1}}"#),
            Fixture.json("""
            {"id":"a","type":"assistant","time":{"created":2,"completed":3},"content":[
              {"id":"t1","type":"text","text":"listo"}
            ]}
            """)
        ])
        XCTAssertFalse(ChatRunState.isWorking(finished))
        XCTAssertTrue(ChatRunState.isFinished(finished))

        XCTAssertFalse(ChatRunState.isWorking([]))
    }
}
