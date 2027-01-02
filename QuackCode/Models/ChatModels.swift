import Foundation

struct ServerSession: Hashable {
    var id: String
    var title: String?
    var updated: Double
    /// Agent and model the session has selected on the server.
    var selection: SessionSelection = SessionSelection()
    /// Session the app created only to host its persistent terminals. It is
    /// not a chat and is not offered in "Server sessions".
    var isTerminalHost: Bool = false
    /// The session it was created under: subagents are child sessions that
    /// work in the background and report back to their parent.
    var parentID: String? = nil
    /// A fork copies another session; it is a child too, but it is not a
    /// subagent working for its parent.
    var isFork: Bool = false

    static func parse(_ value: JSONValue) -> ServerSession? {
        guard let id = value["id"]?.stringValue else { return nil }
        let metadata = value["metadata"]?.objectValue
        return ServerSession(
            id: id,
            title: value["title"]?.stringValue,
            updated: value["time"]?["updated"]?.doubleValue ?? 0,
            selection: SessionSelection.parse(value),
            isTerminalHost: metadata?["kind"]?.stringValue == "terminal",
            parentID: value["parentID"]?.stringValue,
            isFork: value["fork"]?.objectValue != nil
        )
    }
}

struct PermissionRequest: Identifiable, Hashable {
    var id: String
    var sessionID: String
    var action: String
    var resources: [String]
    var message: String?

    static func parse(_ value: JSONValue, sessionID: String) -> PermissionRequest? {
        guard let id = value["id"]?.stringValue ?? value["requestID"]?.stringValue else { return nil }
        return PermissionRequest(
            id: id,
            sessionID: value["sessionID"]?.stringValue ?? sessionID,
            action: value["action"]?.stringValue ?? L("acción", "action"),
            resources: value["resources"]?.arrayValue?.compactMap { $0.stringValue } ?? [],
            message: value["message"]?.stringValue
        )
    }
}

/// A step of a message: what the agent thinks, the tool it calls and the
/// text it answers. The view draws them separately so the process can be
/// folded and the answer always stays in view.
struct ChatBlock: Identifiable, Hashable {
    enum Kind: String, Hashable {
        /// Text of the answer.
        case text
        /// The agent's reasoning.
        case reasoning
        /// Call to a tool with its input and its output.
        case tool
        /// Server shell command.
        case shell
        /// System notice or compaction.
        case note
    }

    enum Status: Hashable {
        case running
        case done
        case failed(String)
    }

    var id: String
    var kind: Kind
    var title: String
    var body: String
    var status: Status = .done
    /// When the step started and when its last change arrived, when the
    /// server publishes them.
    var startedAt: Date?
    var updatedAt: Date?
    /// What the tool says about its progress: lines read, a percentage, a
    /// loose message.
    var progress: String?
    /// The server is still writing this part (`state.status` is `streaming`):
    /// it is drawn as in progress even if its full input is missing.
    var isStreaming: Bool = false
    var questionForm: SessionQuestionForm?

    var isRunning: Bool {
        if case .running = status { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    /// The step is no longer working: the view folds it on its own. While it
    /// works it stays expanded.
    var isFinished: Bool { !isRunning }
}

struct ChatMessage: Identifiable, Hashable {
    enum Role: String {
        case user
        case assistant
        case tool
        case system
    }

    /// State of a conversation compaction (`type: "compaction"`). The server
    /// writes it into the thread with its own status, so the summary can be
    /// shown in progress and say why it failed.
    enum Compaction: Hashable {
        case running
        case completed
        case failed(String)

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }
    }

    var id: String
    var role: Role
    var text: String
    var timestamp: Date?
    /// The message split into steps. Empty for those that are not split.
    var blocks: [ChatBlock] = []
    /// The server already closed the message (`time.completed`).
    var isFinished: Bool = true
    /// Only on compactions: their state on the server.
    var compaction: Compaction?
    /// `true` for the synthetic message a subagent sends to its parent
    /// (`<background-result kind="subagent">`): it wakes the main agent,
    /// but it is not its answer and does not finish the turn by itself.
    var isSynthetic: Bool = false

    /// The answer: only the text, without the process that produced it.
    var answer: String {
        blocks
            .filter { $0.kind == .text }
            .map(\.body)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
    }

    /// The process: reasoning, tools and shell, in order.
    var steps: [ChatBlock] {
        blocks.filter { $0.kind != .text }
    }

    /// Some step is working right now.
    var hasRunningStep: Bool {
        blocks.contains(where: \.isRunning)
    }
}

/// How a turn ended, so the notification and the card can say it.
enum TurnOutcome: Equatable {
    case finished
    case failed(String)
    case interrupted(String)
}

enum ChatStatus: Equatable {
    case unknown
    case idle
    case running
    case awaitingPermission
    case failed(String)

