import Foundation

/// Which kind of harness owns a board item.
enum HarnessKind: String, Codable, Sendable {
    case openCode
    case localModel
    case claudeCode
    case codex
    case antigravity
}

/// Attention state of a board item, in display priority order.
enum HarnessPresence: String, Codable, CaseIterable, Sendable {
    case needsYou
    case working
    case done
    case failed
    case idle
}

/// Where tapping a board item goes.
enum HarnessTarget: Equatable, Hashable, Codable, Sendable {
    case openCode(sessionID: String)
    case localChat(conversationID: UUID, endpointID: UUID)
    case harness(conversationID: UUID, connectionID: UUID)
}

struct HarnessBoardItem: Identifiable, Equatable, Sendable {
    var id: String
    var kind: HarnessKind
    var harnessLabel: String
    var title: String
    var subtitle: String?
    var presence: HarnessPresence
    var unread: Int
    var detail: String?
    var rate: Double?
    var updatedAt: Date?
    var target: HarnessTarget
}

extension HarnessBoardItem {
    /// Local-model chats and harness conversations are stored on the device
    /// and can be deleted from the board; OpenCode sessions belong to the server.
    var isRemovable: Bool {
        switch target {
        case .openCode:
            return false
        case .localChat(_, _), .harness(_, _):
            return true
        }
    }
}

struct OpenCodeBoardInput: Equatable, Sendable {
    var serverID: UUID?
    var serverName: String
    var sessionID: String
    var title: String
    var isRunning: Bool
    var hasPendingPermission: Bool
    var pendingAction: String?
    var isFailed: Bool
    var unread: Int
    var modelName: String?
    var updatedAt: Date?
}

struct LocalBoardInput: Equatable, Sendable {
    var conversationID: UUID
    var endpointID: UUID
    var endpointName: String
    var runtimeKind: LocalRuntimeKind
    var title: String
    var modelDisplayName: String?
    var isGenerating: Bool
    var isFailed: Bool
    var unread: Int
    var lastRate: Double?
    var updatedAt: Date?
}

struct HarnessBoardInput: Equatable, Sendable {
    var conversationID: UUID
    var connectionID: UUID
    var connectionName: String
    var kind: HarnessKind
    var title: String
    var isWorking: Bool
    var isFailed: Bool
    var hasPendingQuestion: Bool
    var pendingQuestionHeader: String?
    var lastFailure: String?
    var lastMessageAt: Date?
    var model: String?
    var updatedAt: Date?
}

struct HarnessBoardSection: Equatable, Sendable {
    var presence: HarnessPresence
    var items: [HarnessBoardItem]
}

enum HarnessBoardBuilder {
    private static let presenceOrder: [HarnessPresence] = [
        .needsYou, .working, .done, .failed, .idle
    ]

    static func items(
        openCode: [OpenCodeBoardInput],
        local: [LocalBoardInput],
        harness: [HarnessBoardInput] = []
    ) -> [HarnessBoardItem] {
        let openItems = openCode.map { input in
            let trimmed = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty ? L("Sesión sin título", "Untitled session") : input.title
            return HarnessBoardItem(
                id: "opencode:\(input.sessionID)",
                kind: .openCode,
                harnessLabel: openCodeLabel(serverName: input.serverName),
                title: title,
                subtitle: input.modelName,
                presence: openCodePresence(input),
                unread: input.unread,
                detail: input.pendingAction,
                rate: nil,
                updatedAt: input.updatedAt,
                target: .openCode(sessionID: input.sessionID)
            )
        }
        let localItems = local.map { input in
            let trimmed = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty ? L("Chat local", "Local chat") : input.title
            return HarnessBoardItem(
                id: "local:\(input.conversationID.uuidString)",
                kind: .localModel,
                harnessLabel: localLabel(endpointName: input.endpointName, kind: input.runtimeKind),
                title: title,
                subtitle: input.modelDisplayName,
                presence: localPresence(input),
                unread: input.unread,
                detail: nil,
                rate: input.lastRate,
                updatedAt: input.updatedAt,
                target: .localChat(
                    conversationID: input.conversationID,
                    endpointID: input.endpointID
                )
            )
        }
        let harnessItems = harness.map { input in
            let trimmedTitle = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmedTitle.isEmpty ? L("Conversación", "Conversation") : input.title
            let trimmedModel = input.model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let subtitle = trimmedModel.isEmpty ? nil : trimmedModel
            let presence = harnessPresence(input)
            return HarnessBoardItem(
                id: "harness:\(input.conversationID.uuidString)",
                kind: input.kind,
                harnessLabel: harnessLabel(
                    kind: input.kind,
                    connectionName: input.connectionName
                ),
                title: title,
                subtitle: subtitle,
                presence: presence,
                unread: 0,
                detail: harnessDetail(input, presence: presence),
                rate: nil,
                updatedAt: input.lastMessageAt ?? input.updatedAt,
                target: .harness(
                    conversationID: input.conversationID,
                    connectionID: input.connectionID
                )
            )
        }
        return (openItems + localItems + harnessItems).sorted(by: isOrderedBefore)
    }

