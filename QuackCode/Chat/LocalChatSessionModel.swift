import Foundation

/// State and streaming lifecycle of one local chat tab.
@MainActor
final class LocalChatSessionModel: ObservableObject {
    private(set) var engine: LocalChatEngine
    @Published private(set) var conversation: LocalConversation
    @Published private(set) var endpoint: LocalEndpoint?
    @Published private(set) var model: LocalModel?
    @Published var draft = ""
    @Published private(set) var isGenerating = false
    @Published private(set) var streamingText = ""
    @Published private(set) var streamingReasoning = ""
    @Published private(set) var currentMetrics: LocalTurnMetrics?
    @Published private(set) var failure: LocalChatFailure?
    @Published private(set) var needsRecovery = false
    @Published private(set) var unreadCount = 0
    /// Where the conversation was left, kept across tab switches.
    var scrollMemory = ChatScrollMemory()

    /// Persists conversations at turn boundaries, never per delta.
    var onChange: ((LocalConversation) -> Void)?
    /// Fires once after finish/fail/cancel; S6 relays hook here later.
    var onTurnEnd: ((LocalTurnEnd) -> Void)?
    var onTurnStarted: (() -> Void)?
    var onCompletionNotification: ((CompletionNotificationNotice) -> Void)?
    private var completionGate: CompletionNotificationGate
    private var completionTurnKey: String?
    private(set) var lastCompletionDecision: CompletionNotificationDecision?

    private let catalogueProvider: (LocalEndpoint) -> LocalProbeOutcome?
    private let clientProvider: (LocalEndpoint) -> LocalEndpointClient
    private let isActive: () -> Bool
    private var streamTask: Task<Void, Never>?
    private var turnToken = 0
    private var terminalHandled = false

    init(
        conversation: LocalConversation,
        endpoint: LocalEndpoint?,
        model: LocalModel?,
        catalogueProvider: @escaping (LocalEndpoint) -> LocalProbeOutcome?,
        clientProvider: @escaping (LocalEndpoint) -> LocalEndpointClient,
        isActive: @escaping () -> Bool
    ) {
        self.engine = LocalChatEngine(conversation: conversation)
        self.conversation = conversation
        self.endpoint = endpoint
        self.model = model
        self.catalogueProvider = catalogueProvider
        self.clientProvider = clientProvider
        self.isActive = isActive
        self.currentMetrics = engine.currentMetrics
        self.needsRecovery = engine.needsRecovery
        self.failure = endpoint == nil ? .endpointMissing : nil
        self.completionGate = CompletionNotificationGate(
            source: .localModel(conversationID: conversation.id)
        )
    }

    func updateEndpoint(_ endpoint: LocalEndpoint?) {
        self.endpoint = endpoint
        if endpoint == nil {
            failure = .endpointMissing
        } else if failure == .endpointMissing {
            failure = engine.failure
        }
    }

    func updateModel(_ model: LocalModel?) {
        self.model = model
    }

    func setModel(id: String, displayName: String?) {
        engine.setModel(id: id, displayName: displayName)
        syncFromEngine()
        onChange?(engine.conversation)
    }

    func markRead() {
        engine.markRead()
        syncFromEngine()
    }

    func send() {
        guard ComposerTextEditing.canSend(draft), !engine.isGenerating else { return }
        let prompt = draft
        if let failure = preflightFailure() {
            syncFromEngine()
            self.failure = failure
            isGenerating = false
            return
        }
        guard engine.beginTurn(prompt: prompt, now: Date()) else { return }
        draft = ""
        syncFromEngine()
        onChange?(engine.conversation)
        startStreaming()
    }

    func retry() {
        guard engine.needsRecovery, !engine.isGenerating else { return }
        if let failure = preflightFailure() {
            syncFromEngine()
            self.failure = failure
            isGenerating = false
            return
        }
        guard engine.retryPending(now: Date()) else { return }
        syncFromEngine()
        onChange?(engine.conversation)
        startStreaming()
    }

    func stop() {
        guard engine.isGenerating else { return }
        terminalHandled = true
        turnToken += 1
        streamTask?.cancel()
        streamTask = nil
        engine.cancelTurn(now: Date(), active: isActive())
        syncFromEngine()
        finishCompletionTurn(outcome: .cancelled)
        notifyTerminal(outcome: .stopped)
    }

    /// S5 handoff hook: starts a turn from another harness.
    @discardableResult
    func receiveHandoff(text: String, origin: LocalMessageOrigin, now: Date = Date()) -> Bool {
        guard !engine.isGenerating else { return false }
        if let failure = preflightFailure() {
            syncFromEngine()
            self.failure = failure
            isGenerating = false
            return false
        }
        guard engine.beginTurn(prompt: text, now: now, origin: origin) else { return false }
        syncFromEngine()
        onChange?(engine.conversation)
        startStreaming()
        return true
    }

    private func preflightFailure() -> LocalChatFailure? {
        LocalChatPreflight.failure(
            endpoint: endpoint,
            modelID: conversation.modelID,
            catalogue: endpoint.flatMap { catalogueProvider($0) },
            isDemo: endpoint?.isDemo ?? false
        )
    }

