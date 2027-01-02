import CoreGraphics
import Foundation

/// State of a chat tab. The real thread lives on the server; only what the tab
/// shows and its progress are kept here.
@MainActor
final class ChatSessionModel: ObservableObject {
    let sessionID: String

    @Published var title: String
    @Published var messages: [ChatMessage] = []
    @Published var status: ChatStatus = .unknown
    @Published var unreadCount: Int = 0
    @Published var permissions: [PermissionRequest] = []
    @Published var draft: String = ""
    @Published var isSending = false
    @Published private(set) var pendingPromptQueue = PendingPromptQueue()
    @Published private(set) var subagentItems: [SubagentEntry] = []
    @Published var lastError: String?
    /// The failure behind `lastError`, kept so its text can follow a change
    /// of language.
    private var lastFailure: Error?
    @Published var loaded = false

    /// Where the reader left the thread and whether it was following the end,
    /// kept on the session so switching tabs returns to the same place.
    var scrollPolicy = ChatScrollPolicy()
    var scrollPointY: CGFloat?

    /// Tokens the conversation's context occupies. The limit comes from the
    /// chosen model and is set by the view, from the server catalogue.
    @Published var contextUsed: Int?

    /// Compaction asked for from the app and not finished yet. While it lasts
    /// the session keeps running even if the thread's last message is the
    /// previous one: so the thread keeps being polled and the summary in
    /// progress is seen.
    @Published var isCompacting = false
    /// Compaction that was already in the thread when the new one was asked
    /// for. The new one is recognised by carrying another id.
    private var compactionBaseline: String?

    /// Agent and model the session uses on the server. They are read from the
    /// server itself and changed with `POST /api/session/{id}/agent|model`.
    @Published var agentID: String?
    @Published var model: ModelRef?
    @Published var isSwitching = false

    /// What the agent is doing right now, reduced from the server events. It
    /// is the activity bar and what the tab says.
    @Published private(set) var activity = AgentActivity()
    /// The steps arriving through the stream that the thread does not carry
    /// yet.
    @Published private(set) var liveParts: [LivePart] = []

    /// Authoritative state of the turn. It is published as a copy, at most
    /// every 50 ms, so a token does not invalidate the view even once.
    private var activityState = AgentActivity()
    private var partsState: [LivePart] = []
    private var flushTask: Task<Void, Never>?
    /// A reading from the server is already in flight. The poll, the end of the
    /// turn, the reconnection and the pull-to-refresh may find each other, and
    /// two readings at once left the thread jumping back and forth.
    private var isRefreshing = false
    /// When the title and selection were last read from the server, so that
    /// opening a tab again does not ask for them every time.
    private var lastInfoRefresh: Date?
    /// Number of the turn: it goes up in `markTurnStarted` and every end
    /// notice refers to its own, so the notice of a finished turn never
    /// closes the next one.
    private(set) var turnToken = 0
    /// When the turn started and whether its answer is already in the thread:
    /// while it is not, the thread is read even if no notice arrives.
    private var turnStartedAt: Date?
    private var turnSettled = false
    /// Thread as it was when the app started the turn. The server may still
    /// return the previous turn for a moment: a reading that does not carry
    /// the new turn neither closes it nor throws away its live answer.
    private var turnBaselineCount = 0
    private var turnBaselineLastID: String?
    /// The end of the turn being waited for, so its notice arriving twice
    /// does not wait for it twice.
    private var settlingToken: Int?
    /// Subagents working for this chat and whether their report has already
    /// woken the main agent. A subagent ending never finishes the turn: the
    /// main agent still has to finish its final round after the report.
    private var turnGate = TurnGate()
    /// The main session itself is executing its own steps (not only children).
    private var parentExecuting = false
    /// Thread when the main agent's current execution started: an old
    /// finished reading cannot close the new round before its answer arrives.
    private var executionBaselineCount = 0
    private var executionBaselineLastID: String?
    private var executionBaselineLastTextCount = 0

    /// The thread already carries the turn the app started.
    private var threadHasTurn: Bool {
        messages.count > turnBaselineCount || messages.last?.id != turnBaselineLastID
    }

    /// The chat cannot finish while a subagent works or while the main agent
    /// is about to be woken by its report.
    private var heldBySubagents: Bool {
        turnGate.held
    }

    /// The thread moved since the main agent's current execution started.
    private var executionHasProgress: Bool {
        messages.count > executionBaselineCount
            || messages.last?.id != executionBaselineLastID
            || (messages.last?.text.count ?? 0) != executionBaselineLastTextCount
    }

