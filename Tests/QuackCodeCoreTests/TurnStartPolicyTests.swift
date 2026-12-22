import XCTest
@testable import QuackCodeCore

final class TurnStartPolicyTests: XCTestCase {
    private func policy(
        status: ChatStatus = .idle,
        subagents: Bool = false,
        compacting: Bool = false,
        activity: Bool = false
    ) -> Bool {
        TurnStartPolicy.startsNewTurn(
            status: status,
            hasPendingSubagents: subagents,
            isCompacting: compacting,
            activityActive: activity
        )
    }

    func testEachActiveConditionPreventsANewTurnIndependently() {
        XCTAssertFalse(policy(status: .running))
        XCTAssertFalse(policy(status: .awaitingPermission))
        XCTAssertFalse(policy(subagents: true))
        XCTAssertFalse(policy(compacting: true))
        XCTAssertFalse(policy(activity: true))
    }

    func testCombinedActiveConditionsAlsoPreventANewTurn() {
        XCTAssertFalse(policy(
            status: .running,
            subagents: true,
            compacting: true,
            activity: true
        ))
        XCTAssertFalse(policy(status: .awaitingPermission, subagents: true))
        XCTAssertFalse(policy(subagents: true, compacting: true, activity: true))
        XCTAssertFalse(policy(status: .running, activity: true))
    }

    func testIdleUnknownAndFailedStartANewTurnWhenNothingElseIsActive() {
        XCTAssertTrue(policy(status: .idle))
        XCTAssertTrue(policy(status: .unknown))
        XCTAssertTrue(policy(status: .failed("boom")))
    }
}
