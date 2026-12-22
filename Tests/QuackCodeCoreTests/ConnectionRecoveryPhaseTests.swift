import Foundation
import XCTest
@testable import QuackCodeCore

final class ConnectionRecoveryPhaseTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1000)

    private func requireEquatable<T: Equatable>(_ value: T) {
        XCTAssertEqual(value, value)
    }

    private func requireSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    func testInitialState() {
        let recovery = ConnectionRecovery()
        requireEquatable(recovery)
        requireSendable(recovery)

        XCTAssertEqual(recovery.phase, .active)
        XCTAssertEqual(recovery.health, .connected)
        XCTAssertEqual(recovery.attempts, 0)
        XCTAssertNil(recovery.failingSince)
        XCTAssertNil(recovery.suppressUntil)
        XCTAssertFalse(recovery.graceActive)
        XCTAssertFalse(recovery.awaitingResync)
        XCTAssertFalse(recovery.suppresses(at: t0))

        let background = ConnectionRecovery(phase: .background)
        XCTAssertEqual(background.phase, .background)
        XCTAssertEqual(background.health, .connected)
        XCTAssertEqual(background.attempts, 0)
        XCTAssertNil(background.failingSince)
        XCTAssertNil(background.suppressUntil)
        XCTAssertFalse(background.graceActive)
        XCTAssertFalse(background.awaitingResync)
        XCTAssertTrue(background.suppresses(at: t0))
    }

    func testInactiveSetsWindowAndStaysQuiet() {
        var recovery = ConnectionRecovery()
        let actions = recovery.setPhase(.inactive, at: t0)

        XCTAssertEqual(actions, [.stayQuiet])
        XCTAssertEqual(recovery.phase, .inactive)
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(8))
        XCTAssertFalse(recovery.graceActive)
        XCTAssertEqual(recovery.health, .connected)
        XCTAssertTrue(recovery.suppresses(at: t0.addingTimeInterval(7.999)))
        XCTAssertTrue(recovery.suppresses(at: t0.addingTimeInterval(8)))
        XCTAssertTrue(recovery.suppresses(at: t0.addingTimeInterval(100)))

        let repeated = recovery.setPhase(.inactive, at: t0.addingTimeInterval(100))
        XCTAssertEqual(repeated, [.stayQuiet])
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(8))
    }

    func testActiveSuppressionWindowEndsExactlyAtEightSeconds() {
        var recovery = ConnectionRecovery()
        XCTAssertEqual(recovery.setPhase(.inactive, at: t0), [.stayQuiet])
        let actions = recovery.setPhase(.active, at: t0)

        XCTAssertEqual(actions, [.clearUserFacingError, .restartEventStream])
        XCTAssertEqual(recovery.phase, .active)
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(8))
        XCTAssertTrue(recovery.awaitingResync)
        XCTAssertFalse(recovery.graceActive)
        XCTAssertTrue(recovery.suppresses(at: t0.addingTimeInterval(7.999)))
        XCTAssertFalse(recovery.suppresses(at: t0.addingTimeInterval(8)))
        XCTAssertEqual(
            recovery.classification(of: .offline, at: t0.addingTimeInterval(7.999)),
            .expected
        )
        XCTAssertEqual(
            recovery.classification(of: .offline, at: t0.addingTimeInterval(8)),
            .transient
        )
    }

    func testBackgroundGraceAndRepeatBackground() {
        var recovery = ConnectionRecovery()
        let actions = recovery.setPhase(.background, at: t0)

        XCTAssertEqual(actions, [.beginBackgroundGrace, .scheduleBackgroundRefresh])
        XCTAssertEqual(recovery.phase, .background)
        XCTAssertTrue(recovery.graceActive)
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(8))

        let repeated = recovery.setPhase(.background, at: t0.addingTimeInterval(1))
        XCTAssertEqual(repeated, [.scheduleBackgroundRefresh])
        XCTAssertEqual(recovery.phase, .background)
        XCTAssertTrue(recovery.graceActive)
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(9))
    }

    func testActiveFromConnectedAfterBackgroundRestartsStream() {
        var recovery = ConnectionRecovery()
        _ = recovery.setPhase(.background, at: t0)

        let actions = recovery.setPhase(.active, at: t0.addingTimeInterval(2))
        XCTAssertEqual(actions, [.endBackgroundGrace, .clearUserFacingError, .restartEventStream])
        XCTAssertEqual(recovery.phase, .active)
        XCTAssertFalse(recovery.graceActive)
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(10))
        XCTAssertTrue(recovery.awaitingResync)
        XCTAssertEqual(recovery.health, .connected)

        let connected = recovery.streamConnected(at: t0.addingTimeInterval(3))
        XCTAssertEqual(connected, [.clearUserFacingError, .resyncAll])
        XCTAssertFalse(recovery.awaitingResync)
        XCTAssertEqual(recovery.health, .connected)
        XCTAssertEqual(
            recovery.streamConnected(at: t0.addingTimeInterval(4)),
            [.clearUserFacingError]
        )
    }

    func testActiveFromReconnectingResetsBudget() {
        var recovery = ConnectionRecovery()
        _ = recovery.connectionFailed(.offline, at: t0)
        _ = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(1))
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 2))
        _ = recovery.setPhase(.background, at: t0.addingTimeInterval(2))

        let actions = recovery.setPhase(.active, at: t0.addingTimeInterval(3))
        XCTAssertEqual(actions, [.endBackgroundGrace, .clearUserFacingError, .reconnectServer])
        XCTAssertEqual(recovery.phase, .active)
        XCTAssertEqual(recovery.attempts, 0)
        XCTAssertNil(recovery.failingSince)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 0))
        XCTAssertTrue(recovery.awaitingResync)
        XCTAssertFalse(recovery.graceActive)
    }

    func testActiveFromNeedsReconnectResetsBudgetAndHandlesNoGrace() {
        var unreachable = ConnectionRecovery()
        _ = unreachable.connectionFailed(.offline, at: t0)
        _ = unreachable.connectionFailed(.offline, at: t0.addingTimeInterval(1))
        _ = unreachable.connectionFailed(.offline, at: t0.addingTimeInterval(20))
        XCTAssertEqual(unreachable.health, .needsReconnect(.unreachable))
        _ = unreachable.setPhase(.background, at: t0.addingTimeInterval(21))
        let active = unreachable.setPhase(.active, at: t0.addingTimeInterval(22))
        XCTAssertEqual(active, [.endBackgroundGrace, .clearUserFacingError, .reconnectServer])
        XCTAssertEqual(unreachable.attempts, 0)
        XCTAssertNil(unreachable.failingSince)
        XCTAssertEqual(unreachable.health, .reconnecting(attempt: 0))
        XCTAssertTrue(unreachable.awaitingResync)

        var rejected = ConnectionRecovery()
        _ = rejected.connectionFailed(.rejected(404), at: t0)
        XCTAssertEqual(rejected.health, .needsReconnect(.rejected(404)))
        _ = rejected.setPhase(.background, at: t0.addingTimeInterval(1))
        _ = rejected.backgroundGraceExpired(at: t0.addingTimeInterval(2))
        let noGrace = rejected.setPhase(.active, at: t0.addingTimeInterval(3))
        XCTAssertEqual(noGrace, [.clearUserFacingError, .reconnectServer])
        XCTAssertEqual(rejected.attempts, 0)
        XCTAssertNil(rejected.failingSince)
        XCTAssertEqual(rejected.health, .reconnecting(attempt: 0))
    }

    func testActiveFromUnauthorizedShowsReconnectAndActiveRepeatStaysQuiet() {
        var recovery = ConnectionRecovery()
        _ = recovery.setPhase(.background, at: t0)
        _ = recovery.connectionFailed(.unauthorized, at: t0.addingTimeInterval(1))
        XCTAssertEqual(recovery.health, .needsReconnect(.unauthorized))

        let actions = recovery.setPhase(.active, at: t0.addingTimeInterval(2))
        XCTAssertEqual(actions, [.endBackgroundGrace, .showReconnect(.unauthorized)])
        XCTAssertEqual(recovery.health, .needsReconnect(.unauthorized))
        XCTAssertEqual(recovery.setPhase(.active, at: t0.addingTimeInterval(3)), [.stayQuiet])

        var active = ConnectionRecovery()
        XCTAssertEqual(active.setPhase(.active, at: t0), [.stayQuiet])
        XCTAssertNil(active.suppressUntil)
    }

    func testConnectionSucceededClearsFailureState() {
        var recovery = ConnectionRecovery()
        _ = recovery.connectionFailed(.offline, at: t0)
        _ = recovery.setPhase(.inactive, at: t0.addingTimeInterval(1))
        let actions = recovery.connectionSucceeded(at: t0.addingTimeInterval(2))

        XCTAssertEqual(actions, [.clearUserFacingError])
        XCTAssertEqual(recovery.health, .connected)
        XCTAssertEqual(recovery.attempts, 0)
        XCTAssertNil(recovery.failingSince)
        XCTAssertNil(recovery.suppressUntil)
        XCTAssertTrue(recovery.awaitingResync)
    }
}
