import XCTest
@testable import QuackCodeCore

final class TurnActivityPlanTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func card(
        _ session: String,
        at offset: TimeInterval = 0,
        finished: Bool = false,
        active: Bool = true
    ) -> TurnActivityCard {
        TurnActivityCard(
            sessionID: session,
            startedAt: start.addingTimeInterval(offset),
            finished: finished,
            active: active
        )
    }

    func testUpsertKeepsOneCardAndEndsEveryOther() {
        let cards = [
            card("a", at: 1),
            card("b", at: 2),
            card("a", at: 0, finished: true)
        ]
        let plan = TurnActivityPlan.upsert(cards: cards, sessionID: "b")

        XCTAssertEqual(plan.keep, 1)
        XCTAssertEqual(plan.end, [0, 2])
        XCTAssertEqual(Set(cards.indices).subtracting(plan.end), [1])
    }

    func testUpsertReusesTheSessionsCardAndEndsDuplicates() {
        let cards = [
            card("b", at: 0),
            card("a", at: 1),
            card("b", at: 2)
        ]
        let plan = TurnActivityPlan.upsert(cards: cards, sessionID: "b")

        XCTAssertEqual(plan.keep, 0)
        XCTAssertEqual(plan.end, [1, 2])
        XCTAssertEqual(plan.end.count, 2, "only one process stays on the island")
    }

    func testUpsertWithoutAMatchingCardEndsAllBeforeRequestingNew() {
        let cards = [card("a"), card("b", finished: true)]
        let plan = TurnActivityPlan.upsert(cards: cards, sessionID: "c")

        XCTAssertNil(plan.keep)
        XCTAssertEqual(plan.end, [0, 1])
    }

    func testFinishKeepsTheSessionsCardOrNoneWhenAlreadySwiped() {
        let cards = [card("a", finished: true), card("b", at: 1)]
        let plan = TurnActivityPlan.finish(cards: cards, sessionID: "b")

        XCTAssertEqual(plan.keep, 1)
        XCTAssertEqual(plan.end, [0])

        let swiped = TurnActivityPlan.finish(cards: [card("a")], sessionID: "b")
        XCTAssertNil(swiped.keep, "a swiped card is not created again")
        XCTAssertEqual(swiped.end, [0])
    }

    func testReviewedTurnEndsItsSessionCard() {
        let cards = [card("a"), card("b"), card("a", finished: true)]
        let end = TurnActivityPlan.endSession(cards: cards, sessionID: "a")

        XCTAssertEqual(end, [0, 2])
    }

    func testDismissFinishedEndsReviewedCardsAndKeepsNewestRunning() {
        let cards = [
            card("a", finished: true),
            card("b", at: 0),
            card("b", at: 1),
            card("c", finished: true)
        ]
        let plan = TurnActivityPlan.dismissFinished(cards: cards, sessionID: nil)

        XCTAssertEqual(Set(plan.end), [0, 1, 3])
        XCTAssertEqual(Set(cards.indices).subtracting(plan.end), [2])
    }

    func testDismissFinishedForOneSessionLeavesOtherSessionsAlone() {
        let cards = [
            card("a", finished: true),
            card("b", finished: true),
            card("a", at: 1)
        ]
        let plan = TurnActivityPlan.dismissFinished(cards: cards, sessionID: "a")

        XCTAssertEqual(plan.end, [0], "only a's reviewed card is ended")
    }
}