    var label: String {
        switch self {
        case .unknown:
            return L("Sin estado", "No state")
        case .idle:
            return L("En espera", "Idle")
        case .running:
            return L("Ejecutando", "Running")
        case .awaitingPermission:
            return L("Pide permiso", "Waiting for permission")
        case .failed(let message):
            return L("Error: \(message)", "Error: \(message)")
        }
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isAwaitingPermission: Bool {
        if case .awaitingPermission = self { return true }
        return false
    }
}

/// What the permission poll says the chat's status should be. The thread still
/// rules when the last pending permission disappears: `ChatSessionModel`
/// reconciles the status with it instead of leaving the chat stuck in
/// «awaiting permission» with no card to answer.
enum PermissionSync {
    static func nextStatus(current: ChatStatus, hasPermissions: Bool) -> ChatStatus {
        if hasPermissions { return .awaitingPermission }
        if current.isAwaitingPermission { return .idle }
        return current
    }
}

/// What the thread itself says about the agent's work, without depending on
/// the server's notices.
enum ChatRunState {
    /// The turn ended: the last message is not the user's and the agent's is
    /// closed, with no step in progress. A compaction in progress also counts
    /// as agent work: the turn is still alive.
    ///
    /// It also has to carry a result (`hasResult`): a message that has arrived
    /// without anything written yet does not close the turn, because its text
    /// may still be coming and the chat was left «en espera» with no answer.
    static func isFinished(_ messages: [ChatMessage]) -> Bool {
        guard let last = messages.last, last.role != .user else { return false }
        if last.hasRunningStep { return false }
        guard let assistant = messages.last(where: { $0.role == .assistant }) else {
            return false
        }
        return assistant.isFinished && !assistant.hasRunningStep && hasResult(messages)
    }

    /// A completed tool call is a displayable result, not the parent's answer.
    static func hasFinalAnswer(_ messages: [ChatMessage]) -> Bool {
        guard let last = messages.last, last.role == .assistant, !last.isSynthetic,
              last.isFinished, !last.hasRunningStep, last.compaction == nil,
              let tail = last.blocks.last(where: { block in
                  block.kind != .text || !block.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }) else { return false }
        return tail.kind == .text && !tail.isStreaming && !tail.isFailed
    }

    /// The thread carries the report of a finished subagent. While the report
    /// is the last message the turn is alive: the main agent still has to
    /// answer after it.
    static func hasSubagentReport(_ messages: [ChatMessage]) -> Bool {
        messages.last?.isSynthetic == true
    }

    /// The main agent already answered in its final round after the subagent's
    /// report: its answer comes after the report and closes the thread.
    static func hasFinalAnswerAfterReport(_ messages: [ChatMessage]) -> Bool {
        guard let report = messages.lastIndex(where: \.isSynthetic) else { return false }
        guard isFinished(messages) else { return false }
        return messages[(report + 1)...].contains { $0.role == .assistant }
    }

    /// The thread itself shows the agent still working: its message is open
    /// or keeps a step in progress, with no later user prompt. It is what
    /// starts the polling again when a chat is opened with the turn already
    /// running on the server.
    static func isWorking(_ messages: [ChatMessage]) -> Bool {
        guard let index = messages.lastIndex(where: { $0.role == .assistant }) else {
            return false
        }
        if messages[(index + 1)...].contains(where: { $0.role == .user }) {
            return false
        }
        return !messages[index].isFinished || messages[index].hasRunningStep
    }

    /// The thread already carries what the turn answers: the answer's text or a
    /// step (a tool, a command) to show. An agent message that has arrived
    /// with nothing in it is not a result yet.
    static func hasResult(_ messages: [ChatMessage]) -> Bool {
        guard let assistant = messages.last(where: { $0.role == .assistant }) else {
            return false
        }

        let answer = assistant.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !answer.isEmpty { return true }

        return assistant.blocks.contains { block in
            block.kind != .text && block.kind != .reasoning
        }
    }
}

/// When a chat's turn can end while it has subagents.
///
/// A subagent never ends the turn on its own, not even while the main agent
/// is still executing a round: the subagent's report has to wake the main
/// agent for one last round, and the turn ends only when that round ends
/// (or when its final answer is already in the thread after the report).
struct TurnGate: Equatable {
    /// Subagent sessions whose execution is still working.
    private(set) var active: Set<String> = []
    /// A subagent ended and its report has not woken the main agent yet.
    private(set) var awaitingWake = false

    /// The chat cannot finish while a subagent works or while the main agent
    /// is about to be woken by its report.
    var held: Bool { !active.isEmpty || awaitingWake }

    var hasPending: Bool { held }

    mutating func reset() {
        active.removeAll()
        awaitingWake = false
    }

    /// The main agent started or resumed its own execution: its report has
    /// woken it.
    mutating func parentStarted() {
        awaitingWake = false
    }

    /// A subagent started or was woken for another round. Returns `true`
    /// when it was not already working.
    @discardableResult
    mutating func subagentStarted(_ id: String) -> Bool {
        let inserted = active.insert(id).inserted
        awaitingWake = false
        return inserted
    }

