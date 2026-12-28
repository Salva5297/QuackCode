import Foundation

enum CompletionSourceKind: String, Codable, Equatable, Sendable {
    case openCode
    case localModel
    case claudeCode
    case codex
    case antigravity
}

extension CompletionSourceKind {
    init(harnessKind: HarnessKind) {
        switch harnessKind {
        case .claudeCode:
            self = .claudeCode
        case .codex:
            self = .codex
        case .antigravity:
            self = .antigravity
        case .localModel:
            self = .localModel
        case .openCode:
            self = .openCode
        }
    }
}

struct CompletionSource: Hashable, Sendable {
    var kind: CompletionSourceKind
    var key: String

    static func openCode(sessionID: String) -> CompletionSource {
        CompletionSource(kind: .openCode, key: "opencode:\(sessionID)")
    }

    static func harness(conversationID: UUID, kind: CompletionSourceKind) -> CompletionSource {
        CompletionSource(kind: kind, key: harnessKey(conversationID: conversationID))
    }

    static func localModel(conversationID: UUID) -> CompletionSource {
        CompletionSource(kind: .localModel, key: localModelKey(conversationID: conversationID))
    }

    static func harnessKey(conversationID: UUID) -> String {
        "harness-\(conversationID.uuidString)"
    }

    static func localModelKey(conversationID: UUID) -> String {
        "local-\(conversationID.uuidString)"
    }

    var notificationKey: String {
        if kind == .openCode, key.hasPrefix("opencode:") {
            return String(key.dropFirst("opencode:".count))
        }
        return key
    }
}

enum CompletionTurnKey {
    static func openCode(sessionID: String, turnToken: Int) -> String {
        "opencode:\(sessionID):\(turnToken)"
    }

    static func claude(conversationID: UUID, nonce: String) -> String {
        "claude:\(conversationID.uuidString):\(nonce)"
    }

    static func codex(conversationID: UUID, threadID: String, turnID: String) -> String {
        "codex:\(conversationID.uuidString):\(threadID):\(turnID)"
    }

    static func codexExec(conversationID: UUID, nonce: String) -> String {
        "codex:\(conversationID.uuidString):exec:\(nonce)"
    }

    static func antigravityACP(conversationID: UUID, sessionID: String, promptID: Int) -> String {
        "antigravity:\(conversationID.uuidString):\(sessionID):\(promptID)"
    }

    static func antigravityHeadless(conversationID: UUID, nonce: String) -> String {
        "antigravity:\(conversationID.uuidString):\(nonce)"
    }

    static func openCodeHarnessACP(conversationID: UUID, sessionID: String, promptID: Int) -> String {
        "opencodeHarness:\(conversationID.uuidString):\(sessionID):\(promptID)"
    }

    static func openCodeHarnessHeadless(conversationID: UUID, nonce: String) -> String {
        "opencodeHarness:\(conversationID.uuidString):\(nonce)"
    }

    static func localModel(conversationID: UUID, turnToken: Int) -> String {
        "local:\(conversationID.uuidString):\(turnToken)"
    }
}

enum CompletionOutcome: Equatable, Sendable {
    case completed
    case failed(String)
    case cancelled
}

extension CompletionOutcome {
    init(turnOutcome: TurnOutcome) {
        switch turnOutcome {
        case .finished:
            self = .completed
        case .failed(let message):
            self = .failed(message)
        case .interrupted:
            self = .cancelled
        }
    }
}

enum CompletionSignal: Equatable, Sendable {
    case mainRunStarted(turnKey: String)
    case mainIntermediateTaskEnded(turnKey: String)
    case stepOrToolCompleted(turnKey: String, id: String?)
    case subagentStarted(turnKey: String, id: String)
    case subagentFinished(turnKey: String, id: String)
    case parentWoke(turnKey: String)
    case reportArrived(turnKey: String)
    case questionAsked(turnKey: String, batchID: String)
    case questionSettled(turnKey: String, batchID: String)
    case permissionRequested(turnKey: String, id: String)
    case permissionResolved(turnKey: String, id: String)
    case compactionStarted(turnKey: String)
    case compactionEnded(turnKey: String)
    case mainFinalCompleted(turnKey: String, outcome: CompletionOutcome, finalAnswerSettled: Bool)
    case mainFailed(turnKey: String)
    case mainCancelled(turnKey: String)

