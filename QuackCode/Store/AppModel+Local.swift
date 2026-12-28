import Foundation
import UIKit

extension AppModel {
    func localAPIKey(for endpoint: LocalEndpoint) -> String {
        Keychain.load(account: endpoint.keychainAccount)
    }

    func localClient(for endpoint: LocalEndpoint) -> LocalEndpointClient {
        // Local chat streams through a background session: the answer keeps
        // arriving while iOS has the app suspended, so the turn finishes and
        // posts its notification without the app open.
        LocalEndpointClient(
            endpoint: endpoint,
            apiKey: localAPIKey(for: endpoint),
            transport: LocalChatBackgroundTransport.shared
        )
    }

    private func localModel(for endpoint: LocalEndpoint, id: String) -> LocalModel? {
        if endpoint.isDemo {
            return DemoLocalFixtures.models().first { $0.id == id }
        }
        return localCatalogs[endpoint.id]?.models.first { $0.id == id }
    }

    func localProbeOutcome(for endpoint: LocalEndpoint) -> LocalProbeOutcome? {
        if endpoint.isDemo {
            return LocalProbeOutcome(
                kind: .openAICompatible,
                models: DemoLocalFixtures.models(),
                contextLengthOverride: nil
            )
        }
        return localCatalogs[endpoint.id]
    }

    func checkLocalEndpoint(
        baseURL: String,
        forcedKind: LocalRuntimeKind?,
        apiKey: String
    ) async -> LocalProbeResult {
        let normalized: String
        switch LocalEndpointURL.validate(baseURL) {
        case .success(let value):
            normalized = value
        case .failure(let error):
            return .failure(error)
        }

        let endpoint = LocalEndpoint(
            name: "",
            kind: forcedKind ?? .openAICompatible,
            baseURL: normalized
        )
        return await LocalEndpointClient(endpoint: endpoint, apiKey: apiKey)
            .check(forcedKind: forcedKind)
    }

    @discardableResult
    func addLocalEndpoint(
        name: String,
        baseURL: String,
        apiKey: String,
        outcome: LocalProbeOutcome
    ) -> LocalEndpoint? {
        let normalized: String
        switch LocalEndpointURL.validate(baseURL) {
        case .success(let value):
            normalized = value
        case .failure:
            return nil
        }

        let candidate = LocalEndpoint(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: outcome.kind,
            baseURL: normalized,
            isDemo: false,
            lastUsed: Date()
        )
        let (updated, id) = LocalEndpointStore.upsert(candidate, in: localEndpoints)
        guard let saved = updated.first(where: { $0.id == id }) else { return nil }

        if apiKey.isEmpty {
            Keychain.delete(account: saved.keychainAccount)
        } else {
            Keychain.save(apiKey, account: saved.keychainAccount)
        }

        localEndpoints = updated
        LocalEndpointStore.save(updated)
        localCatalogs[saved.id] = outcome
        localEndpointErrors.removeValue(forKey: saved.id)
        return saved
    }

    func removeLocalEndpoint(id: UUID) {
        guard let endpoint = localEndpoints.first(where: { $0.id == id }) else { return }
        if endpoint.isDemo {
            cleanupLocalDemo()
            return
        }

        Keychain.delete(account: endpoint.keychainAccount)
        let updated = LocalEndpointStore.remove(id: id, from: localEndpoints)
        localEndpoints = updated
        LocalEndpointStore.save(updated)
        localCatalogs.removeValue(forKey: id)
        localEndpointErrors.removeValue(forKey: id)
    }

    func refreshLocalEndpoint(id: UUID) async {
        guard let endpoint = localEndpoints.first(where: { $0.id == id }) else { return }

        if endpoint.isDemo {
            localCatalogs[id] = LocalProbeOutcome(
                kind: .openAICompatible,
                models: DemoLocalFixtures.models(),
                contextLengthOverride: nil
            )
            localEndpointErrors.removeValue(forKey: id)
            syncLocalChatModels(for: endpoint)
            return
        }

        let result = await LocalEndpointClient(
            endpoint: endpoint,
            apiKey: localAPIKey(for: endpoint)
        ).models()

        switch result {
        case .success(let outcome):
            localCatalogs[id] = outcome
            localEndpointErrors.removeValue(forKey: id)
            if let index = localEndpoints.firstIndex(where: { $0.id == id }) {
                localEndpoints[index].lastUsed = Date()
                LocalEndpointStore.save(localEndpoints)
                syncLocalChatModels(for: localEndpoints[index])
            }
        case .failure(let error):
            localEndpointErrors[id] = error
        }
    }