    /// A subagent ended its execution. The turn never ends here, also when
    /// the main agent is still executing its round: its report still has to
    /// wake it for the final round.
    mutating func subagentFinished(_ id: String) {
        active.remove(id)
        if active.isEmpty {
            awaitingWake = true
        }
    }

    /// The thread carries the subagent's report: the wake was delivered.
    /// The turn still waits for the main agent's final answer, because the
    /// report is the last message and does not close the thread.
    mutating func reportArrived() {
        awaitingWake = false
    }

    /// Replaces the working subagents with the server's active sessions.
    /// When the sync drops the last one —it ended while the app was away—
    /// its report is still pending: the turn does not end here.
    mutating func replaceActive(_ ids: Set<String>) {
        let removed = !active.subtracting(ids).isEmpty
        active = ids
        if !active.isEmpty {
            awaitingWake = false
        } else if removed {
            awaitingWake = true
        }
    }

    /// The main agent ended a round: the turn finishes only when no subagent
    /// is working and no report is waiting to wake it.
    func parentEnded() -> Bool {
        !held
    }
}

/// What a subagent event changes in its parent chat.
enum SubagentChange: Equatable {
    case started(String)
    case finished(String)
}

enum SubagentStatus: String, Equatable, Sendable {
    case working
    case completed
    case failed
}

struct SubagentEntry: Identifiable, Equatable, Sendable {
    var id: String
    var parentID: String?
    var title: String?
    var agent: String?
    var status: SubagentStatus
    var updatedAt: Date?
}

/// Normalized identity fields for a subagent entry: trimmed, with blank values
/// treated as absent.
private func trimmedNonEmpty(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

enum SubagentRoster {
    static func displayName(_ entry: SubagentEntry) -> String {
        trimmedNonEmpty(entry.title)
            ?? trimmedNonEmpty(entry.agent)
            ?? L("Subagente", "Subagent")
    }

    static func shortID(_ id: String) -> String {
        guard id.count > 8 else { return id }
        return "…" + String(id.suffix(6))
    }

    static func statusLabel(_ status: SubagentStatus) -> String {
        switch status {
        case .working:
            return L("Trabajando", "Working")
        case .completed:
            return L("Terminado", "Done")
        case .failed:
            return L("Con error", "Failed")
        }
    }

    /// Working first, then failed, then completed; newest first inside each
    /// status, with the id as a deterministic tie-breaker.
    static func sorted(_ entries: [SubagentEntry]) -> [SubagentEntry] {
        entries.sorted { lhs, rhs in
            let leftRank = rank(lhs.status)
            let rightRank = rank(rhs.status)
            if leftRank != rightRank { return leftRank < rightRank }

            switch (lhs.updatedAt, rhs.updatedAt) {
            case let (left?, right?):
                if left != right { return left > right }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                break
            }

            return lhs.id < rhs.id
        }
    }

    private static func rank(_ status: SubagentStatus) -> Int {
        switch status {
        case .working:
            return 0
        case .failed:
            return 1
        case .completed:
            return 2
        }
    }
}

/// Which sessions are subagent children and where the back button goes. Only
/// non-fork links are recorded; a rebuilt value drops entries that disappeared
/// or became forks.
struct SubagentParentLink: Equatable, Sendable {
    private(set) var parents: [String: String] = [:]

    init() {}

    mutating func record(child: String, parent: String) {
        guard let child = trimmedNonEmpty(child),
              let parent = trimmedNonEmpty(parent),
              child != parent
        else {
            return
        }
        parents[child] = parent
    }

    func parentID(of session: String) -> String? {
        parents[session]
    }

    /// Top-most ancestor of a linked subagent. A partial chain stops at the
    /// last known ancestor and a cycle stops at the last non-repeating
    /// ancestor, never returning the starting session.
    func backTarget(of session: String) -> String? {
        var visited: Set<String> = [session]
        var current = parents[session]
        var last: String?
        while let id = current, visited.insert(id).inserted {
            last = id
            current = parents[id]
        }
        return last
    }

    func isSubagent(_ session: String) -> Bool {
        parents[session] != nil
    }
}

/// Parent/child relation of sessions and the subagent sessions still working.
///
/// Subagents always run in the background in child sessions: the parent can end
/// its execution while they work, and each child wakes it with a synthetic
/// `<background-result kind="subagent">` message when it goes idle. The chat
/// must stay running until the main agent finishes its final round, not when a
/// subagent ends.
struct SubagentTracker: Equatable {
    /// Direct parent of each child session.
    private(set) var parents: [String: String] = [:]
    /// Child sessions that are subagents (a fork copies a session, it does not
    /// work for its parent).
    private(set) var subagentIDs: Set<String> = []
    /// Subagent sessions whose execution is still working.
    private(set) var running: Set<String> = []
    /// Visible roster of current non-fork subagents. Forks and descendants of
    /// a fork are never present.
    private(set) var entries: [String: SubagentEntry] = [:]

    static let endEvents: Set<String> = [
        "session.execution.succeeded",
        "session.execution.failed",
        "session.execution.interrupted",
        "session.idle"
    ]

    static let runningEvents: Set<String> = [
        "session.execution.started",
        "session.step.started",
        "session.step.first-token",
        "session.step.failed",
        "session.text.started",
        "session.text.delta",
        "session.text.ended",
        "session.reasoning.started",
        "session.reasoning.delta",
        "session.reasoning.ended",
        "session.tool.input.started",
        "session.tool.input.delta",
        "session.tool.input.ended",
        "session.tool.called",
        "session.tool.progress",
        "session.tool.success",
        "session.tool.failed",
        "session.retry.scheduled",
        "session.compaction.started",
        "session.compaction.delta"
    ]

    mutating func link(
        child: String,
        parent: String,
        fork: Bool = false,
        title: String? = nil,
        agent: String? = nil,
        at: Date = Date()
    ) {
        guard !child.isEmpty, !parent.isEmpty, child != parent else { return }
        parents[child] = parent

        if fork {
            subagentIDs.remove(child)
            running.remove(child)
            entries.removeValue(forKey: child)
            pruneEntriesUnderForks()
            return
        }

        subagentIDs.insert(child)
        guard !hasForkAncestor(child) else {
            entries.removeValue(forKey: child)
            pruneEntriesUnderForks()
            return
        }

        let normalizedTitle = trimmedNonEmpty(title)
        let normalizedAgent = trimmedNonEmpty(agent)
        if var entry = entries[child] {
            entry.parentID = parent
            if let normalizedTitle { entry.title = normalizedTitle }
            if let normalizedAgent { entry.agent = normalizedAgent }
            entry.updatedAt = at
            entries[child] = entry
        } else {
            entries[child] = SubagentEntry(
                id: child,
                parentID: parent,
                title: normalizedTitle,
                agent: normalizedAgent,
                status: .working,
                updatedAt: at
            )
        }
    }

    /// Applies a server event. `session.created` with a `parentID` starts a
    /// child session working (subagents run in the background as soon as they
    /// are created); the child's execution end stops it. Only the parent's own
    /// execution end can finish the chat.
    mutating func apply(_ event: ServerEvent, at: Date = Date()) -> SubagentChange? {
        let type = event.type

        if type == "session.created" {
            guard let child = event.sessionID,
                  let parent = EventRouter.parentID(in: event.payload),
                  !child.isEmpty, !parent.isEmpty, child != parent
            else {
                return nil
            }
            let data = event.payload["data"] ?? event.payload
            let info: JSONValue? =
                data["info"] ?? data["session"]?["info"] ?? data["session"]
            let title = trimmedNonEmpty(
                data["title"]?.stringValue ?? info?["title"]?.stringValue
            )
            let agent = trimmedNonEmpty(
                data["agent"]?.stringValue ?? info?["agent"]?.stringValue
            )
            link(
                child: child,
                parent: parent,
                fork: false,
                title: title,
                agent: agent,
                at: at
            )
            if var entry = entries[child] {
                entry.status = .working
                entry.updatedAt = at
                entries[child] = entry
            }
            return running.insert(child).inserted ? .started(child) : nil
        }

        if type == "session.forked" {
            if let child = event.sessionID,
               let parent = EventRouter.parentID(in: event.payload) {
                link(child: child, parent: parent, fork: true, at: at)
            }
            return nil
        }

        guard let session = event.sessionID, isSubagent(session) else {
            return nil
        }

        if type == "session.deleted" {
            setEntryStatus(session, to: .completed, at: at)
            return running.remove(session) != nil ? .finished(session) : nil
        }

        if type == "session.status" {
            let status = Self.status(event.payload)
            if status == "idle" {
                setEntryStatus(session, to: .completed, at: at)
                return running.remove(session) != nil ? .finished(session) : nil
            }
            if status == "busy" || status == "retry" || status == "running" {
                setEntryStatus(session, to: .working, at: at)
                return running.insert(session).inserted ? .started(session) : nil
            }
            return nil
        }

        // A synthetic report (from a grandchild) or an inbox delivery wakes
        // this child: it runs again until its execution ends.
        if type == "session.synthetic" || type == "session.inbox.delivered" {
            setEntryStatus(session, to: .working, at: at)
            return running.insert(session).inserted ? .started(session) : nil
        }

        if Self.endEvents.contains(type) {
            let failed = type == "session.execution.failed"
                || type == "session.execution.interrupted"
            setEntryStatus(session, to: failed ? .failed : .completed, at: at)
            return running.remove(session) != nil ? .finished(session) : nil
        }

        if Self.runningEvents.contains(type) {
            setEntryStatus(session, to: .working, at: at)
            return running.insert(session).inserted ? .started(session) : nil
        }

        return nil
    }

    /// Replaces which subagents are running, from the server's active sessions.
    /// Active entries work; previously working entries that are gone are done;
    /// failed entries stay failed unless the server says they are working.
    mutating func setRunning(_ active: Set<String>, at: Date = Date()) {
        running = active.filter { subagentIDs.contains($0) }

        for (id, entry) in entries {
            var updated = entry
            if running.contains(id) {
                updated.status = .working
            } else if updated.status == .working {
                updated.status = .completed
            } else {
                continue
            }

            if updated.status != entry.status {
                updated.updatedAt = at
                entries[id] = updated
            }
        }
    }

    /// Non-fork subagent descendants of a session, ready to display.
    func entries(for ancestor: String) -> [SubagentEntry] {
        SubagentRoster.sorted(
            entries.values.filter { entry in
                entry.id != ancestor && ancestors(of: entry.id).contains(ancestor)
            }
        )
    }

    private mutating func setEntryStatus(
        _ session: String,
        to status: SubagentStatus,
        at: Date
    ) {
        guard var entry = entries[session], entry.status != status else { return }
        entry.status = status
        entry.updatedAt = at
        entries[session] = entry
    }

    private func isFork(_ session: String) -> Bool {
        parents[session] != nil && !subagentIDs.contains(session)
    }

    private func hasForkAncestor(_ session: String) -> Bool {
        ancestors(of: session).contains { isFork($0) }
    }

    private mutating func pruneEntriesUnderForks() {
        let pruned = entries.keys.filter { isFork($0) || hasForkAncestor($0) }
        for id in pruned {
            entries.removeValue(forKey: id)
        }
    }

    func isSubagent(_ session: String) -> Bool {
        subagentIDs.contains(session)
    }

    /// Ancestors of a session, nearest first.
    func ancestors(of session: String) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        var current = parents[session]
        while let id = current, seen.insert(id).inserted {
            result.append(id)
            current = parents[id]
        }
        return result
    }

    /// Subagents below a session that are still working.
    func runningDescendants(of session: String) -> Set<String> {
        Set(running.filter { child in
            child != session && ancestors(of: child).contains(session)
        })
    }

    private static func status(_ payload: JSONValue) -> String? {
        let data = payload["data"] ?? payload
        for value in [data["status"], data["type"], data] {
            if let text = value?.stringValue { return text }
            if let text = value?["type"]?.stringValue { return text }
            if let text = value?["status"]?.stringValue { return text }
        }
        return nil
    }
}

/// How much context the conversation carries: what the agent's last turn put
/// into the model and what fits in it.
struct ChatContextUsage: Equatable {
    var used: Int
    var limit: Int?