    var turnKey: String {
        switch self {
        case .mainRunStarted(let key),
             .mainIntermediateTaskEnded(let key),
             .stepOrToolCompleted(let key, _),
             .subagentStarted(let key, _),
             .subagentFinished(let key, _),
             .parentWoke(let key),
             .reportArrived(let key),
             .questionAsked(let key, _),
             .questionSettled(let key, _),
             .permissionRequested(let key, _),
             .permissionResolved(let key, _),
             .compactionStarted(let key),
             .compactionEnded(let key),
             .mainFinalCompleted(let key, _, _),
             .mainFailed(let key),
             .mainCancelled(let key):
            return key
        }
    }
}

enum CompletionSuppression: Equatable, Sendable {
    case notStarted
    case duplicate
    case subagentActive
    case awaitingWake
    case pendingQuestion
    case pendingPermission
    case compacting
    case notSettled
    case notCompleted
    case intermediate
    case unknownTurn
}

struct CompletionNotificationDecision: Equatable, Sendable {
    let shouldNotify: Bool
    let source: CompletionSource?
    let turnKey: String?
    let suppression: CompletionSuppression?
}

struct CompletionNotificationGate: Equatable, Sendable {
    let source: CompletionSource
    private(set) var currentTurnKey: String?
    private(set) var activeSubagents: Set<String>
    private(set) var awaitingWake: Bool
    private(set) var pendingQuestionIDs: Set<String>
    private(set) var pendingPermissionIDs: Set<String>
    private(set) var compacting: Bool
    private(set) var notifiedTurnKeys: Set<String>
    private(set) var currentTurnNotified: Bool
    private(set) var terminalTurnKey: String?

    init(source: CompletionSource) {
        self.source = source
        self.currentTurnKey = nil
        self.activeSubagents = []
        self.awaitingWake = false
        self.pendingQuestionIDs = []
        self.pendingPermissionIDs = []
        self.compacting = false
        self.notifiedTurnKeys = []
        self.currentTurnNotified = false
        self.terminalTurnKey = nil
    }

    var hasPendingWork: Bool {
        !activeSubagents.isEmpty
            || awaitingWake
            || !pendingQuestionIDs.isEmpty
            || !pendingPermissionIDs.isEmpty
            || compacting
    }

    mutating func resetForNewTurn() {
        currentTurnKey = nil
        activeSubagents.removeAll()
        awaitingWake = false
        pendingQuestionIDs.removeAll()
        pendingPermissionIDs.removeAll()
        compacting = false
        notifiedTurnKeys.removeAll()
        currentTurnNotified = false
        terminalTurnKey = nil
    }

