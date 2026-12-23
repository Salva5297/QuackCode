import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum LocalChatRequestBuilder {
    static let maxHistoryMessages = 40

    static func messages(
        from conversation: LocalConversation,
        pendingPrompt: String
    ) -> [LocalChatRequestMessage] {
        let pending = pendingPrompt.trimmingCharacters(in: .whitespacesAndNewlines)

        var history = conversation.messages.compactMap { message -> LocalChatRequestMessage? in
            guard message.failure == nil else { return nil }
            guard message.role == .user || message.role == .assistant else { return nil }
            guard !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return LocalChatRequestMessage(role: message.role.rawValue, content: message.text)
        }

        if !pending.isEmpty {
            if let last = history.last,
               last.role == LocalRole.user.rawValue,
               last.content.trimmingCharacters(in: .whitespacesAndNewlines) == pending
            {
                history.removeLast()
            }
            history.append(LocalChatRequestMessage(role: LocalRole.user.rawValue, content: pending))
        }

        if history.count > maxHistoryMessages {
            history = Array(history.suffix(maxHistoryMessages))
        }
        return history
    }

    static func request(
        baseURL: String,
        model: String,
        messages: [LocalChatRequestMessage],
        apiKey: String
    ) -> URLRequest? {
        guard let url = LocalEndpointURL.resolve(baseURL: baseURL, path: "/v1/chat/completions") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "stream": true,
            "stream_options": ["include_usage": true]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        request.httpBody = data
        return request
    }
}