    /// What is left to use, when the server publishes the limit.
    var remaining: Int? {
        guard let limit else { return nil }
        return max(0, limit - used)
    }

    /// Fraction used, from 0 to 1.
    var fraction: Double? {
        guard let limit, limit > 0 else { return nil }
        return min(1, Double(used) / Double(limit))
    }

    var percent: Int? {
        fraction.map { Int(($0 * 100).rounded()) }
    }

    /// Short number for the header: `816`, `24.3k` or `200k`.
    static func short(_ tokens: Int) -> String {
        guard tokens >= 1000 else { return "\(max(0, tokens))" }
        let thousands = Double(tokens) / 1000
        guard thousands < 100 else { return String(format: "%.0fk", thousands) }

        let number = String(format: "%.1f", thousands)
        let text = AppLanguage.current.isEnglish
            ? number
            : number.replacingOccurrences(of: ".", with: ",")
        return text + "k"
    }
}

enum ChatContextReader {
    /// Tokens the context occupies: the input the agent sent to the model
    /// plus what it wrote. Cache reads were already context and cache writes
    /// are part of the input, so they are not counted separately.
    ///
    /// It is counted since the last compaction, which resets the context:
    /// right after one, what remains is its summary, estimated from its
    /// characters (about four letters per token).
    static func usedTokens(from values: [JSONValue]) -> Int? {
        func time(_ value: JSONValue) -> Double {
            value["time"]?["created"]?.doubleValue ?? 0
        }

        let compaction = values
            .filter { $0["type"]?.stringValue == "compaction" }
            .max { time($0) < time($1) }
        let cutoff = compaction.map(time) ?? 0

        let assistant = values
            .filter { $0["type"]?.stringValue == "assistant" }
            .filter { time($0) >= cutoff }
            .max { time($0) < time($1) }

        if let tokens = assistant?["tokens"] {
            let input = tokens["input"]?.intValue ?? 0
            let cached = tokens["cache"]?["read"]?.intValue ?? 0
            let output = tokens["output"]?.intValue ?? 0
            let used = input + cached + output
            if used > 0 { return used }
        }

        if let summary = compaction?["summary"]?.stringValue, !summary.isEmpty {
            return max(1, summary.count / 4)
        }

        return nil
    }
}

/// Turns the messages projected by the server into something that can be
/// shown without knowing every schema variant.
enum ChatMessageParser {
    static func messages(from values: [JSONValue]) -> [ChatMessage] {
        let parsed: [(index: Int, message: ChatMessage)] = values.enumerated().compactMap { offset, value in
            guard let message = message(from: value) else { return nil }
            return (offset, message)
        }
        return ordered(parsed)
    }

