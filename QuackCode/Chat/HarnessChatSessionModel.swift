import Foundation

@MainActor
final class HarnessChatSessionModel: ObservableObject {
    private(set) var engine: HarnessChatEngine
    @Published private(set) var conversation: HarnessConversation
    @Published private(set) var connection: HarnessConnection?
    @Published var draft = ""
    @Published private(set) var isRunning = false
    @Published private(set) var streamingText = ""
    @Published private(set) var failure: HarnessChatFailure?
    @Published private(set) var questionBatches: [HarnessPendingQuestion] = []
    @Published private(set) var questionError: String?
    @Published private(set) var questionSubmissionInFlight = false
    /// Where the conversation was left, kept across tab switches.
    var scrollMemory = ChatScrollMemory()

    private let transportProvider: (HarnessConnection) -> any HarnessCommandTransport
    private let processTransportProvider: (HarnessConnection) -> any HarnessProcessTransport
    private let passwordProvider: (HarnessConnection) -> String
    var onChange: ((HarnessConversation) -> Void)?
    private var streamTask: Task<Void, Never>?
    private var turnToken = 0
    private var interactiveHandle: HarnessProcessHandle?
    private var interactiveDecoder: HarnessStreamDecoderBox?
    private var interactiveStartEngine: HarnessChatEngine?
    private var interactiveFallbackScript: String?
    private var interactiveNonce: String?
    private var interactivePassword = ""
    private var interactiveConnection: HarnessConnection?
    private var usedOneShotFallback = false
    private var interactiveTurn = HarnessInteractiveTurnCoordinator()
    private var questionWriteAttempts: [String: Int] = [:]
    private var sawInit = false
    private var askedQuestion = false
    private var codexAppServerDriver: CodexAppServerDriver?
    private var codexWriteQueue: [Data] = []
    private var codexWriteTask: Task<Void, Never>?
    private var acpDriver: ACPClientDriver?
    private var acpWriteQueue: [Data] = []
    private var acpWriteTask: Task<Void, Never>?
    var onTurnStarted: (() -> Void)?
    var onTurnEnded: (() -> Void)?
    var onCompletionNotification: ((CompletionNotificationNotice) -> Void)?
    var onQuestionNotification: ((HarnessQuestionNotice) -> Void)?
    var onQuestionCleared: (() -> Void)?
    private var completionGate: CompletionNotificationGate
    private var completionTurnKey: String?
    private var notifiedQuestionID: String?
    private(set) var lastCompletionDecision: CompletionNotificationDecision?

    var currentQuestion: HarnessPendingQuestion? { questionBatches.first }
    var currentQuestionID: String? { questionBatches.first?.id }
    var hasPendingQuestion: Bool { !questionBatches.isEmpty }

    init(
        conversation: HarnessConversation,
        connection: HarnessConnection?,
        transportProvider: @escaping (HarnessConnection) -> any HarnessCommandTransport,
        processTransportProvider: @escaping (HarnessConnection) -> any HarnessProcessTransport,
        passwordProvider: @escaping (HarnessConnection) -> String,
        onChange: ((HarnessConversation) -> Void)? = nil
    ) {
        let loadedConversation = HarnessQuestionPersistence.expireOnLoad(conversation, now: Date())
        self.engine = HarnessChatEngine(conversation: loadedConversation)
        self.conversation = loadedConversation
        self.connection = connection
        self.transportProvider = transportProvider
        self.processTransportProvider = processTransportProvider
        self.passwordProvider = passwordProvider
        self.onChange = onChange
        self.isRunning = false
        self.streamingText = ""
        self.failure = connection == nil ? .missingConnection : nil
        self.questionBatches = []
        self.questionError = nil
        self.questionSubmissionInFlight = false
        self.streamTask = nil
        self.turnToken = 0
        self.completionGate = CompletionNotificationGate(
            source: .harness(
                conversationID: loadedConversation.id,
                kind: CompletionSourceKind(harnessKind: loadedConversation.kind)
            )
        )
    }

    func updateConnection(_ connection: HarnessConnection?) {
        self.connection = connection
        if connection == nil, !engine.isRunning {
            failure = .missingConnection
        } else if connection != nil, failure == .missingConnection {
            failure = engine.failure
        }
    }