    func refreshLocalModels(endpointID: UUID) async {
        await refreshLocalEndpoint(id: endpointID)
    }

    private func syncLocalChatModels(for endpoint: LocalEndpoint) {
        for (_, session) in localChats where session.conversation.endpointID == endpoint.id {
            session.updateEndpoint(endpoint)
            session.updateModel(localModel(for: endpoint, id: session.conversation.modelID))
        }
    }

    func setOllamaModelLoaded(endpointID: UUID, modelID: String, loaded: Bool) async {
        guard let endpoint = localEndpoints.first(where: { $0.id == endpointID }),
              endpoint.kind == .ollama
        else {
            return
        }

        let client = LocalEndpointClient(
            endpoint: endpoint,
            apiKey: localAPIKey(for: endpoint)
        )
        if await client.setOllamaLoaded(loaded, modelID: modelID) {
            await refreshLocalEndpoint(id: endpointID)
        }
    }

    func fetchLocalModelDetails(endpointID: UUID, modelID: String) async -> LocalModelDetails? {
        guard let endpoint = localEndpoints.first(where: { $0.id == endpointID }),
              endpoint.kind == .ollama
        else {
            return nil
        }
        return await LocalEndpointClient(
            endpoint: endpoint,
            apiKey: localAPIKey(for: endpoint)
        ).details(for: modelID)
    }

    // MARK: - Local chat

    func isLocalChatActive(conversationID: UUID) -> Bool {
        guard UIApplication.shared.applicationState == .active else { return false }
        guard let active = activeTab, case .localChat(let activeID, _) = active.tab else {
            return false
        }
        return activeID == conversationID
    }

    @discardableResult
    func newLocalChat(endpointID: UUID? = nil, modelID: String? = nil) -> UUID? {
        let now = Date()

        if endpointID == nil, modelID == nil,
           localEndpoints.count == 1,
           let only = localEndpoints.first, only.isDemo,
           localConversations.contains(where: { $0.id == DemoLocalFixtures.sampleConversationID })
        {
            openLocalChat(conversationID: DemoLocalFixtures.sampleConversationID, endpointID: only.id)
            return DemoLocalFixtures.sampleConversationID
        }

        var chosenEndpoint: LocalEndpoint?
        var chosenModelID = modelID

        if let endpointID {
            chosenEndpoint = localEndpoints.first { $0.id == endpointID }
        } else if let last = lastLocalSelection,
                  let endpoint = localEndpoints.first(where: { $0.id == last.endpointID }) {
            chosenEndpoint = endpoint
            if chosenModelID == nil { chosenModelID = last.modelID }
        } else if let demo = localEndpoints.first(where: { $0.isDemo }) {
            chosenEndpoint = demo
            if chosenModelID == nil { chosenModelID = DemoLocalFixtures.modelID }
        } else if let first = localEndpoints.first {
            chosenEndpoint = first
        }

        guard let endpoint = chosenEndpoint else { return nil }
        let catalogue = localProbeOutcome(for: endpoint)

        var selectedID = chosenModelID
        if let catalogue, let currentID = selectedID,
           !catalogue.models.contains(where: { $0.id == currentID })
        {
            selectedID = nil
        }
        if selectedID == nil || selectedID?.isEmpty == true {
            selectedID = catalogue?.models.first(where: { $0.isChatCapable })?.id
        }
        if selectedID == nil, endpoint.isDemo {
            selectedID = DemoLocalFixtures.modelID
        }
        guard let modelID = selectedID, !modelID.isEmpty else { return nil }

        let model = catalogue?.models.first { $0.id == modelID }
            ?? (endpoint.isDemo ? DemoLocalFixtures.models().first { $0.id == modelID } : nil)
        let conversation = LocalConversation(
            title: "",
            endpointID: endpoint.id,
            modelID: modelID,
            modelDisplayName: model?.displayName,
            createdAt: now,
            updatedAt: now
        )
        localConversations = LocalConversationStore.upsert(conversation, in: localConversations)
        LocalConversationStore.save(localConversations)
        lastLocalSelection = LocalSelection(endpointID: endpoint.id, modelID: modelID)
        if let selection = lastLocalSelection {
            LocalSelectionStore.save(selection)
        }
        openLocalChat(conversationID: conversation.id, endpointID: endpoint.id)
        return conversation.id
    }