    static func messages(from data: Data) -> [ChatMessage] {
        guard let value = JSONValue.parse(data) else { return [] }
        return messages(from: value["data"]?.arrayValue ?? value.arrayValue ?? [])
    }

    /// The thread is always read top to bottom as it happened: first the
    /// prompt and then the agent's work. The server does not always honour
    /// `order=asc`, so it is sorted here by creation time and, when two
    /// messages share a time, the user's goes before the answer.
    private static func ordered(
        _ parsed: [(index: Int, message: ChatMessage)]
    ) -> [ChatMessage] {
        guard parsed.count > 1 else { return parsed.map { $0.message } }

        // Messages without a time inherit the previous one's so the thread is
        // not broken when the server omits `time`.
        var keys: [Date] = []
        var last = Date(timeIntervalSince1970: 0)
        for item in parsed {
            let key = item.message.timestamp ?? last
            keys.append(key)
            last = key
        }

        let keyed = parsed.enumerated().map { position, item in
            (
                key: keys[position],
                rank: rank(item.message.role),
                position: item.index,
                message: item.message
            )
        }

        return keyed.sorted { lhs, rhs in
            if lhs.key != rhs.key { return lhs.key < rhs.key }
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.position < rhs.position
        }.map { $0.message }
    }

    /// Only separates the user from the agent: at the same time, the prompt
    /// goes before the answer. Other messages keep their order.
    private static func rank(_ role: ChatMessage.Role) -> Int {
        switch role {
        case .user:
            return 0
        case .assistant:
            return 1
        case .tool, .system:
            return 2
        }
    }

