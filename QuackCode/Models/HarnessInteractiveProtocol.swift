import Foundation

struct HarnessProcessRequest: Equatable, Sendable {
    let profile: SSHProfile
    let script: String
    let nonce: String
    let password: String
    let timeout: TimeInterval

    init(
        profile: SSHProfile,
        script: String,
        nonce: String,
        password: String = "",
        timeout: TimeInterval = 15
    ) {
        self.profile = profile
        self.script = script
        self.nonce = nonce
        self.password = password
        self.timeout = timeout
    }
}

enum HarnessProcessEvent: Equatable, Sendable {
    case output(Data)
    case exited(Int)
    case missingSentinel
    case failed(HarnessRunError)
}

protocol HarnessProcessHandle: AnyObject, Sendable {
    func write(_ data: Data) async throws
    func close() async
}

protocol HarnessProcessTransport: Sendable {
    func start(_ request: HarnessProcessRequest, onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) -> HarnessProcessHandle
}

/// Pure ordering/fallback gate for one interactive Claude turn. Events that
/// arrive while a question-response write is outstanding are deferred; the
/// caller settles the question first and then replays the deferred events.
/// Terminal events and fallback transitions are accepted at most once per turn.
struct HarnessInteractiveTurnCoordinator: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case interactive
        case fallback
        case finished
    }

    enum TerminalDisposition: Equatable, Sendable {
        case ignore
        case fallback
        case finalize
    }

    private(set) var phase: Phase = .idle
    private(set) var questionWriteInFlight = false
    private(set) var terminalHandled = false
    private var deferredEvents: [HarnessProcessEvent] = []

    var isInteractive: Bool { phase == .interactive }
    var isFallback: Bool { phase == .fallback }
    var hasDeferredEvents: Bool { !deferredEvents.isEmpty }

    mutating func beginInteractiveTurn() {
        phase = .interactive
        questionWriteInFlight = false
        terminalHandled = false
        deferredEvents.removeAll()
    }

    mutating func receive(_ event: HarnessProcessEvent) -> [HarnessProcessEvent] {
        guard phase == .interactive, !terminalHandled else { return [] }
        if questionWriteInFlight {
            deferredEvents.append(event)
            return []
        }
        return [event]
    }

    mutating func beginQuestionResponseWrite() -> Bool {
        guard phase == .interactive, !terminalHandled, !questionWriteInFlight else { return false }
        questionWriteInFlight = true
        return true
    }

    mutating func endQuestionResponseWrite() -> [HarnessProcessEvent] {
        guard questionWriteInFlight else { return [] }
        questionWriteInFlight = false
        let events = deferredEvents
        deferredEvents.removeAll()
        return events
    }

    mutating func claimInteractiveTerminal(fallbackEligible: Bool) -> TerminalDisposition {
        guard phase == .interactive, !terminalHandled else { return .ignore }
        terminalHandled = true
        questionWriteInFlight = false
        deferredEvents.removeAll()
        if fallbackEligible {
            phase = .fallback
            return .fallback
        }
        phase = .finished
        return .finalize
    }

    mutating func finishInteractiveTurn() {
        phase = .finished
        questionWriteInFlight = false
        terminalHandled = true
        deferredEvents.removeAll()
    }
}

/// Pure startup-phase lifecycle for the interactive SSH runner. Once closed,
/// every later phase transition and script write is rejected.
struct HarnessProcessStartLifecycle: Equatable, Sendable {
    enum Phase: String, Equatable, Sendable {
        case idle
        case connecting
        case authenticating
        case openingChannel
        case openingShell
        case writingScript
        case ready
        case closed
    }

    private(set) var phase: Phase = .idle

    var isClosed: Bool { phase == .closed }
    var canWriteScript: Bool { phase == .writingScript && !isClosed }

    mutating func begin() -> Bool {
        guard phase == .idle else { return false }
        phase = .connecting
        return true
    }

    mutating func advance(to next: Phase) -> Bool {
        guard phase != .closed, phase != .idle, phase != .ready,
              next != .closed, next != .idle
        else {
            return false
        }
        phase = next
        return true
    }

    mutating func beginWritingScript() -> Bool {
        guard phase == .openingShell, !isClosed else { return false }
        phase = .writingScript
        return true
    }

    mutating func markReady() -> Bool {
        guard phase == .writingScript, !isClosed else { return false }
        phase = .ready
        return true
    }

    mutating func close() {
        phase = .closed
    }
}
