import XCTest
@testable import QuackCodeCore

final class LocalReadoutTests: XCTestCase {
    func testFullReadoutENAndES() {
        let start = Date(timeIntervalSince1970: 0)
        let metrics = LocalTurnMetrics(
            startedAt: start,
            firstTokenAt: start.addingTimeInterval(0.41),
            finishedAt: start.addingTimeInterval(3.4),
            promptTokens: 1150,
            completionTokens: 54,
            totalTokens: 1204,
            promptTokensPerSecond: 292.68,
            generationTokensPerSecond: 32.6,
            firstTokenSeconds: 0.41,
            elapsedSeconds: 3.4,
            finishReason: "stop",
            failed: false
        )
        let now = start.addingTimeInterval(99)
        withLanguage(.english) {
            let readout = LocalReadout.make(metrics: metrics, contextLength: 32768, now: now)
            XCTAssertEqual(readout.rate, "32.6 tok/s")
            XCTAssertEqual(readout.firstToken, "0.41 s")
            XCTAssertEqual(readout.prompt, "1150")
            XCTAssertEqual(readout.output, "54")
            XCTAssertEqual(readout.context, "1.2k / 32k")
            XCTAssertEqual(readout.elapsed, "3.4 s")
        }
        withLanguage(.spanish) {
            let readout = LocalReadout.make(metrics: metrics, contextLength: 32768, now: now)
            XCTAssertEqual(readout.rate, "32,6 tok/s")
            XCTAssertEqual(readout.firstToken, "0,41 s")
            XCTAssertEqual(readout.context, "1,2k / 32k")
            XCTAssertEqual(readout.elapsed, "3,4 s")
        }
    }

    func testMissingMetricsAndLiveElapsed() {
        let empty = LocalReadout.make(metrics: nil, contextLength: 32768, now: Date())
        XCTAssertNil(empty.rate)
        XCTAssertNil(empty.firstToken)
        XCTAssertNil(empty.prompt)
        XCTAssertNil(empty.output)
        XCTAssertNil(empty.context)
        XCTAssertNil(empty.elapsed)

        let start = Date(timeIntervalSince1970: 100)
        let live = LocalTurnMetrics(startedAt: start)
        withLanguage(.english) {
            let readout = LocalReadout.make(metrics: live, contextLength: nil, now: start.addingTimeInterval(1.2))
            XCTAssertEqual(readout.elapsed, "1.2 s")
            XCTAssertNil(readout.rate)
        }
    }

    func testContextWithoutLimitAndUsedOnly() {
        let start = Date(timeIntervalSince1970: 0)
        let metrics = LocalTurnMetrics(
            startedAt: start,
            promptTokens: 120,
            completionTokens: 30,
            totalTokens: nil
        )
        let noLimit = LocalReadout.make(metrics: metrics, contextLength: nil, now: start)
        XCTAssertEqual(noLimit.context, "150")

        let totalOnly = LocalTurnMetrics(startedAt: start, totalTokens: 200)
        let withLimit = LocalReadout.make(metrics: totalOnly, contextLength: 8192, now: start)
        XCTAssertEqual(withLimit.context, "200 / 8k")
    }

    func testLoadedSampleMetricsRenderValues() {
        let conversation = DemoLocalFixtures.sampleConversation()
        let metrics = conversation.messages.last?.metrics
        withLanguage(.english) {
            let readout = LocalReadout.make(metrics: metrics, contextLength: 32768, now: Date())
            XCTAssertEqual(readout.rate, "28.4 tok/s")
            XCTAssertEqual(readout.firstToken, "0.38 s")
            XCTAssertEqual(readout.prompt, "120")
            XCTAssertEqual(readout.output, "24")
            XCTAssertEqual(readout.context, "144 / 32k")
            XCTAssertEqual(readout.elapsed, "1.2 s")
        }
    }

    func testContextDetailFormatting() {
        XCTAssertEqual(LocalFormat.contextDetail(32768), "32768 (32k)")
        XCTAssertEqual(LocalFormat.contextDetail(512), "512")
        XCTAssertEqual(LocalFormat.contextDetail(nil), "—")
        XCTAssertEqual(LocalFormat.contextDetail(0), "—")
    }
}