    /// The new turn's answer is in the thread, not the previous one's, and no
    /// subagent is still working or waiting to wake its parent.
    private var threadHasResult: Bool {
        !heldBySubagents && threadHasTurn && executionHasProgress
            && ChatRunState.isFinished(messages)
            && (compactionTurn || ChatRunState.hasFinalAnswer(messages))
    }

    var hasPendingSubagents: Bool { heldBySubagents }

    private func setError(_ error: Error) {
        lastFailure = error
        lastError = ErrorText.localized(error)
    }

    /// Clears the visible error and the failure kept behind it.
    private func clearError() {
        lastFailure = nil
        if lastError != nil { lastError = nil }
    }

    /// Rewrites the visible error in the app's new language.
    func relocalizeError() {
        guard lastError != nil, let lastFailure else { return }
        let message = ErrorText.localized(lastFailure)
        if message != lastError { lastError = message }
    }

    /// The chat's title in the app's language: a chat with no title from the
    /// server uses "Sesión" or "Session" and it has to follow a change of
    /// language in notifications and the Dynamic Island too.
    private var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "Sesión" || trimmed == "Session" {
            return L("Sesión", "Session")
        }
        return title
    }

    var onTitleChange: ((String) -> Void)?
    /// El turno acaba de terminar, con lo que pasó: la app lo avisa con una
    /// notificación cuando no lo está mirando.
    var onTurnEnd: ((TurnOutcome) -> Void)?
    var onTurnStarted: (() -> Void)?
    private var completionGate: CompletionNotificationGate
    private var completionTurnKey: String?
    private var compactionTurn = false
    private(set) var lastCompletionDecision: CompletionNotificationDecision?

    /// Last reading of the thread kept on disk, so the chat shows at once when
    /// the app comes back while the server is read again.
    private let messageCache = ChatMessageCache()
    private var didLoadCachedMessages = false

    init(sessionID: String, title: String? = nil) {
        self.sessionID = sessionID
        self.title = title ?? L("Sesión", "Session")
        self.completionGate = CompletionNotificationGate(source: .openCode(sessionID: sessionID))
    }

    /// Reads the cached thread only when the chat is about to be shown. Loading
    /// every restored tab's cache during launch made the app wait on disk work
    /// for chats the user was not looking at.
    func loadCachedMessagesIfNeeded() {
        guard !didLoadCachedMessages, !loaded else { return }
        didLoadCachedMessages = true

        let cached = messageCache.load(sessionID: sessionID)
        guard !cached.isEmpty else { return }

        let parsed = ChatMessageParser.messages(from: cached)
        if !parsed.isEmpty { messages = parsed }
        contextUsed = ChatContextReader.usedTokens(from: cached)
        pendingPromptQueue = PendingPromptQueue(messages: messages)
    }

    var pendingPrompts: [PendingPrompt] {
        pendingPromptQueue.items
    }

    /// The thread with pending prompts and the stream's steps on top.
    /// `messages` is still the server's truth; this only fills in what has not
    /// arrived yet.
    var transcript: [ChatMessage] {
        let server = ChatOverlay.merge(
            messages,
            live: liveParts,
            active: activity.isActive,
            messageID: activity.messageID
        )
        var rows = pendingPromptQueue.displayMessages(server: server)
        for form in questions { form.attach(to: &rows) }
        return rows
    }

    /// A server event: reduced into the turn's state. Duplicates and late ones
    /// are discarded by the reducer itself.
    func apply(event: ServerEvent) {
        let data = event.payload["data"] ?? event.payload
        if event.type == "form.created", let form = SessionQuestionForm(data["form"] ?? data, sessionID: sessionID) {
            setQuestions(questions.filter { $0.id != form.id } + [form])
        } else if ["form.replied", "form.cancelled"].contains(event.type), let id = data["id"]?.stringValue {
            setQuestions(questions.filter { $0.id != id })
        }
        let wasCompacting = activityState.signals.compacting
        AgentActivityReducer.apply(event, to: &activityState, parts: &partsState)
        syncCompactionCompletion(
            previous: wasCompacting,
            current: activityState.signals.compacting
        )
        schedulePublish()
    }

    /// Publishes what the reducer has gathered, without an update per token.
    private func schedulePublish() {
        guard flushTask == nil else { return }

        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard let self, !Task.isCancelled else { return }
            self.flushTask = nil
            self.publishActivity()
        }
    }

    private func publishActivity() {
        if activity != activityState { activity = activityState }
        if liveParts != partsState { liveParts = partsState }
        syncLiveActivity()
    }

    /// The Dynamic Island and the Lock Screen follow the turn: started when the
    /// agent begins, kept in step while it runs and closed, saying how it went,
    /// when it stops. An idle chat has never started one, so nothing is done.
    private func syncLiveActivity() {
        let turn = activityState

        if turn.isActive {
            TurnLiveActivity.shared.report(
                sessionID: sessionID,
                chatTitle: displayTitle,
                turn: turn,
                waiting: !permissions.isEmpty
            )
            return
        }

        // The end of a turn normally comes through `markIdle`; a failure or an
        // interruption does not, and its card must say how it went.
        switch turn.phase {
        case .failed(let message):
            TurnLiveActivity.shared.finish(sessionID: sessionID, outcome: .failed(message))
        case .interrupted(let message):
            TurnLiveActivity.shared.finish(sessionID: sessionID, outcome: .interrupted(message))
        case .idle, .starting, .thinking, .writing, .preparingTool, .runningTool,
             .waitingPermission, .waitingForm, .waitingSubagents, .compacting, .retrying,
             .finishing:
            break
        }
    }

    /// Drops the stream's steps: the thread rules.
    func clearLive() {
        flushTask?.cancel()
        flushTask = nil
        activityState = AgentActivity()
        partsState = []
        publishActivity()
    }

    func refresh(client: OpenCodeClient) async {
        guard !isRefreshing else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let values = try await client.messages(sessionID: sessionID)
            let parsed = ChatMessageParser.messages(from: values)

            // A reading that comes back empty while the chat already has
            // messages must not wipe the thread while the server is still
            // answering: on returning to the app the chat used to disappear
            // and appear again. The last reading stays until a non-empty one
            // (or the cache itself) replaces it.
            let keepOnEmpty = parsed.isEmpty && !messages.isEmpty

            if !keepOnEmpty, parsed != messages {
                messages = parsed
                if parsed.isEmpty {
                    messageCache.remove(sessionID: sessionID)
                } else {
                    let cache = messageCache
                    let sessionID = sessionID
                    Task.detached(priority: .utility) {
                        cache.save(values, sessionID: sessionID)
                    }
                }
            }

            if !keepOnEmpty {
                let used = ChatContextReader.usedTokens(from: values)
                if used != contextUsed { contextUsed = used }
            }

            var queue = pendingPromptQueue
            let _ = queue.reconcile(with: messages)
            if queue != pendingPromptQueue {
                pendingPromptQueue = queue
            }

            if !loaded { loaded = true }
            if lastError != nil { clearError() }

            // El informe del subagente ya está en el hilo: la espera del
            // despertar terminó. Mientras el informe sea el último mensaje el
            // hilo no está terminado, así que el turno no acaba hasta la
            // respuesta final del agente principal. Un cambio cualquiera del
            // hilo (la respuesta anterior completándose, por ejemplo) no
            // basta: con eso la notificación llegaba al acabar el subagente.
            if turnGate.awaitingWake,
               ChatRunState.hasSubagentReport(messages)
                || ChatRunState.hasFinalAnswerAfterReport(messages) {
                turnGate.reportArrived()
                if let key = completionTurnKey {
                    _ = completionGate.apply(.reportArrived(turnKey: key))
                }
            }

            settleCompaction()
            reconcileLive()
            reconcileStatus()

            // El hilo ya trae la respuesta del turno: no se sigue leyendo
            // solo, y el aviso de fin ya no tiene nada que esperar. Con una
            // lectura que aún es del turno anterior —o con subagentes que
            // siguen trabajando— no se suelta.
            if threadHasResult {
                turnSettled = true
                turnStartedAt = nil
            }
        } catch {
            let kind = ConnectionErrorClassifier.kind(of: error)
            let klass = ConnectionErrorClassifier.failureClass(of: kind, phase: .active, suppressing: false)
            if klass == .unauthorized || klass == .terminal {
                lastFailure = error
                let message = ErrorText.localized(error)
                if message != lastError { lastError = message }
            }
        }
    }

    /// The thread already closed the turn's message: the stream is superfluous
    /// and is dropped. It is compared with the current message's id so the new
    /// turn is not released just because the previous one is closed.
    private func reconcileLive() {
        guard !partsState.isEmpty else { return }

        // El hilo ya cerró el mensaje del turno: el flujo sobra y se tira. Con
        // el id del mensaje se compara con el del turno; sin él —el servidor no
        // siempre lo manda—, vale el último mensaje del agente ya cerrado, que
        // si no dejaba el flujo encima del resultado para siempre.
        if let messageID = activityState.messageID {
            if messages.contains(where: { $0.id == messageID && $0.isFinished }) {
                clearLive()
            }
            return
        }

        if let index = messages.lastIndex(where: { $0.role == .assistant }),
           messages[index].isFinished,
           !messages[(index + 1)...].contains(where: { $0.role == .user }) {
            clearLive()
        }
    }

    /// The thread rules over the status: if the agent already closed its
    /// message and no step is working, the session is not running even if the
    /// end notice never arrived or was lost. And the other way round: a chat
    /// opened with the turn already running on the server (another client
    /// started it, or the app was closed) has the agent message still open,
    /// and starts being read again instead of staying still.
    func reconcileStatus() {
        guard !isCompacting else { return }

        if status.isRunning, threadHasResult {
            markIdle()
            return
        }

        if !status.isRunning, !status.isAwaitingPermission,
           ChatRunState.isWorking(messages) || heldBySubagents {
            if ChatRunState.isWorking(messages) {
                if !parentExecuting { snapshotExecution() }
                parentExecuting = true
            }
            markRunning()
        }
    }

    private func snapshotExecution() {
        executionBaselineCount = messages.count
        executionBaselineLastID = messages.last?.id
        executionBaselineLastTextCount = messages.last?.text.count ?? 0
    }

    /// Stops waiting for the requested compaction once the new one is in the
    /// thread and has finished (or failed and says so).
    private func settleCompaction() {
        guard isCompacting else { return }
        guard let compaction = messages.last(where: { $0.compaction != nil }) else { return }
        guard compaction.id != compactionBaseline else { return }
        if compaction.compaction?.isRunning == false {
            isCompacting = false
            compactionBaseline = nil
            syncCompactionCompletion(
                previous: true,
                current: isCompacting || activityState.signals.compacting
            )
        }
    }

    func refreshInfo(client: OpenCodeClient) async {
        guard let info = try? await client.session(id: sessionID) else { return }
        lastInfoRefresh = Date()

        // The title is announced only when it really changed: it is written in
        // the tab, and writing it again on every reading (every 1.5 s while the
        // turn runs) redrew the tab strip and the whole window.
        if let value = info.title, !value.isEmpty, value != title {
            title = value
            onTitleChange?(value)
        }

        // Mientras la app cambia la selección, el servidor aún devuelve la
        // anterior: se deja la de la app, que es la que se está aplicando.
        if !isSwitching {
            if agentID != info.selection.agent { agentID = info.selection.agent }
            if model != info.selection.model { model = info.selection.model }
        }
    }

    func load(client: OpenCodeClient) async {
        // Switching tabs or returning to a tab called `refreshInfo` every time:
        // the title and selection barely change, so a recent reading is reused.
        if lastInfoRefresh == nil
            || Date().timeIntervalSince(lastInfoRefresh ?? .distantPast) >= 30 {
            await refreshInfo(client: client)
        }
        guard !loaded else { return }
        await refresh(client: client)
        await refreshPermissions(client: client)
    }

    /// Changes the model and its power level (variant) on the server.
    func switchModel(_ ref: ModelRef, client: OpenCodeClient) async {
        isSwitching = true
        clearError()
        do {
            try await client.switchModel(sessionID: sessionID, model: ref)
            model = ref
        } catch {
            setError(error)
        }
        isSwitching = false
    }

    /// Changes the agent on the server.
    func switchAgent(_ id: String, client: OpenCodeClient) async {
        isSwitching = true
        clearError()
        do {
            try await client.switchAgent(sessionID: sessionID, agent: id)
            agentID = id
        } catch {
            setError(error)
        }
        isSwitching = false
    }

    /// Runs a server slash command (`/init`, `/compact`, the project's own…).
    /// The text goes whole, with its arguments.
    func run(command: SlashCommand, client: OpenCodeClient) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }

        isSending = true
        clearError()

        do {
            try await client.runCommand(sessionID: sessionID, name: command.name, text: text)
            draft = ""
            await refresh(client: client)
        } catch {
            setError(error)
        }

        isSending = false
    }

    func send(client: OpenCodeClient) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }

        let startsNewTurn = TurnStartPolicy.startsNewTurn(
            status: status,
            hasPendingSubagents: hasPendingSubagents,
            isCompacting: isCompacting,
            activityActive: activity.isActive
        )
        guard let pending = pendingPromptQueue.enqueue(text, at: Date()) else {
            setError(PendingPromptError.tooMany)
            return
        }

        isSending = true
        clearError()
        let previousStatus = status

        // El turno empieza ya en la app, antes de `POST /prompt`: los eventos
        // del servidor pueden llegar mientras la petición y la primera lectura
        // del hilo están en curso, y `markTurnStarted` los borraba —el flujo
        // empezaba a mitad de la respuesta—. Si el envío falla, se deshace sin
        // anunciar ningún final. Un prompt enviado con un turno ya activo no
        // toca el turno, su token, el TurnGate ni el flujo en curso.
        if startsNewTurn {
            markTurnStarted()
            status = .running
        }

        do {
            try await client.sendPrompt(sessionID: sessionID, text: text)
            pendingPromptQueue.markSent(id: pending.id)
            draft = ""
            await refresh(client: client)
        } catch {
            pendingPromptQueue.remove(id: pending.id)
            setError(error)
            if startsNewTurn {
                cancelTurnStart()
                status = previousStatus
            }
        }

        isSending = false
    }

    /// Compacts the conversation (`/compact`). The server queues the summary
    /// and runs it itself: the tab goes into running to show the process and,
    /// as soon as the summary appears in the thread, stops waiting.
    func compact(client: OpenCodeClient) async {
        guard !isSending else { return }

        isSending = true
        clearError()

        let previousStatus = status
        compactionBaseline = messages.last(where: { $0.compaction != nil })?.id
        isCompacting = true
        markTurnStarted()
        compactionTurn = true
        completionTurnKey = nil
        lastCompletionDecision = nil
        status = .running

        do {
            try await client.compactSession(sessionID: sessionID)
            draft = ""
            await refresh(client: client)
        } catch {
            setError(error)
            cancelTurnStart()
            status = previousStatus
        }

        isSending = false
    }

    func reply(permission: PermissionRequest, reply value: String, client: OpenCodeClient) async {
        do {
            try await client.replyPermission(
                sessionID: sessionID,
                requestID: permission.id,
                reply: value
            )
            let previousPermissions = permissions
            permissions.removeAll { $0.id == permission.id }
            applyPermissionCompletionSignals(
                previous: previousPermissions,
                current: permissions
            )
            if permissions.isEmpty {
                status = .running
            }
        } catch {
            setError(error)
        }
    }

    @Published private(set) var questions: [SessionQuestionForm] = []
    @Published private(set) var submittingForms: Set<String> = []
    var onQuestionChange: ((SessionQuestionForm?) -> Void)?
    private var formRevision = 0

    private func setQuestions(_ forms: [SessionQuestionForm]) {
        formRevision += 1
        guard forms != questions else { return }
        let previous = Set(questions.map(\.id))
        let current = Set(forms.map(\.id))
        questions = forms
        if let key = completionTurnKey {
            for id in previous.subtracting(current) { _ = completionGate.apply(.questionSettled(turnKey: key, batchID: id)) }
            for id in current.subtracting(previous) { _ = completionGate.apply(.questionAsked(turnKey: key, batchID: id)) }
        }
        if previous != current { onQuestionChange?(forms.last) }
    }

    func refreshQuestions(client: OpenCodeClient) async {
        let revision = formRevision
        if let forms = try? await client.pendingQuestions(sessionID: sessionID), revision == formRevision {
            setQuestions(forms)
        }
    }

    func submit(_ form: SessionQuestionForm, reply: JSONValue, client: OpenCodeClient) async throws {
        guard questions.contains(form), submittingForms.insert(form.id).inserted else { return }
        defer { submittingForms.remove(form.id) }
        try await client.answerQuestion(sessionID: sessionID, formID: form.id, body: JSONEncoder().encode(reply))
        setQuestions(questions.filter { $0.id != form.id })
        await refresh(client: client)
    }

    func refreshPermissions(client: OpenCodeClient) async {
        await refreshQuestions(client: client)
        guard let values = try? await client.pendingPermissions(sessionID: sessionID) else {
            return
        }

        // The same list is not published again: with the poll every 1.5 s the
        // chat was invalidated for nothing.
        let wasWaiting = status.isAwaitingPermission
        if values != permissions {
            let previousPermissions = permissions
            permissions = values
            applyPermissionCompletionSignals(
                previous: previousPermissions,
                current: permissions
            )
        }
        let next = PermissionSync.nextStatus(current: status, hasPermissions: !values.isEmpty)
        if next != status { status = next }
        if values.isEmpty, wasWaiting {
            // The permission was answered from another client: the thread
            // decides whether the turn carries on or has finished.
            reconcileStatus()
            if isCompacting, status == .idle { status = .running }
        }
    }

    func addPermission(_ permission: PermissionRequest) {
        guard !permissions.contains(where: { $0.id == permission.id }) else { return }
        let previousPermissions = permissions
        permissions.append(permission)
        applyPermissionCompletionSignals(
            previous: previousPermissions,
            current: permissions
        )
        status = .awaitingPermission
    }

    func removePermission(id: String) {
        let previousPermissions = permissions
        permissions.removeAll { $0.id == id }
        applyPermissionCompletionSignals(
            previous: previousPermissions,
            current: permissions
        )
        if permissions.isEmpty, status.isAwaitingPermission {
            status = .running
        }
    }

    func markRunning() {
        status = .running
        clearError()
    }

    private func ensureCompletionTurnStarted() {
        if completionTurnKey == nil, !compactionTurn {
            // A server-started turn must not reuse a previously notified key.
            turnToken += 1
            settlingToken = nil
            lastCompletionDecision = nil
            let key = CompletionTurnKey.openCode(sessionID: sessionID, turnToken: turnToken)
            completionTurnKey = key
            _ = completionGate.apply(.mainRunStarted(turnKey: key))
        }
    }

    private func applyPermissionCompletionSignals(
        previous: [PermissionRequest],
        current: [PermissionRequest]
    ) {
        guard let key = completionTurnKey else { return }
        let before = Set(previous.map(\.id))
        let after = Set(current.map(\.id))
        for id in before.subtracting(after).sorted() {
            _ = completionGate.apply(.permissionResolved(turnKey: key, id: id))
        }
        for id in after.subtracting(before).sorted() {
            _ = completionGate.apply(.permissionRequested(turnKey: key, id: id))
        }
    }

    private func syncCompactionCompletion(previous: Bool, current: Bool) {
        guard let key = completionTurnKey else { return }
        if !previous, current {
            _ = completionGate.apply(.compactionStarted(turnKey: key))
        } else if previous, !current {
            _ = completionGate.apply(.compactionEnded(turnKey: key))
        }
    }

    /// The main session started a new execution, or was woken by a subagent
    /// report. Only a real start counts as the wake: the steps and deltas of a
    /// round that is still running do not clear the pending report, or the
    /// turn would end and notify when that intermediate round ends instead of
    /// when the main agent finishes its final one.
    func parentStarted() {
        ensureCompletionTurnStarted()
        let wakesParent = !parentExecuting
        if wakesParent {
            snapshotExecution()
            if let key = completionTurnKey {
                _ = completionGate.apply(.parentWoke(turnKey: key))
            }
            turnGate.parentStarted()
        }
        parentExecuting = true
        if activityState.signals.waitingSubagents {
            activityState.signals.waitingSubagents = false
            publishActivity()
        }
        markRunning()
    }

    /// Activity of the main agent inside the round it is already executing: a
    /// step, a delta or a tool call. It keeps the parent marked as executing,
    /// but never clears the wake a subagent report still owes it.
    func parentActive() {
        if !parentExecuting { snapshotExecution() }
        parentExecuting = true
        if activityState.signals.waitingSubagents {
            activityState.signals.waitingSubagents = false
            publishActivity()
        }
        markRunning()
    }

    /// A child session (subagent) was created or started working. The chat
    /// stays running while it works.
    func subagentStarted(_ id: String) {
        guard id != sessionID else { return }
        if let key = completionTurnKey {
            _ = completionGate.apply(.subagentStarted(turnKey: key, id: id))
        }
        let inserted = turnGate.subagentStarted(id)
        if !parentExecuting {
            holdForSubagents()
        }
        if !status.isRunning && !status.isAwaitingPermission {
            markRunning()
        }
        if inserted { clearError() }
    }

    /// A child session ended its execution. Its report wakes the main agent:
    /// the chat stays running here and is not finished until the main agent
    /// finishes its next round. Even if the main agent is still executing a
    /// round right now, this one is not the final one: it still has to be
    /// woken by the report.
    func subagentFinished(_ id: String) {
        if let key = completionTurnKey {
            _ = completionGate.apply(.subagentFinished(turnKey: key, id: id))
        }
        turnGate.subagentFinished(id)
        if !status.isRunning && !status.isAwaitingPermission {
            markRunning()
        }
        if heldBySubagents, !parentExecuting { holdForSubagents() }
    }

    /// The main session ended an execution. Returns `true` only when no
    /// subagent is still working and no wake is pending: otherwise the chat
    /// does not end.
    func parentEnded() -> Bool {
        parentExecuting = false
        return turnGate.parentEnded()
    }

    /// Keeps the activity bar saying that the main agent waits for its
    /// subagents, so the chat does not seem finished while they work or
    /// before their report wakes it.
    func holdForSubagents() {
        guard heldBySubagents else { return }
        if !status.isRunning && !status.isAwaitingPermission {
            markRunning()
        }

        let previous = activityState
        var waiting = AgentActivity()
        waiting.agent = previous.agent ?? agentID
        waiting.model = previous.model ?? model
        waiting.startedAt = previous.startedAt ?? Date()
        waiting.lastEventAt = Date()
        waiting.tokens = previous.tokens
        waiting.filesChanged = previous.filesChanged
        waiting.signals = AgentActivity.Signals(waitingSubagents: true)
        activityState = waiting
        publishActivity()
    }

    /// Publishes the sorted subagent roster only when it really changed.
    func updateSubagents(_ entries: [SubagentEntry]) {
        let sorted = SubagentRoster.sorted(entries)
        if sorted != subagentItems {
            subagentItems = sorted
        }
    }

    /// Reconciles the subagent state with the server's active sessions when
    /// a chat is opened or the stream reconnects.
    func syncSubagents(active: Set<String>, parentRunning: Bool) {
        let oldActive = turnGate.active
        let changed = active != oldActive
        if changed { turnGate.replaceActive(active) }

        if parentRunning {
            if turnGate.awaitingWake {
                parentActive()
            } else {
                parentStarted()
            }
        } else if !active.isEmpty {
            parentExecuting = false
            markRunning()
            holdForSubagents()
        } else if changed {
            parentExecuting = false
        }

        if let key = completionTurnKey {
            for id in active.subtracting(oldActive).sorted() {
                _ = completionGate.apply(.subagentStarted(turnKey: key, id: id))
            }
            for id in oldActive.subtracting(active).sorted() {
                _ = completionGate.apply(.subagentFinished(turnKey: key, id: id))
            }
        }
        if heldBySubagents { holdForSubagents() }
        reconcileStatus()
    }

    /// The turn starts in the app before the server announces it: the bar says
    /// "Preparing" from the first instant, with no empty gap.
    func markTurnStarted() {
        // Un turno nuevo deja atrás el flujo y el aviso del anterior: si el
        // aviso seguía «terminando» —o un settle del turno previo aún andaba—
        // el turno nuevo no empezaba y se quedaba sin resultado.
        turnToken += 1
        compactionTurn = false
        let completionKey = CompletionTurnKey.openCode(sessionID: sessionID, turnToken: turnToken)
        completionTurnKey = completionKey
        _ = completionGate.apply(.mainRunStarted(turnKey: completionKey))
        lastCompletionDecision = nil
        onTurnStarted?()
        turnStartedAt = Date()
        turnSettled = false
        settlingToken = nil
        turnBaselineCount = messages.count
        turnBaselineLastID = messages.last?.id
        snapshotExecution()
        parentExecuting = true
        turnGate.reset()

        var fresh = AgentActivity()
        fresh.startedAt = Date()
        fresh.lastEventAt = Date()
        fresh.agent = agentID
        fresh.model = model
        fresh.signals.starting = true
        activityState = fresh
        partsState = []
        publishActivity()
    }

    /// Undoes a turn the app marked as started whose request failed: there is
    /// nothing to wait for and no end to announce.
    private func cancelTurnStart() {
        if let key = completionTurnKey {
            _ = completionGate.apply(.mainFailed(turnKey: key))
        }
        completionTurnKey = nil
        compactionTurn = false
        lastCompletionDecision = nil
        turnToken += 1
        turnStartedAt = nil
        turnSettled = true
        settlingToken = nil
        parentExecuting = false
        turnGate.reset()
        isCompacting = false
        compactionBaseline = nil
        flushTask?.cancel()
        flushTask = nil
        activityState = AgentActivity()
        partsState = []
        publishActivity()
        if heldBySubagents { holdForSubagents() }
    }

    func markIdle(allowNotification: Bool = true) {
        // Lo que pasó en el turno que acaba de terminar: la tarjeta lo cuenta
        // y la app avisa de ello con una notificación.
        let resultInThread = threadHasResult
        let wasRunning = status.isRunning || activityState.isActive
        let held = heldBySubagents
        guard questions.isEmpty else { return }
        let permissionsEmpty = permissions.isEmpty
        let hadCompaction = isCompacting || activityState.signals.compacting || compactionTurn
        let key = completionTurnKey
        let outcome: TurnOutcome

        switch activityState.phase {
        case .failed(let message):
            outcome = .failed(message)
        case .interrupted(let message):
            outcome = .interrupted(message)
        default:
            outcome = .finished
        }

        if permissions.isEmpty {
            status = .idle
        }
        // The turn ended: if the compaction was never seen, stop waiting for
        // it so the loading symbol does not stay forever.
        isCompacting = false
        compactionBaseline = nil
        parentExecuting = false
        turnGate.reset()

        if resultInThread {
            turnSettled = true
            turnStartedAt = nil
            clearLive()
        } else {
            // La respuesta que llegó por el flujo se queda: el servidor aún no
            // la tiene en el hilo, y borrarla aquí dejaba el chat sin el
            // resultado justo cuando decía que había terminado.
            flushTask?.cancel()
            flushTask = nil
            activityState = AgentActivity()
            publishActivity()
        }

        var decision: CompletionNotificationDecision?
        if let key {
            let evidence = OpenCodeCompletionEvidence(
                observedActive: allowNotification && wasRunning && key == completionTurnKey,
                resultInThread: resultInThread,
                heldBySubagents: held,
                permissionsEmpty: permissionsEmpty,
                isCompacting: hadCompaction,
                outcome: CompletionOutcome(turnOutcome: outcome)
            )
            for signal in OpenCodeCompletionClassifier.signals(for: evidence, turnKey: key) {
                decision = completionGate.apply(signal)
            }
        }
        lastCompletionDecision = decision
        compactionTurn = false
        if hadCompaction, let key {
            _ = completionGate.apply(.compactionEnded(turnKey: key))
        }
        completionTurnKey = nil

        // Si el turno ni siquiera había empezado no hay nada que contar.
        guard wasRunning else { return }

        // La tarjeta dice cómo fue y se queda hasta que el usuario la pulse o
        // abra la app; la notificación llega si no está mirando el chat.
        TurnLiveActivity.shared.finish(sessionID: sessionID, outcome: outcome)
        onTurnEnd?(outcome)
    }

    /// El servidor avisa de que el turno ha terminado —o la app lo deduce del
    /// hilo—: antes de soltarlo se sigue leyendo hasta que el hilo trae la
    /// respuesta, porque el mensaje final llega a veces después del aviso y el
    /// chat se quedaba «en espera» sin nada que enseñar.
    ///
    /// La respuesta que ya había llegado por el flujo se queda aunque el
    /// servidor no la mande: nunca se pierde lo que se estaba viendo.
    func settle(client: OpenCodeClient, token: Int, force: Bool = false) async -> Bool {
        // El aviso es del turno `token`: si ya ha empezado otro, este es del
        // anterior y no puede cerrar el nuevo, que era lo que dejaba un turno
        // sí y otro sin resultado.
        guard token == turnToken else { return false }
        if !force, heldBySubagents { return false }
        guard settlingToken != token else { return false }
        settlingToken = token
        defer { if settlingToken == token { settlingToken = nil } }

        // Un turno que ha fallado o se ha detenido ya tiene su resultado (el
        // error o el aviso): no hay que esperar a un mensaje que no va a venir.
        var stopped = false
        switch activityState.phase {
        case .failed, .interrupted:
            stopped = true
        default:
            break
        }

        // La barra dice que está terminando mientras llega la respuesta.
        if !threadHasResult {
            var finishing = activityState
            finishing.signals.finishing = true
            activityState = finishing
            publishActivity()
        }

        await refresh(client: client)
        if !force, heldBySubagents { return false }

        // The final message may come a little after the end notice: it is read
        // a few more times, a little apart, before giving up.
        let deadline = Date().addingTimeInterval(20)
        while token == turnToken, !stopped, !threadHasResult,
              Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard token == turnToken else { return false }
            await refresh(client: client)
            if !force, heldBySubagents { return false }

            switch activityState.phase {
            case .failed, .interrupted:
                stopped = true
            default:
                break
            }
        }

        // El turno siguiente ya empezó: este aviso no puede cerrarlo.
        guard token == turnToken else { return false }
        if !force, heldBySubagents { return false }

        // Si el servidor no la mandó, al menos se dice, en vez de dejar el
        // chat en «en espera» como si no hubiera nada que esperar.
        if !threadHasResult, lastError == nil {
            setError(MessageError(
                spanish: "El servidor no ha enviado la respuesta de este turno.",
                english: "The server has not sent this turn's answer."
            ))
        }

        markIdle()
        return true
    }

    /// El turno empezó y aún no tiene su respuesta en el hilo: se sigue
    /// leyendo aunque el aviso de fin no llegue, para que el resultado salga
    /// siempre sin tener que mandar otro prompt.
    var isAwaitingResult: Bool {
        guard !turnSettled, let startedAt = turnStartedAt else { return false }
        return Date().timeIntervalSince(startedAt) < 120
    }
}
