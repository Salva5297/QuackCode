import Foundation
import XCTest
@testable import QuackCodeCore

final class CommandOutputFramerTests: XCTestCase {
    private let nonce = "0123456789abcdef"

    private func marker(_ code: Int, nonce: String? = nil) -> String {
        "__QC_DONE_\(nonce ?? self.nonce) \(code)\n"
    }

    // MARK: - 1. Payload, trimming and exit codes

    func testFramePayloadAndExitCodes() {
        var framer = CommandOutputFramer(nonce: nonce)
        let events = framer.consume(Data(("hello\nworld\n" + marker(0)).utf8))
        XCTAssertEqual(
            events,
            [.output(Data("hello\nworld".utf8)), .exited(0)]
        )
        XCTAssertEqual(framer.payload, Data("hello\nworld".utf8))
        XCTAssertEqual(framer.exitCode, 0)
        XCTAssertNil(framer.finish())
        XCTAssertTrue(framer.isFinished)

        for code in [0, 1, 127] {
            var one = CommandOutputFramer(nonce: nonce)
            XCTAssertEqual(
                one.consume(Data(("hi\n" + marker(code)).utf8)),
                [.output(Data("hi".utf8)), .exited(code)]
            )
            XCTAssertEqual(one.exitCode, code)
            XCTAssertNil(one.finish())
        }

        var empty = CommandOutputFramer(nonce: nonce)
        XCTAssertEqual(empty.consume(Data(marker(0).utf8)), [.exited(0)])
        XCTAssertTrue(empty.payload.isEmpty)
        XCTAssertEqual(empty.exitCode, 0)
        XCTAssertNil(empty.finish())

        var crlf = CommandOutputFramer(nonce: nonce)
        let crlfInput = "hello\r\n__QC_DONE_\(nonce) 0\r\n"
        XCTAssertEqual(
            crlf.consume(Data(crlfInput.utf8)),
            [.output(Data("hello".utf8)), .exited(0)]
        )
        XCTAssertEqual(crlf.payload, Data("hello".utf8))
    }

    // MARK: - 2. Byte-by-byte and split chunks

    func testByteByByteAndSplitChunks() {
        let combined = "abc\ndef\n" + marker(0)
        var framer = CommandOutputFramer(nonce: nonce)
        var events: [CommandFrameEvent] = []
        let bytes = Array(combined.utf8)
        for (index, byte) in bytes.enumerated() {
            let chunkEvents = framer.consume(Data([byte]))
            if index < bytes.count - 1 {
                XCTAssertTrue(chunkEvents.isEmpty, "Early event at byte \(index)")
            }
            events.append(contentsOf: chunkEvents)
        }
        XCTAssertEqual(
            events,
            [.output(Data("abc\ndef".utf8)), .exited(0)]
        )
        XCTAssertNil(framer.finish())

        var split = CommandOutputFramer(nonce: nonce)
        let text = "line\n" + marker(0)
        let data = Data(text.utf8)
        let first = data.prefix(10)
        let second = data.dropFirst(10).prefix(12)
        let third = data.dropFirst(22)
        XCTAssertTrue(split.consume(Data(first)).isEmpty)
        XCTAssertTrue(split.consume(Data(second)).isEmpty)
        XCTAssertEqual(
            split.consume(Data(third)),
            [.output(Data("line".utf8)), .exited(0)]
        )
        XCTAssertTrue(split.consume(Data("tail".utf8)).isEmpty)
    }

    // MARK: - 3. Malformed markers and EOF

