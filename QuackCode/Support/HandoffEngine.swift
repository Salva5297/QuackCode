import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum HandoffFormatter {
    static let maxBodyCharacters = 12_000
    static let maxPromptCharacters = 4_000

    static func makeEnvelope(
        source: HandoffSource,
        body: String,
        prompt: String?,
        includePrompt: Bool,
        reason: HandoffReason,
        now: Date
    ) -> HandoffEnvelope {
        let trimmedTitle = source.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var truncated = false

        var envelopeBody = escapeMarkers(body)
        if envelopeBody.count > maxBodyCharacters {
            envelopeBody = String(envelopeBody.prefix(maxBodyCharacters)) + "\n… [truncated]"
            truncated = true
        }

        var envelopePrompt: String?
        if includePrompt, let prompt {
            let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                var escaped = escapeMarkers(prompt)
                if escaped.count > maxPromptCharacters {
                    escaped = String(escaped.prefix(maxPromptCharacters)) + "\n… [truncated]"
                    truncated = true
                }
                envelopePrompt = escaped
            }
        }

        return HandoffEnvelope(
            id: UUID(),
            createdAt: now,
            reason: reason,
            hop: source.hop + 1,
            fromLabel: source.label,
            fromTitle: trimmedTitle,
            prompt: envelopePrompt,
            body: envelopeBody,
            truncated: truncated
        )
    }

    static func render(_ envelope: HandoffEnvelope) -> String {
        let title = envelope.fromTitle.isEmpty ? "-" : envelope.fromTitle
        var lines = [
            "[handoff]",
            "from: \(envelope.fromLabel)",
            "title: \(title)",
            "reason: \(envelope.reason.rawValue)",
            "hop: \(envelope.hop)",
            "truncated: \(envelope.truncated ? "yes" : "no")",
            ""
        ]
        if let prompt = envelope.prompt {
            lines.append("## Prompt")
            lines.append(prompt)
            lines.append("")
        }
        lines.append("## Message")
        lines.append(envelope.body)
        lines.append("[/handoff]")
        return lines.joined(separator: "\n")
    }

    static func parse(_ text: String) -> HandoffEnvelopeMeta? {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard let firstIndex = lines.firstIndex(where: { !trimmed($0).isEmpty }),
              let lastIndex = lines.lastIndex(where: { !trimmed($0).isEmpty }),
              firstIndex < lastIndex,
              trimmed(lines[firstIndex]) == "[handoff]",
              trimmed(lines[lastIndex]) == "[/handoff]"
        else {
            return nil
        }

        var seen: Set<String> = []
        var from: String?
        var title: String?
        var reason: HandoffReason?
        var hop: Int?
        var truncatedValue: Bool?

        var sawHeaderEnd = false
        var index = firstIndex + 1
        while index < lastIndex {
            let line = trimmed(lines[index])
            if line.isEmpty {
                sawHeaderEnd = true
                break
            }
            index += 1
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = trimmed(String(line[..<colon]))
            let value = trimmed(String(line[line.index(after: colon)...]))
            switch key {
            case "from":
                guard seen.insert(key).inserted, !value.isEmpty else { return nil }
                from = value
            case "title":
                guard seen.insert(key).inserted else { return nil }
                if value == "-" {
                    title = ""
                } else if value.isEmpty {
                    return nil
                } else {
                    title = value
                }
            case "reason":
                guard seen.insert(key).inserted else { return nil }
                guard let parsed = HandoffReason(rawValue: value) else { return nil }
                reason = parsed
            case "hop":
                guard seen.insert(key).inserted else { return nil }
                guard let parsed = Int(value), parsed >= 0 else { return nil }
                hop = parsed
            case "truncated":
                guard seen.insert(key).inserted else { return nil }
                if value == "yes" {
                    truncatedValue = true
                } else if value == "no" {
                    truncatedValue = false
                } else {
                    return nil
                }
            default:
                continue
            }
        }

        guard sawHeaderEnd,
              let from,
              let title,
              let reason,
              let hop,
              let truncatedValue
        else {
            return nil
        }
        return HandoffEnvelopeMeta(
            from: from,
            title: title,
            reason: reason,
            hop: hop,
            truncated: truncatedValue
        )
    }

    static func containsEnvelope(_ text: String) -> Bool {
        parse(text) != nil
    }

    static func sessionTitle(fromTitle title: String) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return "Handoff" }
        return String("Handoff: \(trimmedTitle)".prefix(60))
    }

    static func sessionTitle(from source: HandoffSource) -> String {
        sessionTitle(fromTitle: source.title)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func escapeMarkers(_ text: String) -> String {
        text
            .replacingOccurrences(of: "[handoff]", with: "[ handoff ]", options: .caseInsensitive)
            .replacingOccurrences(of: "[/handoff]", with: "[ /handoff ]", options: .caseInsensitive)
    }
}

