import ActivityKit
import Foundation
import TurnActivityKit

/// The turn in the Dynamic Island and on the Lock Screen.
///
/// One activity at a time: the chat that is working. It is started when the
/// agent begins and kept in step while it runs —at most one update every couple
/// of seconds, because the agent writes many times a second and the island does
/// not need each one— and, when the turn ends, it says how it went and **stays**
/// there until the user taps it, opens the app or opens that chat.
///
/// Every ActivityKit operation is queued and awaited one after another: ending
/// the previous card finishes before a new one is requested, and all other cards
/// are ended, so the Dynamic Island never shows two processes for one turn.
/// A finished card whose session has already been opened is ended and forgotten
/// instead of showing again.
@MainActor
final class TurnLiveActivity {
    static let shared = TurnLiveActivity()

    private var activity: Activity<TurnActivityAttributes>?
    private var lastState: TurnActivityAttributes.ContentState?
    private var lastUpdate = Date.distantPast
    /// The session showing now in the island.
    private var owner: String?
    /// When the turn that owns the island started: with two chats working, the
    /// one that started later takes it, and the other does not take it back.
    private var ownerStartedAt: Date?
    private var isForeground = true
    private var visibleSessionID: String?
    /// Serial queue of ActivityKit operations: they all run on the main actor
    /// and one after another, never overlapping.
    private var queue: Task<Void, Never>?

    /// Two updates closer than this are dropped, unless the phase changed: a
    /// progress line that moves on every delta would update twenty times a
    /// second for nothing.
    private let interval: TimeInterval = 1.5

    /// Whether the user allows Live Activities in iOS Settings.
    var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    // MARK: - Seeing the app and the chat

    /// The app came to the front or went away. A finished card is only kept
    /// while the user has not opened the app; opening it dismisses it.
    func setForeground(_ foreground: Bool, visibleSessionID: String?) {
        isForeground = foreground
        self.visibleSessionID = foreground ? visibleSessionID : nil
    }

    /// The chat on screen: if its turn already ended, its card has been
    /// reviewed and is dismissed.
    func setVisibleChat(_ sessionID: String?) {
        visibleSessionID = isForeground ? sessionID : nil
        if isForeground, let sessionID {
            dismissFinished(sessionID: sessionID)
        }
    }

    // MARK: - Following a turn

    /// The chat's turn as it is right now. The chat calls it on every publish,
    /// at most every 50 ms while the agent writes.
    func report(
        sessionID: String,
        chatTitle: String,
        turn: AgentActivity,
        waiting: Bool
    ) {
        guard isAvailable else { return }
        let state = Self.state(of: turn, waiting: waiting)

        if owner == sessionID {
            guard state != lastState else { return }

            let now = Date()
            let phaseMoved = state.phase != lastState?.phase
                || state.waiting != lastState?.waiting
            guard phaseMoved || now.timeIntervalSince(lastUpdate) >= interval else {
                return
            }

            lastState = state
            lastUpdate = now
            enqueue { [weak self] in
                await self?.upsert(sessionID: sessionID, chatTitle: chatTitle, state: state)
            }
            return
        }

        // Two chats working at once: the island keeps the turn that started
        // last instead of jumping from one to the other on every step.
        if let startedAt = ownerStartedAt, state.startedAt < startedAt {
            return
        }

        owner = sessionID
        ownerStartedAt = state.startedAt
        lastState = state
        lastUpdate = Date()
        enqueue { [weak self] in
            await self?.upsert(sessionID: sessionID, chatTitle: chatTitle, state: state)
        }
    }

    /// The turn stopped: the card says how it went and **stays** on the island
    /// and on the Lock Screen until the user taps it or opens the app.
    ///
    /// If the chat is on screen, the turn has already been reviewed: its card
    /// is ended at once instead of showing a finished process again.
    func finish(sessionID: String, outcome: TurnOutcome) {
        guard owner == sessionID else { return }

        let reviewed = isForeground && visibleSessionID == sessionID
        let state = Self.closing(outcome, from: lastState)
        owner = nil
        ownerStartedAt = nil
        lastState = nil

        guard let state, !reviewed, isAvailable else {
            enqueue { [weak self] in
                await self?.end(sessionID: sessionID)
            }
            return
        }

        enqueue { [weak self] in
            await self?.finishActivity(sessionID: sessionID, state: state)
        }
    }

    /// Ends the cards that already say how their turn went. The app calls it
    /// when the user opens it —or taps the island, which opens the app—: a
    /// finished card goes away when it is tapped or opened, not before. With a
    /// session, only that chat's reviewed card is ended.
    func dismissFinished(sessionID: String? = nil) {
        if let last = lastState, last.finished {
            if sessionID == nil || owner == sessionID {
                owner = nil
                ownerStartedAt = nil
                lastState = nil
            }
        }

        enqueue { [weak self] in
            await self?.endFinished(sessionID: sessionID)
        }
    }

    // MARK: - Starting, updating and closing

