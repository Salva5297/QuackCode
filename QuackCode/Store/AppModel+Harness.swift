import Foundation

extension AppModel {
    func harnessPassword(for connection: HarnessConnection) -> String {
        if connection.isDemo {
            return ""
        }
        return Keychain.load(account: connection.keychainAccount)
    }

    func harnessTransport(for connection: HarnessConnection) -> any HarnessCommandTransport {
        if connection.isDemo {
            return DemoHarnessTransport(kind: connection.kind)
        }
        return SSHCommandRunner()
    }

    func harnessProcessTransport(for connection: HarnessConnection) -> any HarnessProcessTransport {
        if connection.isDemo {
            return DemoHarnessProcessTransport(kind: connection.kind)
        }
        return SSHCommandRunner()
    }

    func checkHarnessConnection(
        _ connection: HarnessConnection,
        password: String
    ) async -> Result<HarnessCheckResult, HarnessRunError> {
        if !connection.isDemo, password.isEmpty {
            return .failure(.missingPassword)
        }

        let nonce = CommandOutputFramer.makeNonce()
        let script = HarnessCommandBuilder.check(
            kind: connection.kind,
            command: connection.command,
            directory: connection.directory,
            nonce: nonce
        )
        let request = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce,
            password: connection.isDemo ? "" : password,
            timeout: HarnessCommandBuilder.checkTimeout
        )
        let transport = harnessTransport(for: connection)

        var output = Data()
        var exitCode: Int?
        do {
            for try await event in transport.run(request: request) {
                switch event {
                case .output(let data):
                    output.append(data)
                case .exited(let code):
                    exitCode = code
                case .missingSentinel:
                    harnessErrors[connection.id] = .missingSentinel
                    harnessCheckResults.removeValue(forKey: connection.id)
                    return .failure(.missingSentinel)
                }
            }
        } catch let error as HarnessRunError {
            harnessErrors[connection.id] = error
            harnessCheckResults.removeValue(forKey: connection.id)
            return .failure(error)
        } catch {
            harnessErrors[connection.id] = .unreachable
            harnessCheckResults.removeValue(forKey: connection.id)
            return .failure(.unreachable)
        }

        guard let exitCode else {
            harnessErrors[connection.id] = .missingSentinel
            harnessCheckResults.removeValue(forKey: connection.id)
            return .failure(.missingSentinel)
        }

