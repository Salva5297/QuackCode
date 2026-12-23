import Foundation

enum HarnessMessageRole: String, Codable, Equatable, Sendable {
    case user
    case assistant
    case tool
}

enum HarnessMessageKind: Codable, Equatable, Sendable {
    case text
    case tool(name: String, detail: String?)
    case notice(String)
    case questionAnswered(header: String?, summary: String, isSecret: Bool)
    case questionSkipped
    case questionExpired

    private enum CodingKeys: String, CodingKey {
        case type
        case name
        case detail
        case text
        case header
        case summary
        case isSecret
    }

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            self = .text
            return
        }
        let type = (try? container.decodeIfPresent(String.self, forKey: .type)) ?? nil
        switch type {
        case "tool":
            let name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
            let detail = try? container.decodeIfPresent(String.self, forKey: .detail)
            self = .tool(name: name, detail: detail)
        case "notice":
            let text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? ""
            self = .notice(text)
        case "questionAnswered":
            let header = (try? container.decodeIfPresent(String.self, forKey: .header)).flatMap { $0 }
            let summary = (try? container.decodeIfPresent(String.self, forKey: .summary)).flatMap { $0 } ?? ""
            let isSecret = (try? container.decodeIfPresent(Bool.self, forKey: .isSecret)).flatMap { $0 } ?? false
            self = .questionAnswered(header: header, summary: summary, isSecret: isSecret)
        case "questionSkipped":
            self = .questionSkipped
        case "questionExpired":
            self = .questionExpired
        default:
            self = .text
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text:
            try container.encode("text", forKey: .type)
        case .tool(let name, let detail):
            try container.encode("tool", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(detail, forKey: .detail)
        case .notice(let text):
            try container.encode("notice", forKey: .type)
            try container.encode(text, forKey: .text)
        case .questionAnswered(let header, let summary, let isSecret):
            try container.encode("questionAnswered", forKey: .type)
            try container.encodeIfPresent(header, forKey: .header)
            try container.encode(summary, forKey: .summary)
            try container.encode(isSecret, forKey: .isSecret)
        case .questionSkipped:
            try container.encode("questionSkipped", forKey: .type)
        case .questionExpired:
            try container.encode("questionExpired", forKey: .type)
        }
    }
}

struct HarnessTokenUsage: Codable, Equatable, Sendable {
    var input: Int?
    var output: Int?
    var cached: Int?
    var reasoning: Int?

    init(input: Int? = nil, output: Int? = nil, cached: Int? = nil, reasoning: Int? = nil) {
        self.input = input
        self.output = output
        self.cached = cached
        self.reasoning = reasoning
    }

    private enum CodingKeys: String, CodingKey {
        case input
        case output
        case cached
        case reasoning
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        input = try? container.decodeIfPresent(Int.self, forKey: .input)
        output = try? container.decodeIfPresent(Int.self, forKey: .output)
        cached = try? container.decodeIfPresent(Int.self, forKey: .cached)
        reasoning = try? container.decodeIfPresent(Int.self, forKey: .reasoning)
    }

    var summary: String? {
        guard input != nil || output != nil else { return nil }
        let inputValue = input ?? 0
        let outputValue = output ?? 0
        return L(
            "\(inputValue) entrada · \(outputValue) salida tokens",
            "\(inputValue) input · \(outputValue) output tokens"
        )
    }
}