    /// Serialises every ActivityKit mutation: the next operation waits for the
    /// previous one to finish, so two cards are never requested at once.
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled else { return }
            await operation()
        }
    }

    /// Makes sure the only active card is this turn's, reusing the one already
    /// on the island when it belongs to the same session and ending every other
    /// (including a leftover from an earlier launch or a finished chat).
    private func upsert(
        sessionID: String,
        chatTitle: String,
        state: TurnActivityAttributes.ContentState
    ) async {
        guard isAvailable else { return }

        let cards = Activity<TurnActivityAttributes>.activities
        let plan = TurnActivityPlan.upsert(cards: Self.infos(cards), sessionID: sessionID)
        for index in plan.end {
            await cards[index].end(nil, dismissalPolicy: .immediate)
        }

        var target = plan.keep.map { cards[$0] }
        if target == nil {
            target = try? Activity.request(
                attributes: TurnActivityAttributes(sessionID: sessionID, chatTitle: chatTitle),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(300)),
                pushType: nil
            )
        }

        guard let target else { return }
        activity = target
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300))
        await target.update(content)
    }

    /// Shows how the turn ended on the existing card and ends any other card,
    /// so only one process stays on the island. It does not create a finished
    /// card if the user already swiped it away.
    private func finishActivity(
        sessionID: String,
        state: TurnActivityAttributes.ContentState
    ) async {
        let cards = Activity<TurnActivityAttributes>.activities
        let plan = TurnActivityPlan.finish(cards: Self.infos(cards), sessionID: sessionID)
        for index in plan.end {
            await cards[index].end(nil, dismissalPolicy: .immediate)
        }

        guard let index = plan.keep else {
            if activity?.attributes.sessionID == sessionID { activity = nil }
            return
        }

        let target = cards[index]
        activity = target
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300))
        await target.update(content)
    }

    private func end(sessionID: String) async {
        let cards = Activity<TurnActivityAttributes>.activities
        let indexes = TurnActivityPlan.endSession(
            cards: Self.infos(cards),
            sessionID: sessionID
        )
        for index in indexes {
            await cards[index].end(nil, dismissalPolicy: .immediate)
        }

        if activity?.attributes.sessionID == sessionID {
            activity = nil
        }
    }

    private func endFinished(sessionID: String?) async {
        let cards = Activity<TurnActivityAttributes>.activities
        let plan = TurnActivityPlan.dismissFinished(
            cards: Self.infos(cards),
            sessionID: sessionID
        )
        for index in plan.end {
            await cards[index].end(nil, dismissalPolicy: .immediate)
        }

        if let current = activity, current.content.state.finished,
           sessionID == nil || current.attributes.sessionID == sessionID {
            activity = nil
        }
    }

    private static func infos(
        _ cards: [Activity<TurnActivityAttributes>]
    ) -> [TurnActivityCard] {
        cards.map { card in
            TurnActivityCard(
                sessionID: card.attributes.sessionID,
                startedAt: card.content.state.startedAt,
                finished: card.content.state.finished,
                active: card.activityState == .active
            )
        }
    }

    // MARK: - Copy

    /// What the agent is doing, in the words the app already uses.
    static func state(
        of turn: AgentActivity,
        waiting: Bool
    ) -> TurnActivityAttributes.ContentState {
        TurnActivityAttributes.ContentState(
            phase: turn.title,
            detail: detail(of: turn),
            symbol: turn.phase.symbol,
            tone: toneName(turn.phase.tone),
            startedAt: turn.startedAt ?? Date(),
            waiting: waiting,
            files: turn.filesChanged.count,
            tokens: turn.tokens
        )
    }

    /// The action of the moment: the command, the path or the error, on one
    /// line, as the turn bar shows it.
    private static func detail(of turn: AgentActivity) -> String {
        [turn.detail, turn.progress]
            .compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return ToolPresentation.collapsed(value)
            }
            .joined(separator: " · ")
    }

    private static func toneName(_ tone: AgentActivity.Phase.Tone) -> String {
        switch tone {
        case .success:
            return "success"
        case .warning:
            return "warning"
        case .error:
            return "error"
        case .muted, .neutral:
            return "neutral"
        }
    }

    /// The card of a turn that has ended: what happened instead of what was
    /// happening.
    private static func closing(
        _ outcome: TurnOutcome,
        from last: TurnActivityAttributes.ContentState?
    ) -> TurnActivityAttributes.ContentState? {
        guard var state = last else { return nil }
        state.waiting = false
        state.finished = true

        switch outcome {
        case .finished:
            state.phase = L("Turno terminado", "Turn finished")
            state.detail = ""
            state.symbol = "checkmark"
            state.tone = "success"
        case .failed(let message):
            state.phase = L("Error", "Error")
            state.detail = ToolPresentation.collapsed(message)
            state.symbol = "exclamationmark.triangle.fill"
            state.tone = "error"
        case .interrupted(let message):
            state.phase = L("Detenido", "Interrupted")
            state.detail = ToolPresentation.collapsed(message)
            state.symbol = "stop.fill"
            state.tone = "neutral"
        }

        return state
    }
}
