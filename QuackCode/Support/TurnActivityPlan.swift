import Foundation

/// A Live Activity card as the planner sees it: only what decides which card
/// stays on the Dynamic Island.
struct TurnActivityCard: Equatable {
    let sessionID: String
    let startedAt: Date
    let finished: Bool
    let active: Bool
}

/// What to end and what to keep so the Dynamic Island only shows one process.
///
/// The app keeps at most one Live Activity active: a new turn ends every other
/// card before it is requested, a reviewed finished card is ended, and leftovers
/// from an earlier launch are consolidated to the newest running card.
enum TurnActivityPlan {
    struct Decision: Equatable {
        let keep: Int?
        let end: [Int]
    }

    /// For a running turn: reuse the first active card of the session and end
    /// every other (including a finished card of another chat or duplicates).
    static func upsert(cards: [TurnActivityCard], sessionID: String) -> Decision {
        keepFirst(cards: cards, sessionID: sessionID)
    }

    /// For a finished turn: keep the session's card to show how it went and
    /// end every other. When no card remains (`keep == nil`) no finished card
    /// is created again after the user swiped it away.
    static func finish(cards: [TurnActivityCard], sessionID: String) -> Decision {
        keepFirst(cards: cards, sessionID: sessionID)
    }

    /// Ends every card of a session: the turn was reviewed while its chat was
    /// on screen, so no finished card is left to appear again.
    static func endSession(cards: [TurnActivityCard], sessionID: String) -> [Int] {
        cards.indices.filter { cards[$0].sessionID == sessionID }
    }

    /// Ends the finished cards that were reviewed and consolidates duplicate
    /// running cards to the newest one, so only one process stays.
    static func dismissFinished(
        cards: [TurnActivityCard],
        sessionID: String?
    ) -> Decision {
        var end: [Int] = []
        var remaining: [Int] = []

        for (index, card) in cards.enumerated() {
            if card.finished, sessionID == nil || card.sessionID == sessionID {
                end.append(index)
            } else {
                remaining.append(index)
            }
        }

        let running = remaining.filter { cards[$0].active && !cards[$0].finished }
        if running.count > 1 {
            let newest = running.max { cards[$0].startedAt < cards[$1].startedAt }
            if let newest {
                end += running.filter { $0 != newest }
            }
        }

        return Decision(keep: nil, end: end)
    }

    private static func keepFirst(
        cards: [TurnActivityCard],
        sessionID: String
    ) -> Decision {
        var keep: Int?
        var end: [Int] = []

        for (index, card) in cards.enumerated() {
            if keep == nil, card.active, card.sessionID == sessionID {
                keep = index
            } else {
                end.append(index)
            }
        }

        return Decision(keep: keep, end: end)
    }
}
