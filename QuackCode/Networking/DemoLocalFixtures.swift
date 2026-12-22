import Foundation

/// Fixtures shared by the built-in demo server and the Linux pure tests.
enum DemoLocalFixtures {
    static let modelID = "quack-demo-local"
    static let demoEndpointID = UUID(uuidString: "00000000-0000-4000-8000-0000000000D3")!
    static let sampleConversationID = UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!

    static func models() -> [LocalModel] {
        [
            LocalModel(
                id: modelID,
                displayName: "Quack Demo Local",
                contextLength: 32768,
                parameterSize: "1.2B",
                quantization: "Q4_K_M",
                sizeBytes: 800_000_000,
                family: "qwen2",
                format: "gguf",
                capabilities: [.completion, .tools],
                isLoaded: true
            )
        ]
    }

    static func sseChunks(for prompt: String) -> [String] {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let excerpt = String(trimmed.prefix(40))
        let first = excerpt.isEmpty
            ? "Estoy ejecutando la demo local."
            : "Recibido: \(excerpt). Estoy ejecutando la demo local."

        let contentChunks = [
            first,
            " Respondo desde el servidor de demostración",
            " sin salir de tu red."
        ]

        var chunks: [String] = contentChunks.map { content in
            let payload: [String: Any] = [
                "id": "chatcmpl-demo",
                "object": "chat.completion.chunk",
                "model": modelID,
                "choices": [[
                    "index": 0,
                    "delta": ["content": content],
                    "finish_reason": NSNull()
                ]]
            ]
            return sseLine(payload)
        }

        let finish: [String: Any] = [
            "id": "chatcmpl-demo",
            "object": "chat.completion.chunk",
            "model": modelID,
            "choices": [[
                "index": 0,
                "delta": [String: Any](),
                "finish_reason": "stop"
            ]],
            "timings": [
                "prompt_n": 120,
                "prompt_per_second": 315.8,
                "predicted_n": 24,
                "predicted_per_second": 28.4,
                "prompt_ms": 380.0,
                "predicted_ms": 845.0
            ]
        ]
        chunks.append(sseLine(finish))

        let usage: [String: Any] = [
            "id": "chatcmpl-demo",
            "object": "chat.completion.chunk",
            "model": modelID,
            "choices": [Any](),
            "usage": [
                "prompt_tokens": 120,
                "completion_tokens": 24,
                "total_tokens": 144
            ]
        ]
        chunks.append(sseLine(usage))
        chunks.append("data: [DONE]\n\n")
        return chunks
    }

    private static func sseLine(_ payload: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data("{}".utf8)
        return "data: " + String(decoding: data, as: UTF8.self) + "\n\n"
    }

    static func sampleConversation() -> LocalConversation {
        let started = Date(timeIntervalSince1970: 1_700_000_000)
        let firstToken = started.addingTimeInterval(0.38)
        let finished = started.addingTimeInterval(1.2)
        let metrics = LocalTurnMetrics(
            startedAt: started,
            firstTokenAt: firstToken,
            finishedAt: finished,
            promptTokens: 120,
            completionTokens: 24,
            totalTokens: 144,
            promptTokensPerSecond: 315.8,
            generationTokensPerSecond: 28.4,
            firstTokenSeconds: 0.38,
            elapsedSeconds: 1.2,
            finishReason: "stop",
            serverTimings: LocalServerTimings(
                promptTokens: 120,
                promptPerSecond: 315.8,
                predictedTokens: 24,
                predictedPerSecond: 28.4,
                promptMilliseconds: 380,
                predictedMilliseconds: 845
            ),
            failed: false
        )
        let user = LocalMessage(
            role: .user,
            text: "¿Qué puedes hacer en la demo local?",
            createdAt: started
        )
        let assistant = LocalMessage(
            role: .assistant,
            text: "Puedo responder desde el servidor demo local, mostrar la velocidad y guardar la conversación en el dispositivo.",
            createdAt: finished,
            metrics: metrics,
            finishReason: "stop"
        )
        return LocalConversation(
            id: sampleConversationID,
            title: "Demo local",
            endpointID: demoEndpointID,
            modelID: modelID,
            modelDisplayName: "Quack Demo Local",
            messages: [user, assistant],
            createdAt: started,
            updatedAt: finished
        )
    }
}