    static func message(from value: JSONValue) -> ChatMessage? {
        guard let id = value["id"]?.stringValue,
              let type = value["type"]?.stringValue
        else {
            return nil
        }

        let time = date(from: value)
        let finished = (value["time"]?["completed"]?.doubleValue ?? 0) > 0

        switch type {
        case "user", "synthetic":
            guard let text = value["text"]?.stringValue, !text.isEmpty else { return nil }
            return ChatMessage(
                id: id,
                role: .user,
                text: text,
                timestamp: time,
                isSynthetic: type == "synthetic"
            )

        case "assistant":
            let blocks = assistantBlocks(value["content"], messageID: id, finished: finished)
            guard !blocks.isEmpty else { return nil }
            return ChatMessage(
                id: id,
                role: .assistant,
                text: assistantText(value["content"]),
                timestamp: time,
                blocks: blocks,
                isFinished: finished
            )

        case "system":
            guard let text = value["text"]?.stringValue, !text.isEmpty else { return nil }
            return ChatMessage(
                id: id,
                role: .system,
                text: text,
                timestamp: time,
                blocks: [ChatBlock(id: "\(id)-0", kind: .note, title: "system", body: text)]
            )

        case "shell":
            let command = value["command"]?.stringValue ?? ""
            let output = value["output"]?["content"]?.stringValue
                ?? value["output"]?.stringValue
                ?? ""
            let text = [command, output].filter { !$0.isEmpty }.joined(separator: "\n")
            guard !text.isEmpty else { return nil }
            return ChatMessage(
                id: id,
                role: .tool,
                text: text,
                timestamp: time,
                blocks: [ChatBlock(id: "\(id)-0", kind: .shell, title: "shell", body: text)]
            )

        case "compaction":
            // The compaction stays in the thread while it summarizes and when
            // it fails: it used to be dropped if it did not already carry the
            // summary, so `/compact` seemed not to be sent.
            let summary = value["summary"]?.stringValue ?? ""
            let failure = value["error"]?["message"]?.stringValue
            let status = value["status"]?.stringValue ?? "completed"

            let state: ChatMessage.Compaction
            let blockStatus: ChatBlock.Status
            let text: String

            switch status {
            case "running":
                state = .running
                blockStatus = .running
                text = summary.isEmpty
                    ? L("Compactando la conversación…", "Compacting the conversation…")
                    : L("Compactación: \(summary)", "Compaction: \(summary)")
            case "failed":
                state = .failed(failure ?? "")
                blockStatus = .failed(failure ?? "")
                text = failure?.isEmpty == false
                    ? L("La compactación falló: \(failure ?? "")", "Compaction failed: \(failure ?? "")")
                    : L("La compactación falló", "Compaction failed")
            default:
                state = .completed
                blockStatus = .done
                text = summary.isEmpty
                    ? L("Conversación compactada", "Conversation compacted")
                    : L("Compactación: \(summary)", "Compaction: \(summary)")
            }

            // The block carries the summary; in a failed or summary-less
            // compaction, it carries what the message says, so that expanding
            // it shows what happened and not an empty block.
            let body = summary.isEmpty && !state.isRunning ? text : summary

            return ChatMessage(
                id: id,
                role: .system,
                text: text,
                timestamp: time,
                blocks: [
                    ChatBlock(
                        id: "\(id)-0",
                        kind: .note,
                        title: "compaction",
                        body: body,
                        status: blockStatus
                    )
                ],
                isFinished: !state.isRunning,
                compaction: state
            )

        default:
            // idle, agent-switched, model-switched, location-switched and other
            // control messages add nothing to the visible thread.
            return nil
        }
    }

