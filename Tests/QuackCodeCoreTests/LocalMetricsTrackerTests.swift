import XCTest
@testable import QuackCodeCore

final class LocalMetricsTrackerTests: XCTestCase {
    func testFirstTokenLatencyElapsedAndUsageOnly() {
        var tracker = LocalMetricsTracker()
        let start = Date(timeIntervalSince1970: 1_000)
        tracker.start(at: start)
        tracker.recordDelta(at: start.addingTimeInterval(0.41))
        tracker.finish(at: start.addingTimeInterval(3.4), reason: "stop", failed: false)
        XCTAssertEqual(tracker.metrics.firstTokenSeconds ?? -1, 0.41, accuracy: 0.0001)
        XCTAssertEqual(tracker.metrics.elapsedSeconds ?? -1, 3.4, accuracy: 0.0001)
        XCTAssertEqual(tracker.metrics.finishReason, "stop")
        XCTAssertFalse(tracker.metrics.failed)

        var usageOnly = LocalMetricsTracker()
        usageOnly.start(at: start)
        usageOnly.recordUsage(promptTokens: 100, completionTokens: 20, totalTokens: nil)
        usageOnly.finish(at: start.addingTimeInterval(2), reason: "stop", failed: false)
        XCTAssertEqual(usageOnly.metrics.promptTokens, 100)
        XCTAssertEqual(usageOnly.metrics.completionTokens, 20)
        XCTAssertNil(usageOnly.metrics.totalTokens)
        XCTAssertNil(usageOnly.metrics.firstTokenAt)
        XCTAssertNil(usageOnly.metrics.generationTokensPerSecond)
        XCTAssertNil(usageOnly.metrics.promptTokensPerSecond)
        XCTAssertEqual(usageOnly.metrics.elapsedSeconds ?? -1, 2, accuracy: 0.0001)
    }

    func testServerTimingsOverrideAndFillCounts() {
        var tracker = LocalMetricsTracker()
        tracker.start(at: Date(timeIntervalSince1970: 0))
        let timings = LocalServerTimings(
            promptTokens: 120,
            promptPerSecond: 50,
            predictedTokens: 24,
            predictedPerSecond: 28.4,
            promptMilliseconds: 10,
            predictedMilliseconds: 20
        )
        tracker.recordTimings(timings)
        XCTAssertEqual(tracker.metrics.promptTokens, 120)
        XCTAssertEqual(tracker.metrics.completionTokens, 24)
        XCTAssertEqual(tracker.metrics.promptTokensPerSecond, 50)
        XCTAssertEqual(tracker.metrics.generationTokensPerSecond, 28.4)

        tracker.recordUsage(promptTokens: 100, completionTokens: 20, totalTokens: 120)
        XCTAssertEqual(tracker.metrics.promptTokens, 100)
        XCTAssertEqual(tracker.metrics.completionTokens, 20)
        XCTAssertEqual(tracker.metrics.totalTokens, 120)
        XCTAssertEqual(tracker.metrics.generationTokensPerSecond, 28.4)
        XCTAssertEqual(tracker.metrics.promptTokensPerSecond, 50)
    }

    func testClientEstimateFormula() {
        var tracker = LocalMetricsTracker()
        let start = Date(timeIntervalSince1970: 0)
        tracker.start(at: start)
        tracker.recordDelta(at: start.addingTimeInterval(0.41))
        tracker.recordUsage(promptTokens: 120, completionTokens: 58, totalTokens: 178)
        tracker.finish(at: start.addingTimeInterval(3.4), reason: "stop", failed: false)
        XCTAssertEqual(tracker.metrics.generationTokensPerSecond ?? 0, 58.0 / 2.99, accuracy: 0.0001)
        XCTAssertEqual(tracker.metrics.promptTokensPerSecond ?? 0, 120.0 / 0.41, accuracy: 0.0001)
    }

    func testNilRatesWithoutUsageFailedFinishAndCancel() {
        var tracker = LocalMetricsTracker()
        let start = Date(timeIntervalSince1970: 0)
        tracker.start(at: start)
        tracker.recordDelta(at: start.addingTimeInterval(0.2))
        tracker.finish(at: start.addingTimeInterval(1), reason: "stop", failed: true)
        XCTAssertNil(tracker.metrics.promptTokens)
        XCTAssertNil(tracker.metrics.completionTokens)
        XCTAssertNil(tracker.metrics.generationTokensPerSecond)
        XCTAssertNil(tracker.metrics.promptTokensPerSecond)
        XCTAssertTrue(tracker.metrics.failed)
        XCTAssertEqual(tracker.metrics.firstTokenSeconds ?? -1, 0.2, accuracy: 0.0001)

        var cancelled = LocalMetricsTracker()
        cancelled.start(at: start)
        cancelled.recordDelta(at: start.addingTimeInterval(0.2))
        cancelled.cancel(at: start.addingTimeInterval(0.5))
        XCTAssertEqual(cancelled.metrics.finishReason, "cancelled")
        XCTAssertFalse(cancelled.metrics.failed)
        XCTAssertEqual(cancelled.metrics.elapsedSeconds ?? -1, 0.5, accuracy: 0.0001)
    }
}