    func testWrongNonceOrMalformedMarkerIsPayload() {
        let payload = "a\n"
            + "__QC_DONE_ffffffffffffffff 0\n"
            + "__QC_DONE_\(nonce) extra\n"
            + "__QC_DONE_\(nonce) x\n"
            + "b\n"
        let input = payload + marker(0)
        var framer = CommandOutputFramer(nonce: nonce)
        let events = framer.consume(Data(input.utf8))
        let expectedPayload = "a\n"
            + "__QC_DONE_ffffffffffffffff 0\n"
            + "__QC_DONE_\(nonce) extra\n"
            + "__QC_DONE_\(nonce) x\n"
            + "b"
        XCTAssertEqual(
            events,
            [.output(Data(expectedPayload.utf8)), .exited(0)]
        )
        XCTAssertNil(framer.finish())

        var unterminated = CommandOutputFramer(nonce: nonce)
        let unterminatedInput = "payload\n__QC_DONE_\(nonce) 0"
        XCTAssertTrue(unterminated.consume(Data(unterminatedInput.utf8)).isEmpty)
        XCTAssertEqual(unterminated.finish(), .missingSentinel)
        XCTAssertTrue(unterminated.payload.isEmpty)
        XCTAssertNil(unterminated.exitCode)
        XCTAssertFalse(unterminated.isFinished)
    }

    // MARK: - 4. Missing sentinel / finish

    func testMissingSentinelAndFinish() {
        var framer = CommandOutputFramer(nonce: nonce)
        XCTAssertTrue(framer.consume(Data("hello\n".utf8)).isEmpty)
        XCTAssertEqual(framer.finish(), .missingSentinel)
        XCTAssertNil(framer.exitCode)
        XCTAssertTrue(framer.payload.isEmpty)
        XCTAssertFalse(framer.isFinished)

        var finished = CommandOutputFramer(nonce: nonce)
        XCTAssertEqual(finished.consume(Data(marker(0).utf8)), [.exited(0)])
        XCTAssertNil(finished.finish())
        XCTAssertNil(finished.finish())
        XCTAssertTrue(finished.isFinished)
        XCTAssertEqual(finished.exitCode, 0)
    }

    // MARK: - 5. Truncation cap

    func testTruncationCap() {
        var buffered = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8)
        let overBuffer = String(
            repeating: "a",
            count: 8 + CommandOutputFramer.markerReserveBytes + 1
        )
        XCTAssertTrue(buffered.consume(Data(overBuffer.utf8)).isEmpty)
        XCTAssertEqual(buffered.finish(), .truncated)
        XCTAssertTrue(buffered.consume(Data(marker(0).utf8)).isEmpty)
        XCTAssertEqual(buffered.finish(), .truncated)
        XCTAssertFalse(buffered.isFinished)