struct HarnessMessage: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var role: HarnessMessageRole
    var text: String
    var kind: HarnessMessageKind
    var timestamp: Date
    var usage: HarnessTokenUsage?

    init(
        id: UUID = UUID(),
        role: HarnessMessageRole,
        text: String = "",
        kind: HarnessMessageKind = .text,
        timestamp: Date = Date(timeIntervalSince1970: 0),
        usage: HarnessTokenUsage? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.kind = kind
        self.timestamp = timestamp
        self.usage = usage
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case role
        case text
        case kind
        case timestamp
        case usage
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decodeIfPresent(UUID.self, forKey: .id)).flatMap { $0 } ?? UUID()
        role = (try? container.decodeIfPresent(HarnessMessageRole.self, forKey: .role)).flatMap { $0 } ?? .assistant
        text = (try? container.decodeIfPresent(String.self, forKey: .text)).flatMap { $0 } ?? ""
        kind = (try? container.decodeIfPresent(HarnessMessageKind.self, forKey: .kind)).flatMap { $0 } ?? .text
        timestamp = (try? container.decodeIfPresent(Date.self, forKey: .timestamp)).flatMap { $0 }
            ?? Date(timeIntervalSince1970: 0)
        usage = (try? container.decodeIfPresent(HarnessTokenUsage.self, forKey: .usage)).flatMap { $0 }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(role, forKey: .role)
        try container.encode(text, forKey: .text)
        try container.encode(kind, forKey: .kind)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encodeIfPresent(usage, forKey: .usage)
    }
}

enum HarnessStreamEvent: Equatable, Sendable {
    case sessionStarted(sessionID: String, model: String?)
    case textDelta(String)
    case assistantText(String)
    case toolStarted(name: String, detail: String?)
    case toolFinished(name: String, status: String?)
    case usage(HarnessTokenUsage)
    case result(text: String?, sessionID: String?, isError: Bool)
    case failed(String)
    case notice(String)
    case questionAsked(HarnessQuestionBatch)
    case questionCancelled(requestID: String)
}

struct HarnessSessionSummary: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var title: String
    var directory: String?
    var updatedAt: Date?
    var path: String?

    init(
        id: String,
        title: String,
        directory: String? = nil,
        updatedAt: Date? = nil,
        path: String? = nil
    ) {
        self.id = id
        self.title = title
        self.directory = directory
        self.updatedAt = updatedAt
        self.path = path
    }
}

struct HarnessTranscript: Equatable, Sendable {
    var messages: [HarnessMessage]
    var truncated: Bool
}

struct HarnessConversation: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var connectionID: UUID
    var kind: HarnessKind
    var title: String
    var nativeSessionID: String?
    var messages: [HarnessMessage]
    var createdAt: Date
    var updatedAt: Date
    var lastFailure: String?
    var pendingQuestions: [HarnessQuestionBatch]

    init(
        id: UUID = UUID(),
        connectionID: UUID,
        kind: HarnessKind = .claudeCode,
        title: String = "",
        nativeSessionID: String? = nil,
        messages: [HarnessMessage] = [],
        createdAt: Date = Date(timeIntervalSince1970: 0),
        updatedAt: Date = Date(timeIntervalSince1970: 0),
        lastFailure: String? = nil,
        pendingQuestions: [HarnessQuestionBatch] = []
    ) {
        self.id = id
        self.connectionID = connectionID
        self.kind = kind
        self.title = title
        self.nativeSessionID = nativeSessionID
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastFailure = lastFailure
        self.pendingQuestions = pendingQuestions
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case connectionID
        case kind
        case title
        case nativeSessionID
        case messages
        case createdAt
        case updatedAt
        case lastFailure
        case pendingQuestions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decodeIfPresent(UUID.self, forKey: .id)).flatMap { $0 } ?? UUID()
        connectionID = (try? container.decodeIfPresent(UUID.self, forKey: .connectionID)).flatMap { $0 } ?? UUID()
        kind = (try? container.decodeIfPresent(HarnessKind.self, forKey: .kind)).flatMap { $0 } ?? .claudeCode
        title = (try? container.decodeIfPresent(String.self, forKey: .title)).flatMap { $0 } ?? ""
        nativeSessionID = (try? container.decodeIfPresent(String.self, forKey: .nativeSessionID)).flatMap { $0 }
        createdAt = (try? container.decodeIfPresent(Date.self, forKey: .createdAt)).flatMap { $0 }
            ?? Date(timeIntervalSince1970: 0)
        updatedAt = (try? container.decodeIfPresent(Date.self, forKey: .updatedAt)).flatMap { $0 }
            ?? Date(timeIntervalSince1970: 0)
        lastFailure = (try? container.decodeIfPresent(String.self, forKey: .lastFailure)).flatMap { $0 }

        let rawPending = ((try? container.decodeIfPresent([JSONValue].self, forKey: .pendingQuestions)) ?? nil) ?? []
        let pendingDecoder = JSONDecoder()
        let pendingEncoder = JSONEncoder()
        var decodedPending: [HarnessQuestionBatch] = []
        for value in rawPending {
            guard case .object = value,
                  let data = try? pendingEncoder.encode(value),
                  let batch = try? pendingDecoder.decode(HarnessQuestionBatch.self, from: data)
            else {
                continue
            }
            decodedPending.append(batch)
        }
        pendingQuestions = decodedPending

        let rawMessages = ((try? container.decodeIfPresent([JSONValue].self, forKey: .messages)) ?? nil) ?? []
        let messageDecoder = JSONDecoder()
        let messageEncoder = JSONEncoder()
        var decodedMessages: [HarnessMessage] = []
        for value in rawMessages {
            guard case .object = value,
                  let data = try? messageEncoder.encode(value),
                  let message = try? messageDecoder.decode(HarnessMessage.self, from: data)
            else {
                continue
            }
            decodedMessages.append(message)
        }
        messages = decodedMessages
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(connectionID, forKey: .connectionID)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(nativeSessionID, forKey: .nativeSessionID)
        try container.encode(messages, forKey: .messages)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(lastFailure, forKey: .lastFailure)
        try container.encode(pendingQuestions, forKey: .pendingQuestions)
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L("Charla con arnés", "Harness chat") : trimmed
    }
}