        let result = HarnessCheckParser.parse(
            output: String(decoding: output, as: UTF8.self),
            exitCode: exitCode,
            kind: connection.kind
        )
        harnessCheckResults[connection.id] = result
        harnessErrors.removeValue(forKey: connection.id)
        return .success(result)
    }

    @discardableResult
    func addHarnessConnection(
        _ connection: HarnessConnection,
        password: String,
        check: HarnessCheckResult
    ) -> HarnessConnection? {
        guard connection.kind.isCLIKind,
              check.kind == connection.kind,
              check.failure == nil,
              check.succeeded,
              connection.isDemo || !password.isEmpty
        else {
            return nil
        }

        var saved = connection
        saved.lastChecked = Date()
        saved.lastVersion = check.version

        if saved.isDemo {
            Keychain.delete(account: saved.keychainAccount)
        } else {
            Keychain.save(password, account: saved.keychainAccount)
        }

        harnessConnections = HarnessConnectionStore.upsert(saved, in: harnessConnections)
        HarnessConnectionStore.save(harnessConnections)
        harnessCheckResults[saved.id] = check
        harnessErrors.removeValue(forKey: saved.id)
        return saved
    }

    func removeHarnessConnection(id: UUID) {
        guard let connection = harnessConnections.first(where: { $0.id == id }) else { return }
        Keychain.delete(account: connection.keychainAccount)
        harnessConnections = HarnessConnectionStore.remove(id: id, from: harnessConnections)
        HarnessConnectionStore.save(harnessConnections)
        harnessCheckResults.removeValue(forKey: id)
        harnessErrors.removeValue(forKey: id)

        let removedConversationIDs = harnessConversations.filter { $0.connectionID == id }.map(\.id)
        if !removedConversationIDs.isEmpty {
            for conversationID in removedConversationIDs {
                harnessChats[conversationID]?.stop()
                harnessChats.removeValue(forKey: conversationID)
                clearHarnessNotification(conversationID: conversationID)
            }
            let removedTabIDs = tabs.filter { item in
                if case .harness(let conversationID, _) = item.tab {
                    return removedConversationIDs.contains(conversationID)
                }
                return false
            }.map(\.id)
            tabs.removeAll { removedTabIDs.contains($0.id) }
            if let active = activeTabID, removedTabIDs.contains(active) {
                activeTabID = tabs.first?.id
                TurnNotifier.shared.setVisibleChat(
                    visibleNotificationKey(for: activeTab?.tab)
                )
            }
            if let split = splitTabID, removedTabIDs.contains(split) { splitTabID = nil }
            harnessConversations = HarnessConversationStore.removeAll(connectionID: id, from: harnessConversations)
            HarnessConversationStore.save(harnessConversations)
            persist()
        }
        harnessConfigItems.removeValue(forKey: id)
        harnessNativeSessions.removeValue(forKey: id)
        harnessDetailErrors.removeValue(forKey: id)
    }

    // MARK: - Conversations and chat

    @discardableResult
    func newHarnessConversation(connectionID: UUID) -> UUID? {
        guard let connection = harnessConnections.first(where: { $0.id == connectionID }),
              connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity || connection.kind == .openCode
        else {
            return nil
        }
        let now = Date()
        let conversation = HarnessConversation(
            connectionID: connectionID,
            kind: connection.kind,
            title: "",
            nativeSessionID: nil,
            messages: [],
            createdAt: now,
            updatedAt: now,
            lastFailure: nil
        )
        harnessConversations = HarnessConversationStore.upsert(conversation, in: harnessConversations)
        HarnessConversationStore.save(harnessConversations)
        openHarnessConversation(conversationID: conversation.id)
        return conversation.id
    }

    func openHarnessConversation(conversationID: UUID) {
        if let existing = tabs.first(where: { $0.tab.harnessConversationID == conversationID }) {
            activeSection = .work
            selectTab(existing.id)
            _ = harnessChatModel(for: conversationID)
            return
        }
        let stored = harnessConversations.first(where: { $0.id == conversationID })
        let live = harnessChats[conversationID]
        guard let conversation = stored ?? live?.conversation else { return }
        activeSection = .work
        addsTab(TabItem(tab: .harness(
            conversationID: conversationID,
            connectionID: conversation.connectionID
        )))
        _ = harnessChatModel(for: conversationID)
    }

    func updateHarnessConversation(_ conversation: HarnessConversation) {
        harnessConversations = HarnessConversationStore.upsert(conversation, in: harnessConversations)
        HarnessConversationStore.save(harnessConversations)
    }

    /// Deletes a harness conversation and its stored history on the device,
    /// closing any tab that shows it.
    func deleteHarnessConversation(conversationID: UUID) {
        if let session = harnessChats[conversationID] {
            session.stop()
            session.onChange = nil
            session.onTurnStarted = nil
            session.onTurnEnded = nil
            session.onCompletionNotification = nil
            session.onQuestionNotification = nil
            session.onQuestionCleared = nil
        }
        harnessChats.removeValue(forKey: conversationID)
        clearHarnessQuestionNotification(conversationID: conversationID)
        clearHarnessNotification(conversationID: conversationID)
        harnessConversations = HarnessConversationStore.remove(
            id: conversationID,
            from: harnessConversations
        )
        HarnessConversationStore.save(harnessConversations)
        let tabIDs = tabs.filter { $0.tab.harnessConversationID == conversationID }.map(\.id)
        for id in tabIDs {
            closeTab(id)
        }
        persist()
    }

    func harnessChatModel(for conversationID: UUID) -> HarnessChatSessionModel? {
        guard let conversation = harnessConversations.first(where: { $0.id == conversationID }) ?? harnessChats[conversationID]?.conversation else {
            return nil
        }
        let connection = harnessConnections.first { $0.id == conversation.connectionID }
        if let existing = harnessChats[conversationID] {
            // The tab body asks for its session while SwiftUI draws a view:
            // publishing its connection there warns ("Publishing changes from
            // within view updates is not allowed"). A change (or its removal)
            // is applied right after this update.
            if existing.connection != connection {
                Task { @MainActor [weak existing] in
                    existing?.updateConnection(connection)
                }
            }
            return existing
        }
        let session = HarnessChatSessionModel(
            conversation: conversation,
            connection: connection,
            transportProvider: { [weak self] connection in
                self?.harnessTransport(for: connection) ?? DemoHarnessTransport(kind: connection.kind)
            },
            processTransportProvider: { [weak self] connection in
                self?.harnessProcessTransport(for: connection) ?? DemoHarnessProcessTransport(kind: connection.kind)
            },
            passwordProvider: { [weak self] connection in
                self?.harnessPassword(for: connection) ?? ""
            },
            onChange: { [weak self] conversation in
                self?.updateHarnessConversation(conversation)
            }
        )
        session.onCompletionNotification = { [weak self] notice in
            self?.announceHarnessCompletion(notice)
        }
        session.onQuestionNotification = { [weak self] notice in
            self?.announceHarnessQuestion(notice)
        }
        session.onQuestionCleared = { [weak self] in
            self?.clearHarnessQuestionNotification(conversationID: conversationID)
        }
        session.onTurnStarted = { [weak self] in
            self?.clearHarnessNotification(conversationID: conversationID)
            self?.refreshTurnBackgroundTask()
        }
        session.onTurnEnded = { [weak self] in
            self?.refreshTurnBackgroundTask()
        }
        harnessChats[conversationID] = session
        return session
    }

    func harnessBoardInputs() -> [HarnessBoardInput] {
        var ids: [UUID] = []
        var seen = Set<UUID>()
        for id in harnessConversations.map(\.id) where seen.insert(id).inserted {
            ids.append(id)
        }
        for id in harnessChats.keys.sorted(by: { $0.uuidString < $1.uuidString }) where seen.insert(id).inserted {
            ids.append(id)
        }
        return ids.compactMap { id in
            let live = harnessChats[id]
            guard let conversation = live?.conversation ?? harnessConversations.first(where: { $0.id == id }) else { return nil }
            let connection = harnessConnections.first(where: { $0.id == conversation.connectionID })
            let connectionName = connection?.name ?? L("Conexión no disponible", "Connection unavailable")
            let liveFailure = live?.failure
            let hasStoredFailure = conversation.lastFailure != nil && conversation.lastFailure != "cancelled"
            let isFailed = connection == nil || (liveFailure != nil && liveFailure != .cancelled) || (liveFailure == nil && hasStoredFailure)
            let lastFailure: String?
            if connection == nil {
                lastFailure = HarnessChatFailure.missingConnection.message
            } else if let liveFailure, liveFailure != .cancelled {
                lastFailure = liveFailure.message
            } else if liveFailure == nil, hasStoredFailure {
                lastFailure = L("El último turno falló.", "The last turn failed.")
            } else {
                lastFailure = nil
            }
            return HarnessBoardInput(
                conversationID: conversation.id,
                connectionID: conversation.connectionID,
                connectionName: connectionName,
                kind: conversation.kind,
                title: conversation.title,
                isWorking: live?.isRunning ?? false,
                isFailed: isFailed,
                hasPendingQuestion: live?.hasPendingQuestion ?? false,
                pendingQuestionHeader: live?.currentQuestion?.questions.first?.header,
                lastFailure: lastFailure,
                lastMessageAt: conversation.messages.last?.timestamp,
                model: connection?.model,
                updatedAt: conversation.updatedAt
            )
        }
    }

    func announceHarnessCompletion(_ notice: CompletionNotificationNotice) {
        guard notice.decision.shouldNotify else { return }
        TurnNotifier.shared.announce(
            decision: notice.decision,
            title: notice.title,
            conversationID: notice.conversationID,
            connectionID: notice.connectionID
        )
    }

    func announceHarnessQuestion(_ notice: HarnessQuestionNotice) {
        TurnNotifier.shared.announceQuestion(notice)
    }

    func clearHarnessQuestionNotification(conversationID: UUID) {
        TurnNotifier.shared.clearQuestion(
            key: CompletionSource.harnessKey(conversationID: conversationID)
        )
    }

    func clearHarnessNotification(conversationID: UUID) {
        TurnNotifier.shared.clear(key: CompletionSource.harnessKey(conversationID: conversationID))
    }

    // MARK: - Claude discovery and native sessions

    private func runHarnessScript(for connection: HarnessConnection, script: String, nonce: String, timeout: TimeInterval?) async -> Result<(output: String, exitCode: Int), HarnessRunError> {
        let password = harnessPassword(for: connection)
        if !connection.isDemo && password.isEmpty {
            return .failure(.missingPassword)
        }
        let request = HarnessCommandRequest(
            profile: connection.sshProfile,
            script: script,
            nonce: nonce,
            password: connection.isDemo ? "" : password,
            timeout: timeout
        )
        let transport = harnessTransport(for: connection)
        var output = Data()
        var exitCode: Int?
        do {
            for try await event in transport.run(request: request) {
                switch event {
                case .output(let data):
                    output.append(data)
                case .exited(let code):
                    exitCode = code
                case .missingSentinel:
                    return .failure(.missingSentinel)
                }
            }
        } catch let error as HarnessRunError {
            return .failure(error)
        } catch {
            return .failure(.unreachable)
        }
        guard let exitCode else {
            return .failure(.missingSentinel)
        }
        return .success((String(decoding: output, as: UTF8.self), exitCode))
    }

    func refreshHarnessConfig(connectionID: UUID) async -> [HarnessConfigItem] {
        guard let connection = harnessConnections.first(where: { $0.id == connectionID }) else {
            return []
        }
        guard connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity || connection.kind == .openCode else {
            harnessDetailErrors[connectionID] = .unsupportedKind
            return []
        }
        let nonce = CommandOutputFramer.makeNonce()
        let script: String
        let timeout: TimeInterval
        if connection.kind == .claudeCode {
            script = ClaudeHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)
            timeout = ClaudeHarnessCommandBuilder.configTimeout
        } else if connection.kind == .codex {
            script = CodexHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)
            timeout = CodexHarnessCommandBuilder.configTimeout
        } else if connection.kind == .openCode {
            script = OpenCodeHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)
            timeout = OpenCodeHarnessCommandBuilder.configTimeout
        } else {
            script = AntigravityHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)
            timeout = AntigravityHarnessCommandBuilder.configTimeout
        }
        let result = await runHarnessScript(
            for: connection,
            script: script,
            nonce: nonce,
            timeout: timeout
        )
        switch result {
        case .failure(let error):
            harnessDetailErrors[connectionID] = error
            return []
        case .success(let run):
            guard run.exitCode == 0 else {
                harnessDetailErrors[connectionID] = .commandFailed(run.exitCode)
                return []
            }
            let output = run.output
            let items: [HarnessConfigItem]
            if connection.kind == .claudeCode {
                items = ClaudeConfigParser.inventory(output: output, nonce: nonce)
            } else if connection.kind == .codex {
                items = CodexConfigParser.inventory(output: output, nonce: nonce)
            } else if connection.kind == .openCode {
                items = OpenCodeConfigParser.inventory(output: output, nonce: nonce)
            } else {
                items = AntigravityConfigParser.inventory(output: output, nonce: nonce)
            }
            harnessConfigItems[connectionID] = items
            harnessDetailErrors.removeValue(forKey: connectionID)
            return items
        }
    }

    func refreshHarnessSessions(connectionID: UUID) async -> [HarnessSessionSummary] {
        guard let connection = harnessConnections.first(where: { $0.id == connectionID }) else {
            return []
        }
        guard connection.kind == .claudeCode || connection.kind == .codex else {
            harnessDetailErrors[connectionID] = .unsupportedKind
            return []
        }
        let nonce = CommandOutputFramer.makeNonce()
        let script: String
        let timeout: TimeInterval
        if connection.kind == .claudeCode {
            script = ClaudeHarnessCommandBuilder.sessions(nonce: nonce)
            timeout = ClaudeHarnessCommandBuilder.sessionsTimeout
        } else {
            script = CodexHarnessCommandBuilder.sessions(nonce: nonce)
            timeout = CodexHarnessCommandBuilder.sessionsTimeout
        }
        let result = await runHarnessScript(
            for: connection,
            script: script,
            nonce: nonce,
            timeout: timeout
        )
        switch result {
        case .failure(let error):
            harnessDetailErrors[connectionID] = error
            return []
        case .success(let run):
            guard run.exitCode == 0 else {
                harnessDetailErrors[connectionID] = .commandFailed(run.exitCode)
                return []
            }
            let output = run.output
            let filtered: [HarnessSessionSummary]
            if connection.kind == .claudeCode {
                let summaries = ClaudeSessionParser.parseSummaries(output: output, nonce: nonce)
                filtered = ClaudeSessionParser.filter(summaries, directory: connection.directory)
            } else {
                let summaries = CodexSessionParser.parseSummaries(output: output, nonce: nonce)
                filtered = CodexSessionParser.filter(summaries, directory: connection.directory)
            }
            harnessNativeSessions[connectionID] = filtered
            harnessDetailErrors.removeValue(forKey: connectionID)
            return filtered
        }
    }

    func readHarnessSession(connectionID: UUID, path: String) async -> HarnessTranscript? {
        guard let connection = harnessConnections.first(where: { $0.id == connectionID }) else {
            return nil
        }
        guard connection.kind == .claudeCode || connection.kind == .codex else {
            harnessDetailErrors[connectionID] = .unsupportedKind
            return nil
        }
        let nonce = CommandOutputFramer.makeNonce()
        let script: String
        let timeout: TimeInterval
        if connection.kind == .claudeCode {
            script = ClaudeHarnessCommandBuilder.readSession(path: path, nonce: nonce)
            timeout = ClaudeHarnessCommandBuilder.readTimeout
        } else {
            script = CodexHarnessCommandBuilder.readSession(path: path, nonce: nonce)
            timeout = CodexHarnessCommandBuilder.readTimeout
        }
        let result = await runHarnessScript(
            for: connection,
            script: script,
            nonce: nonce,
            timeout: timeout
        )
        switch result {
        case .failure(let error):
            harnessDetailErrors[connectionID] = error
            return nil
        case .success(let run):
            guard run.exitCode == 0 else {
                harnessDetailErrors[connectionID] = .commandFailed(run.exitCode)
                return nil
            }
            let output = run.output
            let transcript: HarnessTranscript
            if connection.kind == .claudeCode {
                transcript = ClaudeSessionParser.parseTranscript(content: output)
            } else {
                transcript = CodexSessionParser.parseTranscript(content: output)
            }
            harnessDetailErrors.removeValue(forKey: connectionID)
            return transcript
        }
    }

    func openNativeHarnessSession(connectionID: UUID, summary: HarnessSessionSummary) async -> UUID? {
        guard let connection = harnessConnections.first(where: { $0.id == connectionID }),
              connection.kind == .claudeCode || connection.kind == .codex
        else {
            return nil
        }
        if let existing = harnessConversations.first(where: {
            $0.connectionID == connectionID && $0.nativeSessionID == summary.id
        }) {
            openHarnessConversation(conversationID: existing.id)
            return existing.id
        }
        guard let path = summary.path, !path.isEmpty else { return nil }
        guard let transcript = await readHarnessSession(connectionID: connectionID, path: path) else {
            return nil
        }
        let now = Date()
        var messages = transcript.messages
        if transcript.truncated {
            let notice = L(
                "El historial de la sesión está truncado.",
                "The session history is truncated."
            )
            messages.append(HarnessMessage(
                role: .assistant,
                text: notice,
                kind: .notice(notice),
                timestamp: now
            ))
        }
        let conversation = HarnessConversation(
            connectionID: connectionID,
            kind: connection.kind,
            title: summary.title,
            nativeSessionID: summary.id,
            messages: messages,
            createdAt: now,
            updatedAt: summary.updatedAt ?? now,
            lastFailure: nil
        )
        harnessConversations = HarnessConversationStore.upsert(conversation, in: harnessConversations)
        HarnessConversationStore.save(harnessConversations)
        openHarnessConversation(conversationID: conversation.id)
        return conversation.id
    }
}