        var markerOverCap = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8)
        let overPayload = "123456789\n" + marker(0)
        XCTAssertTrue(markerOverCap.consume(Data(overPayload.utf8)).isEmpty)
        XCTAssertEqual(markerOverCap.finish(), .truncated)
        XCTAssertNil(markerOverCap.exitCode)
        XCTAssertTrue(markerOverCap.payload.isEmpty)

        var exact = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8)
        let exactPayload = "12345678\n" + marker(0)
        XCTAssertEqual(
            exact.consume(Data(exactPayload.utf8)),
            [.output(Data("12345678".utf8)), .exited(0)]
        )
        XCTAssertNil(exact.finish())
    }

    // MARK: - 6. Nonce and defaults

    func testNonceFormatAndDefaults() {
        XCTAssertEqual(CommandOutputFramer.maxPayloadBytes, 4 * 1024 * 1024)
        XCTAssertEqual(CommandOutputFramer.markerReserveBytes, 64)

        let allowed = Set("0123456789abcdef")
        for _ in 0..<5 {
            let value = CommandOutputFramer.makeNonce()
            XCTAssertEqual(value.count, 16)
            XCTAssertTrue(value.allSatisfy { allowed.contains($0) }, "Bad nonce \(value)")
        }

        var custom = CommandOutputFramer(nonce: "customnonce")
        XCTAssertEqual(
            custom.consume(Data("x\n__QC_DONE_customnonce 7\n".utf8)),
            [.output(Data("x".utf8)), .exited(7)]
        )
        XCTAssertNil(custom.finish())
        XCTAssertEqual(custom.exitCode, 7)
    }

    // MARK: - 7. Streaming mode

    func testStreamingModeEmitsLinesBeforeSentinelAndTruncates() {
        var streaming = CommandOutputFramer(nonce: nonce, streaming: true)
        let firstEvents = streaming.consume(Data("one\ntwo\n".utf8))
        XCTAssertEqual(
            firstEvents,
            [.output(Data("one\n".utf8)), .output(Data("two\n".utf8))]
        )
        XCTAssertFalse(streaming.isFinished)
        let endEvents = streaming.consume(Data("__QC_DONE_\(nonce) 0\nextra\n".utf8))
        XCTAssertEqual(endEvents, [.exited(0)])
        XCTAssertTrue(streaming.isFinished)
        XCTAssertNil(streaming.finish())
        XCTAssertEqual(streaming.payload, Data("one\ntwo\n".utf8))

        var overLine = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8, streaming: true)
        XCTAssertEqual(overLine.consume(Data("123456789\n".utf8)), [])
        XCTAssertTrue(overLine.isTruncated)
        XCTAssertFalse(overLine.isFinished)
        XCTAssertEqual(overLine.consume(Data("__QC_DONE_\(nonce) 0\n".utf8)), [])
        XCTAssertEqual(overLine.finish(), .truncated)
        XCTAssertTrue(overLine.payload.isEmpty)

        var withinCap = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8, streaming: true)
        XCTAssertEqual(
            withinCap.consume(Data("1234567\n".utf8)),
            [.output(Data("1234567\n".utf8))]
        )
        XCTAssertEqual(withinCap.consume(Data("__QC_DONE_\(nonce) 0\n".utf8)), [.exited(0)])
        XCTAssertNil(withinCap.finish())
        XCTAssertEqual(withinCap.payload.count, 8)

        var pendingOver = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8, streaming: true)
        XCTAssertEqual(pendingOver.consume(Data(String(repeating: "a", count: 73).utf8)), [])
        XCTAssertTrue(pendingOver.isTruncated)
        XCTAssertEqual(pendingOver.finish(), .truncated)
        XCTAssertTrue(pendingOver.payload.isEmpty)

        var perConsume = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 8, streaming: true)
        XCTAssertEqual(
            perConsume.consume(Data("1234\n".utf8)),
            [.output(Data("1234\n".utf8))]
        )
        XCTAssertEqual(perConsume.consume(Data("5678\n".utf8)), [])
        XCTAssertTrue(perConsume.isTruncated)
        XCTAssertEqual(perConsume.consume(Data("__QC_DONE_\(nonce) 0\n".utf8)), [])
        XCTAssertEqual(perConsume.finish(), .truncated)
        XCTAssertLessThanOrEqual(perConsume.payload.count, 8)
        XCTAssertEqual(perConsume.payload, Data("1234\n".utf8))
    }

    func testStreamingModeHandlesSplitLinesCRLFAndMissingSentinel() {
        let text = "abc\n__QC_DONE_\(nonce) 3\n"
        var byteByByte = CommandOutputFramer(nonce: nonce, streaming: true)
        var collected: [CommandFrameEvent] = []
        let bytes = Array(text.utf8)
        for (index, byte) in bytes.enumerated() {
            let events = byteByByte.consume(Data([byte]))
            if index < bytes.count - 1 {
                for event in events {
                    if case .exited = event {
                        XCTFail("Sentinel emitted before its newline")
                    }
                }
            }
            collected.append(contentsOf: events)
        }
        XCTAssertEqual(collected, [.output(Data("abc\n".utf8)), .exited(3)])
        XCTAssertTrue(byteByByte.isFinished)
        XCTAssertNil(byteByByte.finish())
        XCTAssertEqual(byteByByte.consume(Data("later\n".utf8)), [])

        var crlf = CommandOutputFramer(nonce: nonce, streaming: true)
        XCTAssertEqual(
            crlf.consume(Data("hi\r\n__QC_DONE_\(nonce) 0\r\n".utf8)),
            [.output(Data("hi\r\n".utf8)), .exited(0)]
        )
        XCTAssertEqual(crlf.payload, Data("hi\r\n".utf8))
        XCTAssertNil(crlf.finish())

        var missing = CommandOutputFramer(nonce: nonce, streaming: true)
        XCTAssertEqual(missing.consume(Data("abc".utf8)), [])
        XCTAssertEqual(missing.finish(), .missingSentinel)
        XCTAssertTrue(missing.payload.isEmpty)
        XCTAssertEqual(missing.consume(Data("x\n".utf8)), [])
    }
}