enum HarnessConversationStore {
    static let storageKey = "opencode.harness.conversations.v1"
    static let maxConversations = 30

    static func load(defaults: UserDefaults = .standard, now: Date = Date()) -> [HarnessConversation] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([HarnessConversation].self, from: data)
        else {
            return []
        }
        let capped = Array(sorted(decoded.filter { $0.kind.isCLIKind }).prefix(maxConversations))
        return capped.map { HarnessQuestionPersistence.expireOnLoad($0, now: now) }
    }

    static func save(_ conversations: [HarnessConversation], defaults: UserDefaults = .standard) {
        let trimmed = Array(sorted(conversations).prefix(maxConversations))
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func upsert(
        _ conversation: HarnessConversation,
        in list: [HarnessConversation]
    ) -> [HarnessConversation] {
        var updated = list.filter { $0.id != conversation.id }
        updated.insert(conversation, at: 0)
        return Array(updated.prefix(maxConversations))
    }

    static func remove(id: UUID, from list: [HarnessConversation]) -> [HarnessConversation] {
        list.filter { $0.id != id }
    }

    static func removeAll(connectionID: UUID, from list: [HarnessConversation]) -> [HarnessConversation] {
        list.filter { $0.connectionID != connectionID }
    }

    static func sorted(_ list: [HarnessConversation]) -> [HarnessConversation] {
        list.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

enum HarnessChatFailure: Error, Equatable, Sendable, LocalizedError {
    case missingConnection
    case missingPassword
    case unsupportedKind
    case invalidPrompt
    case cancelled
    case connectionClosed
    case authenticationFailed
    case passwordNotSupported
    case unreachable
    case timedOut
    case invalidChannel
    case missingSentinel
    case truncated
    case emptyStream
    case emptyOutput
    case malformed
    case missingResult
    case resultError(String?)
    case processExit(Int)
    case streamFailed(String)

    static func from(_ error: HarnessRunError) -> HarnessChatFailure {
        switch error {
        case .connectionClosed:
            return .connectionClosed
        case .authenticationFailed:
            return .authenticationFailed
        case .passwordNotSupported:
            return .passwordNotSupported
        case .unreachable:
            return .unreachable
        case .timedOut:
            return .timedOut
        case .invalidChannel:
            return .invalidChannel
        case .missingPassword:
            return .missingPassword
        case .missingSentinel:
            return .missingSentinel
        case .truncated:
            return .truncated
        case .cancelled:
            return .cancelled
        case .unsupportedKind:
            return .unsupportedKind
        case .commandFailed(let code):
            return .processExit(code)
        }
    }

    var persistenceCode: String {
        switch self {
        case .missingConnection:
            return "missingConnection"
        case .missingPassword:
            return "missingPassword"
        case .unsupportedKind:
            return "unsupportedKind"
        case .invalidPrompt:
            return "invalidPrompt"
        case .cancelled:
            return "cancelled"
        case .connectionClosed:
            return "connectionClosed"
        case .authenticationFailed:
            return "authenticationFailed"
        case .passwordNotSupported:
            return "passwordNotSupported"
        case .unreachable:
            return "unreachable"
        case .timedOut:
            return "timedOut"
        case .invalidChannel:
            return "invalidChannel"
        case .missingSentinel:
            return "missingSentinel"
        case .truncated:
            return "truncated"
        case .emptyStream:
            return "emptyStream"
        case .emptyOutput:
            return "emptyOutput"
        case .malformed:
            return "malformed"
        case .missingResult:
            return "missingResult"
        case .resultError:
            return "resultError"
        case .processExit:
            return "processExit"
        case .streamFailed:
            return "streamFailed"
        }
    }

    var message: String {
        switch self {
        case .missingConnection:
            return L(
                "La conexión de esta conversación ya no está guardada.",
                "This conversation's connection is no longer saved."
            )
        case .missingPassword:
            return L("Escribe la contraseña SSH.", "Type the SSH password.")
        case .unsupportedKind:
            return L(
                "Este tipo de arnés no está disponible todavía.",
                "This harness kind is not available yet."
            )
        case .invalidPrompt:
            return L(
                "El mensaje no puede empezar por «-».",
                "The message cannot start with “-”."
            )
        case .cancelled:
            return L("Se detuvo la ejecución.", "The run was stopped.")
        case .connectionClosed:
            return L("La conexión SSH se cerró.", "The SSH connection closed.")
        case .authenticationFailed:
            return L("Usuario o contraseña incorrectos.", "Wrong username or password.")
        case .passwordNotSupported:
            return L(
                "El servidor no acepta autenticación por contraseña.",
                "The server does not accept password authentication."
            )
        case .unreachable:
            return L(
                "No se pudo conectar con el servidor SSH.",
                "Could not connect to the SSH server."
            )
        case .timedOut:
            return L(
                "La conexión SSH tardó demasiado.",
                "The SSH connection took too long."
            )
        case .invalidChannel:
            return L(
                "El servidor rechazó la sesión SSH.",
                "The server rejected the SSH session."
            )
        case .missingSentinel:
            return L(
                "La salida del comando no terminó correctamente.",
                "The command output did not finish correctly."
            )
        case .truncated:
            return L(
                "La salida del comando es demasiado grande.",
                "The command output is too large."
            )
        case .emptyStream:
            return L("La respuesta llegó vacía.", "The response came back empty.")
        case .emptyOutput:
            return L(
                "El arnés no devolvió salida.",
                "The harness returned no output."
            )
        case .malformed:
            return L(
                "La salida del arnés no se pudo leer.",
                "The harness output could not be parsed."
            )
        case .missingResult:
            return L(
                "La respuesta terminó sin resultado.",
                "The response ended without a result."
            )
        case .resultError(let detail):
            let cleaned = Self.normalizedErrorDetail(detail)
            if cleaned.isEmpty {
                return L(
                    "Claude Code devolvió un error.",
                    "Claude Code returned an error."
                )
            }
            return L(
                "Claude Code devolvió un error: \(cleaned)",
                "Claude Code returned an error: \(cleaned)"
            )
        case .processExit(let code):
            return L(
                "El arnés terminó con código \(code).",
                "The harness exited with code \(code)."
            )
        case .streamFailed(let reason):
            return L(
                "El arnés falló: \(reason)",
                "The harness failed: \(reason)"
            )
        }
    }

    var errorDescription: String? { message }

    private static func normalizedErrorDetail(_ detail: String?) -> String {
        guard let detail else { return "" }
        let collapsed = detail
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if collapsed.count <= 200 { return collapsed }
        return String(collapsed.prefix(200))
    }
}

struct HarnessChatEngine: Equatable {
    private(set) var conversation: HarnessConversation
    private(set) var isRunning = false
    private(set) var streamingText = ""
    private(set) var failure: HarnessChatFailure?
    private(set) var lastUsage: HarnessTokenUsage?

    var pendingQuestionBatches: [HarnessQuestionBatch] { conversation.pendingQuestions }

    private var pendingFailure: HarnessChatFailure?
    private var resultSeen = false
    private var resultText: String?

    init(conversation: HarnessConversation) {
        self.conversation = conversation
    }

    mutating func beginTurn(prompt: String, now: Date) -> Bool {
        guard !isRunning, conversation.pendingQuestions.isEmpty, ComposerTextEditing.canSend(prompt) else { return false }
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        conversation.messages.append(HarnessMessage(
            role: .user,
            text: trimmed,
            kind: .text,
            timestamp: now
        ))
        if conversation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let singleLine = trimmed
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            conversation.title = String(singleLine.prefix(48))
        }
        conversation.updatedAt = now
        conversation.lastFailure = nil
        streamingText = ""
        lastUsage = nil
        failure = nil
        pendingFailure = nil
        resultSeen = false
        resultText = nil
        isRunning = true
        return true
    }

    mutating func apply(_ event: HarnessStreamEvent, now: Date) {
        guard isRunning else { return }
        switch event {
        case .sessionStarted(let sessionID, _):
            setNativeSessionIfNeeded(sessionID)
        case .textDelta(let text):
            guard !text.isEmpty else { return }
            streamingText += text
            conversation.updatedAt = now
        case .assistantText(let text):
            guard !text.isEmpty else { return }
            streamingText = text
            conversation.updatedAt = now
        case .toolStarted(let name, let detail):
            flushStreamingAssistant(now: now)
            let display = (detail?.isEmpty == false) ? "\(name) › \(detail ?? "")" : name
            conversation.messages.append(HarnessMessage(
                role: .tool,
                text: display,
                kind: .tool(name: name, detail: detail),
                timestamp: now
            ))
            conversation.updatedAt = now
        case .toolFinished:
            break
        case .usage(let usage):
            lastUsage = usage
        case .result(let text, let sessionID, let isError):
            resultSeen = true
            if let sessionID {
                setNativeSessionIfNeeded(sessionID)
            }
            resultText = text
            if isError {
                if pendingFailure == nil {
                    pendingFailure = .resultError(text)
                }
            } else if streamingText.isEmpty, let text, !text.isEmpty {
                streamingText = text
            }
        case .failed(let reason):
            if pendingFailure == nil {
                pendingFailure = Self.failure(forReason: reason)
            }
        case .notice(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            flushStreamingAssistant(now: now)
            conversation.messages.append(HarnessMessage(
                role: .assistant,
                text: text,
                kind: .notice(text),
                timestamp: now
            ))
            conversation.updatedAt = now
        case .questionAsked(let batch):
            let duplicate = conversation.pendingQuestions.contains { existing in
                if existing.id == batch.id { return true }
                let requestID = batch.source.requestID
                return !requestID.isEmpty && existing.source.requestID == requestID
            }
            guard !duplicate else { return }
            conversation.pendingQuestions.append(batch)
            conversation.updatedAt = now
        case .questionCancelled(let requestID):
            guard !requestID.isEmpty,
                  let index = conversation.pendingQuestions.firstIndex(where: { $0.source.requestID == requestID })
            else {
                return
            }
            conversation.pendingQuestions.remove(at: index)
            conversation.messages.append(HarnessQuestionPersistence.expiredMessage(timestamp: now))
            conversation.updatedAt = now
        }
    }

    @discardableResult
    mutating func settleCurrentQuestion(response: HarnessQuestionResponse, now: Date) -> HarnessQuestionBatch? {
        guard let first = conversation.pendingQuestions.first, first.id == response.batchID else {
            return nil
        }
        conversation.pendingQuestions.removeFirst()
        if response.isDeclined {
            conversation.messages.append(HarnessQuestionPersistence.skippedMessage(timestamp: now))
        } else {
            conversation.messages.append(
                HarnessQuestionPersistence.answeredMessage(
                    batch: first,
                    response: response,
                    timestamp: now
                )
            )
        }
        conversation.updatedAt = now
        return first
    }

    @discardableResult
    mutating func expirePendingQuestions(now: Date) -> [HarnessQuestionBatch] {
        let removed = conversation.pendingQuestions
        guard !removed.isEmpty else { return [] }
        conversation.pendingQuestions = []
        for _ in removed {
            conversation.messages.append(HarnessQuestionPersistence.expiredMessage(timestamp: now))
        }
        conversation.updatedAt = now
        return removed
    }

    @discardableResult
    mutating func finish(exitCode: Int?, now: Date) -> Bool {
        guard isRunning else { return false }
        _ = expirePendingQuestions(now: now)
        if let pendingFailure {
            return fail(pendingFailure, now: now)
        }
        if let exitCode, exitCode != 0 {
            return fail(.processExit(exitCode), now: now)
        }
        guard resultSeen else {
            return fail(.missingResult, now: now)
        }
        if streamingText.isEmpty, let resultText, !resultText.isEmpty {
            streamingText = resultText
        }
        flushStreamingAssistant(now: now)
        failure = nil
        pendingFailure = nil
        resultSeen = false
        resultText = nil
        conversation.lastFailure = nil
        conversation.updatedAt = now
        isRunning = false
        return true
    }

    @discardableResult
    mutating func fail(_ failure: HarnessChatFailure, now: Date) -> Bool {
        guard isRunning else { return false }
        flushStreamingAssistant(now: now)
        _ = expirePendingQuestions(now: now)
        self.failure = failure
        conversation.lastFailure = failure.persistenceCode
        conversation.updatedAt = now
        pendingFailure = nil
        resultSeen = false
        resultText = nil
        isRunning = false
        return true
    }

    @discardableResult
    mutating func cancel(now: Date) -> Bool {
        guard isRunning else { return false }
        flushStreamingAssistant(now: now)
        _ = expirePendingQuestions(now: now)
        failure = .cancelled
        conversation.lastFailure = "cancelled"
        conversation.updatedAt = now
        pendingFailure = nil
        resultSeen = false
        resultText = nil
        isRunning = false
        return true
    }

    private mutating func flushStreamingAssistant(now: Date) {
        guard !streamingText.isEmpty else { return }
        conversation.messages.append(HarnessMessage(
            role: .assistant,
            text: streamingText,
            kind: .text,
            timestamp: now,
            usage: lastUsage
        ))
        streamingText = ""
        lastUsage = nil
    }

    private mutating func setNativeSessionIfNeeded(_ sessionID: String) {
        guard !sessionID.isEmpty else { return }
        let existing = conversation.nativeSessionID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if existing.isEmpty {
            conversation.nativeSessionID = sessionID
        }
    }

    private static func failure(forReason reason: String) -> HarnessChatFailure {
        switch reason {
        case "cancelled":
            return .cancelled
        case "empty-stream":
            return .emptyStream
        case "empty-output":
            return .emptyOutput
        case "malformed":
            return .malformed
        case "missing-result":
            return .missingResult
        default:
            if reason.hasPrefix("exit("), reason.hasSuffix(")") {
                let digits = reason.dropFirst(5).dropLast()
                if let code = Int(digits) {
                    return .processExit(code)
                }
            }
            return .streamFailed(reason)
        }
    }
}
