import XCTest
@testable import QuackCodeCore

final class LocalRunLogTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let endpoint = LocalEndpoint(
        id: UUID(),
        name: "Mac",
        kind: .ollama,
        baseURL: "http://127.0.0.1:11434"
    )

    private func metrics(finished: Bool = true, prompt: Int? = 120, completion: Int? = 24, rate: Double? = 28.4, failed: Bool = false) -> LocalTurnMetrics {
        LocalTurnMetrics(
            startedAt: start,
            firstTokenAt: start.addingTimeInterval(0.38),
            finishedAt: finished ? start.addingTimeInterval(1.2) : nil,
            promptTokens: prompt,
            completionTokens: completion,
            totalTokens: nil,
            generationTokensPerSecond: rate,
            firstTokenSeconds: 0.38,
            elapsedSeconds: finished ? 1.2 : nil,
            finishReason: "stop",
            failed: failed
        )
    }

    private func conversation(modelDisplayName: String? = "Qwen") -> LocalConversation {
        LocalConversation(
            id: UUID(),
            title: "Chat",
            endpointID: endpoint.id,
            modelID: "qwen2.5:7b",
            modelDisplayName: modelDisplayName,
            messages: [],
            createdAt: start,
            updatedAt: start
        )
    }

    func testRecordReturnsNilWithoutFinishedAtAndFillsFields() throws {
        let unfinished = LocalRunLog.record(
            metrics: metrics(finished: false),
            conversation: conversation(),
            endpoint: endpoint,
            modelDisplayName: nil
        )
        XCTAssertNil(unfinished)

        let record = try XCTUnwrap(LocalRunLog.record(
            metrics: metrics(),
            conversation: conversation(),
            endpoint: endpoint,
            modelDisplayName: nil
        ))
        XCTAssertEqual(record.endpointID, endpoint.id)
        XCTAssertEqual(record.endpointName, "Mac")
        XCTAssertEqual(record.runtimeKind, .ollama)
        XCTAssertEqual(record.modelID, "qwen2.5:7b")
        XCTAssertEqual(record.modelDisplayName, "Qwen")
        XCTAssertEqual(record.finishedAt, start.addingTimeInterval(1.2))

        let override = try XCTUnwrap(LocalRunLog.record(
            metrics: metrics(),
            conversation: conversation(modelDisplayName: nil),
            endpoint: endpoint,
            modelDisplayName: "Named"
        ))
        XCTAssertEqual(override.modelDisplayName, "Named")
        let fallback = try XCTUnwrap(LocalRunLog.record(
            metrics: metrics(),
            conversation: conversation(modelDisplayName: nil),
            endpoint: endpoint,
            modelDisplayName: nil
        ))
        XCTAssertEqual(fallback.modelDisplayName, "qwen2.5:7b")
    }

    func testAppendPrependsCaps100AndStorageKey() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(LocalRunLog.storageKey, "opencode.local.runs.v1")
        XCTAssertTrue(LocalRunLog.load(defaults: defaults).isEmpty)

        let base = LocalRunRecord(
            id: UUID(),
            conversationID: UUID(),
            endpointID: endpoint.id,
            endpointName: endpoint.displayName,
            runtimeKind: .ollama,
            modelID: "m",
            modelDisplayName: "M",
            finishedAt: start,
            metrics: metrics()
        )
        var runs: [LocalRunRecord] = []
        for _ in 0..<105 {
            runs = LocalRunLog.append(base, to: runs)
        }
        XCTAssertEqual(runs.count, 100)
        LocalRunLog.save(runs, defaults: defaults)
        XCTAssertEqual(LocalRunLog.load(defaults: defaults).count, 100)

        let newer = LocalRunRecord(
            id: UUID(),
            conversationID: UUID(),
            endpointID: endpoint.id,
            endpointName: endpoint.displayName,
            runtimeKind: .ollama,
            modelID: "m",
            modelDisplayName: "M",
            finishedAt: start.addingTimeInterval(10),
            metrics: metrics()
        )
        let prepended = LocalRunLog.append(newer, to: runs)
        XCTAssertEqual(prepended.count, 100)
        XCTAssertEqual(prepended.first?.id, newer.id)
    }

    func testSummaryTotalsAndAverageRate() {
        let first = LocalRunRecord(
            id: UUID(), conversationID: UUID(), endpointID: endpoint.id,
            endpointName: "Mac", runtimeKind: .ollama, modelID: "m", modelDisplayName: "M",
            finishedAt: start, metrics: metrics(prompt: 120, completion: 24, rate: 20)
        )
        let second = LocalRunRecord(
            id: UUID(), conversationID: UUID(), endpointID: endpoint.id,
            endpointName: "Mac", runtimeKind: .ollama, modelID: "m", modelDisplayName: "M",
            finishedAt: start, metrics: metrics(prompt: 10, completion: nil, rate: 40)
        )
        let third = LocalRunRecord(
            id: UUID(), conversationID: UUID(), endpointID: endpoint.id,
            endpointName: "Mac", runtimeKind: .ollama, modelID: "m", modelDisplayName: "M",
            finishedAt: start, metrics: metrics(prompt: nil, completion: 5, rate: nil)
        )
        let summary = LocalRunLog.summary([first, second, third])
        XCTAssertEqual(summary.turns, 3)
        XCTAssertEqual(summary.promptTokens, 130)
        XCTAssertEqual(summary.completionTokens, 29)
        XCTAssertEqual(summary.averageGenerationRate ?? 0, 30, accuracy: 0.0001)

        let empty = LocalRunLog.summary([])
        XCTAssertEqual(empty.turns, 0)
        XCTAssertEqual(empty.promptTokens, 0)
        XCTAssertEqual(empty.completionTokens, 0)
        XCTAssertNil(empty.averageGenerationRate)
    }
}
