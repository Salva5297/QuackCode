import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum AppLifecyclePhase: Equatable, Sendable {
    case active
    case inactive
    case background
}

enum ConnectionErrorKind: Equatable, Sendable {
    case cancelled
    case offline
    case serverError(Int)
    case unauthorized
    case rejected(Int)
    case invalidConfiguration
    case malformed
}

enum ConnectionFailureClass: Equatable, Sendable {
    case expected
    case transient
    case unauthorized
    case terminal
}

enum RecoveryReason: Equatable, Sendable {
    case unauthorized
    case unreachable
    case invalidConfiguration
    case malformed
    case rejected(Int)
}

enum ConnectionHealth: Equatable, Sendable {
    case connected
    case reconnecting(attempt: Int)
    case needsReconnect(RecoveryReason)
}

enum RecoveryAction: Equatable, Sendable {
    case stayQuiet
    case retry(after: TimeInterval)
    case restartEventStream
    case reconnectServer
    case resyncAll
    case beginBackgroundGrace
    case endBackgroundGrace
    case scheduleBackgroundRefresh
    case clearUserFacingError
    case showReconnect(RecoveryReason)
}

enum ConnectionErrorClassifier {
    static func kind(of error: Error) -> ConnectionErrorKind {
        if error is CancellationError {
            return .cancelled
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .cancelled:
                return .cancelled
            case .badURL, .unsupportedURL:
                return .invalidConfiguration
            default:
                return .offline
            }
        }

        if let clientError = error as? OpenCodeClientError {
            switch clientError {
            case .http(let code, _):
                if code == 401 || code == 403 {
                    return .unauthorized
                }
                if code == 408 || code == 429 || (500...599).contains(code) {
                    return .serverError(code)
                }
                return .rejected(code)
            case .network, .transport:
                return .offline
            case .invalidConfiguration:
                return .invalidConfiguration
            case .malformed:
                return .malformed
            }
        }

        return .offline
    }

    static func failureClass(
        of kind: ConnectionErrorKind,
        phase: AppLifecyclePhase,
        suppressing: Bool
    ) -> ConnectionFailureClass {
        switch kind {
        case .cancelled:
            return .expected
        case .unauthorized:
            return .unauthorized
        case .invalidConfiguration, .malformed, .rejected:
            return .terminal
        case .offline, .serverError:
            return phase != .active || suppressing ? .expected : .transient
        }
    }
}

struct ConnectionRecovery: Equatable, Sendable {
    static let suppressionWindow: TimeInterval = 8
    static let revealDelay: TimeInterval = 20
    static let revealAttempts = 3
    static let backgroundGrace: TimeInterval = 25
    static let backgroundRefreshDelay: TimeInterval = 5 * 60
    static let maxRetryDelay: TimeInterval = EventStreamBackoff.maximumDelay

    private(set) var phase: AppLifecyclePhase
    private(set) var health: ConnectionHealth
    private(set) var attempts: Int
    private(set) var failingSince: Date?
    private(set) var suppressUntil: Date?
    private(set) var graceActive: Bool
    private(set) var awaitingResync: Bool

    init(phase: AppLifecyclePhase = .active) {
        self.phase = phase
        self.health = .connected
        self.attempts = 0
        self.failingSince = nil
        self.suppressUntil = nil
        self.graceActive = false
        self.awaitingResync = false
    }

    func suppresses(at now: Date) -> Bool {
        phase != .active || (suppressUntil.map { now < $0 } ?? false)
    }

    func classification(
        of kind: ConnectionErrorKind,
        at now: Date
    ) -> ConnectionFailureClass {
        ConnectionErrorClassifier.failureClass(
            of: kind,
            phase: phase,
            suppressing: suppresses(at: now)
        )
    }

    mutating func setPhase(
        _ newPhase: AppLifecyclePhase,
        at now: Date
    ) -> [RecoveryAction] {
        if newPhase != .background, newPhase == phase {
            return [.stayQuiet]
        }

        switch newPhase {
        case .inactive:
            phase = .inactive
            suppressUntil = now.addingTimeInterval(Self.suppressionWindow)
            return [.stayQuiet]

        case .background:
            phase = .background
            suppressUntil = now.addingTimeInterval(Self.suppressionWindow)
            if !graceActive {
                graceActive = true
                return [.beginBackgroundGrace, .scheduleBackgroundRefresh]
            }
            return [.scheduleBackgroundRefresh]

        case .active:
            guard phase != .active else { return [.stayQuiet] }
            phase = .active
            suppressUntil = now.addingTimeInterval(Self.suppressionWindow)
            var actions: [RecoveryAction] = []
            if graceActive {
                graceActive = false
                actions.append(.endBackgroundGrace)
            }

            if health == .needsReconnect(.unauthorized) {
                actions.append(.showReconnect(.unauthorized))
                return actions
            }

            if health == .connected {
                awaitingResync = true
                actions.append(.clearUserFacingError)
                actions.append(.restartEventStream)
                return actions
            }

            attempts = 0
            failingSince = nil
            health = .reconnecting(attempt: 0)
            awaitingResync = true
            actions.append(.clearUserFacingError)
            actions.append(.reconnectServer)
            return actions
        }
    }

