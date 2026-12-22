import XCTest
@testable import QuackCodeCore

final class DemoLocalFixturesTests: XCTestCase {
    func testDemoModelsMetadata() throws {
        let models = DemoLocalFixtures.models()
        XCTAssertEqual(models.count, 1)
        let model = try XCTUnwrap(models.first)
        XCTAssertEqual(model.id, "quack-demo-local")
        XCTAssertEqual(model.displayName, "Quack Demo Local")
        XCTAssertEqual(model.contextLength, 32768)
        XCTAssertEqual(model.quantization, "Q4_K_M")
        XCTAssertEqual(model.parameterSize, "1.2B")
        XCTAssertEqual(model.sizeBytes, 800_000_000)
        XCTAssertEqual(model.family, "qwen2")
        XCTAssertEqual(model.format, "gguf")
        XCTAssertEqual(model.capabilities, [.completion, .tools])
    }

    func testSSEChunksDecodeDeltasFinishTimingsUsageDone() {
        let chunks = DemoLocalFixtures.sseChunks(for: "hola")
        XCTAssertEqual(chunks.count, 6)
        var decoder = LocalChatStreamDecoder()
        var events: [LocalStreamEvent] = []
        for chunk in chunks {
            events += decoder.consume(Data(chunk.utf8))
        }
        events += decoder.finish()

        let deltas = events.compactMap { event -> String? in
            if case .delta(let text) = event { return text }
            return nil
        }
        XCTAssertEqual(deltas.count, 3)
        XCTAssertTrue(deltas.first?.contains("hola") ?? false)

        let finishIndex = events.firstIndex { if case .finish = $0 { return true } else { return false } }
        let timingsIndex = events.firstIndex { if case .timings = $0 { return true } else { return false } }
        let usageIndex = events.firstIndex { if case .usage = $0 { return true } else { return false } }
        let doneIndex = events.firstIndex(of: .done)
        XCTAssertNotNil(finishIndex)
        XCTAssertNotNil(timingsIndex)
        XCTAssertNotNil(usageIndex)
        XCTAssertNotNil(doneIndex)
        XCTAssertLessThan(timingsIndex!, usageIndex!)
        XCTAssertLessThan(usageIndex!, doneIndex!)

        guard let timingsIndex, case .timings(let timings) = events[timingsIndex] else {
            return XCTFail("Faltan timings")
        }
        XCTAssertEqual(timings.predictedPerSecond, 28.4)
        guard let usageIndex, case .usage(let prompt, let completion, let total) = events[usageIndex] else {
            return XCTFail("Falta usage")
        }
        XCTAssertEqual(prompt, 120)
        XCTAssertEqual(completion, 24)
        XCTAssertEqual(total, 144)
    }

    func testSampleConversationMetrics() throws {
        let conversation = DemoLocalFixtures.sampleConversation()
        XCTAssertEqual(conversation.id, DemoLocalFixtures.sampleConversationID)
        XCTAssertEqual(conversation.endpointID, DemoLocalFixtures.demoEndpointID)
        XCTAssertEqual(conversation.messages.count, 2)
        let assistant = try XCTUnwrap(conversation.messages.last)
        XCTAssertEqual(assistant.role, .assistant)
        let metrics = try XCTUnwrap(assistant.metrics)
        XCTAssertEqual(metrics.generationTokensPerSecond, 28.4)
        XCTAssertEqual(metrics.firstTokenSeconds, 0.38)
        XCTAssertEqual(metrics.elapsedSeconds, 1.2)
        XCTAssertEqual(metrics.promptTokens, 120)
        XCTAssertEqual(metrics.completionTokens, 24)
        XCTAssertFalse(metrics.failed)
    }

    func testInstallPortChangeAndCleanupPreserveRealData() {
        let realEndpoint = LocalEndpoint(
            name: "Real",
            kind: .ollama,
            baseURL: "http://127.0.0.1:11434"
        )
        let realConversation = LocalConversation(
            title: "Real chat",
            endpointID: realEndpoint.id,
            modelID: "qwen2.5:7b",
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
        var endpoints = [realEndpoint]
        var conversations = [realConversation]

        LocalDemo.install(baseURL: "http://127.0.0.1:51234/", endpoints: &endpoints, conversations: &conversations)
        XCTAssertEqual(endpoints.count, 2)
        XCTAssertEqual(conversations.count, 2)
        let firstDemo = endpoints.first { $0.isDemo }
        XCTAssertEqual(firstDemo?.id, DemoLocalFixtures.demoEndpointID)
        XCTAssertEqual(firstDemo?.baseURL, "http://127.0.0.1:51234")
        XCTAssertEqual(firstDemo?.kind, .openAICompatible)
        XCTAssertTrue(firstDemo?.name.isEmpty ?? false)

        LocalDemo.install(baseURL: "http://127.0.0.1:60000", endpoints: &endpoints, conversations: &conversations)
        XCTAssertEqual(endpoints.count, 2)
        XCTAssertEqual(conversations.count, 2)
        let changedDemo = endpoints.first { $0.isDemo }
        XCTAssertEqual(changedDemo?.id, DemoLocalFixtures.demoEndpointID)
        XCTAssertEqual(changedDemo?.baseURL, "http://127.0.0.1:60000")
        XCTAssertEqual(conversations.filter { $0.id == DemoLocalFixtures.sampleConversationID }.count, 1)
        XCTAssertEqual(
            conversations.first { $0.id == DemoLocalFixtures.sampleConversationID }?.endpointID,
            DemoLocalFixtures.demoEndpointID
        )

        LocalDemo.cleanup(endpoints: &endpoints, conversations: &conversations)
        XCTAssertEqual(endpoints, [realEndpoint])
        XCTAssertEqual(conversations, [realConversation])
    }
}