    /// Splits the agent message's content into steps: reasoning, tools and
    /// text.
    static func assistantBlocks(
        _ content: JSONValue?,
        messageID: String,
        finished: Bool
    ) -> [ChatBlock] {
        guard let content else { return [] }

        let parts: [[String: JSONValue]]
        if let object = content.objectValue {
            parts = [object]
        } else if let array = content.arrayValue {
            parts = array.compactMap { $0.objectValue }
        } else {
            parts = []
        }

        var blocks: [ChatBlock] = []

        for (index, part) in parts.enumerated() {
            let id = part["id"]?.stringValue ?? "\(messageID)-\(index)"
            let text = part["text"]?.stringValue ?? ""

            switch part["type"]?.stringValue ?? "" {
            case "tool":
                blocks.append(toolBlock(part, id: id, finished: finished))

            case "reasoning":
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                blocks.append(ChatBlock(id: id, kind: .reasoning, title: "reasoning", body: text))

            default:
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                blocks.append(ChatBlock(id: id, kind: .text, title: "text", body: text))
            }
        }

        // While the message is still open, the last written step is the one
        // being composed: it shows the loading symbol. A running tool already
        // draws itself, by its state.
        if !finished, let last = blocks.indices.last,
           blocks[last].kind == .text || blocks[last].kind == .reasoning {
            blocks[last].status = .running
        }

        return blocks
    }

    private static func toolBlock(
        _ part: [String: JSONValue],
        id: String,
        finished: Bool
    ) -> ChatBlock {
        let name = part["tool"]?.stringValue
            ?? part["name"]?.stringValue
            ?? L("herramienta", "tool")
        let state = part["state"]

        var lines = inputLines(state?["input"])
        if let progress = ToolPresentation.progress(state?["metadata"]) {
            lines.append(progress)
        }
        if let output = outputText(state?["output"]) {
            lines.append(output)
        }

        // The state the server sends while it writes a call is `streaming`:
        // the step is in progress, not finished. It used to fall into the
        // default case and be drawn with its finished mark, folded.
        let raw = (state?["status"]?.stringValue ?? "").lowercased()
        let status: ChatBlock.Status
        var isStreaming = false

        switch raw {
        case "error", "failed", "failure":
            status = .failed(state?["error"]?["message"]?.stringValue ?? "")
        case "pending", "queued", "running", "started", "streaming", "in_progress":
            status = .running
            isStreaming = raw == "streaming"
        case "completed", "complete", "success", "done", "finished":
            status = .done
        default:
            // No known status: if the message is still open, the step is the
            // one being composed; if it already closed, it ended.
            status = finished ? .done : .running
        }

        let started = milliseconds(state?["time"]?["start"] ?? state?["time"]?["created"])
        let updated = milliseconds(state?["time"]?["end"] ?? state?["time"]?["updated"])

        return ChatBlock(
            id: id,
            kind: .tool,
            title: name,
            body: lines.joined(separator: "\n"),
            status: status,
            startedAt: started,
            updatedAt: updated,
            progress: ToolPresentation.progress(state?["metadata"]),
            isStreaming: isStreaming
        )
    }

    private static func milliseconds(_ value: JSONValue?) -> Date? {
        guard let value = value?.doubleValue, value > 0 else { return nil }
        return Date(timeIntervalSince1970: value / 1000)
    }

    /// What the tool received, on one line: the command or the path. If the
    /// input arrives half-written (`state.input` is the JSON being typed), it
    /// is shown as is and not parsed.
    private static func inputLines(_ input: JSONValue?) -> [String] {
        guard let input else { return [] }

        if let text = input.stringValue {
            let collapsed = ToolPresentation.collapsed(text)
            return collapsed.isEmpty ? [] : [collapsed]
        }

        guard let object = input.objectValue else { return [] }

        let preferred = [
            "command", "filePath", "path", "pattern", "query", "url", "description", "prompt"
        ]

        for key in preferred {
            if let value = object[key]?.stringValue, !value.isEmpty {
                return [key == "command" ? "$ \(value)" : "\(key): \(value)"]
            }
        }

        for key in object.keys.sorted() {
            if let value = object[key]?.stringValue, !value.isEmpty {
                return ["\(key): \(value)"]
            }
        }

        return []
    }

    private static func outputText(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        if let text = value.stringValue, !text.isEmpty { return text }
        if let text = value["content"]?.stringValue, !text.isEmpty { return text }
        if let text = value["text"]?.stringValue, !text.isEmpty { return text }
        return nil
    }

