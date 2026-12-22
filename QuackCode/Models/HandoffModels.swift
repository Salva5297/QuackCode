import Foundation

enum HandoffReason: String, Codable, Sendable {
    case manual
    case relay
}

struct HandoffSource: Codable, Hashable, Sendable {
    var kind: HarnessKind
    var label: String
    var title: String
    var serverID: UUID? = nil
    var sessionID: String? = nil
    var endpointID: UUID? = nil
    var conversationID: UUID? = nil
    var hop: Int = 0
}

enum HandoffTarget: Codable, Hashable, Sendable {
    case openCodeSession(serverID: UUID, sessionID: String, label: String)
    case openCodeNewSession(serverID: UUID, label: String)
    case localConversation(endpointID: UUID, conversationID: UUID, label: String)
    case localNewConversation(endpointID: UUID, modelID: String, label: String)

    var label: String {
        switch self {
        case .openCodeSession(_, _, let label),
             .openCodeNewSession(_, let label),
             .localConversation(_, _, let label),
             .localNewConversation(_, _, let label):
            return label
        }
    }
}

struct HandoffEnvelope: Codable, Equatable, Sendable {
    var id: UUID
    var createdAt: Date
    var reason: HandoffReason
    var hop: Int
    var fromLabel: String
    var fromTitle: String
    var prompt: String?
    var body: String
    var truncated: Bool
}

struct HandoffEnvelopeMeta: Equatable, Sendable {
    var from: String
    var title: String
    var reason: HandoffReason
    var hop: Int
    var truncated: Bool
}

struct HandoffSessionSummary: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
}

struct HandoffServerSummary: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var isActive: Bool
    var sessions: [HandoffSessionSummary]
}

struct HandoffLocalInput: Equatable, Sendable {
    var endpoint: LocalEndpoint
    var models: [LocalModel]
    var conversations: [LocalConversation]
}

struct HandoffTargetInputs: Equatable, Sendable {
    var servers: [HandoffServerSummary]
    var locals: [HandoffLocalInput]
    var source: HandoffSource
}

struct HandoffTargetOption: Identifiable, Equatable, Sendable {
    var id: String
    var groupTitle: String
    var title: String
    var subtitle: String?
    var target: HandoffTarget
    var isEnabled: Bool
    var disabledNote: String?
    var symbolName: String
}

enum HandoffDeliveryStep: Equatable, Sendable {
    case openCodePrompt(serverID: UUID, sessionID: String, text: String, openAndFocus: Bool)
    case openCodeNewSession(serverID: UUID, title: String, text: String, openAndFocus: Bool)
    case localAppend(
        conversationID: UUID?,
        endpointID: UUID,
        modelID: String?,
        text: String,
        origin: LocalMessageOrigin
    )
}

enum HandoffFailureCode: Codable, Equatable, Sendable {
    case unreachable
    case unauthorized
    case http(Int)
    case notFound
    case localEndpointMissing
    case localModelMissing
    case busy
    case cancelled

    var message: String {
        switch self {
        case .unreachable:
            return L("No se pudo conectar con el destino.", "Could not connect to the target.")
        case .unauthorized:
            return L("El destino pide autenticación.", "The target asks for authentication.")
        case .http(let code):
            return L("El destino respondió \(code).", "The target answered \(code).")
        case .notFound:
            return L("La sesión de destino ya no existe.", "The target session no longer exists.")
        case .localEndpointMissing:
            return L(
                "El servidor local de destino ya no está guardado.",
                "The target local server is no longer saved."
            )
        case .localModelMissing:
            return L(
                "El modelo de destino ya no está disponible.",
                "The target model is no longer available."
            )
        case .busy:
            return L(
                "La conversación local de destino está ocupada.",
                "The target local conversation is busy."
            )
        case .cancelled:
            return L("El envío se canceló.", "The handoff was cancelled.")
        }
    }
}

enum HandoffStatus: String, Codable, Sendable {
    case delivered
    case failed
}

struct HandoffRecord: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var createdAt: Date
    var sourceLabel: String
    var targetLabel: String
    var reason: HandoffReason
    var status: HandoffStatus
    var failure: HandoffFailureCode?
    var truncated: Bool
    var characters: Int
}
