import XCTest
@testable import QuackCodeCore

final class ChatScrollPolicyTests: XCTestCase {
    func testStartsFollowingWithoutNewSteps() {
        let policy = ChatScrollPolicy()
        XCTAssertTrue(policy.followsLatest)
        XCTAssertFalse(policy.hasNewWhilePaused)
    }

    func testContentWhileFollowingDoesNotAnnounceNewSteps() {
        var policy = ChatScrollPolicy()
        policy.contentChanged()
        XCTAssertTrue(policy.followsLatest)
        XCTAssertFalse(policy.hasNewWhilePaused)
    }

    func testTouchingPausesAndNewContentShowsNewSteps() {
        var policy = ChatScrollPolicy()
        policy.userTouched()
        XCTAssertFalse(policy.followsLatest)

        policy.contentChanged()
        XCTAssertFalse(policy.followsLatest)
        XCTAssertTrue(policy.hasNewWhilePaused)

        // More pieces of the same answer keep the notice, without flicker.
        policy.contentChanged()
        XCTAssertTrue(policy.hasNewWhilePaused)
    }

    func testLettingGoAtTheEndFollowsAgain() {
        var policy = ChatScrollPolicy()
        policy.userTouched()
        policy.contentChanged()

        policy.userLetGo(atBottom: true)
        XCTAssertTrue(policy.followsLatest)
        XCTAssertFalse(policy.hasNewWhilePaused)
    }

    func testLettingGoFurtherUpStaysPaused() {
        var policy = ChatScrollPolicy()
        policy.userTouched()
        policy.contentChanged()

        policy.userLetGo(atBottom: false)
        XCTAssertFalse(policy.followsLatest)
        XCTAssertTrue(policy.hasNewWhilePaused)
    }

    func testResumeFollowsAgainAndClearsTheNotice() {
        var policy = ChatScrollPolicy()
        policy.userTouched()
        policy.contentChanged()

        policy.resume()
        XCTAssertTrue(policy.followsLatest)
        XCTAssertFalse(policy.hasNewWhilePaused)
    }

    func testSendingAPromptFollowsEvenWhenPaused() {
        var policy = ChatScrollPolicy()
        policy.userTouched()
        policy.contentChanged()

        policy.sentPrompt()
        XCTAssertTrue(policy.followsLatest)
        XCTAssertFalse(policy.hasNewWhilePaused)
    }

    func testScrollMemoryRestoresPointOnlyWhenAwayFromTheEnd() {
        var memory = ChatScrollMemory()
        XCTAssertTrue(memory.followsEnd)
        XCTAssertNil(memory.restorePointY)

        memory.remember(followsEnd: false, pointY: 320)
        XCTAssertEqual(memory.restorePointY, 320)

        memory.remember(followsEnd: true, pointY: 900)
        XCTAssertTrue(memory.followsEnd)
        XCTAssertNil(memory.restorePointY)
        XCTAssertEqual(memory.pointY, 900)
    }

    func testMetricsAtEndOfLongThreadAreAtBottom() {
        let metrics = ChatScrollMetrics(
            contentHeight: 1000,
            containerHeight: 500,
            contentOffsetY: 500,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 1000
        )
        XCTAssertTrue(metrics.isAtBottom)
        XCTAssertFalse(metrics.isPastBottom)
    }

    func testMetricsPastBottomWhenContentShrankUnderTheOffset() {
        // A step folded and the content went from 1000 to 300 pt while the
        // offset stayed 500 pt below the top.
        let metrics = ChatScrollMetrics(
            contentHeight: 300,
            containerHeight: 500,
            contentOffsetY: 500,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 1000
        )
        XCTAssertTrue(metrics.isPastBottom)
        XCTAssertTrue(metrics.isAtBottom)
    }

    func testMetricsPastBottomWhenLongThreadShrankButStillScrolls() {
        // Content is still taller than the viewport, but less tall than the
        // old maximum offset.
        let metrics = ChatScrollMetrics(
            contentHeight: 800,
            containerHeight: 500,
            contentOffsetY: 700,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 1200
        )
        XCTAssertTrue(metrics.isPastBottom)
        XCTAssertTrue(metrics.isAtBottom)
    }

    func testMetricsWithSafeAreaInsetsAtRestAreNotPastBottom() {
        // A short thread under the navigation bar and above the composer:
        // the scroll view sits at its top inset, not between the content and
        // the top of the container.
        let metrics = ChatScrollMetrics(
            contentHeight: 366.67,
            containerHeight: 403.67,
            contentOffsetY: -37,
            topInset: 37,
            bottomInset: 136,
            visibleMaxY: 576.67
        )
        XCTAssertFalse(metrics.isPastBottom)
        XCTAssertTrue(metrics.isAtBottom)
    }

    func testMetricsShortThreadSittingAtItsEndIsAtBottom() {
        // With bottom alignment the visible rectangle can be taller than a
        // short thread; that is still the end, not an empty viewport.
        let metrics = ChatScrollMetrics(
            contentHeight: 200,
            containerHeight: 500,
            contentOffsetY: -300,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 200
        )
        XCTAssertTrue(metrics.isAtBottom)
        XCTAssertFalse(metrics.isPastBottom)
    }

    func testMetricsShortThreadScrolledPastItsEndIsPastBottom() {
        // Overscroll at the end counts as being at the end for letting go,
        // while isPastBottom flags the empty viewport to repair.
        let metrics = ChatScrollMetrics(
            contentHeight: 200,
            containerHeight: 500,
            contentOffsetY: 100,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 600
        )
        XCTAssertTrue(metrics.isPastBottom)
        XCTAssertTrue(metrics.isAtBottom)
    }

    func testMetricsDetectContentAndContainerSizeChanges() {
        let base = ChatScrollMetrics(
            contentHeight: 1000,
            containerHeight: 500,
            contentOffsetY: 500,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 1000
        )
        let moved = ChatScrollMetrics(
            contentHeight: 1000,
            containerHeight: 500,
            contentOffsetY: 400,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 900
        )
        let rotated = ChatScrollMetrics(
            contentHeight: 1400,
            containerHeight: 300,
            contentOffsetY: 500,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 800
        )

        XCTAssertFalse(base.changedSize(from: moved))
        XCTAssertTrue(base.changedSize(from: rotated))
    }

    func testMetricsDetectWidthChangesFromRotation() {
        let portrait = ChatScrollMetrics(
            contentHeight: 1000,
            containerHeight: 500,
            contentOffsetY: 200,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 700,
            containerWidth: 390
        )
        let landscape = ChatScrollMetrics(
            contentHeight: 700,
            containerHeight: 390,
            contentOffsetY: 200,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 590,
            containerWidth: 844
        )
        let moved = ChatScrollMetrics(
            contentHeight: 1000,
            containerHeight: 500,
            contentOffsetY: 300,
            topInset: 0,
            bottomInset: 0,
            visibleMaxY: 800,
            containerWidth: 390
        )

        XCTAssertTrue(portrait.changedWidth(from: landscape))
        XCTAssertTrue(landscape.changedWidth(from: portrait))
        XCTAssertFalse(portrait.changedWidth(from: moved))
    }
}