    func openLocalChat(conversationID: UUID, endpointID: UUID) {
        guard let conversation = localConversations.first(where: { $0.id == conversationID }) else {
            return
        }
        // Un aviso o la hoja de servidores locales puede abrir el chat desde
        // otra sección: la pestaña tiene que quedar a la vista, no solo activa.
        activeSection = .work
        let resolvedEndpointID = localEndpoints.contains(where: { $0.id == endpointID })
            ? endpointID
            : conversation.endpointID
        if let existing = tabs.first(where: { $0.tab.localChatConversationID == conversationID }) {
            selectTab(existing.id)
        } else {
            let item = TabItem(tab: .localChat(
                conversationID: conversationID,
                endpointID: resolvedEndpointID
            ))
            addsTab(item)
        }
        _ = localChatModel(for: conversationID)
        Task { [weak self] in
            await self?.refreshLocalModels(endpointID: resolvedEndpointID)
        }
    }

    func localChatModel(for conversationID: UUID) -> LocalChatSessionModel? {
        guard let conversation = localConversations.first(where: { $0.id == conversationID }) else {
            return nil
        }
        let endpoint = localEndpoints.first { $0.id == conversation.endpointID }
        let model = endpoint.flatMap { localModel(for: $0, id: conversation.modelID) }

        if let existing = localChats[conversationID] {
            // The tab body asks for its session while SwiftUI draws a view:
            // publishing its endpoint or model there warns ("Publishing changes
            // from within view updates is not allowed"). A real change is
            // applied right after this update, and nothing is published when
            // the session already has them.
            if existing.endpoint != endpoint || existing.model != model {
                Task { @MainActor [weak existing] in
                    existing?.updateEndpoint(endpoint)
                    existing?.updateModel(model)
                }
            }
            return existing
        }

        let session = LocalChatSessionModel(
            conversation: conversation,
            endpoint: endpoint,
            model: model,
            catalogueProvider: { [weak self] endpoint in
                self?.localProbeOutcome(for: endpoint)
            },
            clientProvider: { [weak self] endpoint in
                self?.localClient(for: endpoint) ?? LocalEndpointClient(endpoint: endpoint)
            },
            isActive: { [weak self] in
                self?.isLocalChatActive(conversationID: conversationID) ?? false
            }
        )
        session.onChange = { [weak self] conversation in
            guard let self else { return }
            self.localConversations = LocalConversationStore.upsert(conversation, in: self.localConversations)
            LocalConversationStore.save(self.localConversations)
        }
        session.onTurnEnd = { [weak self] end in
            self?.recordLocalTurnEnd(end)
            self?.scheduleLocalRelays(end)
            self?.refreshTurnBackgroundTask()
        }
        session.onTurnStarted = { [weak self] in
            self?.clearLocalNotification(conversationID: conversationID)
            self?.refreshTurnBackgroundTask()
        }
        session.onCompletionNotification = { [weak self] notice in
            self?.announceLocalCompletion(notice)
        }
        localChats[conversationID] = session

        if let endpoint {
            Task { [weak self] in
                await self?.refreshLocalModels(endpointID: endpoint.id)
            }
        }
        return session
    }

    func announceLocalCompletion(_ notice: CompletionNotificationNotice) {
        guard notice.decision.shouldNotify else { return }
        TurnNotifier.shared.announce(
            decision: notice.decision,
            title: notice.title,
            conversationID: notice.conversationID,
            connectionID: nil
        )
    }

    func clearLocalNotification(conversationID: UUID) {
        TurnNotifier.shared.clear(
            key: CompletionSource.localModelKey(conversationID: conversationID)
        )
    }

    private func recordLocalTurnEnd(_ end: LocalTurnEnd) {
        guard let conversation = localConversations.first(where: { $0.id == end.conversationID }),
              let endpoint = localEndpoints.first(where: { $0.id == conversation.endpointID }),
              let record = LocalRunLog.record(
                  metrics: end.metrics,
                  conversation: conversation,
                  endpoint: endpoint,
                  modelDisplayName: conversation.modelDisplayName
              )
        else {
            return
        }
        localRuns = LocalRunLog.append(record, to: localRuns)
        LocalRunLog.save(localRuns)
    }

    func markLocalChatRead(_ conversationID: UUID) {
        localChats[conversationID]?.markRead()
    }

    func sendLocalPrompt(conversationID: UUID) {
        localChatModel(for: conversationID)?.send()
    }

    func stopLocalChat(conversationID: UUID) {
        localChats[conversationID]?.stop()
    }

