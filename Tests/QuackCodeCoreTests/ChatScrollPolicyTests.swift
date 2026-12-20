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
}
