import Foundation

struct LocalChatEngine: Equatable {
    private(set) var conversation: LocalConversation
    private(set) var isGenerating = false
    private(set) var failure: LocalChatFailure?
    private(set) var unreadCount = 0
    private(set) var pendingPrompt: String?
    private(set) var streamingText = ""
    private(set) var streamingReasoning = ""
    private(set) var currentMetrics: LocalTurnMetrics?

    private var tracker = LocalMetricsTracker()
    private var pendingFinishReason: String?
    private var pendingStreamError: String?

    init(conversation: LocalConversation) {
        self.conversation = conversation
        self.currentMetrics = conversation.messages
            .last(where: { $0.role == .assistant && $0.metrics != nil })?
            .metrics
    }

    var needsRecovery: Bool {
        !isGenerating && conversation.messages.last?.role == .user
    }

    mutating func beginTurn(
        prompt: String,
        now: Date,
        origin: LocalMessageOrigin? = nil
    ) -> Bool {
        guard !isGenerating, ComposerTextEditing.canSend(prompt) else { return false }
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        conversation.messages.append(LocalMessage(
            role: .user,
            text: trimmed,
            createdAt: now,
            origin: origin
        ))
        if conversation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            conversation.title = String(trimmed.prefix(48))
        }
        conversation.updatedAt = now
        pendingPrompt = trimmed
        streamingText = ""
        streamingReasoning = ""
        pendingFinishReason = nil
        pendingStreamError = nil
        tracker = LocalMetricsTracker()
        tracker.start(at: now)
        currentMetrics = tracker.metrics
        failure = nil
        isGenerating = true
        return true
    }

    mutating func apply(_ event: LocalStreamEvent, now: Date) {
        guard isGenerating else { return }
        switch event {
        case .delta(let text):
            guard !text.isEmpty else { return }
            streamingText += text
            tracker.recordDelta(at: now)
            currentMetrics = tracker.metrics
        case .reasoningDelta(let text):
            guard !text.isEmpty else { return }
            streamingReasoning += text
            tracker.recordDelta(at: now)
            currentMetrics = tracker.metrics
        case .usage(let prompt, let completion, let total):
            tracker.recordUsage(
                promptTokens: prompt,
                completionTokens: completion,
                totalTokens: total
            )
            currentMetrics = tracker.metrics
        case .timings(let timings):
            tracker.recordTimings(timings)
            currentMetrics = tracker.metrics
        case .finish(let reason):
            pendingFinishReason = reason
        case .done:
            break
        case .error(let message):
            pendingStreamError = message
        }
    }

    mutating func finishTurn(now: Date, active: Bool) {
        guard isGenerating else { return }
        if let streamError = pendingStreamError {
            failTurn(.stream(streamError), now: now, active: active)
            return
        }

        let metrics = tracker.metrics
        let hasContent = !streamingText.isEmpty || !streamingReasoning.isEmpty
        let hasUsage = metrics.promptTokens != nil
            || metrics.completionTokens != nil
            || metrics.totalTokens != nil

        if hasContent || hasUsage {
            tracker.finish(at: now, reason: pendingFinishReason, failed: false)
            currentMetrics = tracker.metrics
            let assistant = LocalMessage(
                role: .assistant,
                text: streamingText,
                reasoning: streamingReasoning.isEmpty ? nil : streamingReasoning,
                createdAt: now,
                metrics: tracker.metrics,
                failure: nil,
                finishReason: pendingFinishReason
            )
            conversation.messages.append(assistant)
            conversation.updatedAt = now
        } else {
            tracker.finish(at: now, reason: pendingFinishReason, failed: true)
            currentMetrics = tracker.metrics
            let assistant = LocalMessage(
                role: .assistant,
                text: "",
                createdAt: now,
                metrics: tracker.metrics,
                failure: .emptyResponse,
                finishReason: pendingFinishReason
            )
            conversation.messages.append(assistant)
            conversation.updatedAt = now
            failure = .emptyResponse
        }

        if !active { unreadCount += 1 }
        clearPending()
        isGenerating = false
    }

    mutating func failTurn(_ failure: LocalChatFailure, now: Date, active: Bool) {
        guard isGenerating else { return }
        tracker.finish(at: now, reason: pendingFinishReason, failed: true)
        currentMetrics = tracker.metrics
        let assistant = LocalMessage(
            role: .assistant,
            text: streamingText,
            reasoning: streamingReasoning.isEmpty ? nil : streamingReasoning,
            createdAt: now,
            metrics: tracker.metrics,
            failure: failure,
            finishReason: pendingFinishReason
        )
        conversation.messages.append(assistant)
        conversation.updatedAt = now
        self.failure = failure
        if !active { unreadCount += 1 }
        clearPending()
        isGenerating = false
    }

    mutating func cancelTurn(now: Date, active: Bool) {
        guard isGenerating else { return }
        tracker.cancel(at: now)
        currentMetrics = tracker.metrics
        if !streamingText.isEmpty || !streamingReasoning.isEmpty {
            let assistant = LocalMessage(
                role: .assistant,
                text: streamingText,
                reasoning: streamingReasoning.isEmpty ? nil : streamingReasoning,
                createdAt: now,
                metrics: tracker.metrics,
                failure: nil,
                finishReason: "cancelled"
            )
            conversation.messages.append(assistant)
            conversation.updatedAt = now
        }
        failure = nil
        if !active { unreadCount += 1 }
        clearPending()
        isGenerating = false
    }

    mutating func retryPending(now: Date) -> Bool {
        guard needsRecovery, !isGenerating,
              let last = conversation.messages.last,
              last.role == .user
        else {
            return false
        }
        conversation.messages.removeLast()
        if beginTurn(prompt: last.text, now: now, origin: last.origin) {
            return true
        }
        conversation.messages.append(last)
        return false
    }

    mutating func markRead() {
        unreadCount = 0
    }

    mutating func setModel(id: String, displayName: String?) {
        conversation.modelID = id
        conversation.modelDisplayName = displayName
    }

    func requestMessages() -> [LocalChatRequestMessage] {
        LocalChatRequestBuilder.messages(from: conversation, pendingPrompt: pendingPrompt ?? "")
    }

    private mutating func clearPending() {
        pendingPrompt = nil
        streamingText = ""
        streamingReasoning = ""
        pendingFinishReason = nil
        pendingStreamError = nil
    }
}