    mutating func resetBudget() {
        attempts = 0
        failingSince = nil
        suppressUntil = nil
        awaitingResync = true
        if case .needsReconnect = health {
            health = .reconnecting(attempt: 0)
        }
    }

    mutating func connectionSucceeded(at now: Date) -> [RecoveryAction] {
        _ = now
        health = .connected
        attempts = 0
        failingSince = nil
        suppressUntil = nil
        awaitingResync = true
        return [.clearUserFacingError]
    }

    mutating func connectionFailed(
        _ kind: ConnectionErrorKind,
        at now: Date
    ) -> [RecoveryAction] {
        switch classification(of: kind, at: now) {
        case .expected:
            if phase != .active {
                return [.stayQuiet]
            }
            if suppresses(at: now) {
                attempts += 1
                health = .reconnecting(attempt: attempts)
                return [.retry(after: EventStreamBackoff.delay(forAttempt: attempts))]
            }
            return [.stayQuiet]

        case .unauthorized:
            health = .needsReconnect(.unauthorized)
            awaitingResync = true
            return phase == .active ? [.showReconnect(.unauthorized)] : [.stayQuiet]

        case .terminal:
            let reason = Self.reason(kind)
            health = .needsReconnect(reason)
            awaitingResync = true
            return phase == .active ? [.showReconnect(reason)] : [.stayQuiet]

        case .transient:
            attempts += 1
            if failingSince == nil {
                failingSince = now
            }
            awaitingResync = true

            if health == .needsReconnect(.unreachable) {
                return [.retry(after: Self.maxRetryDelay)]
            }

            let elapsed = now.timeIntervalSince(failingSince ?? now)
            if attempts >= Self.revealAttempts, elapsed >= Self.revealDelay {
                health = .needsReconnect(.unreachable)
                return [
                    .showReconnect(.unreachable),
                    .retry(after: Self.maxRetryDelay)
                ]
            }

            health = .reconnecting(attempt: attempts)
            return [.retry(after: EventStreamBackoff.delay(forAttempt: attempts))]
        }
    }

    mutating func streamConnected(at now: Date) -> [RecoveryAction] {
        _ = now
        let recovering = awaitingResync || health != .connected || attempts > 0
        health = .connected
        attempts = 0
        failingSince = nil
        suppressUntil = nil
        awaitingResync = false
        return recovering
            ? [.clearUserFacingError, .resyncAll]
            : [.clearUserFacingError]
    }

    mutating func streamFailed(
        _ kind: ConnectionErrorKind,
        at now: Date
    ) -> [RecoveryAction] {
        switch classification(of: kind, at: now) {
        case .expected:
            awaitingResync = true
            return [.stayQuiet]

        case .unauthorized:
            health = .needsReconnect(.unauthorized)
            awaitingResync = true
            return phase == .active ? [.showReconnect(.unauthorized)] : [.stayQuiet]

        case .terminal:
            let reason = Self.reason(kind)
            health = .needsReconnect(reason)
            awaitingResync = true
            return phase == .active ? [.showReconnect(reason)] : [.stayQuiet]

        case .transient:
            attempts += 1
            if failingSince == nil {
                failingSince = now
            }
            awaitingResync = true

            if health == .needsReconnect(.unreachable) {
                return [.stayQuiet]
            }

            let elapsed = now.timeIntervalSince(failingSince ?? now)
            if attempts >= Self.revealAttempts, elapsed >= Self.revealDelay {
                health = .needsReconnect(.unreachable)
                return [.showReconnect(.unreachable)]
            }

            health = .reconnecting(attempt: attempts)
            return [.stayQuiet]
        }
    }

    mutating func networkRegained(at now: Date) -> [RecoveryAction] {
        _ = now
        guard phase == .active else { return [.stayQuiet] }
        if health == .needsReconnect(.unauthorized) {
            return [.stayQuiet]
        }
        if health == .connected {
            awaitingResync = true
            return [.restartEventStream]
        }

        attempts = 0
        failingSince = nil
        health = .reconnecting(attempt: 0)
        awaitingResync = true
        return [.reconnectServer]
    }

    mutating func backgroundGraceExpired(at now: Date) -> [RecoveryAction] {
        _ = now
        guard graceActive else { return [.stayQuiet] }
        graceActive = false
        return [.endBackgroundGrace]
    }

    mutating func backgroundProbeSucceeded(at now: Date) -> [RecoveryAction] {
        _ = now
        health = .connected
        attempts = 0
        failingSince = nil
        awaitingResync = false
        return [.clearUserFacingError, .resyncAll]
    }

    mutating func backgroundProbeFailed(at now: Date) -> [RecoveryAction] {
        _ = now
        return [.stayQuiet]
    }

    private static func reason(_ kind: ConnectionErrorKind) -> RecoveryReason {
        switch kind {
        case .unauthorized:
            return .unauthorized
        case .offline, .serverError:
            return .unreachable
        case .invalidConfiguration:
            return .invalidConfiguration
        case .malformed:
            return .malformed
        case .rejected(let code):
            return .rejected(code)
        case .cancelled:
            return .unreachable
        }
    }
}
