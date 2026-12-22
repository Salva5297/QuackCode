import Foundation

struct LocalChatRequestMessage: Equatable, Sendable {
    var role: String
    var content: String
}

enum LocalRole: String, Codable, Sendable {
    case user
    case assistant
}

struct LocalMessageOrigin: Codable, Equatable, Sendable {
    var isHandoff: Bool
    var hop: Int
}

enum LocalTurnOutcome: String, Codable, Equatable, Sendable {
    case completed
    case failed
    case stopped
}

/// Failures shown in local chat in the app's language.
enum LocalChatFailure: Error, Equatable, Codable, Sendable, LocalizedError {
    case endpointMissing
    case endpointUnreachable
    case unauthorized
    case loading
    case http(Int)
    case malformedResponse
    case emptyResponse
    case streamInterrupted
    case stream(String)
    case modelMissing

    init?(endpointError: LocalEndpointError) {
        switch endpointError {
        case .unreachable:
            self = .endpointUnreachable
        case .unauthorized:
            self = .unauthorized
        case .loading:
            self = .loading
        case .http(404):
            self = .modelMissing
        case .http(let code):
            self = .http(code)
        case .malformed, .notLocalModelServer, .userInfoInURL:
            self = .malformedResponse
        case .invalidURL:
            self = .endpointUnreachable
        case .cancelled:
            return nil
        }
    }

    var errorDescription: String? {
        switch self {
        case .endpointMissing:
            return L(
                "El servidor local de esta conversación ya no está guardado.",
                "This conversation's local server is no longer saved."
            )
        case .endpointUnreachable:
            return L(
                "No se pudo conectar con el servidor local.",
                "Could not connect to the local server."
            )
        case .unauthorized:
            return L(
                "El servidor local pide una clave API.",
                "The local server asks for an API key."
            )
        case .loading:
            return L(
                "El servidor está cargando el modelo. Inténtalo en un momento.",
                "The server is loading the model. Try again in a moment."
            )
        case .http(let code):
            return L(
                "El servidor local respondió \(code).",
                "The local server answered \(code)."
            )
        case .malformedResponse:
            return L(
                "El servidor local devolvió una respuesta inesperada.",
                "The local server returned an unexpected response."
            )
        case .emptyResponse:
            return L(
                "El modelo no devolvió texto.",
                "The model returned no text."
            )
        case .streamInterrupted:
            return L(
                "Se cortó la respuesta del modelo.",
                "The model's answer was cut off."
            )
        case .stream(let detail):
            return L(
                "El modelo falló: \(detail)",
                "The model failed: \(detail)"
            )
        case .modelMissing:
            return L(
                "El modelo ya no está disponible en ese servidor.",
                "The model is no longer available on that server."
            )
        }
    }
}

struct LocalMessage: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var role: LocalRole
    var text: String
    var reasoning: String?
    var createdAt: Date
    var metrics: LocalTurnMetrics?
    var failure: LocalChatFailure?
    var finishReason: String?
    var origin: LocalMessageOrigin?

    init(
        id: UUID = UUID(),
        role: LocalRole,
        text: String,
        reasoning: String? = nil,
        createdAt: Date,
        metrics: LocalTurnMetrics? = nil,
        failure: LocalChatFailure? = nil,
        finishReason: String? = nil,
        origin: LocalMessageOrigin? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.reasoning = reasoning
        self.createdAt = createdAt
        self.metrics = metrics
        self.failure = failure
        self.finishReason = finishReason
        self.origin = origin
    }
}

struct LocalConversation: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var endpointID: UUID
    var modelID: String
    var modelDisplayName: String?
    var messages: [LocalMessage]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "",
        endpointID: UUID,
        modelID: String,
        modelDisplayName: String? = nil,
        messages: [LocalMessage] = [],
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.endpointID = endpointID
        self.modelID = modelID
        self.modelDisplayName = modelDisplayName
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L("Chat local", "Local chat") : title
    }
}

struct LocalSelection: Codable, Equatable, Sendable {
    var endpointID: UUID
    var modelID: String
}

struct LocalRunRecord: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var conversationID: UUID
    var endpointID: UUID
    var endpointName: String
    var runtimeKind: LocalRuntimeKind
    var modelID: String
    var modelDisplayName: String
    var finishedAt: Date
    var metrics: LocalTurnMetrics
}

struct LocalUsageSummary: Equatable, Sendable {
    var turns: Int
    var promptTokens: Int
    var completionTokens: Int
    var averageGenerationRate: Double?
}

struct LocalTurnEnd: Equatable, Sendable {
    var conversationID: UUID
    var assistantMessageID: UUID?
    var assistantText: String
    var userPrompt: String
    var origin: LocalMessageOrigin?
    var outcome: LocalTurnOutcome
    var finishReason: String?
    var metrics: LocalTurnMetrics

    var turnKey: String {
        "local:\(conversationID.uuidString):\(assistantMessageID?.uuidString ?? "none")"
    }

    /// Only the current turn's trailing assistant row belongs to this end event;
    /// earlier assistant answers are never searched.
    static func make(
        conversation: LocalConversation,
        outcome: LocalTurnOutcome,
        metrics: LocalTurnMetrics
    ) -> LocalTurnEnd {
        let last = conversation.messages.last
        let assistant = last?.role == .assistant ? last : nil
        let user = conversation.messages.last(where: { $0.role == .user })
        return LocalTurnEnd(
            conversationID: conversation.id,
            assistantMessageID: assistant?.id,
            assistantText: assistant?.text ?? "",
            userPrompt: user?.text ?? "",
            origin: user?.origin,
            outcome: outcome,
            finishReason: assistant?.finishReason ?? metrics.finishReason,
            metrics: metrics
        )
    }
}

/// Pre-stream validation shared by send and retry. An absent catalogue means
/// unknown (allowed); a loaded/seeded catalogue lacking the model rejects.
enum LocalChatPreflight {
    static func failure(
        endpoint: LocalEndpoint?,
        modelID: String,
        catalogue: LocalProbeOutcome?,
        isDemo: Bool
    ) -> LocalChatFailure? {
        guard endpoint != nil else { return .endpointMissing }
        let id = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return .modelMissing }
        let effectiveCatalogue = catalogue ?? (isDemo
            ? LocalProbeOutcome(
                kind: .openAICompatible,
                models: DemoLocalFixtures.models(),
                contextLengthOverride: nil
            )
            : nil)
        if let effectiveCatalogue, !effectiveCatalogue.models.contains(where: { $0.id == id }) {
            return .modelMissing
        }
        return nil
    }
}