    /// Deletes a local conversation and its stored history on the device,
    /// closing any tab that shows it.
    func deleteLocalConversation(conversationID: UUID) {
        if let session = localChats[conversationID] {
            session.stop()
            session.onChange = nil
            session.onTurnEnd = nil
            session.onTurnStarted = nil
            session.onCompletionNotification = nil
        }
        localChats.removeValue(forKey: conversationID)
        clearLocalNotification(conversationID: conversationID)
        localConversations = LocalConversationStore.remove(
            id: conversationID,
            from: localConversations
        )
        LocalConversationStore.save(localConversations)
        let tabIDs = tabs.filter { $0.tab.localChatConversationID == conversationID }.map(\.id)
        for id in tabIDs {
            closeTab(id)
        }
        persist()
    }

    func selectLocalModel(conversationID: UUID, endpointID: UUID, modelID: String) {
        guard let index = localConversations.firstIndex(where: { $0.id == conversationID }) else {
            return
        }
        let endpoint = localEndpoints.first { $0.id == endpointID }
        let model = endpoint.flatMap { localModel(for: $0, id: modelID) }
        localConversations[index].endpointID = endpointID
        localConversations[index].modelID = modelID
        localConversations[index].modelDisplayName = model?.displayName
        localConversations[index].updatedAt = Date()
        LocalConversationStore.save(localConversations)

        if let session = localChats[conversationID] {
            session.updateEndpoint(endpoint)
            session.updateModel(model)
            session.setModel(id: modelID, displayName: model?.displayName)
        }
        lastLocalSelection = LocalSelection(endpointID: endpointID, modelID: modelID)
        if let selection = lastLocalSelection {
            LocalSelectionStore.save(selection)
        }
        if let tabIndex = tabs.firstIndex(where: { $0.tab.localChatConversationID == conversationID }) {
            tabs[tabIndex].tab = .localChat(conversationID: conversationID, endpointID: endpointID)
            persist()
        }
    }

    // MARK: - Built-in local demo

    func installLocalDemo(baseURL: String) {
        var endpoints = localEndpoints
        var conversations = localConversations
        LocalDemo.install(baseURL: baseURL, endpoints: &endpoints, conversations: &conversations)
        localEndpoints = endpoints
        localConversations = conversations
        LocalEndpointStore.save(localEndpoints)
        LocalConversationStore.save(localConversations)

        localCatalogs[DemoLocalFixtures.demoEndpointID] = LocalProbeOutcome(
            kind: .openAICompatible,
            models: DemoLocalFixtures.models(),
            contextLengthOverride: nil
        )
        localEndpointErrors.removeValue(forKey: DemoLocalFixtures.demoEndpointID)

        guard let demoEndpoint = localEndpoints.first(where: { $0.id == DemoLocalFixtures.demoEndpointID }) else {
            return
        }
        for (_, session) in localChats
        where session.conversation.endpointID == DemoLocalFixtures.demoEndpointID {
            session.updateEndpoint(demoEndpoint)
            session.updateModel(DemoLocalFixtures.models().first { $0.id == session.conversation.modelID })
        }
    }

    func cleanupLocalDemo() {
        for conversation in localConversations
        where conversation.endpointID == DemoLocalFixtures.demoEndpointID
            || conversation.id == DemoLocalFixtures.sampleConversationID {
            clearLocalNotification(conversationID: conversation.id)
        }
        var endpoints = localEndpoints
        var conversations = localConversations
        LocalDemo.cleanup(endpoints: &endpoints, conversations: &conversations)
        localEndpoints = endpoints
        localConversations = conversations
        LocalEndpointStore.save(localEndpoints)
        LocalConversationStore.save(localConversations)
        localCatalogs.removeValue(forKey: DemoLocalFixtures.demoEndpointID)
        localEndpointErrors.removeValue(forKey: DemoLocalFixtures.demoEndpointID)

        let demoIDs = Set(localChats.compactMap { id, session -> UUID? in
            session.conversation.endpointID == DemoLocalFixtures.demoEndpointID
                || id == DemoLocalFixtures.sampleConversationID ? id : nil
        })
        for id in demoIDs {
            localChats.removeValue(forKey: id)
        }

        let removedTabs = tabs.filter { item in
            if case .localChat(let conversationID, let endpointID) = item.tab {
                return endpointID == DemoLocalFixtures.demoEndpointID
                    || conversationID == DemoLocalFixtures.sampleConversationID
            }
            return false
        }.map(\.id)
        guard !removedTabs.isEmpty else { return }
        tabs.removeAll { removedTabs.contains($0.id) }
        if let active = activeTabID, removedTabs.contains(active) {
            activeTabID = tabs.first?.id
        }
        if let split = splitTabID, removedTabs.contains(split) {
            splitTabID = nil
        }
        persist()
    }