    static func assistantText(_ content: JSONValue?) -> String {
        guard let content else { return "" }

        if let object = content.objectValue {
            return partText(object)
        }

        if let array = content.arrayValue {
            return array
                .compactMap { partText($0.objectValue ?? [:]) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n\n")
        }

        return ""
    }

    private static func partText(_ part: [String: JSONValue]) -> String {
        switch part["type"]?.stringValue ?? "" {
        case "text":
            return part["text"]?.stringValue ?? ""

        case "reasoning":
            let text = part["text"]?.stringValue ?? ""
            return text.isEmpty ? "" : L("Razonamiento: \(text)", "Reasoning: \(text)")

        case "tool":
            let name = part["tool"]?.stringValue
                ?? part["name"]?.stringValue
                ?? L("herramienta", "tool")
            let state = part["state"]

            if state?["status"]?.stringValue == "error" {
                let message = state?["error"]?["message"]?.stringValue ?? ""
                return L("Herramienta \(name) falló\(message.isEmpty ? "" : ": \(message)")", "Tool \(name) failed\(message.isEmpty ? "" : ": \(message)")")
            }

            if let input = state?["input"]?.objectValue,
               let command = input["command"]?.stringValue {
                return L("Herramienta \(name): \(command)", "Tool \(name): \(command)")
            }

            return L("Herramienta \(name)", "Tool \(name)")

        default:
            return part["text"]?.stringValue ?? ""
        }
    }

    private static func date(from value: JSONValue) -> Date? {
        let ms = value["time"]?["created"]?.doubleValue
            ?? value["time"]?["completed"]?.doubleValue
        guard let ms, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}


/// OpenCode v2 sends the actionable question separately from the tool output.
struct SessionQuestionForm: Identifiable, Hashable {
    struct Option: Identifiable, Hashable {
        let id: String
        let label: String
        let detail: String?
    }

    struct Field: Identifiable, Hashable {
        let id: String
        let title: String?
        let prompt: String
        let options: [Option]
        let multiple: Bool
        let custom: Bool
    }

    let id: String
    let toolID: String?
    let messageID: String?
    let fields: [Field]

    init?(_ value: JSONValue, sessionID: String) {
        guard value["sessionID"]?.stringValue == sessionID,
              let id = value["id"]?.stringValue, !id.isEmpty,
              let entries = value["fields"]?.arrayValue, !entries.isEmpty else { return nil }
        let metadata = value["metadata"]
        guard metadata?["kind"]?.stringValue == "question" || value["title"]?.stringValue == "Questions" else { return nil }
        self.id = id
        toolID = metadata?["tool"]?["id"]?.stringValue
        messageID = metadata?["tool"]?["messageID"]?.stringValue
        var parsed: [Field] = []
        for entry in entries {
            guard let key = entry["key"]?.stringValue, !parsed.contains(where: { $0.id == key }),
                  let type = entry["type"]?.stringValue, type == "string" || type == "multiselect",
                  entry["hidden"]?.boolValue != true, entry["when"] == nil else { return nil }
            let options = (entry["options"]?.arrayValue ?? []).compactMap { item -> Option? in
                guard let label = item["label"]?.stringValue else { return nil }
                return Option(id: item["value"]?.stringValue ?? label, label: label, detail: item["description"]?.stringValue)
            }
            let title = entry["title"]?.stringValue
            parsed.append(Field(id: key, title: title, prompt: entry["description"]?.stringValue ?? title ?? key,
                                options: options, multiple: type == "multiselect", custom: options.isEmpty || entry["custom"]?.boolValue == true))
        }
        fields = parsed
    }

    func reply(selected: [String: Set<String>], text: [String: String]) -> JSONValue? {
        var answer: [String: JSONValue] = [:]
        for field in fields {
            var values = field.options.map(\.id).filter { selected[field.id]?.contains($0) == true }
            let other = text[field.id, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
            if field.custom, !other.isEmpty, !values.contains(other) { values.append(other) }
            guard let first = values.first, field.multiple || values.count == 1 else { return nil }
            answer[field.id] = field.multiple ? .array(values.map(JSONValue.string)) : .string(first)
        }
        return .object(["answer": .object(answer)])
    }

    func attach(to rows: inout [ChatMessage]) {
        for i in rows.indices.reversed() where messageID == nil || rows[i].id == messageID {
            if let j = rows[i].blocks.lastIndex(where: {
                $0.kind == .tool && $0.title.lowercased() == "question" && $0.questionForm == nil &&
                    ($0.id == toolID || ($0.isRunning && (toolID == nil || messageID != nil)))
            }) {
                rows[i].blocks[j].questionForm = self
                return
            }
        }
        let block = ChatBlock(id: id, kind: .tool, title: "question", body: "", status: .running, questionForm: self)
        rows.append(ChatMessage(id: "form-" + id, role: .assistant, text: "", blocks: [block], isFinished: false))
    }
}