    func send() {
        guard ComposerTextEditing.canSend(draft), !engine.isRunning else { return }
        guard let connection else {
            failure = .missingConnection
            return
        }
        guard connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity || connection.kind == .openCode else {
            failure = .unsupportedKind
            return
        }
        let password = passwordProvider(connection)
        if !connection.isDemo && password.isEmpty {
            failure = .missingPassword
            return
        }

        let prompt = draft
        let nonce = CommandOutputFramer.makeNonce()
        let interactiveScript: String?
        let fallbackScript: String?
        let script: String
        if connection.kind == .claudeCode {
            interactiveScript = ClaudeInteractiveCommandBuilder.interactiveRun(connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)
            fallbackScript = ClaudeHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)
            script = interactiveScript ?? ""
        } else if connection.kind == .codex {
            switch CodexHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce) {
            case .success(let value):
                fallbackScript = value
                interactiveScript = CodexHarnessCommandBuilder.appServer(connection: connection, nonce: nonce)
                script = interactiveScript ?? ""
            case .failure:
                failure = .invalidPrompt
                return
            }
        } else if connection.kind == .openCode {
            interactiveScript = OpenCodeHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
            switch OpenCodeHarnessCommandBuilder.run(prompt: prompt, connection: connection, nonce: nonce) {
            case .success(let value):
                fallbackScript = value
                script = value
            case .failure:
                failure = .invalidPrompt
                return
            }
        } else {
            interactiveScript = AntigravityHarnessCommandBuilder.acp(connection: connection, nonce: nonce)
            switch AntigravityHarnessCommandBuilder.run(prompt: prompt, connection: connection, nonce: nonce) {
            case .success(let value):
                fallbackScript = value
                script = value
            case .failure:
                failure = .invalidPrompt
                return
            }
        }
        guard engine.beginTurn(prompt: prompt, now: Date()) else { return }
        draft = ""
        sync()
        onChange?(engine.conversation)

        let request = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce,
            password: connection.isDemo ? "" : password,
            timeout: nil,
            streaming: true
        )
        turnToken += 1
        let token = turnToken
        completionGate.resetForNewTurn()
        completionTurnKey = nil
        lastCompletionDecision = nil
        notifiedQuestionID = nil
        onTurnStarted?()
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            if connection.kind == .claudeCode {
                await self.runInteractiveClaude(
                    prompt: prompt,
                    connection: connection,
                    password: connection.isDemo ? "" : password,
                    nonce: nonce,
                    interactiveScript: interactiveScript ?? "",
                    fallbackScript: fallbackScript ?? "",
                    token: token
                )
                return
            }
            if connection.kind == .codex {
                await self.runCodexAppServer(
                    prompt: prompt,
                    connection: connection,
                    password: connection.isDemo ? "" : password,
                    nonce: nonce,
                    appServerScript: interactiveScript ?? "",
                    fallbackScript: fallbackScript ?? "",
                    token: token
                )
                return
            }
            if connection.kind == .antigravity || connection.kind == .openCode {
                await self.runAntigravityACP(
                    prompt: prompt,
                    connection: connection,
                    password: connection.isDemo ? "" : password,
                    nonce: nonce,
                    acpScript: interactiveScript ?? "",
                    fallbackScript: fallbackScript ?? "",
                    token: token
                )
                return
            }
            var decoder: HarnessStreamDecoderBox
            if connection.kind == .codex {
                decoder = .codex(CodexStreamDecoder())
            } else if connection.kind == .openCode {
                decoder = .openCode(OpenCodeStreamDecoder())
            } else {
                decoder = .antigravity(AntigravityStreamDecoder())
            }
            let transport = transportProvider(connection)
            var exitCode: Int?
            do {
                for try await event in transport.run(request: request) {
                    if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                        return
                    }
                    switch event {
                    case .output(let data):
                        for streamEvent in decoder.consume(data) {
                            self.engine.apply(streamEvent, now: Date())
                        }
                        self.sync()
                    case .exited(let code):
                        exitCode = code
                    case .missingSentinel:
                        self.finishTerminal(
                            self.engine.fail(.missingSentinel, now: Date()),
                            token: token
                        )
                        return
                    }
                }
                if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                    return
                }
                guard let exitCode else {
                    self.finishTerminal(
                        self.engine.fail(.missingSentinel, now: Date()),
                        token: token
                    )
                    return
                }
                for streamEvent in decoder.finish(exitCode: exitCode) {
                    self.engine.apply(streamEvent, now: Date())
                }
                let didFinish = self.engine.finish(exitCode: exitCode, now: Date())
                self.finishTerminal(didFinish, token: token)
            } catch is CancellationError {
                return
            } catch let error as HarnessRunError {
                if Task.isCancelled || self.turnToken != token { return }
                if error == .cancelled {
                    self.finishTerminal(self.engine.cancel(now: Date()), token: token)
                } else {
                    self.finishTerminal(
                        self.engine.fail(HarnessChatFailure.from(error), now: Date()),
                        token: token
                    )
                }
            } catch {
                if Task.isCancelled || self.turnToken != token { return }
                self.finishTerminal(
                    self.engine.fail(.streamFailed(error.localizedDescription), now: Date()),
                    token: token
                )
            }
        }
    }

    private func startCompletionTurn(turnKey: String, token: Int) {
        guard token == turnToken else { return }
        completionTurnKey = turnKey
        _ = completionGate.apply(.mainRunStarted(turnKey: turnKey))
    }

    private func applyCompletionSignal(
        _ signal: CompletionSignal,
        token: Int
    ) -> CompletionNotificationDecision? {
        guard token == turnToken else { return nil }
        let decision = completionGate.apply(signal)
        if decision.shouldNotify {
            lastCompletionDecision = decision
            deliverCompletion(decision)
        }
        return decision
    }

    private func feedCompletionEvents(_ events: [CompletionSourceEvent], token: Int) {
        guard token == turnToken, let key = completionTurnKey else { return }
        for event in events {
            _ = applyCompletionSignal(event.signal(turnKey: key), token: token)
        }
    }

    private func feedCompletionFailure(_ outcome: CompletionOutcome, token: Int) {
        guard token == turnToken, let key = completionTurnKey else { return }
        let signal: CompletionSignal
        switch outcome {
        case .cancelled:
            signal = .mainCancelled(turnKey: key)
        case .completed, .failed:
            signal = .mainFailed(turnKey: key)
        }
        lastCompletionDecision = applyCompletionSignal(signal, token: token)
    }

    private func deliverCompletion(_ decision: CompletionNotificationDecision) {
        guard decision.shouldNotify else { return }
        let notice = CompletionNotificationNotice(
            decision: decision,
            title: engine.conversation.title,
            conversationID: engine.conversation.id,
            connectionID: engine.conversation.connectionID,
            kind: CompletionSourceKind(harnessKind: engine.conversation.kind)
        )
        lastCompletionDecision = decision
        onCompletionNotification?(notice)
    }

    private func syncQuestionCompletionSignals(
        previous: [HarnessPendingQuestion],
        token: Int
    ) {
        guard token == turnToken, let key = completionTurnKey else { return }
        let before = Set(previous.map(\.id))
        let after = Set(engine.pendingQuestionBatches.map(\.id))
        for id in after.subtracting(before).sorted() {
            _ = applyCompletionSignal(.questionAsked(turnKey: key, batchID: id), token: token)
        }
        for id in before.subtracting(after).sorted() {
            _ = applyCompletionSignal(.questionSettled(turnKey: key, batchID: id), token: token)
        }
    }

    private func startCodexTurnIfNeeded(driver: CodexAppServerDriver, token: Int) {
        guard token == turnToken,
              let threadID = driver.threadID,
              !threadID.isEmpty,
              let turnID = driver.turnID,
              !turnID.isEmpty
        else {
            return
        }
        let key = CompletionTurnKey.codex(
            conversationID: engine.conversation.id,
            threadID: threadID,
            turnID: turnID
        )
        if completionTurnKey != key {
            startCompletionTurn(turnKey: key, token: token)
        }
    }

    private func startAntigravityACPTurnIfNeeded(
        driver: ACPClientDriver,
        token: Int
    ) {
        guard token == turnToken,
              driver.sawPromptSent,
              let sessionID = driver.sessionID,
              !sessionID.isEmpty
        else {
            return
        }
        let key: String
        if engine.conversation.kind == .openCode {
            key = CompletionTurnKey.openCodeHarnessACP(
                conversationID: engine.conversation.id,
                sessionID: sessionID,
                promptID: token
            )
        } else {
            key = CompletionTurnKey.antigravityACP(
                conversationID: engine.conversation.id,
                sessionID: sessionID,
                promptID: token
            )
        }
        if completionTurnKey != key {
            startCompletionTurn(turnKey: key, token: token)
        }
    }

    private func runInteractiveClaude(
        prompt: String,
        connection: HarnessConnection,
        password: String,
        nonce: String,
        interactiveScript: String,
        fallbackScript: String,
        token: Int
    ) async {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        startCompletionTurn(
            turnKey: CompletionTurnKey.claude(
                conversationID: engine.conversation.id,
                nonce: nonce
            ),
            token: token
        )
        interactiveTurn.beginInteractiveTurn()
        interactiveStartEngine = engine
        interactiveFallbackScript = fallbackScript
        interactiveNonce = nonce
        interactivePassword = password
        interactiveConnection = connection
        sawInit = false
        askedQuestion = false
        usedOneShotFallback = false
        questionWriteAttempts.removeAll()
        interactiveDecoder = .claude(ClaudeStreamDecoder())

        let processRequest = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: interactiveScript,
            nonce: nonce,
            password: connection.isDemo ? "" : password,
            timeout: 15
        )
        let processTransport = processTransportProvider(connection)
        let handle = processTransport.start(processRequest) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleInteractiveEvent(event, token: token)
            }
        }
        interactiveHandle = handle
        do {
            try await handle.write(ClaudeInteractiveInput.userMessage(prompt: prompt))
        } catch let error as HarnessRunError {
            handleInteractiveTerminal(exitCode: nil, failed: true, error: error, token: token)
        } catch {
            handleInteractiveTerminal(exitCode: nil, failed: true, error: .connectionClosed, token: token)
        }
    }

    private func runCodexAppServer(
        prompt: String,
        connection: HarnessConnection,
        password: String,
        nonce: String,
        appServerScript: String,
        fallbackScript: String,
        token: Int
    ) async {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        interactiveTurn.beginInteractiveTurn()
        interactiveStartEngine = engine
        interactiveFallbackScript = fallbackScript
        interactiveNonce = nonce
        interactivePassword = password
        interactiveConnection = connection
        sawInit = false
        askedQuestion = false
        usedOneShotFallback = false
        questionWriteAttempts.removeAll()
        codexWriteQueue.removeAll()
        codexWriteTask?.cancel()
        codexWriteTask = nil
        var driver = CodexAppServerDriver(
            connection: connection,
            prompt: prompt,
            resumeSessionID: engine.conversation.nativeSessionID
        )
        let initializeLines = driver.start()
        codexAppServerDriver = driver
        let processRequest = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: appServerScript,
            nonce: nonce,
            password: connection.isDemo ? "" : password,
            timeout: 15
        )
        let processTransport = processTransportProvider(connection)
        let handle = processTransport.start(processRequest) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleCodexAppServerEvent(event, token: token)
            }
        }
        interactiveHandle = handle
        guard let initializeLine = initializeLines.first else {
            handleCodexAppServerTerminal(
                exitCode: nil,
                failed: true,
                error: HarnessRunError.invalidChannel,
                driverTerminal: nil,
                token: token
            )
            return
        }
        do {
            guard token == turnToken, !Task.isCancelled else { return }
            try await handle.write(initializeLine)
        } catch let error as HarnessRunError {
            handleCodexAppServerTerminal(
                exitCode: nil,
                failed: true,
                error: error,
                driverTerminal: nil,
                token: token
            )
        } catch is CancellationError {
            handleCodexAppServerTerminal(
                exitCode: nil,
                failed: true,
                error: HarnessRunError.cancelled,
                driverTerminal: nil,
                token: token
            )
        } catch {
            handleCodexAppServerTerminal(
                exitCode: nil,
                failed: true,
                error: HarnessRunError.connectionClosed,
                driverTerminal: nil,
                token: token
            )
        }
    }

    private func runAntigravityACP(
        prompt: String,
        connection: HarnessConnection,
        password: String,
        nonce: String,
        acpScript: String,
        fallbackScript: String,
        token: Int
    ) async {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        interactiveTurn.beginInteractiveTurn()
        interactiveStartEngine = engine
        interactiveFallbackScript = fallbackScript
        interactiveNonce = nonce
        interactivePassword = password
        interactiveConnection = connection
        sawInit = false
        askedQuestion = false
        usedOneShotFallback = false
        questionWriteAttempts.removeAll()
        acpWriteQueue.removeAll()
        acpWriteTask?.cancel()
        acpWriteTask = nil
        var driver = ACPClientDriver(
            connection: connection,
            prompt: prompt,
            resumeSessionID: engine.conversation.nativeSessionID
        )
        let initializeLines = driver.start()
        acpDriver = driver
        let processRequest = HarnessProcessRequest(
            profile: connection.sshProfile,
            script: acpScript,
            nonce: nonce,
            password: connection.isDemo ? "" : password,
            timeout: 15
        )
        let processTransport = processTransportProvider(connection)
        let handle = processTransport.start(processRequest) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleAntigravityACPEvent(event, token: token)
            }
        }
        interactiveHandle = handle
        guard let initializeLine = initializeLines.first else {
            handleAntigravityACPTerminal(
                exitCode: nil,
                failed: true,
                error: HarnessRunError.invalidChannel,
                driverTerminal: nil,
                token: token
            )
            return
        }
        do {
            guard token == turnToken, !Task.isCancelled else { return }
            try await handle.write(initializeLine)
        } catch {
            guard token == turnToken, !Task.isCancelled else { return }
            handleAntigravityACPTerminal(
                exitCode: nil,
                failed: true,
                error: ACPWriteError.map(error),
                driverTerminal: nil,
                token: token
            )
        }
    }

    private func handleAntigravityACPEvent(_ event: HarnessProcessEvent, token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        let accepted = interactiveTurn.receive(event)
        for event in accepted {
            processAntigravityACPEvent(event, token: token)
        }
    }

    private func processAntigravityACPEvent(_ event: HarnessProcessEvent, token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning, interactiveTurn.isInteractive else {
            return
        }
        switch event {
        case .output(let data):
            guard var driver = acpDriver else { return }
            let step = driver.consume(data, now: Date())
            startAntigravityACPTurnIfNeeded(driver: driver, token: token)
            let completionEvents = driver.drainCompletionEvents()
            acpDriver = driver
            let previousQuestions = engine.pendingQuestionBatches
            applyACPStepEvents(step.events, token: token)
            syncQuestionCompletionSignals(previous: previousQuestions, token: token)
            feedCompletionEvents(completionEvents, token: token)
            sync()
            onChange?(engine.conversation)
            if !step.writes.isEmpty {
                writeACPLines(step.writes, token: token)
            }
            if let terminal = step.terminal {
                handleAntigravityACPTerminal(
                    exitCode: nil,
                    failed: true,
                    error: nil,
                    driverTerminal: terminal,
                    token: token
                )
            }
        case .exited(let code):
            handleAntigravityACPTerminal(
                exitCode: code,
                failed: false,
                error: nil,
                driverTerminal: nil,
                token: token
            )
        case .missingSentinel:
            handleAntigravityACPTerminal(
                exitCode: nil,
                failed: true,
                error: nil,
                driverTerminal: nil,
                token: token
            )
        case .failed(let error):
            handleAntigravityACPTerminal(
                exitCode: nil,
                failed: true,
                error: error,
                driverTerminal: nil,
                token: token
            )
        }
    }

    private func applyACPStepEvents(_ events: [HarnessStreamEvent], token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        for event in events {
            switch event {
            case .sessionStarted:
                sawInit = true
                engine.apply(event, now: Date())
            case .questionAsked:
                askedQuestion = true
                engine.apply(event, now: Date())
            default:
                engine.apply(event, now: Date())
            }
        }
    }

    private func writeACPLines(_ lines: [Data], token: Int) {
        guard token == turnToken,
              !Task.isCancelled,
              engine.isRunning,
              interactiveTurn.isInteractive,
              !lines.isEmpty
        else {
            return
        }
        acpWriteQueue.append(contentsOf: lines)
        guard acpWriteTask == nil else { return }
        acpWriteTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.drainACPWriteQueue(token: token)
        }
    }

    private func drainACPWriteQueue(token: Int) async {
        defer {
            acpWriteTask = nil
        }
        while !acpWriteQueue.isEmpty {
            guard token == turnToken,
                  !Task.isCancelled,
                  engine.isRunning,
                  interactiveTurn.isInteractive
            else {
                acpWriteQueue.removeAll()
                return
            }
            let next = acpWriteQueue.removeFirst()
            guard let handle = interactiveHandle else {
                acpWriteQueue.removeAll()
                handleAntigravityACPTerminal(
                    exitCode: nil,
                    failed: true,
                    error: HarnessRunError.connectionClosed,
                    driverTerminal: nil,
                    token: token
                )
                return
            }
            do {
                try await handle.write(next)
            } catch {
                acpWriteQueue.removeAll()
                handleAntigravityACPTerminal(
                    exitCode: nil,
                    failed: true,
                    error: ACPWriteError.map(error),
                    driverTerminal: nil,
                    token: token
                )
                return
            }
        }
    }

    private func handleAntigravityACPTerminal(
        exitCode: Int?,
        failed: Bool,
        error: HarnessRunError?,
        driverTerminal: ACPTerminal?,
        token: Int
    ) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        let driverFailed: Bool
        let failureKind: ACPFailure?
        if case .failed(let failure)? = driverTerminal {
            driverFailed = true
            failureKind = failure
        } else {
            driverFailed = false
            failureKind = nil
        }
        let cancelled = error == .cancelled || driverTerminal == .cancelled
        let fallbackEligible = !cancelled && ACPStartupFallback.shouldUseHeadless(
            sawPromptSent: acpDriver?.sawPromptSent ?? false,
            cancelled: error == .cancelled,
            askedQuestion: askedQuestion,
            alreadyFellBack: usedOneShotFallback,
            failure: failureKind
        )
        if case .completed? = driverTerminal {
            switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: false) {
            case .ignore:
                return
            default:
                break
            }
            closeInteractiveSession()
            finishTerminal(engine.finish(exitCode: 0, now: Date()), token: token)
            return
        }
        if cancelled {
            switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: false) {
            case .ignore:
                return
            default:
                break
            }
            feedCompletionFailure(.cancelled, token: token)
            closeInteractiveSession()
            finishTerminal(engine.cancel(now: Date()), token: token)
            return
        }
        switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: fallbackEligible) {
        case .ignore:
            return
        case .fallback:
            usedOneShotFallback = true
            closeInteractiveSession()
            let fallbackConnection = interactiveConnection
            let fallbackScript = interactiveFallbackScript
            let fallbackNonce = interactiveNonce ?? ""
            let fallbackPassword = interactivePassword
            engine = interactiveStartEngine ?? engine
            clearInteractiveTurnState()
            engine.apply(
                .notice(L(
                    HarnessQuestionCopy.questionsUnavailableES,
                    HarnessQuestionCopy.questionsUnavailableEN
                )),
                now: Date()
            )
            sync()
            onChange?(engine.conversation)
            if let fallbackConnection, let fallbackScript {
                if fallbackConnection.kind == .openCode {
                    runOpenCodeHeadlessFallback(
                        connection: fallbackConnection,
                        fallbackScript: fallbackScript,
                        nonce: fallbackNonce,
                        password: fallbackPassword,
                        token: token
                    )
                } else {
                    runAntigravityHeadlessFallback(
                        connection: fallbackConnection,
                        fallbackScript: fallbackScript,
                        nonce: fallbackNonce,
                        password: fallbackPassword,
                        token: token
                    )
                }
            } else {
                finishTerminal(engine.fail(.connectionClosed, now: Date()), token: token)
            }
        case .finalize:
            closeInteractiveSession()
            if let error {
                feedCompletionFailure(
                    error == .cancelled ? .cancelled : .failed(error.localizedDescription),
                    token: token
                )
                finishTerminal(engine.fail(HarnessChatFailure.from(error), now: Date()), token: token)
                return
            }
            feedCompletionFailure(.failed("terminal"), token: token)
            if driverFailed {
                finishTerminal(engine.finish(exitCode: nil, now: Date()), token: token)
                return
            }
            if let exitCode {
                finishTerminal(engine.finish(exitCode: exitCode, now: Date()), token: token)
                return
            }
            if failed {
                finishTerminal(engine.fail(.missingSentinel, now: Date()), token: token)
                return
            }
            finishTerminal(engine.fail(.connectionClosed, now: Date()), token: token)
        }
    }

    private func runAntigravityHeadlessFallback(
        connection: HarnessConnection,
        fallbackScript: String,
        nonce: String,
        password: String,
        token: Int
    ) {
        guard token == turnToken else { return }
        startCompletionTurn(
            turnKey: CompletionTurnKey.antigravityHeadless(
                conversationID: engine.conversation.id,
                nonce: nonce
            ),
            token: token
        )
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            let request = HarnessCommandRequest(
                profile: connection.sshProfile,
                script: fallbackScript,
                nonce: nonce,
                password: connection.isDemo ? "" : password,
                timeout: nil,
                streaming: true
            )
            let transport = transportProvider(connection)
            var decoder: HarnessStreamDecoderBox = .antigravity(AntigravityStreamDecoder())
            var exitCode: Int?
            do {
                for try await event in transport.run(request: request) {
                    if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                        return
                    }
                    switch event {
                    case .output(let data):
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.consume(data)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.sync()
                    case .exited(let code):
                        exitCode = code
                    case .missingSentinel:
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.finish(exitCode: nil)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                        return
                    }
                }
                if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                    return
                }
                guard let exitCode else {
                    self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                    return
                }
                let previousQuestions = self.engine.pendingQuestionBatches
                let events = decoder.finish(exitCode: exitCode)
                self.applyFallbackEvents(events, decoder: &decoder)
                self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                let didFinish = self.engine.finish(exitCode: exitCode, now: Date())
                self.finishTerminal(didFinish, token: token)
            } catch is CancellationError {
                return
            } catch let error as HarnessRunError {
                if Task.isCancelled || self.turnToken != token { return }
                if error == .cancelled {
                    self.finishTerminal(self.engine.cancel(now: Date()), token: token)
                } else {
                    self.finishTerminal(
                        self.engine.fail(HarnessChatFailure.from(error), now: Date()),
                        token: token
                    )
                }
            } catch {
                if Task.isCancelled || self.turnToken != token { return }
                self.finishTerminal(
                    self.engine.fail(.streamFailed(error.localizedDescription), now: Date()),
                    token: token
                )
            }
        }
    }

    private func handleCodexAppServerEvent(_ event: HarnessProcessEvent, token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        let accepted = interactiveTurn.receive(event)
        for acceptedEvent in accepted {
            processCodexAppServerEvent(acceptedEvent, token: token)
        }
    }

    private func processCodexAppServerEvent(_ event: HarnessProcessEvent, token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning, interactiveTurn.isInteractive else {
            return
        }
        switch event {
        case .output(let data):
            guard var driver = codexAppServerDriver else { return }
            let step = driver.consume(data, now: Date())
            startCodexTurnIfNeeded(driver: driver, token: token)
            let completionEvents = driver.drainCompletionEvents()
            codexAppServerDriver = driver
            let previousQuestions = engine.pendingQuestionBatches
            applyCodexStepEvents(step.events, token: token)
            syncQuestionCompletionSignals(previous: previousQuestions, token: token)
            feedCompletionEvents(completionEvents, token: token)
            sync()
            onChange?(engine.conversation)
            if !step.writes.isEmpty {
                writeCodexAppServerLines(step.writes, token: token)
            }
            if let terminal = step.terminal {
                handleCodexAppServerTerminal(
                    exitCode: nil,
                    failed: true,
                    error: nil,
                    driverTerminal: terminal,
                    token: token
                )
            }
        case .exited(let code):
            handleCodexAppServerTerminal(
                exitCode: code,
                failed: false,
                error: nil,
                driverTerminal: nil,
                token: token
            )
        case .missingSentinel:
            handleCodexAppServerTerminal(
                exitCode: nil,
                failed: true,
                error: nil,
                driverTerminal: nil,
                token: token
            )
        case .failed(let error):
            handleCodexAppServerTerminal(
                exitCode: nil,
                failed: true,
                error: error,
                driverTerminal: nil,
                token: token
            )
        }
    }

    private func applyCodexStepEvents(_ events: [HarnessStreamEvent], token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        for event in events {
            switch event {
            case .sessionStarted:
                sawInit = true
                engine.apply(event, now: Date())
            case .questionAsked:
                askedQuestion = true
                engine.apply(event, now: Date())
            default:
                engine.apply(event, now: Date())
            }
        }
    }

    private func writeCodexAppServerLines(_ lines: [Data], token: Int) {
        guard token == turnToken,
              !Task.isCancelled,
              engine.isRunning,
              interactiveTurn.isInteractive,
              !lines.isEmpty
        else {
            return
        }
        codexWriteQueue.append(contentsOf: lines)
        guard codexWriteTask == nil else { return }
        codexWriteTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.drainCodexWriteQueue(token: token)
        }
    }

    private func drainCodexWriteQueue(token: Int) async {
        defer {
            codexWriteTask = nil
        }
        while !codexWriteQueue.isEmpty {
            guard token == turnToken,
                  !Task.isCancelled,
                  engine.isRunning,
                  interactiveTurn.isInteractive
            else {
                codexWriteQueue.removeAll()
                return
            }
            let next = codexWriteQueue.removeFirst()
            guard let handle = interactiveHandle else {
                codexWriteQueue.removeAll()
                handleCodexAppServerTerminal(
                    exitCode: nil,
                    failed: true,
                    error: HarnessRunError.connectionClosed,
                    driverTerminal: nil,
                    token: token
                )
                return
            }
            do {
                try await handle.write(next)
            } catch let error as HarnessRunError {
                codexWriteQueue.removeAll()
                handleCodexAppServerTerminal(
                    exitCode: nil,
                    failed: true,
                    error: error,
                    driverTerminal: nil,
                    token: token
                )
                return
            } catch is CancellationError {
                codexWriteQueue.removeAll()
                handleCodexAppServerTerminal(
                    exitCode: nil,
                    failed: true,
                    error: HarnessRunError.cancelled,
                    driverTerminal: nil,
                    token: token
                )
                return
            } catch {
                codexWriteQueue.removeAll()
                handleCodexAppServerTerminal(
                    exitCode: nil,
                    failed: true,
                    error: HarnessRunError.connectionClosed,
                    driverTerminal: nil,
                    token: token
                )
                return
            }
        }
    }

    private func handleCodexAppServerTerminal(
        exitCode: Int?,
        failed: Bool,
        error: HarnessRunError?,
        driverTerminal: CodexAppServerTerminal?,
        token: Int
    ) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        let driverFailureReason: String?
        if case .failed(let reason)? = driverTerminal {
            driverFailureReason = reason
        } else {
            driverFailureReason = nil
        }
        let cancelled = error == .cancelled || driverFailureReason == "cancelled"
        let fallbackEligible = !cancelled && CodexAppServerFallback.shouldUseExec(
            sawTurnStarted: codexAppServerDriver?.sawTurnStarted ?? false,
            cancelled: error == .cancelled,
            askedQuestion: askedQuestion,
            alreadyFellBack: usedOneShotFallback
        )
        if case .completed? = driverTerminal {
            switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: false) {
            case .ignore:
                return
            default:
                break
            }
            closeInteractiveSession()
            finishTerminal(engine.finish(exitCode: 0, now: Date()), token: token)
            return
        }
        if cancelled {
            switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: false) {
            case .ignore:
                return
            default:
                break
            }
            feedCompletionFailure(.cancelled, token: token)
            closeInteractiveSession()
            finishTerminal(engine.cancel(now: Date()), token: token)
            return
        }
        switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: fallbackEligible) {
        case .ignore:
            return
        case .fallback:
            usedOneShotFallback = true
            closeInteractiveSession()
            let fallbackConnection = interactiveConnection
            let fallbackScript = interactiveFallbackScript
            let fallbackNonce = interactiveNonce ?? ""
            let fallbackPassword = interactivePassword
            engine = interactiveStartEngine ?? engine
            clearInteractiveTurnState()
            engine.apply(
                .notice(L(
                    HarnessQuestionCopy.questionsUnavailableES,
                    HarnessQuestionCopy.questionsUnavailableEN
                )),
                now: Date()
            )
            sync()
            onChange?(engine.conversation)
            if let fallbackConnection, let fallbackScript {
                runCodexOneShotFallback(
                    connection: fallbackConnection,
                    fallbackScript: fallbackScript,
                    nonce: fallbackNonce,
                    password: fallbackPassword,
                    token: token
                )
            } else {
                finishTerminal(engine.fail(.connectionClosed, now: Date()), token: token)
            }
        case .finalize:
            closeInteractiveSession()
            if let error {
                feedCompletionFailure(
                    error == .cancelled ? .cancelled : .failed(error.localizedDescription),
                    token: token
                )
                finishTerminal(engine.fail(HarnessChatFailure.from(error), now: Date()), token: token)
                return
            }
            feedCompletionFailure(.failed("terminal"), token: token)
            if driverFailureReason != nil {
                finishTerminal(engine.finish(exitCode: nil, now: Date()), token: token)
                return
            }
            if let exitCode {
                finishTerminal(engine.finish(exitCode: exitCode, now: Date()), token: token)
                return
            }
            if failed {
                finishTerminal(engine.fail(.missingSentinel, now: Date()), token: token)
                return
            }
            finishTerminal(engine.fail(.connectionClosed, now: Date()), token: token)
        }
    }

    private func runCodexOneShotFallback(
        connection: HarnessConnection,
        fallbackScript: String,
        nonce: String,
        password: String,
        token: Int
    ) {
        guard token == turnToken else { return }
        startCompletionTurn(
            turnKey: CompletionTurnKey.codexExec(
                conversationID: engine.conversation.id,
                nonce: nonce
            ),
            token: token
        )
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            let request = HarnessCommandRequest(
                profile: connection.sshProfile,
                script: fallbackScript,
                nonce: nonce,
                password: connection.isDemo ? "" : password,
                timeout: nil,
                streaming: true
            )
            let transport = transportProvider(connection)
            var decoder: HarnessStreamDecoderBox = .codex(CodexStreamDecoder())
            var exitCode: Int?
            do {
                for try await event in transport.run(request: request) {
                    if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                        return
                    }
                    switch event {
                    case .output(let data):
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.consume(data)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.sync()
                    case .exited(let code):
                        exitCode = code
                    case .missingSentinel:
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.finish(exitCode: nil)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                        return
                    }
                }
                if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                    return
                }
                guard let exitCode else {
                    self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                    return
                }
                let previousQuestions = self.engine.pendingQuestionBatches
                let events = decoder.finish(exitCode: exitCode)
                self.applyFallbackEvents(events, decoder: &decoder)
                self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                let didFinish = self.engine.finish(exitCode: exitCode, now: Date())
                self.finishTerminal(didFinish, token: token)
            } catch is CancellationError {
                return
            } catch let error as HarnessRunError {
                if Task.isCancelled || self.turnToken != token { return }
                if error == .cancelled {
                    self.finishTerminal(self.engine.cancel(now: Date()), token: token)
                } else {
                    self.finishTerminal(
                        self.engine.fail(HarnessChatFailure.from(error), now: Date()),
                        token: token
                    )
                }
            } catch {
                if Task.isCancelled || self.turnToken != token { return }
                self.finishTerminal(
                    self.engine.fail(.streamFailed(error.localizedDescription), now: Date()),
                    token: token
                )
            }
        }
    }

    private func runOpenCodeHeadlessFallback(
        connection: HarnessConnection,
        fallbackScript: String,
        nonce: String,
        password: String,
        token: Int
    ) {
        guard token == turnToken else { return }
        startCompletionTurn(
            turnKey: CompletionTurnKey.openCodeHarnessHeadless(
                conversationID: engine.conversation.id,
                nonce: nonce
            ),
            token: token
        )
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            let request = HarnessCommandRequest(
                profile: connection.sshProfile,
                script: fallbackScript,
                nonce: nonce,
                password: connection.isDemo ? "" : password,
                timeout: nil,
                streaming: true
            )
            let transport = transportProvider(connection)
            var decoder: HarnessStreamDecoderBox = .openCode(OpenCodeStreamDecoder())
            var exitCode: Int?
            do {
                for try await event in transport.run(request: request) {
                    if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                        return
                    }
                    switch event {
                    case .output(let data):
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.consume(data)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.sync()
                    case .exited(let code):
                        exitCode = code
                    case .missingSentinel:
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.finish(exitCode: nil)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                        return
                    }
                }
                if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                    return
                }
                guard let exitCode else {
                    self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                    return
                }
                let previousQuestions = self.engine.pendingQuestionBatches
                let events = decoder.finish(exitCode: exitCode)
                self.applyFallbackEvents(events, decoder: &decoder)
                self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                let didFinish = self.engine.finish(exitCode: exitCode, now: Date())
                self.finishTerminal(didFinish, token: token)
            } catch is CancellationError {
                return
            } catch let error as HarnessRunError {
                if Task.isCancelled || self.turnToken != token { return }
                if error == .cancelled {
                    self.finishTerminal(self.engine.cancel(now: Date()), token: token)
                } else {
                    self.finishTerminal(
                        self.engine.fail(HarnessChatFailure.from(error), now: Date()),
                        token: token
                    )
                }
            } catch {
                if Task.isCancelled || self.turnToken != token { return }
                self.finishTerminal(
                    self.engine.fail(.streamFailed(error.localizedDescription), now: Date()),
                    token: token
                )
            }
        }
    }

    private func processDeferredQuestionEvents(_ events: [HarnessProcessEvent], token: Int) {
        for event in events {
            if connection?.kind == .codex {
                processCodexAppServerEvent(event, token: token)
            } else if connection?.kind == .antigravity || connection?.kind == .openCode {
                processAntigravityACPEvent(event, token: token)
            } else {
                processInteractiveEvent(event, token: token)
            }
        }
    }

    private func handleInteractiveEvent(_ event: HarnessProcessEvent, token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        let accepted = interactiveTurn.receive(event)
        for acceptedEvent in accepted {
            processInteractiveEvent(acceptedEvent, token: token)
        }
    }

    private func processInteractiveEvent(_ event: HarnessProcessEvent, token: Int) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning, interactiveTurn.isInteractive else {
            return
        }
        switch event {
        case .output(let data):
            guard var decoder = interactiveDecoder else { return }
            let events = decoder.consume(data)
            let previousQuestions = engine.pendingQuestionBatches
            for streamEvent in events {
                switch streamEvent {
                case .sessionStarted:
                    sawInit = true
                    engine.apply(streamEvent, now: Date())
                case .questionAsked:
                    askedQuestion = true
                    engine.apply(streamEvent, now: Date())
                case .questionCancelled:
                    engine.apply(streamEvent, now: Date())
                default:
                    engine.apply(streamEvent, now: Date())
                }
            }
            syncQuestionCompletionSignals(previous: previousQuestions, token: token)
            let completionEvents = decoder.drainCompletionEvents()
            let writes = decoder.drainPendingControlWrites()
            interactiveDecoder = decoder
            feedCompletionEvents(completionEvents, token: token)
            sync()
            onChange?(engine.conversation)
            for response in writes {
                writeAutoDeny(response, token: token)
            }
        case .exited(let code):
            handleInteractiveTerminal(exitCode: code, failed: false, error: nil, token: token)
        case .missingSentinel:
            handleInteractiveTerminal(exitCode: nil, failed: true, error: nil, token: token)
        case .failed(let error):
            handleInteractiveTerminal(exitCode: nil, failed: true, error: error, token: token)
        }
    }

    private func handleInteractiveTerminal(
        exitCode: Int?,
        failed: Bool,
        error: HarnessRunError?,
        token: Int
    ) {
        guard token == turnToken, !Task.isCancelled, engine.isRunning else { return }
        let fallbackEligible = error != .cancelled
            && ClaudeInteractiveFallback.shouldUseOneShot(
                sawInit: sawInit,
                exitCode: exitCode,
                failed: failed,
                cancelled: false,
                askedQuestion: askedQuestion,
                alreadyFellBack: usedOneShotFallback
            )
        switch interactiveTurn.claimInteractiveTerminal(fallbackEligible: fallbackEligible) {
        case .ignore:
            return

        case .fallback:
            usedOneShotFallback = true
            closeInteractiveSession()
            var decoder = interactiveDecoder ?? .claude(ClaudeStreamDecoder())
            _ = decoder.drainPendingControlWrites()
            let fallbackConnection = interactiveConnection
            let fallbackScript = interactiveFallbackScript
            let fallbackNonce = interactiveNonce ?? ""
            let fallbackPassword = interactivePassword
            engine = interactiveStartEngine ?? engine
            clearInteractiveTurnState()
            engine.apply(
                .notice(L(
                    HarnessQuestionCopy.questionsUnavailableES,
                    HarnessQuestionCopy.questionsUnavailableEN
                )),
                now: Date()
            )
            sync()
            onChange?(engine.conversation)
            if let fallbackConnection, let fallbackScript {
                runOneShotFallback(
                    connection: fallbackConnection,
                    fallbackScript: fallbackScript,
                    nonce: fallbackNonce,
                    password: fallbackPassword,
                    token: token
                )
            } else {
                finishTerminal(engine.fail(.connectionClosed, now: Date()), token: token)
            }
            return

        case .finalize:
            closeInteractiveSession()
            let existingDecoder = interactiveDecoder
            clearInteractiveTurnState()
            if let error {
                feedCompletionFailure(
                    error == .cancelled ? .cancelled : .failed(error.localizedDescription),
                    token: token
                )
                if error == .cancelled {
                    finishTerminal(engine.cancel(now: Date()), token: token)
                } else {
                    finishTerminal(engine.fail(HarnessChatFailure.from(error), now: Date()), token: token)
                }
                return
            }
            if let exitCode {
                var decoder = existingDecoder ?? .claude(ClaudeStreamDecoder())
                let previousQuestions = engine.pendingQuestionBatches
                let events = decoder.finish(exitCode: exitCode)
                for event in events {
                    engine.apply(event, now: Date())
                }
                syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                let completionEvents = decoder.drainCompletionEvents()
                _ = decoder.drainPendingControlWrites()
                feedCompletionEvents(completionEvents, token: token)
                finishTerminal(engine.finish(exitCode: exitCode, now: Date()), token: token)
                return
            }
            feedCompletionFailure(.failed("missing-exit"), token: token)
            finishTerminal(engine.fail(.missingSentinel, now: Date()), token: token)
        }
    }

    private func runOneShotFallback(
        connection: HarnessConnection,
        fallbackScript: String,
        nonce: String,
        password: String,
        token: Int
    ) {
        guard token == turnToken else { return }
        if completionTurnKey == nil {
            startCompletionTurn(
                turnKey: CompletionTurnKey.claude(
                    conversationID: engine.conversation.id,
                    nonce: nonce
                ),
                token: token
            )
        }
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            guard let self else { return }
            let request = HarnessCommandRequest(
                profile: connection.sshProfile,
                script: fallbackScript,
                nonce: nonce,
                password: connection.isDemo ? "" : password,
                timeout: nil,
                streaming: true
            )
            let transport = transportProvider(connection)
            var decoder: HarnessStreamDecoderBox = .claude(ClaudeStreamDecoder())
            var exitCode: Int?
            do {
                for try await event in transport.run(request: request) {
                    if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                        return
                    }
                    switch event {
                    case .output(let data):
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.consume(data)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.sync()
                    case .exited(let code):
                        exitCode = code
                    case .missingSentinel:
                        let previousQuestions = self.engine.pendingQuestionBatches
                        let events = decoder.finish(exitCode: nil)
                        self.applyFallbackEvents(events, decoder: &decoder)
                        self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                        self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                        self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                        return
                    }
                }
                if Task.isCancelled || self.turnToken != token || !self.engine.isRunning {
                    return
                }
                guard let exitCode else {
                    self.finishTerminal(self.engine.fail(.missingSentinel, now: Date()), token: token)
                    return
                }
                let previousQuestions = self.engine.pendingQuestionBatches
                let events = decoder.finish(exitCode: exitCode)
                self.applyFallbackEvents(events, decoder: &decoder)
                self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)
                self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)
                let didFinish = self.engine.finish(exitCode: exitCode, now: Date())
                self.finishTerminal(didFinish, token: token)
            } catch is CancellationError {
                return
            } catch let error as HarnessRunError {
                if Task.isCancelled || self.turnToken != token { return }
                if error == .cancelled {
                    self.finishTerminal(self.engine.cancel(now: Date()), token: token)
                } else {
                    self.finishTerminal(
                        self.engine.fail(HarnessChatFailure.from(error), now: Date()),
                        token: token
                    )
                }
            } catch {
                if Task.isCancelled || self.turnToken != token { return }
                self.finishTerminal(
                    self.engine.fail(.streamFailed(error.localizedDescription), now: Date()),
                    token: token
                )
            }
        }
    }

    private func applyFallbackEvents(
        _ events: [HarnessStreamEvent],
        decoder: inout HarnessStreamDecoderBox
    ) {
        for event in events {
            if case .questionAsked = event { continue }
            if case .questionCancelled = event { continue }
            engine.apply(event, now: Date())
        }
        _ = decoder.drainPendingControlWrites()
    }

    private func writeAutoDeny(_ data: Data, token: Int) {
        guard token == turnToken, engine.isRunning else { return }
        guard let handle = interactiveHandle else {
            _ = engine.expirePendingQuestions(now: Date())
            closeInteractiveSession()
            finishTerminal(engine.fail(.connectionClosed, now: Date()), token: token)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await handle.write(data)
            } catch let error as HarnessRunError {
                guard token == self.turnToken, self.engine.isRunning else { return }
                _ = self.engine.expirePendingQuestions(now: Date())
                self.closeInteractiveSession()
                self.finishTerminal(
                    self.engine.fail(HarnessChatFailure.from(error), now: Date()),
                    token: token
                )
            } catch {
                guard token == self.turnToken, self.engine.isRunning else { return }
                _ = self.engine.expirePendingQuestions(now: Date())
                self.closeInteractiveSession()
                self.finishTerminal(self.engine.fail(.connectionClosed, now: Date()), token: token)
            }
        }
    }

    func submitQuestion(_ response: HarnessQuestionResponse) {
        guard engine.isRunning,
              !questionSubmissionInFlight,
              let batch = currentQuestion,
              batch.id == response.batchID
        else {
            return
        }
        let data: Data
        switch batch.source {
        case .claudeControlRequest:
            data = ClaudeQuestionCodec.encodeAllow(batch: batch, response: response)
        case .codexServerRequest:
            data = CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
        case .acpElicitation:
            data = ACPQuestionCodec.encodeResponse(batch: batch, response: response)
        }
        writeQuestionResponse(data: data, response: response)
    }

    func skipCurrentQuestion() {
        guard engine.isRunning, !questionSubmissionInFlight, let batch = currentQuestion else {
            return
        }
        let response = HarnessQuestionResponse(batchID: batch.id, answers: [], isDeclined: true)
        let data: Data
        switch batch.source {
        case .claudeControlRequest:
            data = ClaudeQuestionCodec.encodeDeny(batch: batch)
        case .codexServerRequest:
            data = CodexQuestionCodec.encodeSkip(batch: batch)
        case .acpElicitation:
            data = ACPQuestionCodec.encodeDecline(batch: batch)
        }
        writeQuestionResponse(data: data, response: response)
    }

    private func writeQuestionResponse(data: Data, response: HarnessQuestionResponse) {
        guard engine.isRunning,
              !questionSubmissionInFlight,
              let batch = currentQuestion,
              batch.id == response.batchID
        else {
            return
        }
        guard interactiveTurn.beginQuestionResponseWrite() else { return }
        guard let handle = interactiveHandle else {
            _ = interactiveTurn.endQuestionResponseWrite()
            _ = engine.expirePendingQuestions(now: Date())
            questionError = nil
            questionSubmissionInFlight = false
            finishTerminal(engine.fail(.connectionClosed, now: Date()), token: turnToken)
            return
        }
        questionSubmissionInFlight = true
        questionError = nil
        let token = turnToken
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await handle.write(data)
                guard token == self.turnToken else { return }
                _ = self.engine.settleCurrentQuestion(response: response, now: Date())
                if let key = self.completionTurnKey {
                    _ = self.applyCompletionSignal(
                        .questionSettled(turnKey: key, batchID: batch.id),
                        token: token
                    )
                }
                self.questionWriteAttempts.removeValue(forKey: batch.id)
                self.questionSubmissionInFlight = false
                self.questionError = nil
                self.sync()
                self.onChange?(self.engine.conversation)
                let deferred = self.interactiveTurn.endQuestionResponseWrite()
                self.processDeferredQuestionEvents(deferred, token: token)
            } catch {
                guard token == self.turnToken else { return }
                self.handleQuestionWriteFailure(batchID: batch.id, token: token)
            }
        }
    }

    private func handleQuestionWriteFailure(batchID: String, token: Int) {
        questionSubmissionInFlight = false
        let attempts = (questionWriteAttempts[batchID] ?? 0) + 1
        questionWriteAttempts[batchID] = attempts
        let deferred = interactiveTurn.endQuestionResponseWrite()
        if attempts < 2 {
            questionError = L(HarnessQuestionCopy.writeFailedES, HarnessQuestionCopy.writeFailedEN)
            sync()
            processDeferredQuestionEvents(deferred, token: token)
            return
        }
        let previousQuestions = engine.pendingQuestionBatches
        _ = engine.expirePendingQuestions(now: Date())
        syncQuestionCompletionSignals(previous: previousQuestions, token: token)
        questionError = nil
        closeInteractiveSession()
        let failure = HarnessChatFailure.streamFailed(
            L(HarnessQuestionCopy.sendFailedES, HarnessQuestionCopy.sendFailedEN)
        )
        finishTerminal(engine.fail(failure, now: Date()), token: token)
    }

    func stop() {
        guard engine.isRunning else { return }
        if let key = completionTurnKey {
            _ = completionGate.apply(.mainCancelled(turnKey: key))
        }
        turnToken += 1
        streamTask?.cancel()
        streamTask = nil
        var interrupt: Data?
        if var driver = codexAppServerDriver {
            interrupt = driver.interrupt()
            codexAppServerDriver = driver
        } else if var driver = acpDriver {
            interrupt = driver.cancel()
            acpDriver = driver
        }
        closeInteractiveSession(interrupt: interrupt)
        clearInteractiveTurnState()
        interactiveTurn.finishInteractiveTurn()
        if engine.cancel(now: Date()) {
            sync()
            onChange?(engine.conversation)
        }
        completionTurnKey = nil
        lastCompletionDecision = nil
        onTurnEnded?()
    }

    private func closeInteractiveSession(interrupt: Data? = nil) {
        let handle = interactiveHandle
        interactiveHandle = nil
        if let interrupt, let handle {
            Task { @MainActor in
                do {
                    try await handle.write(interrupt)
                } catch {
                    // Stop already finalized; still close the handle.
                }
                await handle.close()
            }
        } else {
            Task { @MainActor in
                _ = await handle?.close()
            }
        }
    }

    private func clearInteractiveTurnState() {
        interactiveDecoder = nil
        interactiveStartEngine = nil
        interactiveFallbackScript = nil
        interactiveNonce = nil
        interactivePassword = ""
        interactiveConnection = nil
        codexAppServerDriver = nil
        codexWriteQueue.removeAll()
        codexWriteTask?.cancel()
        codexWriteTask = nil
        acpDriver = nil
        acpWriteQueue.removeAll()
        acpWriteTask?.cancel()
        acpWriteTask = nil
        questionError = nil
        questionSubmissionInFlight = false
    }

    private func finishTerminal(_ didTerminal: Bool, token: Int) {
        guard turnToken == token, didTerminal else { return }
        closeInteractiveSession()
        clearInteractiveTurnState()
        interactiveTurn.finishInteractiveTurn()
        sync()
        onChange?(engine.conversation)
        completionTurnKey = nil
        onTurnEnded?()
    }

    private func sync() {
        conversation = engine.conversation
        isRunning = engine.isRunning
        streamingText = engine.streamingText
        questionBatches = engine.pendingQuestionBatches
        syncQuestionNotification()
        if !isRunning || questionBatches.isEmpty {
            questionError = nil
            questionSubmissionInFlight = false
        }
        if let engineFailure = engine.failure {
            failure = engineFailure
        } else if connection == nil {
            failure = .missingConnection
        } else {
            failure = nil
        }
    }

    /// Announces a question when one appears and withdraws the notice when it
    /// is answered, skipped, expired or the turn ends. The session only tells
    /// what changed; the notification itself belongs to the app.
    private func syncQuestionNotification() {
        let batch = engine.pendingQuestionBatches.first
        let current = batch?.id
        guard current != notifiedQuestionID else { return }
        notifiedQuestionID = current
        guard let batch, let first = batch.questions.first else {
            onQuestionCleared?()
            return
        }
        onQuestionNotification?(HarnessQuestionNotice(
            conversationID: engine.conversation.id,
            connectionID: engine.conversation.connectionID,
            title: engine.conversation.title,
            header: first.header,
            question: first.question
        ))
    }
}
