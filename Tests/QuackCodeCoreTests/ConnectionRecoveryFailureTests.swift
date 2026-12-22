import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

final class ConnectionRecoveryFailureTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1000)

    func testBackgroundAndWindowFailuresAreSilent() {
        var background = ConnectionRecovery()
        _ = background.setPhase(.background, at: t0)
        let backgroundBefore = background
        XCTAssertEqual(
            background.connectionFailed(.offline, at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(background, backgroundBefore)

        var inactive = ConnectionRecovery()
        _ = inactive.setPhase(.inactive, at: t0)
        let inactiveBefore = inactive
        XCTAssertEqual(
            inactive.connectionFailed(.serverError(503), at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(inactive, inactiveBefore)

        var window = ConnectionRecovery()
        _ = window.setPhase(.inactive, at: t0)
        XCTAssertEqual(window.setPhase(.active, at: t0), [.clearUserFacingError, .restartEventStream])
        let failure = window.connectionFailed(.offline, at: t0.addingTimeInterval(2))
        XCTAssertEqual(failure, [.retry(after: EventStreamBackoff.delay(forAttempt: 1))])
        XCTAssertEqual(window.attempts, 1)
        XCTAssertEqual(window.health, .reconnecting(attempt: 1))
        XCTAssertNil(window.failingSince)
        XCTAssertEqual(window.suppressUntil, t0.addingTimeInterval(8))

        var streamWindow = ConnectionRecovery()
        _ = streamWindow.setPhase(.inactive, at: t0)
        _ = streamWindow.setPhase(.active, at: t0)
        XCTAssertEqual(
            streamWindow.streamFailed(.offline, at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(streamWindow.health, .connected)
        XCTAssertEqual(streamWindow.attempts, 0)
        XCTAssertNil(streamWindow.failingSince)
        XCTAssertTrue(streamWindow.awaitingResync)

        var streamBackground = ConnectionRecovery()
        _ = streamBackground.setPhase(.background, at: t0)
        XCTAssertEqual(
            streamBackground.streamFailed(.offline, at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(streamBackground.health, .connected)
        XCTAssertTrue(streamBackground.awaitingResync)
    }

    func testActiveConnectionFailureRetriesThenReveals() {
        var recovery = ConnectionRecovery()

        let first = recovery.connectionFailed(.offline, at: t0)
        XCTAssertEqual(first, [.retry(after: EventStreamBackoff.delay(forAttempt: 1))])
        XCTAssertEqual(first, [.retry(after: 2)])
        XCTAssertEqual(recovery.attempts, 1)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 1))
        XCTAssertEqual(recovery.failingSince, t0)
        XCTAssertTrue(recovery.awaitingResync)

        let second = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(1))
        XCTAssertEqual(second, [.retry(after: 4)])
        XCTAssertEqual(recovery.attempts, 2)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 2))

        let third = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(2))
        XCTAssertEqual(third, [.retry(after: 8)])
        XCTAssertEqual(recovery.attempts, 3)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 3))
        XCTAssertEqual(recovery.failingSince, t0)

        let reveal = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(20))
        XCTAssertEqual(reveal, [.showReconnect(.unreachable), .retry(after: 10)])
        XCTAssertEqual(recovery.attempts, 4)
        XCTAssertEqual(recovery.health, .needsReconnect(.unreachable))

        let later = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(21))
        XCTAssertEqual(later, [.retry(after: 10)])
        XCTAssertEqual(recovery.attempts, 5)
        XCTAssertEqual(recovery.health, .needsReconnect(.unreachable))
    }

    func testServerErrorFollowsTransientPath() {
        var recovery = ConnectionRecovery()
        XCTAssertEqual(
            recovery.connectionFailed(.serverError(503), at: t0),
            [.retry(after: 2)]
        )
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 1))
        _ = recovery.connectionFailed(.serverError(503), at: t0.addingTimeInterval(1))
        let third = recovery.connectionFailed(.serverError(503), at: t0.addingTimeInterval(2))
        XCTAssertEqual(third, [.retry(after: 8)])
        let reveal = recovery.connectionFailed(.serverError(503), at: t0.addingTimeInterval(20))
        XCTAssertEqual(reveal, [.showReconnect(.unreachable), .retry(after: 10)])
        XCTAssertEqual(recovery.health, .needsReconnect(.unreachable))
    }

    func testStreamFailedQuietBeforeAfterSingleReveal() {
        var recovery = ConnectionRecovery()
        XCTAssertEqual(recovery.streamFailed(.offline, at: t0), [.stayQuiet])
        XCTAssertEqual(recovery.attempts, 1)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 1))

        XCTAssertEqual(
            recovery.streamFailed(.offline, at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(recovery.attempts, 2)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 2))

        XCTAssertEqual(
            recovery.streamFailed(.offline, at: t0.addingTimeInterval(20)),
            [.showReconnect(.unreachable)]
        )
        XCTAssertEqual(recovery.attempts, 3)
        XCTAssertEqual(recovery.health, .needsReconnect(.unreachable))

        XCTAssertEqual(
            recovery.streamFailed(.offline, at: t0.addingTimeInterval(21)),
            [.stayQuiet]
        )
        XCTAssertEqual(recovery.attempts, 4)
        XCTAssertEqual(recovery.health, .needsReconnect(.unreachable))
    }

    func testUnauthorizedAndTerminalRevealRules() {
        var active = ConnectionRecovery()
        XCTAssertEqual(
            active.connectionFailed(.unauthorized, at: t0),
            [.showReconnect(.unauthorized)]
        )
        XCTAssertEqual(active.health, .needsReconnect(.unauthorized))
        XCTAssertTrue(active.awaitingResync)

        var background = ConnectionRecovery()
        _ = background.setPhase(.background, at: t0)
        XCTAssertEqual(
            background.connectionFailed(.unauthorized, at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(background.health, .needsReconnect(.unauthorized))
        XCTAssertTrue(background.awaitingResync)
        XCTAssertEqual(
            background.setPhase(.active, at: t0.addingTimeInterval(2)),
            [.endBackgroundGrace, .showReconnect(.unauthorized)]
        )

        var rejected = ConnectionRecovery()
        XCTAssertEqual(
            rejected.connectionFailed(.rejected(404), at: t0),
            [.showReconnect(.rejected(404))]
        )
        XCTAssertEqual(rejected.health, .needsReconnect(.rejected(404)))
        XCTAssertTrue(rejected.awaitingResync)

        var terminal = ConnectionRecovery()
        _ = terminal.setPhase(.background, at: t0)
        XCTAssertEqual(
            terminal.connectionFailed(.invalidConfiguration, at: t0.addingTimeInterval(1)),
            [.stayQuiet]
        )
        XCTAssertEqual(terminal.health, .needsReconnect(.invalidConfiguration))
        XCTAssertEqual(
            terminal.setPhase(.active, at: t0.addingTimeInterval(2)),
            [.endBackgroundGrace, .clearUserFacingError, .reconnectServer]
        )
        XCTAssertEqual(terminal.health, .reconnecting(attempt: 0))

        var activeTerminal = ConnectionRecovery()
        XCTAssertEqual(
            activeTerminal.connectionFailed(.malformed, at: t0),
            [.showReconnect(.malformed)]
        )
        XCTAssertEqual(activeTerminal.health, .needsReconnect(.malformed))
        XCTAssertTrue(activeTerminal.awaitingResync)

        var stream = ConnectionRecovery()
        XCTAssertEqual(
            stream.streamFailed(.unauthorized, at: t0),
            [.showReconnect(.unauthorized)]
        )
        XCTAssertEqual(stream.health, .needsReconnect(.unauthorized))
    }

    func testPostForegroundWindowExpiresThenAccumulatesFailure() {
        var recovery = ConnectionRecovery()
        _ = recovery.setPhase(.inactive, at: t0)
        _ = recovery.setPhase(.active, at: t0.addingTimeInterval(1))
        XCTAssertEqual(recovery.suppressUntil, t0.addingTimeInterval(9))

        let inside = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(2))
        XCTAssertEqual(inside, [.retry(after: 2)])
        XCTAssertEqual(recovery.attempts, 1)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 1))
        XCTAssertNil(recovery.failingSince)

        let boundary = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(9))
        XCTAssertEqual(boundary, [.retry(after: 4)])
        XCTAssertEqual(recovery.attempts, 2)
        XCTAssertEqual(recovery.failingSince, t0.addingTimeInterval(9))
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 2))

        let third = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(10))
        XCTAssertEqual(third, [.retry(after: 8)])
        XCTAssertEqual(recovery.attempts, 3)
        XCTAssertEqual(recovery.health, .reconnecting(attempt: 3))

        let reveal = recovery.connectionFailed(.offline, at: t0.addingTimeInterval(29))
        XCTAssertEqual(reveal, [.showReconnect(.unreachable), .retry(after: 10)])
        XCTAssertEqual(recovery.health, .needsReconnect(.unreachable))
    }

    func testStreamConnectedClearsAndResyncs() {
        var recovery = ConnectionRecovery()
        _ = recovery.connectionFailed(.offline, at: t0)
        let actions = recovery.streamConnected(at: t0.addingTimeInterval(1))

        XCTAssertEqual(actions, [.clearUserFacingError, .resyncAll])
        XCTAssertEqual(recovery.health, .connected)
        XCTAssertEqual(recovery.attempts, 0)
        XCTAssertNil(recovery.failingSince)
        XCTAssertNil(recovery.suppressUntil)
        XCTAssertFalse(recovery.awaitingResync)
        XCTAssertEqual(
            recovery.streamConnected(at: t0.addingTimeInterval(2)),
            [.clearUserFacingError]
        )

        var awaiting = ConnectionRecovery()
        _ = awaiting.setPhase(.inactive, at: t0)
        _ = awaiting.setPhase(.active, at: t0)
        XCTAssertTrue(awaiting.awaitingResync)
        XCTAssertEqual(
            awaiting.streamConnected(at: t0.addingTimeInterval(1)),
            [.clearUserFacingError, .resyncAll]
        )
    }

    func testNetworkRegainedBranches() {
        var background = ConnectionRecovery()
        _ = background.setPhase(.background, at: t0)
        let backgroundBefore = background
        XCTAssertEqual(background.networkRegained(at: t0.addingTimeInterval(1)), [.stayQuiet])
        XCTAssertEqual(background, backgroundBefore)

        var inactive = ConnectionRecovery()
        _ = inactive.setPhase(.inactive, at: t0)
        let inactiveBefore = inactive
        XCTAssertEqual(inactive.networkRegained(at: t0.addingTimeInterval(1)), [.stayQuiet])
        XCTAssertEqual(inactive, inactiveBefore)

        var unauthorized = ConnectionRecovery()
        _ = unauthorized.connectionFailed(.unauthorized, at: t0)
        let unauthorizedBefore = unauthorized
        XCTAssertEqual(unauthorized.networkRegained(at: t0.addingTimeInterval(1)), [.stayQuiet])
        XCTAssertEqual(unauthorized, unauthorizedBefore)

        var connected = ConnectionRecovery()
        XCTAssertEqual(connected.networkRegained(at: t0), [.restartEventStream])
        XCTAssertTrue(connected.awaitingResync)
        XCTAssertEqual(connected.health, .connected)

        var reconnecting = ConnectionRecovery()
        _ = reconnecting.connectionFailed(.offline, at: t0)
        XCTAssertEqual(reconnecting.networkRegained(at: t0.addingTimeInterval(1)), [.reconnectServer])
        XCTAssertEqual(reconnecting.attempts, 0)
        XCTAssertNil(reconnecting.failingSince)
        XCTAssertEqual(reconnecting.health, .reconnecting(attempt: 0))
        XCTAssertTrue(reconnecting.awaitingResync)

        var rejected = ConnectionRecovery()
        _ = rejected.connectionFailed(.rejected(404), at: t0)
        XCTAssertEqual(rejected.networkRegained(at: t0.addingTimeInterval(1)), [.reconnectServer])
        XCTAssertEqual(rejected.attempts, 0)
        XCTAssertNil(rejected.failingSince)
        XCTAssertEqual(rejected.health, .reconnecting(attempt: 0))
        XCTAssertTrue(rejected.awaitingResync)
    }

    func testResetBudget() {
        var connected = ConnectionRecovery()
        connected.resetBudget()
        XCTAssertEqual(connected.attempts, 0)
        XCTAssertNil(connected.failingSince)
        XCTAssertNil(connected.suppressUntil)
        XCTAssertTrue(connected.awaitingResync)
        XCTAssertEqual(connected.health, .connected)

        var reconnecting = ConnectionRecovery()
        _ = reconnecting.connectionFailed(.offline, at: t0)
        _ = reconnecting.connectionFailed(.offline, at: t0.addingTimeInterval(1))
        _ = reconnecting.setPhase(.inactive, at: t0.addingTimeInterval(2))
        reconnecting.resetBudget()
        XCTAssertEqual(reconnecting.attempts, 0)
        XCTAssertNil(reconnecting.failingSince)
        XCTAssertNil(reconnecting.suppressUntil)
        XCTAssertTrue(reconnecting.awaitingResync)
        XCTAssertEqual(reconnecting.health, .reconnecting(attempt: 2))

        var needed = ConnectionRecovery()
        _ = needed.connectionFailed(.rejected(404), at: t0)
        needed.resetBudget()
        XCTAssertEqual(needed.attempts, 0)
        XCTAssertNil(needed.failingSince)
        XCTAssertNil(needed.suppressUntil)
        XCTAssertTrue(needed.awaitingResync)
        XCTAssertEqual(needed.health, .reconnecting(attempt: 0))
    }

    func testGraceExpiryAndBackgroundProbe() {
        var grace = ConnectionRecovery()
        _ = grace.setPhase(.background, at: t0)
        XCTAssertTrue(grace.graceActive)
        XCTAssertEqual(
            grace.backgroundGraceExpired(at: t0.addingTimeInterval(25)),
            [.endBackgroundGrace]
        )
        XCTAssertFalse(grace.graceActive)
        XCTAssertEqual(
            grace.backgroundGraceExpired(at: t0.addingTimeInterval(26)),
            [.stayQuiet]
        )

        var probe = ConnectionRecovery()
        _ = probe.connectionFailed(.offline, at: t0)
        let succeeded = probe.backgroundProbeSucceeded(at: t0.addingTimeInterval(1))
        XCTAssertEqual(succeeded, [.clearUserFacingError, .resyncAll])
        XCTAssertEqual(probe.health, .connected)
        XCTAssertEqual(probe.attempts, 0)
        XCTAssertNil(probe.failingSince)
        XCTAssertFalse(probe.awaitingResync)

        var backgroundProbe = ConnectionRecovery()
        _ = backgroundProbe.setPhase(.background, at: t0)
        XCTAssertTrue(backgroundProbe.graceActive)
        XCTAssertEqual(backgroundProbe.suppressUntil, t0.addingTimeInterval(8))
        _ = backgroundProbe.backgroundProbeSucceeded(at: t0.addingTimeInterval(1))
        XCTAssertTrue(backgroundProbe.graceActive)
        XCTAssertEqual(backgroundProbe.phase, .background)
        XCTAssertEqual(backgroundProbe.suppressUntil, t0.addingTimeInterval(8))

        var failed = ConnectionRecovery()
        _ = failed.connectionFailed(.offline, at: t0)
        let before = failed
        XCTAssertEqual(failed.backgroundProbeFailed(at: t0.addingTimeInterval(1)), [.stayQuiet])
        XCTAssertEqual(failed, before)
    }

    func testConnectionSucceededAndStreamConnectedState() {
        var recovery = ConnectionRecovery()
        _ = recovery.connectionFailed(.offline, at: t0)
        let succeeded = recovery.connectionSucceeded(at: t0.addingTimeInterval(1))
        XCTAssertEqual(succeeded, [.clearUserFacingError])
        XCTAssertEqual(recovery.health, .connected)
        XCTAssertEqual(recovery.attempts, 0)
        XCTAssertNil(recovery.failingSince)
        XCTAssertNil(recovery.suppressUntil)
        XCTAssertTrue(recovery.awaitingResync)
    }
}
