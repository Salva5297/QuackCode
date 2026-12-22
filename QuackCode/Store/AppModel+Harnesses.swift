import Foundation

struct HandoffRequest: Identifiable, Equatable {
    var id: UUID
    var source: HandoffSource
    var body: String
    var prompt: String?
}

extension AppModel {
    func beginHandoff(source: HandoffSource, body: String, prompt: String?) {
        handoffRequest = HandoffRequest(id: UUID(), source: source, body: body, prompt: prompt)
    }

    func handoffOptions(for source: HandoffSource) async -> [HandoffTargetOption] {
        var serverSummaries: [HandoffServerSummary] = []
        if let activeID = activeServerID {
            var sessions: [HandoffSessionSummary] = []
            if let client, let fetched = try? await client.sessions() {
                sessions = fetched
                    .filter { !$0.isTerminalHost && $0.parentID == nil }
                    .map { HandoffSessionSummary(id: $0.id, title: $0.title ?? "") }
            }
            serverSummaries.append(HandoffServerSummary(
                id: activeID,
                name: activeBookmark?.displayName ?? t("Servidor", "Server"),
                isActive: true,
                sessions: sessions
            ))
        }
        for bookmark in servers.filter { $0.id != activeServerID } {
            serverSummaries.append(HandoffServerSummary(
                id: bookmark.id,
                name: bookmark.displayName,
                isActive: false,
                sessions: []
            ))
        }

        let localInputs = localEndpoints.map { endpoint in
            HandoffLocalInput(
                endpoint: endpoint,
                models: localProbeOutcome(for: endpoint)?.models ?? [],
                conversations: localConversations.filter { $0.endpointID == endpoint.id }
            )
        }

        return HandoffTargetDirectory.options(HandoffTargetInputs(
            servers: serverSummaries,
            locals: localInputs,
            source: source
        ))
    }

    @discardableResult
    func deliverHandoff(
        envelope: HandoffEnvelope,
        rendered: String,
        to target: HandoffTarget,
        targetLabel: String
    ) async -> HandoffRecord {
        let steps = HandoffDeliveryPlanner.steps(
            envelope: envelope,
            rendered: rendered,
            target: target,
            activeServerID: activeServerID
        )
        for step in steps {
            switch step {
            case .openCodePrompt(let serverID, let sessionID, let text, let openAndFocus):
                guard let (client, _) = handoffClient(for: serverID) else {
                    return appendHandoffRecord(
                        envelope: envelope,
                        rendered: rendered,
                        targetLabel: targetLabel,
                        failure: .unreachable
                    )
                }
                do {
                    try await client.sendPrompt(sessionID: sessionID, text: text)
                    if openAndFocus {
                        await openSession(sessionID)
                        scheduleRefresh(sessionID: sessionID)
                    }
                    return appendHandoffRecord(
                        envelope: envelope,
                        rendered: rendered,
                        targetLabel: targetLabel,
                        failure: nil
                    )
                } catch {
                    return appendHandoffRecord(
                        envelope: envelope,
                        rendered: rendered,
                        targetLabel: targetLabel,
                        failure: HandoffFailureMapper.openCode(error)
                    )
                }

            case .openCodeNewSession(let serverID, let title, let text, let openAndFocus):
                guard let (client, bookmark) = handoffClient(for: serverID) else {
                    return appendHandoffRecord(
                        envelope: envelope,
                        rendered: rendered,
                        targetLabel: targetLabel,
                        failure: .unreachable
                    )
                }
                do {
                    let created = try await client.createSession(
                        title: title,
                        directory: bookmark.defaultDirectory,
                        agent: serverID == activeServerID ? lastAgentID : nil,
                        model: serverID == activeServerID ? lastModel : nil
                    )
                    try await client.sendPrompt(sessionID: created.id, text: text)
                    if openAndFocus {
                        openChat(created)
                        scheduleRefresh(sessionID: created.id)
                    }
                    return appendHandoffRecord(
                        envelope: envelope,
                        rendered: rendered,
                        targetLabel: targetLabel,
                        failure: nil
                    )
                } catch {
                    return appendHandoffRecord(
                        envelope: envelope,
                        rendered: rendered,
                        targetLabel: targetLabel,
                        failure: HandoffFailureMapper.openCode(error)
                    )
                }

            case .localAppend(let conversationID, let endpointID, let modelID, let text, let origin):
                let failure = deliverLocalHandoff(
                    envelope: envelope,
                    conversationID: conversationID,
                    endpointID: endpointID,
                    modelID: modelID,
                    text: text,
                    origin: origin
                )
                return appendHandoffRecord(
                    envelope: envelope,
                    rendered: rendered,
                    targetLabel: targetLabel,
                    failure: failure
                )
            }
        }

        return appendHandoffRecord(
            envelope: envelope,
            rendered: rendered,
            targetLabel: targetLabel,
            failure: .notFound
        )
    }