    // MARK: - Harness board

    /// Removes a local-model or harness conversation listed on the board.
    /// OpenCode sessions belong to the server and are left untouched.
    func deleteHarnessBoardItem(_ item: HarnessBoardItem) {
        switch item.target {
        case .localChat(let conversationID, _):
            deleteLocalConversation(conversationID: conversationID)
        case .harness(let conversationID, _):
            deleteHarnessConversation(conversationID: conversationID)
        case .openCode:
            break
        }
    }

    func openHarness(_ target: HarnessTarget) {
        switch target {
        case .openCode(let sessionID):
            if let existing = tabs.first(where: { $0.tab.chatSessionID == sessionID }) {
                activeSection = .work
                selectTab(existing.id)
            } else {
                Task { [weak self] in
                    await self?.openSession(sessionID)
                }
            }
        case .localChat(let conversationID, let endpointID):
            let endpointExists = localEndpoints.contains(where: { $0.id == endpointID })
            let conversationExists = localConversations.contains(where: { $0.id == conversationID })
                || localChats[conversationID] != nil
            guard endpointExists || conversationExists else { return }
            openLocalChat(conversationID: conversationID, endpointID: endpointID)
        case .harness(let conversationID, _):
            openHarnessConversation(conversationID: conversationID)
        }
    }

    func harnessBoardItems() -> [HarnessBoardItem] {
        var openCode: [OpenCodeBoardInput] = []
        if activeServerID != nil {
            let serverName = activeBookmark?.displayName ?? settings.normalizedBaseURL?.absoluteString ?? settings.baseURL
            var ordered: [(String, TabItem?)] = []
            var seen: Set<String> = []
            for item in tabs {
                if case .chat(let sessionID) = item.tab, seen.insert(sessionID).inserted {
                    ordered.append((sessionID, item))
                }
            }
            for sessionID in chats.keys where seen.insert(sessionID).inserted {
                ordered.append((sessionID, nil))
            }
            for (sessionID, tab) in ordered {
                let chat = chats[sessionID]
                let title: String
                if let chat {
                    title = visibleTitle(for: chat)
                } else if let tab {
                    title = self.title(for: tab)
                } else {
                    title = ""
                }
                let isFailed: Bool
                if let status = chat?.status, case .failed = status {
                    isFailed = true
                } else {
                    isFailed = false
                }
                openCode.append(OpenCodeBoardInput(
                    serverID: activeServerID,
                    serverName: serverName,
                    sessionID: sessionID,
                    title: title,
                    isRunning: chat?.status.isRunning ?? false,
                    hasPendingPermission: !(chat?.permissions.isEmpty ?? true) || (chat?.status.isAwaitingPermission ?? false),
                    pendingAction: chat?.permissions.first?.action,
                    isFailed: isFailed,
                    unread: tab.map { unread(for: $0) } ?? chat?.unreadCount ?? 0,
                    modelName: chat?.model?.id,
                    updatedAt: chat?.messages.last?.timestamp
                ))
            }
        }

        var localIDs = localConversations.map(\.id)
        var seenLocal = Set(localIDs)
        for id in localChats.keys where seenLocal.insert(id).inserted {
            localIDs.append(id)
        }
        let local: [LocalBoardInput] = localIDs.compactMap { id in
            let live = localChats[id]
            let stored = localConversations.first(where: { $0.id == id })
            guard let conversation = live?.conversation ?? stored else { return nil }
            let endpoint = localEndpoints.first(where: { $0.id == conversation.endpointID })
            let lastAssistant = conversation.messages.last(where: { $0.role == .assistant })
            let isFailed = endpoint == nil || live?.failure != nil || lastAssistant?.failure != nil
            return LocalBoardInput(
                conversationID: conversation.id,
                endpointID: conversation.endpointID,
                endpointName: endpoint?.displayName ?? L("Servidor no guardado", "Server not saved"),
                runtimeKind: endpoint?.kind ?? .openAICompatible,
                title: conversation.title,
                modelDisplayName: conversation.modelDisplayName,
                isGenerating: live?.isGenerating ?? false,
                isFailed: isFailed,
                unread: live?.unreadCount ?? 0,
                lastRate: lastAssistant?.metrics?.generationTokensPerSecond,
                updatedAt: conversation.updatedAt
            )
        }
        let harness = harnessBoardInputs()
        return HarnessBoardBuilder.items(openCode: openCode, local: local, harness: harness)
    }
}