enum HandoffComposer {
    static func prompt(before messageID: String, in messages: [ChatMessage]) -> String? {
        guard let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].role == .assistant
        else {
            return nil
        }
        var cursor = index - 1
        while cursor >= 0 {
            let message = messages[cursor]
            if message.role == .user,
               !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                return message.text
            }
            cursor -= 1
        }
        return nil
    }

    static func prompt(before messageID: UUID, in messages: [LocalMessage]) -> String? {
        guard let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].role == .assistant
        else {
            return nil
        }
        var cursor = index - 1
        while cursor >= 0 {
            let message = messages[cursor]
            if message.role == .user,
               !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                return message.text
            }
            cursor -= 1
        }
        return nil
    }
}

enum HandoffTargetDirectory {
    static func options(_ inputs: HandoffTargetInputs) -> [HandoffTargetOption] {
        var result: [HandoffTargetOption] = []
        let sourceNote = L("origen", "source")

        for server in inputs.servers {
            let groupTitle = HarnessBoardBuilder.openCodeLabel(serverName: server.name)
            for session in server.sessions {
                let trimmed = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = trimmed.isEmpty ? L("Sesión sin título", "Untitled session") : session.title
                let isSource = inputs.source.kind == .openCode
                    && inputs.source.serverID == server.id
                    && inputs.source.sessionID == session.id
                result.append(HandoffTargetOption(
                    id: "opencode-session:\(server.id.uuidString):\(session.id)",
                    groupTitle: groupTitle,
                    title: title,
                    subtitle: server.name,
                    target: .openCodeSession(
                        serverID: server.id,
                        sessionID: session.id,
                        label: "\(server.name) · \(title)"
                    ),
                    isEnabled: !isSource,
                    disabledNote: isSource ? sourceNote : nil,
                    symbolName: "bubble.left.and.text.bubble.right"
                ))
            }

            let newTitle = server.isActive
                ? L("Nueva sesión", "New session")
                : L("Nueva sesión en \(server.name)", "New session on \(server.name)")
            result.append(HandoffTargetOption(
                id: "opencode-new:\(server.id.uuidString)",
                groupTitle: groupTitle,
                title: newTitle,
                subtitle: nil,
                target: .openCodeNewSession(
                    serverID: server.id,
                    label: "\(server.name) · \(L("Nueva sesión", "New session"))"
                ),
                isEnabled: true,
                disabledNote: nil,
                symbolName: "plus"
            ))
        }

        for local in inputs.locals {
            let endpoint = local.endpoint
            let groupTitle = HarnessBoardBuilder.localLabel(
                endpointName: endpoint.displayName,
                kind: endpoint.kind
            )
            for model in local.models where model.isChatCapable {
                result.append(HandoffTargetOption(
                    id: "local-model:\(endpoint.id.uuidString):\(model.id)",
                    groupTitle: groupTitle,
                    title: L(
                        "Nueva conversación con \(model.displayName)",
                        "New conversation with \(model.displayName)"
                    ),
                    subtitle: LocalFormat.modelSummary(model),
                    target: .localNewConversation(
                        endpointID: endpoint.id,
                        modelID: model.id,
                        label: "\(endpoint.displayName) · \(model.displayName)"
                    ),
                    isEnabled: true,
                    disabledNote: nil,
                    symbolName: "cpu"
                ))
            }

            for conversation in local.conversations {
                let modelName = conversation.modelDisplayName ?? conversation.modelID
                let label = "\(endpoint.displayName) · \(modelName)"
                let isSource = inputs.source.kind == .localModel
                    && inputs.source.endpointID == endpoint.id
                    && inputs.source.conversationID == conversation.id
                result.append(HandoffTargetOption(
                    id: "local-conversation:\(endpoint.id.uuidString):\(conversation.id.uuidString)",
                    groupTitle: groupTitle,
                    title: conversation.displayTitle,
                    subtitle: label,
                    target: .localConversation(
                        endpointID: endpoint.id,
                        conversationID: conversation.id,
                        label: label
                    ),
                    isEnabled: !isSource,
                    disabledNote: isSource ? sourceNote : nil,
                    symbolName: "cpu"
                ))
            }
        }

        return result
    }
}