    mutating func apply(_ signal: CompletionSignal) -> CompletionNotificationDecision {
        let key = signal.turnKey
        if case .mainRunStarted = signal {
            return applyRunStarted(key: key)
        }
        guard let currentTurnKey else {
            return decision(shouldNotify: false, turnKey: key, suppression: .notStarted)
        }
        guard key == currentTurnKey else {
            return decision(shouldNotify: false, turnKey: key, suppression: .unknownTurn)
        }
        switch signal {
        case .mainRunStarted:
            return decision(shouldNotify: false, turnKey: key, suppression: .intermediate)
        case .mainIntermediateTaskEnded, .stepOrToolCompleted:
            return decision(shouldNotify: false, turnKey: key, suppression: .intermediate)
        case .subagentStarted(_, let id):
            activeSubagents.insert(id)
            return decision(shouldNotify: false, turnKey: key, suppression: .subagentActive)
        case .subagentFinished(_, let id):
            activeSubagents.remove(id)
            if activeSubagents.isEmpty {
                awaitingWake = true
            }
            let suppression: CompletionSuppression = activeSubagents.isEmpty
                ? .awaitingWake
                : .subagentActive
            return decision(shouldNotify: false, turnKey: key, suppression: suppression)
        case .parentWoke, .reportArrived:
            awaitingWake = false
            return decision(shouldNotify: false, turnKey: key, suppression: .intermediate)
        case .questionAsked(_, let batchID):
            pendingQuestionIDs.insert(batchID)
            return decision(shouldNotify: false, turnKey: key, suppression: .pendingQuestion)
        case .questionSettled(_, let batchID):
            pendingQuestionIDs.remove(batchID)
            let suppression: CompletionSuppression = pendingQuestionIDs.isEmpty
                ? .intermediate
                : .pendingQuestion
            return decision(shouldNotify: false, turnKey: key, suppression: suppression)
        case .permissionRequested(_, let id):
            pendingPermissionIDs.insert(id)
            return decision(shouldNotify: false, turnKey: key, suppression: .pendingPermission)
        case .permissionResolved(_, let id):
            pendingPermissionIDs.remove(id)
            let suppression: CompletionSuppression = pendingPermissionIDs.isEmpty
                ? .intermediate
                : .pendingPermission
            return decision(shouldNotify: false, turnKey: key, suppression: suppression)
        case .compactionStarted:
            compacting = true
            return decision(shouldNotify: false, turnKey: key, suppression: .compacting)
        case .compactionEnded:
            compacting = false
            return decision(shouldNotify: false, turnKey: key, suppression: .intermediate)
        case .mainFailed, .mainCancelled:
            terminalTurnKey = key
            clearTerminalWork()
            return decision(shouldNotify: false, turnKey: key, suppression: .notCompleted)
        case .mainFinalCompleted(_, let outcome, let finalAnswerSettled):
            return applyFinal(
                key: key,
                outcome: outcome,
                finalAnswerSettled: finalAnswerSettled
            )
        }
    }

    private mutating func applyRunStarted(key: String) -> CompletionNotificationDecision {
        if currentTurnKey == key {
            return decision(shouldNotify: false, turnKey: key, suppression: .intermediate)
        }
        currentTurnKey = key
        activeSubagents.removeAll()
        awaitingWake = false
        pendingQuestionIDs.removeAll()
        pendingPermissionIDs.removeAll()
        compacting = false
        terminalTurnKey = nil
        currentTurnNotified = notifiedTurnKeys.contains(key)
        return decision(shouldNotify: false, turnKey: key, suppression: .intermediate)
    }

    private mutating func applyFinal(
        key: String,
        outcome: CompletionOutcome,
        finalAnswerSettled: Bool
    ) -> CompletionNotificationDecision {
        if currentTurnNotified || notifiedTurnKeys.contains(key) {
            return decision(shouldNotify: false, turnKey: key, suppression: .duplicate)
        }
        if terminalTurnKey == key {
            return decision(shouldNotify: false, turnKey: key, suppression: .notCompleted)
        }
        if outcome != .completed {
            terminalTurnKey = key
            clearTerminalWork()
            return decision(shouldNotify: false, turnKey: key, suppression: .notCompleted)
        }
        if !activeSubagents.isEmpty {
            return decision(shouldNotify: false, turnKey: key, suppression: .subagentActive)
        }
        if awaitingWake {
            return decision(shouldNotify: false, turnKey: key, suppression: .awaitingWake)
        }
        if !pendingQuestionIDs.isEmpty {
            return decision(shouldNotify: false, turnKey: key, suppression: .pendingQuestion)
        }
        if !pendingPermissionIDs.isEmpty {
            return decision(shouldNotify: false, turnKey: key, suppression: .pendingPermission)
        }
        if compacting {
            return decision(shouldNotify: false, turnKey: key, suppression: .compacting)
        }
        if !finalAnswerSettled {
            terminalTurnKey = key
            clearTerminalWork()
            return decision(shouldNotify: false, turnKey: key, suppression: .notSettled)
        }
        currentTurnNotified = true
        notifiedTurnKeys.insert(key)
        terminalTurnKey = key
        clearTerminalWork()
        return decision(shouldNotify: true, turnKey: key, suppression: nil)
    }

    private mutating func clearTerminalWork() {
        pendingQuestionIDs.removeAll()
        pendingPermissionIDs.removeAll()
        compacting = false
        activeSubagents.removeAll()
        awaitingWake = false
    }

