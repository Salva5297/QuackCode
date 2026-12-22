import Foundation

struct LocalServerTimings: Codable, Equatable, Sendable {
    var promptTokens: Int?
    var promptPerSecond: Double?
    var predictedTokens: Int?
    var predictedPerSecond: Double?
    var promptMilliseconds: Double?
    var predictedMilliseconds: Double?

    private enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_n"
        case promptPerSecond = "prompt_per_second"
        case predictedTokens = "predicted_n"
        case predictedPerSecond = "predicted_per_second"
        case promptMilliseconds = "prompt_ms"
        case predictedMilliseconds = "predicted_ms"
    }
}

enum LocalStreamEvent: Equatable {
    case delta(String)
    case reasoningDelta(String)
    case usage(promptTokens: Int, completionTokens: Int, totalTokens: Int?)
    case timings(LocalServerTimings)
    case finish(reason: String?)
    case done
    case error(String)
}

struct LocalChatStreamDecoder {
    private var parser = SSEParser()

    mutating func consume(_ chunk: Data) -> [LocalStreamEvent] {
        var events: [LocalStreamEvent] = []
        for byte in chunk {
            if let message = parser.consume(byte) {
                events.append(contentsOf: Self.events(from: message.data))
            }
        }
        return events
    }

    mutating func finish() -> [LocalStreamEvent] {
        guard let message = parser.finish() else { return [] }
        return Self.events(from: message.data)
    }

    static func decode(jsonData: Data) -> [LocalStreamEvent] {
        let text = String(decoding: jsonData, as: UTF8.self)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if trimmed == "[DONE]" {
            return [.done]
        }
        if trimmed.hasPrefix("data:") || trimmed.contains("\ndata:") {
            var decoder = LocalChatStreamDecoder()
            var events = decoder.consume(jsonData)
            events.append(contentsOf: decoder.finish())
            return events
        }
        guard let value = JSONValue.parse(jsonData), value.objectValue != nil else {
            return []
        }
        return events(from: value, streaming: false)
    }

    private static func events(from payload: String) -> [LocalStreamEvent] {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed == "[DONE]" { return [.done] }
        guard let value = JSONValue.parse(Data(trimmed.utf8)), value.objectValue != nil else {
            return []
        }
        return events(from: value, streaming: true)
    }

    private static func events(from value: JSONValue, streaming: Bool) -> [LocalStreamEvent] {
        if let error = value["error"] {
            if let message = error["message"]?.stringValue {
                return [.error(message)]
            }
            if let text = error.stringValue {
                return [.error(text)]
            }
            return [.error("error")]
        }

        var events: [LocalStreamEvent] = []

        if let choice = value["choices"]?.arrayValue?.first {
            if let payload = choice["delta"] ?? choice["message"] {
                if let reasoning = payload["reasoning"]?.stringValue
                    ?? payload["reasoning_content"]?.stringValue,
                   !reasoning.isEmpty
                {
                    events.append(.reasoningDelta(reasoning))
                }
                if let content = payload["content"]?.stringValue, !content.isEmpty {
                    events.append(.delta(content))
                }
            }
            if let finish = choice["finish_reason"], finish != .null,
               let reason = finish.stringValue
            {
                events.append(.finish(reason: reason))
            }
        }

        if let timings = value["timings"]?.objectValue {
            events.append(.timings(timingsValue(timings)))
        }

        if let usage = value["usage"],
           let prompt = usage["prompt_tokens"]?.intValue,
           let completion = usage["completion_tokens"]?.intValue
        {
            let total = usage["total_tokens"]?.intValue
            events.append(.usage(promptTokens: prompt, completionTokens: completion, totalTokens: total))
        }

        return events
    }

    private static func timingsValue(_ object: [String: JSONValue]) -> LocalServerTimings {
        LocalServerTimings(
            promptTokens: object["prompt_n"]?.intValue,
            promptPerSecond: object["prompt_per_second"]?.doubleValue,
            predictedTokens: object["predicted_n"]?.intValue,
            predictedPerSecond: object["predicted_per_second"]?.doubleValue,
            promptMilliseconds: object["prompt_ms"]?.doubleValue,
            predictedMilliseconds: object["predicted_ms"]?.doubleValue
        )
    }
}