    private func startStreaming() {
        turnToken += 1
        let token = turnToken
        terminalHandled = false
        isGenerating = true
        streamTask?.cancel()
        streamTask = nil
        startCompletionTurn(token: token)

        guard let endpoint else {
            finalizeFailure(.endpointMissing, token: token)
            return
        }
        let client = clientProvider(endpoint)
        guard let request = LocalChatRequestBuilder.request(
            baseURL: endpoint.baseURL,
            model: conversation.modelID,
            messages: engine.requestMessages(),
            apiKey: client.apiKey
        ) else {
            finalizeFailure(.malformedResponse, token: token)
            return
        }

        streamTask = Task { [weak self] in
            guard let self else { return }
            var decoder = LocalChatStreamDecoder()
            var sawDone = false
            var receivedContent = false

            do {
                for try await chunk in client.transport.stream(request) {
                    if Task.isCancelled || self.turnToken != token || self.terminalHandled { return }
                    for event in decoder.consume(chunk) {
                        if case .done = event {
                            sawDone = true
                            break
                        }
                        if case .delta = event { receivedContent = true }
                        if case .reasoningDelta = event { receivedContent = true }
                        self.engine.apply(event, now: Date())
                    }
                    self.syncFromEngine()
                    if sawDone { break }
                }
                if Task.isCancelled || self.turnToken != token || self.terminalHandled { return }
                if !sawDone {
                    for event in decoder.finish() {
                        if case .done = event {
                            sawDone = true
                            break
                        }
                        if case .delta = event { receivedContent = true }
                        if case .reasoningDelta = event { receivedContent = true }
                        self.engine.apply(event, now: Date())
                    }
                    self.syncFromEngine()
                }
                self.finalizeCompleted(token: token)
                if sawDone {
                    self.streamTask?.cancel()
                }
            } catch is CancellationError {
                self.finalizeCancelled(token: token)
            } catch let error as URLError where error.code == .cancelled {
                // Una cancelación que no viene de `stop()` (la red o el
                // sistema) no puede dejar el turno en curso: se cierra como
                // detenido. Si venía de `stop()`, ya está terminal y
                // `finalizeCancelled` no hace nada.
                self.finalizeCancelled(token: token)
            } catch let error as LocalEndpointError {
                if error == .cancelled {
                    self.finalizeCancelled(token: token)
                } else if let mapped = LocalChatFailure(endpointError: error) {
                    let finalFailure: LocalChatFailure = (receivedContent && mapped == .endpointUnreachable)
                        ? .streamInterrupted
                        : mapped
                    self.finalizeFailure(finalFailure, token: token)
                } else {
                    self.finalizeCancelled(token: token)
                }
            } catch {
                let mapped: LocalChatFailure = receivedContent ? .streamInterrupted : .endpointUnreachable
                self.finalizeFailure(mapped, token: token)
            }
        }
    }

    private func finalizeCompleted(token: Int) {
        guard token == turnToken, !terminalHandled, engine.isGenerating else { return }
        terminalHandled = true
        engine.finishTurn(now: Date(), active: isActive())
        let last = engine.conversation.messages.last
        let outcome: LocalTurnOutcome = (last?.role == .assistant && last?.failure != nil)
            ? .failed
            : .completed
        syncFromEngine()
        finishCompletionTurn(outcome: outcome == .completed ? .completed : .failed(""))
        notifyTerminal(outcome: outcome)
    }

    private func finalizeFailure(_ failure: LocalChatFailure, token: Int) {
        guard token == turnToken, !terminalHandled, engine.isGenerating else { return }
        terminalHandled = true
        engine.failTurn(failure, now: Date(), active: isActive())
        syncFromEngine()
        finishCompletionTurn(outcome: .failed(""))
        notifyTerminal(outcome: .failed)
    }

    private func finalizeCancelled(token: Int) {
        guard token == turnToken, !terminalHandled, engine.isGenerating else { return }
        terminalHandled = true
        engine.cancelTurn(now: Date(), active: isActive())
        syncFromEngine()
        finishCompletionTurn(outcome: .cancelled)
        notifyTerminal(outcome: .stopped)
    }

    private func startCompletionTurn(token: Int) {
        completionGate.resetForNewTurn()
        completionTurnKey = nil
        lastCompletionDecision = nil
        onTurnStarted?()
        guard token == turnToken else { return }
        let key = CompletionTurnKey.localModel(
            conversationID: engine.conversation.id,
            turnToken: token
        )
        completionTurnKey = key
        _ = completionGate.apply(.mainRunStarted(turnKey: key))
    }

    private func finishCompletionTurn(outcome: CompletionOutcome) {
        guard let key = completionTurnKey else { return }
        let decision: CompletionNotificationDecision
        switch outcome {
        case .completed:
            decision = completionGate.apply(.mainFinalCompleted(
                turnKey: key,
                outcome: .completed,
                finalAnswerSettled: true
            ))
        case .failed:
            decision = completionGate.apply(.mainFailed(turnKey: key))
        case .cancelled:
            decision = completionGate.apply(.mainCancelled(turnKey: key))
        }
        lastCompletionDecision = decision
        completionTurnKey = nil
        guard decision.shouldNotify else { return }
        let notice = CompletionNotificationNotice(
            decision: decision,
            title: engine.conversation.displayTitle,
            conversationID: engine.conversation.id,
            connectionID: nil,
            kind: .localModel
        )
        onCompletionNotification?(notice)
    }

    private func syncFromEngine() {
        conversation = engine.conversation
        isGenerating = engine.isGenerating
        streamingText = engine.streamingText
        streamingReasoning = engine.streamingReasoning
        currentMetrics = engine.currentMetrics
        failure = engine.failure ?? (endpoint == nil ? .endpointMissing : nil)
        needsRecovery = engine.needsRecovery
        unreadCount = engine.unreadCount
    }

    private func notifyTerminal(outcome: LocalTurnOutcome) {
        onChange?(engine.conversation)
        guard let metrics = engine.currentMetrics else { return }
        let end = LocalTurnEnd.make(
            conversation: engine.conversation,
            outcome: outcome,
            metrics: metrics
        )
        onTurnEnd?(end)
    }
}