    private func decision(
        shouldNotify: Bool,
        turnKey: String,
        suppression: CompletionSuppression?
    ) -> CompletionNotificationDecision {
        CompletionNotificationDecision(
            shouldNotify: shouldNotify,
            source: source,
            turnKey: turnKey,
            suppression: suppression
        )
    }
}

enum CompletionSourceEvent: Equatable, Sendable {
    case mainRunStarted
    case mainIntermediateTaskEnded
    case stepOrToolCompleted(id: String?)
    case subagentStarted(id: String)
    case subagentFinished(id: String)
    case parentWoke
    case reportArrived
    case questionAsked(batchID: String)
    case questionSettled(batchID: String)
    case permissionRequested(id: String)
    case permissionResolved(id: String)
    case compactionStarted
    case compactionEnded
    case mainFinalCompleted(outcome: CompletionOutcome, finalAnswerSettled: Bool)
    case mainFailed
    case mainCancelled

    func signal(turnKey: String) -> CompletionSignal {
        switch self {
        case .mainRunStarted:
            return .mainRunStarted(turnKey: turnKey)
        case .mainIntermediateTaskEnded:
            return .mainIntermediateTaskEnded(turnKey: turnKey)
        case .stepOrToolCompleted(let id):
            return .stepOrToolCompleted(turnKey: turnKey, id: id)
        case .subagentStarted(let id):
            return .subagentStarted(turnKey: turnKey, id: id)
        case .subagentFinished(let id):
            return .subagentFinished(turnKey: turnKey, id: id)
        case .parentWoke:
            return .parentWoke(turnKey: turnKey)
        case .reportArrived:
            return .reportArrived(turnKey: turnKey)
        case .questionAsked(let batchID):
            return .questionAsked(turnKey: turnKey, batchID: batchID)
        case .questionSettled(let batchID):
            return .questionSettled(turnKey: turnKey, batchID: batchID)
        case .permissionRequested(let id):
            return .permissionRequested(turnKey: turnKey, id: id)
        case .permissionResolved(let id):
            return .permissionResolved(turnKey: turnKey, id: id)
        case .compactionStarted:
            return .compactionStarted(turnKey: turnKey)
        case .compactionEnded:
            return .compactionEnded(turnKey: turnKey)
        case .mainFinalCompleted(let outcome, let settled):
            return .mainFinalCompleted(turnKey: turnKey, outcome: outcome, finalAnswerSettled: settled)
        case .mainFailed:
            return .mainFailed(turnKey: turnKey)
        case .mainCancelled:
            return .mainCancelled(turnKey: turnKey)
        }
    }
}

struct CompletionNotificationNotice: Equatable, Sendable {
    let decision: CompletionNotificationDecision
    let title: String
    let conversationID: UUID
    let connectionID: UUID?
    let kind: CompletionSourceKind
}

enum CompletionNotificationTarget: Equatable, Sendable {
    case openCode(sessionID: String)
    case localModel(conversationID: UUID)
    case harness(conversationID: UUID, connectionID: UUID)
}

struct OpenCodeCompletionEvidence: Equatable, Sendable {
    let observedActive: Bool
    let resultInThread: Bool
    let heldBySubagents: Bool
    let permissionsEmpty: Bool
    let isCompacting: Bool
    let outcome: CompletionOutcome
}

enum OpenCodeCompletionClassifier {
    static func signals(for evidence: OpenCodeCompletionEvidence, turnKey: String) -> [CompletionSignal] {
        guard evidence.observedActive else { return [] }
        switch evidence.outcome {
        case .completed:
            let settled = evidence.resultInThread
                && !evidence.heldBySubagents
                && evidence.permissionsEmpty
                && !evidence.isCompacting
            return [.mainFinalCompleted(
                turnKey: turnKey,
                outcome: .completed,
                finalAnswerSettled: settled
            )]
        case .failed:
            return [.mainFailed(turnKey: turnKey)]
        case .cancelled:
            return [.mainCancelled(turnKey: turnKey)]
        }
    }
}