    static func grouped(_ items: [HarnessBoardItem]) -> [HarnessBoardSection] {
        presenceOrder.compactMap { presence in
            let sectionItems = items.filter { $0.presence == presence }
            guard !sectionItems.isEmpty else { return nil }
            return HarnessBoardSection(presence: presence, items: sectionItems)
        }
    }

    static func presenceLabel(_ presence: HarnessPresence) -> String {
        switch presence {
        case .needsYou:
            return L("Te necesita", "Needs you")
        case .working:
            return L("Trabajando", "Working")
        case .done:
            return L("Terminado", "Done")
        case .failed:
            return L("Con error", "Failed")
        case .idle:
            return L("En espera", "Idle")
        }
    }

    static func openCodeLabel(serverName: String) -> String {
        "OpenCode · \(serverName)"
    }

    static func localLabel(endpointName: String, kind: LocalRuntimeKind) -> String {
        "Local · \(kind.displayName) · \(endpointName)"
    }

    static func harnessLabel(kind: HarnessKind, connectionName: String) -> String {
        "\(kind.displayName) · \(connectionName)"
    }

    private static func harnessPresence(_ input: HarnessBoardInput) -> HarnessPresence {
        if input.hasPendingQuestion { return .needsYou }
        if input.isWorking { return .working }
        if input.isFailed { return .failed }
        return .idle
    }

    private static func harnessDetail(
        _ input: HarnessBoardInput,
        presence: HarnessPresence
    ) -> String? {
        if presence == .needsYou {
            let header = input.pendingQuestionHeader?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return header.isEmpty ? HarnessBoardCopy.pendingQuestionLabel : header
        }
        guard let raw = input.lastFailure else { return nil }
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(200))
    }

    private static func openCodePresence(_ input: OpenCodeBoardInput) -> HarnessPresence {
        if input.hasPendingPermission { return .needsYou }
        if input.isRunning { return .working }
        if input.isFailed { return .failed }
        if input.unread > 0 { return .done }
        return .idle
    }

    private static func localPresence(_ input: LocalBoardInput) -> HarnessPresence {
        if input.isGenerating { return .working }
        if input.isFailed { return .failed }
        if input.unread > 0 { return .done }
        return .idle
    }

    private static func rank(_ presence: HarnessPresence) -> Int {
        switch presence {
        case .needsYou: return 0
        case .working: return 1
        case .done: return 2
        case .failed: return 3
        case .idle: return 4
        }
    }

    private static func isOrderedBefore(_ lhs: HarnessBoardItem, _ rhs: HarnessBoardItem) -> Bool {
        let leftRank = rank(lhs.presence)
        let rightRank = rank(rhs.presence)
        if leftRank != rightRank { return leftRank < rightRank }

        switch (lhs.updatedAt, rhs.updatedAt) {
        case let (left?, right?):
            if left != right { return left > right }
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            break
        }

        let titleOrder = lhs.title.localizedStandardCompare(rhs.title)
        if titleOrder != .orderedSame {
            return titleOrder == .orderedAscending
        }
        return lhs.id < rhs.id
    }
}

/// Empty-state copy for the board, kept pure so both languages are testable.
enum HarnessBoardCopy {
    static var emptyEyebrow: String {
        L("Sin conversaciones", "No conversations")
    }

    static var emptyMessage: String {
        L(
            "Aún no hay conversaciones. Abre una sesión o habla con un modelo local.",
            "No conversations yet. Open a session or chat with a local model."
        )
    }

    static var newSessionLabel: String {
        L("Nueva sesión", "New session")
    }

    static var localChatLabel: String {
        L("Chat local", "Local chat")
    }

    static var pendingQuestionLabel: String {
        L("Pregunta pendiente", "Question waiting")
    }

    static var selectLabel: String {
        L("Seleccionar", "Select")
    }

    static var doneLabel: String {
        L("Hecho", "Done")
    }

    static var selectAllLabel: String {
        L("Todas", "All")
    }

    static var selectNoneLabel: String {
        L("Ninguna", "None")
    }

    static var deleteLabel: String {
        L("Borrar", "Delete")
    }

    static func deleteCountLabel(_ count: Int) -> String {
        L("Borrar (\(count))", "Delete (\(count))")
    }

    static func selectionCountLabel(_ count: Int) -> String {
        count == 1
            ? L("1 conversación", "1 conversation")
            : L("\(count) conversaciones", "\(count) conversations")
    }

    static var deleteConfirmTitle: String {
        L("¿Borrar la conversación?", "Delete the conversation?")
    }

    static func deleteSelectionConfirmTitle(_ count: Int) -> String {
        L("¿Borrar \(selectionCountLabel(count))?", "Delete \(selectionCountLabel(count))?")
    }

    static var deleteConfirmMessage: String {
        L(
            "Se borra del dispositivo con su historial. No se puede deshacer.",
            "It is removed from this device with its history. It cannot be undone."
        )
    }

    static var deleteSelectionMessage: String {
        L(
            "Se borran del dispositivo con su historial. No se puede deshacer.",
            "They are removed from this device with their history. It cannot be undone."
        )
    }

    static var deleteRowLabel: String {
        L("Borrar conversación", "Delete conversation")
    }
}
