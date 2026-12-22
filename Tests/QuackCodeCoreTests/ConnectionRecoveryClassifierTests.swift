import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

final class ConnectionRecoveryClassifierTests: XCTestCase {
    private enum OtherError: Error {
        case boom
    }

    private func requireEquatable<T: Equatable>(_ value: T) {
        XCTAssertEqual(value, value)
    }

    private func requireSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    func testFrozenConstantsAndConformances() {
        XCTAssertEqual(ConnectionRecovery.suppressionWindow, 8)
        XCTAssertEqual(ConnectionRecovery.revealDelay, 20)
        XCTAssertEqual(ConnectionRecovery.revealAttempts, 3)
        XCTAssertEqual(ConnectionRecovery.backgroundGrace, 25)
        XCTAssertEqual(ConnectionRecovery.backgroundRefreshDelay, 300)
        XCTAssertEqual(ConnectionRecovery.maxRetryDelay, EventStreamBackoff.maximumDelay)

        let recovery = ConnectionRecovery()
        requireEquatable(recovery)
        requireSendable(recovery)
        requireEquatable(AppLifecyclePhase.active)
        requireSendable(AppLifecyclePhase.background)
        requireEquatable(ConnectionErrorKind.offline)
        requireSendable(ConnectionErrorKind.serverError(500))
        requireEquatable(ConnectionFailureClass.transient)
        requireSendable(ConnectionFailureClass.expected)
        requireEquatable(RecoveryReason.unreachable)
        requireSendable(RecoveryReason.rejected(404))
        requireEquatable(ConnectionHealth.reconnecting(attempt: 2))
        requireSendable(ConnectionHealth.needsReconnect(.unauthorized))
        requireEquatable(RecoveryAction.retry(after: 2))
        requireSendable(RecoveryAction.showReconnect(.unreachable))
    }

    func testKindMappingsForCancellationAndURLError() {
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: CancellationError()), .cancelled)
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: URLError(.cancelled)), .cancelled)
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: URLError(.badURL)), .invalidConfiguration)
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: URLError(.unsupportedURL)), .invalidConfiguration)

        for code in [
            URLError.Code.notConnectedToInternet,
            .timedOut,
            .networkConnectionLost,
            .cannotConnectToHost,
            .cannotFindHost
        ] {
            XCTAssertEqual(ConnectionErrorClassifier.kind(of: URLError(code)), .offline, "\(code)")
        }
    }

    func testKindMappingsForOpenCodeClientErrorsAndUnknownErrors() {
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: OpenCodeClientError.http(401, "x")), .unauthorized)
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: OpenCodeClientError.http(403, "")), .unauthorized)
        for code in [408, 429, 500, 503] {
            XCTAssertEqual(
                ConnectionErrorClassifier.kind(of: OpenCodeClientError.http(code, "")),
                .serverError(code)
            )
        }
        for code in [400, 404, 418] {
            XCTAssertEqual(
                ConnectionErrorClassifier.kind(of: OpenCodeClientError.http(code, "")),
                .rejected(code)
            )
        }

        XCTAssertEqual(
            ConnectionErrorClassifier.kind(of: OpenCodeClientError.network(URLError(.timedOut))),
            .offline
        )
        XCTAssertEqual(
            ConnectionErrorClassifier.kind(of: OpenCodeClientError.network(URLError(.cancelled))),
            .offline
        )
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: OpenCodeClientError.transport("x")), .offline)
        XCTAssertEqual(
            ConnectionErrorClassifier.kind(of: OpenCodeClientError.invalidConfiguration("x")),
            .invalidConfiguration
        )
        XCTAssertEqual(
            ConnectionErrorClassifier.kind(of: OpenCodeClientError.malformed("x")),
            .malformed
        )
        XCTAssertEqual(ConnectionErrorClassifier.kind(of: OtherError.boom), .offline)
    }

    func testFailureClassMatrix() {
        let phases: [AppLifecyclePhase] = [.active, .inactive, .background]

        for phase in phases {
            for suppressing in [false, true] {
                XCTAssertEqual(
                    ConnectionErrorClassifier.failureClass(of: .cancelled, phase: phase, suppressing: suppressing),
                    .expected
                )
                XCTAssertEqual(
                    ConnectionErrorClassifier.failureClass(of: .unauthorized, phase: phase, suppressing: suppressing),
                    .unauthorized
                )
                for terminal in [
                    ConnectionErrorKind.invalidConfiguration,
                    .malformed,
                    .rejected(404)
                ] {
                    XCTAssertEqual(
                        ConnectionErrorClassifier.failureClass(
                            of: terminal,
                            phase: phase,
                            suppressing: suppressing
                        ),
                        .terminal,
                        "\(terminal) \(phase) \(suppressing)"
                    )
                }

                let expectedOffline: ConnectionFailureClass =
                    phase == .active && !suppressing ? .transient : .expected
                XCTAssertEqual(
                    ConnectionErrorClassifier.failureClass(of: .offline, phase: phase, suppressing: suppressing),
                    expectedOffline,
                    "offline \(phase) \(suppressing)"
                )
                XCTAssertEqual(
                    ConnectionErrorClassifier.failureClass(
                        of: .serverError(503),
                        phase: phase,
                        suppressing: suppressing
                    ),
                    expectedOffline,
                    "serverError \(phase) \(suppressing)"
                )
            }
        }
    }

    func testRecoveryClassificationUsesPhaseAndWindow() {
        let t0 = Date(timeIntervalSince1970: 100)
        var recovery = ConnectionRecovery()
        XCTAssertEqual(recovery.classification(of: .offline, at: t0), .transient)
        XCTAssertEqual(recovery.classification(of: .unauthorized, at: t0), .unauthorized)

        XCTAssertEqual(recovery.setPhase(.inactive, at: t0), [.stayQuiet])
        XCTAssertEqual(recovery.classification(of: .offline, at: t0), .expected)

        _ = recovery.setPhase(.active, at: t0)
        XCTAssertEqual(recovery.classification(of: .offline, at: t0.addingTimeInterval(7.999)), .expected)
        XCTAssertEqual(recovery.classification(of: .offline, at: t0.addingTimeInterval(8)), .transient)
    }
}
