import Foundation

enum RelayOutcome: String, Codable, Sendable {
    case completed
    case failed
    case stopped
}

struct RelayTurn: Equatable, Sendable {
    var source: HandoffSource
    var turnKey: String
    var outcome: RelayOutcome
    var answer: String?
    var prompt: String?
    var now: Date
}

enum RelayDeliveryStatus: Codable, Equatable, Sendable {
    case delivered(at: Date)
    case failed(at: Date, failure: HandoffFailureCode)
}

struct RelayRule: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var source: HandoffSource
    var target: HandoffTarget
    var includePrompt: Bool
    var isEnabled: Bool
    var createdAt: Date
    var lastDeliveredTurnKey: String?
    var lastDelivery: RelayDeliveryStatus?
}

struct RelayDecision: Equatable, Sendable {
    var ruleID: UUID
    var target: HandoffTarget
    var envelope: HandoffEnvelope
    var rendered: String
}
