import Foundation

enum PendingPromptState: Equatable, Sendable {
    case sending
    case queued
}

struct PendingPrompt: Identifiable, Equatable, Sendable {
    var id: UUID
    var text: String
    var createdAt: Date
    var state: PendingPromptState
    var afterMessageID: String?
}

enum PendingPromptError: Error, Equatable, Sendable, LocalizedError {
    case tooMany

    var errorDescription: String? {
        L("Demasiados mensajes en cola.", "Too many queued messages.")
    }
}

/// Prompts sent while the server is still working on a turn. The server has no
/// separate queue API: the app shows them at once and removes them when the
/// thread echoes them or the request fails.
struct PendingPromptQueue: Equatable, Sendable {
    static let maxPending = 20

    private(set) var items: [PendingPrompt] = []
    private(set) var knownUserMessageIDs: Set<String> = []
    private(set) var lastServerMessageID: String? = nil

    init(messages: [ChatMessage] = []) {
        knownUserMessageIDs = Set(
            messages
                .filter { $0.role == .user && !$0.isSynthetic }
                .map(\.id)
        )
        lastServerMessageID = messages.last?.id
    }

    /// Adds a trimmed prompt in `.sending` state, or returns nil when it is
    /// blank or the queue is full.
    mutating func enqueue(_ text: String, at: Date, id: UUID = UUID()) -> PendingPrompt? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, items.count < Self.maxPending else { return nil }

        let prompt = PendingPrompt(
            id: id,
            text: trimmed,
            createdAt: at,
            state: .sending,
            afterMessageID: lastServerMessageID
        )
        items.append(prompt)
        return prompt
    }

    mutating func markSent(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              items[index].state == .sending
        else {
            return
        }
        items[index].state = .queued
    }

    @discardableResult
    mutating func remove(id: UUID) -> PendingPrompt? {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return items.remove(at: index)
    }

    /// Reconciles the pending prompts with a server reading. Only user messages
    /// that are new, non-synthetic and after the prompt's anchor are eligible;
    /// duplicates are consumed one at a time in FIFO order. The consumed
    /// indexes are local to this pass: the queue only remembers message ids
    /// that were already in the thread.
    @discardableResult
    mutating func reconcile(with messages: [ChatMessage]) -> [PendingPrompt] {
        let anchorIndex = Dictionary(
            messages.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        var consumedIndexes: Set<Int> = []
        var remaining: [PendingPrompt] = []
        var consumed: [PendingPrompt] = []

        for prompt in items {
            let start: Int
            if let anchor = prompt.afterMessageID, let index = anchorIndex[anchor] {
                start = index + 1
            } else {
                start = 0
            }

            var matched: Int?
            if start < messages.count {
                for index in start..<messages.count {
                    guard !consumedIndexes.contains(index) else { continue }
                    let message = messages[index]
                    guard message.role == .user, !message.isSynthetic else { continue }
                    guard !knownUserMessageIDs.contains(message.id) else { continue }
                    let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text == prompt.text {
                        matched = index
                        break
                    }
                }
            }

            if let matched {
                consumedIndexes.insert(matched)
                consumed.append(prompt)
            } else {
                remaining.append(prompt)
            }
        }

        items = remaining
        knownUserMessageIDs.formUnion(
            messages
                .filter { $0.role == .user && !$0.isSynthetic }
                .map(\.id)
        )
        lastServerMessageID = messages.last?.id
        return consumed
    }

    /// The server thread followed by the pending prompts as user rows.
    func displayMessages(server: [ChatMessage]) -> [ChatMessage] {
        server + items.map { prompt in
            ChatMessage(
                id: "pending-\(prompt.id.uuidString)",
                role: .user,
                text: prompt.text,
                timestamp: prompt.createdAt,
                isFinished: true
            )
        }
    }
}

enum TurnStartPolicy {
    static func startsNewTurn(
        status: ChatStatus,
        hasPendingSubagents: Bool,
        isCompacting: Bool,
        activityActive: Bool
    ) -> Bool {
        if status.isRunning || status.isAwaitingPermission || hasPendingSubagents
            || isCompacting || activityActive {
            return false
        }
        return true
    }
}
