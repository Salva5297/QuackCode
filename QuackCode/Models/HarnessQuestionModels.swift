import Foundation

extension JSONValue: @unchecked Sendable {}

struct HarnessQuestionOption: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let label: String
    let description: String?

    init(id: String, label: String, description: String? = nil) {
        self.id = id
        self.label = label
        self.description = description
    }
}

struct HarnessQuestion: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var header: String?
    var question: String
    var options: [HarnessQuestionOption]
    var allowsMultiple: Bool
    var allowsOther: Bool
    var isSecret: Bool
    var isRequired: Bool

    init(
        id: String,
        header: String? = nil,
        question: String,
        options: [HarnessQuestionOption] = [],
        allowsMultiple: Bool = false,
        allowsOther: Bool = false,
        isSecret: Bool = false,
        isRequired: Bool = true
    ) {
        self.id = id
        self.header = header
        self.question = question
        self.options = options
        self.allowsMultiple = allowsMultiple
        self.allowsOther = allowsOther
        self.isSecret = isSecret
        self.isRequired = isRequired
    }
}

enum HarnessQuestionSource: Codable, Equatable, Sendable {
    case claudeControlRequest(requestID: String, originalInput: JSONValue)
    case codexServerRequest(id: JSONValue, threadID: String, turnID: String, itemID: String)
    case acpElicitation(
        id: JSONValue,
        sessionID: String?,
        toolCallID: String?,
        message: String,
        requestedSchema: JSONValue
    )

    var requestID: String {
        switch self {
        case .claudeControlRequest(let requestID, _):
            return requestID
        case .codexServerRequest(let id, _, _, _), .acpElicitation(let id, _, _, _, _):
            if let string = id.stringValue {
                return string
            }
            if let integer = id.intValue {
                return String(integer)
            }
            return ""
        }
    }
}

struct HarnessQuestionBatch: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var source: HarnessQuestionSource
    var questions: [HarnessQuestion]
    var message: String?
    var createdAt: Date

    init(
        id: String,
        source: HarnessQuestionSource,
        questions: [HarnessQuestion],
        message: String? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.id = id
        self.source = source
        self.questions = questions
        self.message = message
        self.createdAt = createdAt
    }
}

struct HarnessQuestionAnswer: Codable, Equatable, Sendable {
    var questionID: String
    var selectedOptionIDs: [String]
    var otherText: String?

    init(questionID: String, selectedOptionIDs: [String] = [], otherText: String? = nil) {
        self.questionID = questionID
        self.selectedOptionIDs = selectedOptionIDs
        self.otherText = otherText
    }
}

struct HarnessQuestionResponse: Codable, Equatable, Sendable {
    var batchID: String
    var answers: [HarnessQuestionAnswer]
    var isDeclined: Bool

    init(batchID: String, answers: [HarnessQuestionAnswer] = [], isDeclined: Bool = false) {
        self.batchID = batchID
        self.answers = answers
        self.isDeclined = isDeclined
    }

    func answer(for questionID: String) -> HarnessQuestionAnswer? {
        answers.first { $0.questionID == questionID }
    }
}

enum HarnessPendingQuestionState: String, Codable, Equatable, Sendable {
    case pending
    case answered
    case skipped
    case expired
}

typealias HarnessPendingQuestion = HarnessQuestionBatch

struct HarnessQuestionQueue: Equatable, Sendable {
    private(set) var batches: [HarnessQuestionBatch]

    var current: HarnessQuestionBatch? { batches.first }
    var isEmpty: Bool { batches.isEmpty }
    var count: Int { batches.count }

    init(batches: [HarnessQuestionBatch] = []) {
        self.batches = []
        for batch in batches {
            _ = enqueue(batch)
        }
    }

    @discardableResult
    mutating func enqueue(_ batch: HarnessQuestionBatch) -> Bool {
        let duplicate = batches.contains { existing in
            if existing.id == batch.id {
                return true
            }
            let requestID = batch.source.requestID
            return !requestID.isEmpty && existing.source.requestID == requestID
        }
        guard !duplicate else { return false }
        batches.append(batch)
        return true
    }

    @discardableResult
    mutating func settle(_ response: HarnessQuestionResponse) -> HarnessQuestionBatch? {
        guard let first = batches.first, first.id == response.batchID else { return nil }
        batches.removeFirst()
        return first
    }

    @discardableResult
    mutating func cancel(requestID: String) -> HarnessQuestionBatch? {
        guard !requestID.isEmpty,
              let index = batches.firstIndex(where: { $0.source.requestID == requestID })
        else {
            return nil
        }
        return batches.remove(at: index)
    }