    private func handoffClient(for serverID: UUID) -> (OpenCodeClient, ServerBookmark)? {
        if serverID == activeServerID {
            guard let client, let bookmark = activeBookmark else { return nil }
            return (client, bookmark)
        }
        guard let bookmark = servers.first(where: { $0.id == serverID }),
              let client = OpenCodeClient(
                  settings: bookmark.connectionSettings,
                  password: Keychain.load(account: bookmark.keychainAccount)
              )
        else {
            return nil
        }
        return (client, bookmark)
    }

    private func deliverLocalHandoff(
        envelope: HandoffEnvelope,
        conversationID: UUID?,
        endpointID: UUID,
        modelID: String?,
        text: String,
        origin: LocalMessageOrigin
    ) -> HandoffFailureCode? {
        guard let endpoint = localEndpoints.first(where: { $0.id == endpointID }) else {
            return .localEndpointMissing
        }

        if let conversationID {
            guard let conversation = localConversations.first(where: {
                $0.id == conversationID && $0.endpointID == endpointID
            }) else {
                return .notFound
            }
            let outcome = localProbeOutcome(for: endpoint)
            if let outcome {
                guard let model = outcome.models.first(where: { $0.id == conversation.modelID }),
                      model.isChatCapable
                else {
                    return .localModelMissing
                }
            }
            guard let session = localChatModel(for: conversationID) else {
                return .notFound
            }
            if session.isGenerating { return .busy }
            openLocalChat(conversationID: conversationID, endpointID: endpointID)
            let started = session.receiveHandoff(text: text, origin: origin)
            if started { return nil }
            return HandoffFailureMapper.localReceive(
                endpointPresent: localEndpoints.contains(where: { $0.id == endpointID }),
                sessionFailure: session.failure,
                isGenerating: session.isGenerating
            )
        }

        guard let modelID else { return .localModelMissing }
        let outcome = localProbeOutcome(for: endpoint)
        guard let outcome,
              let model = outcome.models.first(where: { $0.id == modelID }),
              model.isChatCapable
        else {
            return .localModelMissing
        }

        let now = Date()
        let conversation = LocalConversation(
            id: UUID(),
            title: HandoffFormatter.sessionTitle(fromTitle: envelope.fromTitle),
            endpointID: endpoint.id,
            modelID: model.id,
            modelDisplayName: model.displayName,
            messages: [],
            createdAt: now,
            updatedAt: now
        )
        localConversations = LocalConversationStore.upsert(conversation, in: localConversations)
        LocalConversationStore.save(localConversations)
        openLocalChat(conversationID: conversation.id, endpointID: endpoint.id)
        guard let session = localChatModel(for: conversation.id) else {
            return .localModelMissing
        }
        let started = session.receiveHandoff(text: text, origin: origin)
        if started { return nil }
        return HandoffFailureMapper.localReceive(
            endpointPresent: localEndpoints.contains(where: { $0.id == endpoint.id }),
            sessionFailure: session.failure,
            isGenerating: session.isGenerating
        )
    }

    private func appendHandoffRecord(
        envelope: HandoffEnvelope,
        rendered: String,
        targetLabel: String,
        failure: HandoffFailureCode?
    ) -> HandoffRecord {
        let record = HandoffRecord(
            id: UUID(),
            createdAt: Date(),
            sourceLabel: envelope.fromLabel,
            targetLabel: targetLabel,
            reason: envelope.reason,
            status: failure == nil ? .delivered : .failed,
            failure: failure,
            truncated: envelope.truncated,
            characters: rendered.count
        )
        handoffs = HandoffLog.append(record, to: handoffs)
        HandoffLog.save(handoffs)
        return record
    }
}