enum HandoffDeliveryPlanner {
    static func steps(
        envelope: HandoffEnvelope,
        rendered: String,
        target: HandoffTarget,
        activeServerID: UUID?
    ) -> [HandoffDeliveryStep] {
        switch target {
        case .openCodeSession(let serverID, let sessionID, _):
            return [.openCodePrompt(
                serverID: serverID,
                sessionID: sessionID,
                text: rendered,
                openAndFocus: serverID == activeServerID
            )]
        case .openCodeNewSession(let serverID, _):
            return [.openCodeNewSession(
                serverID: serverID,
                title: HandoffFormatter.sessionTitle(fromTitle: envelope.fromTitle),
                text: rendered,
                openAndFocus: serverID == activeServerID
            )]
        case .localConversation(let endpointID, let conversationID, _):
            return [.localAppend(
                conversationID: conversationID,
                endpointID: endpointID,
                modelID: nil,
                text: rendered,
                origin: LocalMessageOrigin(isHandoff: true, hop: envelope.hop)
            )]
        case .localNewConversation(let endpointID, let modelID, _):
            return [.localAppend(
                conversationID: nil,
                endpointID: endpointID,
                modelID: modelID,
                text: rendered,
                origin: LocalMessageOrigin(isHandoff: true, hop: envelope.hop)
            )]
        }
    }
}

enum HandoffFailureMapper {
    static func openCode(_ error: Error) -> HandoffFailureCode {
        if error is CancellationError { return .cancelled }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? .cancelled : .unreachable
        }
        guard let clientError = error as? OpenCodeClientError else {
            return .unreachable
        }
        switch clientError {
        case .http(let code, _):
            if code == 401 || code == 403 { return .unauthorized }
            if code == 404 { return .notFound }
            return .http(code)
        case .network(let urlError):
            return urlError.code == .cancelled ? .cancelled : .unreachable
        case .transport, .invalidConfiguration, .malformed:
            return .unreachable
        }
    }

    static func localReceive(
        endpointPresent: Bool,
        sessionFailure: LocalChatFailure?,
        isGenerating: Bool
    ) -> HandoffFailureCode {
        if !endpointPresent || sessionFailure == LocalChatFailure.endpointMissing {
            return .localEndpointMissing
        }
        if sessionFailure == LocalChatFailure.modelMissing {
            return .localModelMissing
        }
        if isGenerating { return .busy }
        return .localModelMissing
    }
}

enum HandoffLog {
    static let storageKey = "opencode.handoffs.v1"
    static let maxRecords = 50

    static func load(defaults: UserDefaults = .standard) -> [HandoffRecord] {
        guard let data = defaults.data(forKey: storageKey),
              let records = try? JSONDecoder().decode([HandoffRecord].self, from: data)
        else {
            return []
        }
        return records
    }

    static func save(_ records: [HandoffRecord], defaults: UserDefaults = .standard) {
        let trimmed = Array(records.prefix(maxRecords))
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func append(_ record: HandoffRecord, to records: [HandoffRecord]) -> [HandoffRecord] {
        Array(([record] + records).prefix(maxRecords))
    }

    static func recent(_ records: [HandoffRecord], limit: Int = 5) -> [HandoffRecord] {
        guard limit > 0 else { return [] }
        return Array(records.prefix(limit))
    }

    static func clear() -> [HandoffRecord] {
        []
    }
}