    @discardableResult
    mutating func expireAll() -> [HarnessQuestionBatch] {
        let removed = batches
        batches.removeAll()
        return removed
    }
}

enum HarnessQuestionPersistence {
    static func responseState(_ response: HarnessQuestionResponse) -> HarnessPendingQuestionState {
        response.isDeclined ? .skipped : .answered
    }

    static func summary(for batch: HarnessQuestionBatch, response: HarnessQuestionResponse) -> String {
        var segments: [String] = []
        for question in batch.questions {
            let answer = response.answer(for: question.id)
            let value: String
            if question.isSecret {
                value = HarnessQuestionCopy.secretMask
            } else {
                var labels: [String] = []
                let selected = Set(answer?.selectedOptionIDs ?? [])
                for option in question.options where selected.contains(option.id) {
                    labels.append(option.label)
                }
                var parts: [String] = []
                let labelText = labels.joined(separator: ", ")
                if !labelText.isEmpty {
                    parts.append(labelText)
                }
                let other = (answer?.otherText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !other.isEmpty {
                    parts.append(other)
                }
                value = parts.joined(separator: ", ")
            }
            guard !value.isEmpty else { continue }
            if let header = question.header?.trimmingCharacters(in: .whitespacesAndNewlines),
               !header.isEmpty
            {
                segments.append("\(header): \(value)")
            } else {
                segments.append(value)
            }
        }
        if segments.isEmpty {
            return L("Sin respuesta", "No answer")
        }
        return segments.joined(separator: " · ")
    }

    static func answeredMessage(
        batch: HarnessQuestionBatch,
        response: HarnessQuestionResponse,
        timestamp: Date
    ) -> HarnessMessage {
        let summary = summary(for: batch, response: response)
        let isSecret = batch.questions.contains { $0.isSecret }
        return HarnessMessage(
            role: .user,
            text: summary,
            kind: .questionAnswered(
                header: batch.questions.first?.header,
                summary: summary,
                isSecret: isSecret
            ),
            timestamp: timestamp
        )
    }

    static func skippedMessage(timestamp: Date) -> HarnessMessage {
        let text = L("Pregunta omitida", "Question skipped")
        return HarnessMessage(
            role: .user,
            text: text,
            kind: .questionSkipped,
            timestamp: timestamp
        )
    }

    static func expiredMessage(timestamp: Date) -> HarnessMessage {
        let text = L("Pregunta caducada", "Question expired")
        return HarnessMessage(
            role: .assistant,
            text: text,
            kind: .questionExpired,
            timestamp: timestamp
        )
    }

    static func expireOnLoad(_ conversation: HarnessConversation, now: Date) -> HarnessConversation {
        guard !conversation.pendingQuestions.isEmpty else { return conversation }
        var updated = conversation
        var messages = updated.messages
        for _ in updated.pendingQuestions {
            messages.append(expiredMessage(timestamp: now))
        }
        updated.messages = messages
        updated.pendingQuestions = []
        updated.updatedAt = now
        return updated
    }
}

/// A harness question waiting for the user, as the notification that announces
/// it carries it: only what is needed to say which chat asks and what it asks,
/// so the notification never carries an answer or a secret.
struct HarnessQuestionNotice: Equatable, Sendable {
    var conversationID: UUID
    var connectionID: UUID
    var title: String
    var header: String?
    var question: String
}

/// Identifiers, copy and pure rules of the harness question notifications. The
/// copy is built here, away from UserNotifications, so it can be checked; the
/// notification itself lives in `TurnNotifier`.
enum HarnessQuestionAlerts {
    static let notificationPrefix = "opencode.turn.question."

    static func notificationID(forKey key: String) -> String {
        notificationPrefix + key
    }

    /// Title of the notification: the word for a question with the chat's name,
    /// or the app's if the chat has none.
    static func title(_ notice: HarnessQuestionNotice) -> String {
        let chat = notice.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = L("Pregunta", "Question")
        guard !chat.isEmpty else {
            return L("Pregunta de QuackCode", "QuackCode question")
        }
        return "\(label) · \(chat)"
    }

    /// Body of the notification: the header, when it adds something, and the
    /// question. The options and any answer stay out of it.
    static func body(_ notice: HarnessQuestionNotice) -> String {
        var lines: [String] = []
        let header = notice.header?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !header.isEmpty {
            lines.append(ToolPresentation.collapsedHead(header, limit: 120))
        }
        let question = ToolPresentation.collapsedHead(notice.question, limit: 240)
        if !question.isEmpty {
            lines.append(question)
        }
        return lines.joined(separator: "\n")
    }
}
