import Foundation

enum RelayEngine {
    static func decisions(turn: RelayTurn, rules: [RelayRule]) -> [RelayDecision] {
        var decisions: [RelayDecision] = []
        for rule in rules {
            guard RelayStore.matches(rule.source, turn.source) else { continue }
            guard rule.isEnabled, turn.outcome == .completed else { continue }
            guard let answer = turn.answer else { continue }
            guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            guard rule.lastDeliveredTurnKey != turn.turnKey else { continue }
            guard turn.source.hop == 0 else { continue }
            if let prompt = turn.prompt, HandoffFormatter.containsEnvelope(prompt) {
                continue
            }

            let envelope = HandoffFormatter.makeEnvelope(
                source: turn.source,
                body: answer,
                prompt: turn.prompt,
                includePrompt: rule.includePrompt,
                reason: .relay,
                now: turn.now
            )
            let rendered = HandoffFormatter.render(envelope)
            decisions.append(RelayDecision(
                ruleID: rule.id,
                target: rule.target,
                envelope: envelope,
                rendered: rendered
            ))
        }
        return decisions
    }
}

enum RelayStore {
    static let storageKey = "opencode.relays.v1"

    static func load(defaults: UserDefaults = .standard) -> [RelayRule] {
        guard let data = defaults.data(forKey: storageKey),
              let rules = try? JSONDecoder().decode([RelayRule].self, from: data)
        else {
            return []
        }
        return rules
    }

    static func save(_ rules: [RelayRule], defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func upsert(_ rule: RelayRule, in rules: [RelayRule]) -> [RelayRule] {
        var updated = rules
        if let index = updated.firstIndex(where: { $0.id == rule.id }) {
            updated[index] = rule
        } else {
            updated.append(rule)
        }
        return updated
    }

    static func remove(id: UUID, from rules: [RelayRule]) -> [RelayRule] {
        rules.filter { $0.id != id }
    }

    static func matches(_ lhs: HandoffSource, _ rhs: HandoffSource) -> Bool {
        guard lhs.kind == rhs.kind else { return false }
        switch lhs.kind {
        case .openCode:
            return lhs.serverID == rhs.serverID && lhs.sessionID == rhs.sessionID
        case .localModel:
            return lhs.endpointID == rhs.endpointID && lhs.conversationID == rhs.conversationID
        case .claudeCode, .codex, .antigravity:
            return false
        }
    }

    static func rules(for source: HandoffSource, in rules: [RelayRule]) -> [RelayRule] {
        rules.filter { matches($0.source, source) }
    }

    static func markDelivered(
        ruleID: UUID,
        turnKey: String,
        at: Date,
        in rules: [RelayRule]
    ) -> [RelayRule] {
        rules.map { rule in
            guard rule.id == ruleID else { return rule }
            var updated = rule
            updated.lastDeliveredTurnKey = turnKey
            updated.lastDelivery = .delivered(at: at)
            return updated
        }
    }

    static func markFailed(
        ruleID: UUID,
        failure: HandoffFailureCode,
        at: Date,
        in rules: [RelayRule]
    ) -> [RelayRule] {
        rules.map { rule in
            guard rule.id == ruleID else { return rule }
            var updated = rule
            updated.lastDelivery = .failed(at: at, failure: failure)
            return updated
        }
    }
}

enum RelayTurnBuilder {
    static func openCode(
        source: HandoffSource,
        sessionID: String,
        turnToken: Int,
        outcome: RelayOutcome,
        answer: String?,
        prompt: String?
    ) -> RelayTurn {
        RelayTurn(
            source: source,
            turnKey: "opencode:\(sessionID):\(turnToken)",
            outcome: outcome,
            answer: answer,
            prompt: prompt,
            now: Date()
        )
    }

    static func local(
        source: HandoffSource,
        conversationID: UUID,
        assistantMessageID: UUID,
        outcome: RelayOutcome,
        answer: String?,
        prompt: String?,
        promptOrigin: LocalMessageOrigin?
    ) -> RelayTurn {
        var adjusted = source
        adjusted.hop = promptOrigin.map { max(1, $0.hop) } ?? 0
        return RelayTurn(
            source: adjusted,
            turnKey: "local:\(conversationID.uuidString):\(assistantMessageID.uuidString)",
            outcome: outcome,
            answer: answer,
            prompt: prompt,
            now: Date()
        )
    }
}
