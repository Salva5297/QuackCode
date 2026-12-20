import XCTest
@testable import QuackCodeCore

final class EventStreamBackoffTests: XCTestCase {
    func testFirstRetryWaitsTwoSecondsAndGrowsToTen() {
        XCTAssertEqual(EventStreamBackoff.delay(forAttempt: 1), 2)
        XCTAssertEqual(EventStreamBackoff.delay(forAttempt: 2), 4)
        XCTAssertEqual(EventStreamBackoff.delay(forAttempt: 3), 8)
        XCTAssertEqual(EventStreamBackoff.delay(forAttempt: 4), 10)
        XCTAssertEqual(EventStreamBackoff.delay(forAttempt: 20), 10)
    }

    func testConnectionThatClosesAtOnceKeepsGrowingTheBackoff() {
        XCTAssertEqual(
            EventStreamBackoff.nextAttempt(attempt: 0, connectedFor: 0.1),
            1
        )
        XCTAssertEqual(
            EventStreamBackoff.nextAttempt(attempt: 1, connectedFor: 0.1),
            2
        )
        XCTAssertEqual(
            EventStreamBackoff.nextAttempt(attempt: 2, connectedFor: 29.9),
            3
        )
        XCTAssertEqual(
            EventStreamBackoff.nextAttempt(attempt: 0, connectedFor: nil),
            1
        )
    }

    func testHealthyConnectionResetsTheBackoff() {
        XCTAssertEqual(
            EventStreamBackoff.nextAttempt(attempt: 5, connectedFor: 30),
            1
        )
        XCTAssertEqual(
            EventStreamBackoff.nextAttempt(attempt: 5, connectedFor: 120),
            1
        )
    }
}
