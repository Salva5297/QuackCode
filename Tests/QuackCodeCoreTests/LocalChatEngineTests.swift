import XCTest
@testable import QuackCodeCore

final class LocalChatEngineTests: XCTestCase {
    private let endpointID = UUID()
    private let start = Date(timeIntervalSince1970: 1_000)

    private func conversation(_ messages: [LocalMessage] = []) -> LocalConversation {
        LocalConversation(
            endpointID: endpointID,
            modelID: "qwen2.5:7b",
            modelDisplayName: "Qwen",
            messages: messages,
            createdAt: start,
            updatedAt: start
        )
    }

    func testBeginTurnRejectsBlankWhitespaceNewlinesAndConcurrent() {
        var engine = LocalChatEngine(conversation: conversation())
        XCTAssertFalse(engine.beginTurn(prompt: "", now: start))
        XCTAssertFalse(engine.beginTurn(prompt: "  \n\t", now: start))
        XCTAssertFalse(engine.beginTurn(prompt: "\n", now: start))
        XCTAssertTrue(engine.beginTurn(prompt: "  hola  ", now: start))
        XCTAssertFalse(engine.beginTurn(prompt: "otra", now: start))
        XCTAssertEqual(engine.conversation.title, "hola")
        XCTAssertEqual(engine.conversation.messages.count, 1)
        XCTAssertEqual(engine.conversation.messages.first?.text, "hola")
        XCTAssertTrue(engine.isGenerating)
    }

    func testSuccessfulTurnAppendsUserAssistantReasoningMetrics() {
        var engine = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: start))
        engine.apply(.reasoningDelta("pienso"), now: start.addingTimeInterval(0.1))
        engine.apply(.delta("respuesta"), now: start.addingTimeInterval(0.2))
        engine.apply(.usage(promptTokens: 120, completionTokens: 24, totalTokens: 144), now: start.addingTimeInterval(0.3))
        engine.apply(.finish(reason: "stop"), now: start.addingTimeInterval(0.4))
        engine.finishTurn(now: start.addingTimeInterval(1.2), active: true)
        XCTAssertFalse(engine.isGenerating)
        XCTAssertNil(engine.failure)
        XCTAssertEqual(engine.conversation.messages.count, 2)
        XCTAssertEqual(engine.conversation.messages[1].role, .assistant)
        XCTAssertEqual(engine.conversation.messages[1].text, "respuesta")
        XCTAssertEqual(engine.conversation.messages[1].reasoning, "pienso")
        XCTAssertEqual(engine.conversation.messages[1].finishReason, "stop")
        XCTAssertEqual(engine.conversation.messages[1].metrics?.promptTokens, 120)
        XCTAssertEqual(engine.conversation.messages[1].metrics?.completionTokens, 24)
        XCTAssertEqual(engine.unreadCount, 0)
    }

    func testEmptyResponseAndPendingStreamError() {
        var empty = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(empty.beginTurn(prompt: "hola", now: start))
        empty.finishTurn(now: start.addingTimeInterval(1), active: true)
        XCTAssertEqual(empty.failure, .emptyResponse)
        XCTAssertEqual(empty.conversation.messages.count, 2)
        XCTAssertEqual(empty.conversation.messages[1].failure, .emptyResponse)
        XCTAssertEqual(empty.conversation.messages[1].text, "")
        XCTAssertEqual(empty.conversation.messages[1].metrics?.failed, true)
        XCTAssertNotNil(empty.conversation.messages[1].metrics?.finishedAt)

        var streaming = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(streaming.beginTurn(prompt: "hola", now: start))
        streaming.apply(.delta("parcial"), now: start.addingTimeInterval(0.2))
        streaming.apply(.error("boom"), now: start.addingTimeInterval(0.3))
        streaming.finishTurn(now: start.addingTimeInterval(1), active: true)
        XCTAssertEqual(streaming.failure, .stream("boom"))
        XCTAssertEqual(streaming.conversation.messages.last?.text, "parcial")
        XCTAssertEqual(streaming.conversation.messages.last?.failure, .stream("boom"))
        XCTAssertEqual(streaming.conversation.messages.last?.metrics?.failed, true)
    }

    func testFailTurnCancelUnreadAndMarkRead() {
        var engine = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: start))
        engine.apply(.delta("partial"), now: start.addingTimeInterval(0.2))
        engine.failTurn(.endpointUnreachable, now: start.addingTimeInterval(1), active: false)
        XCTAssertEqual(engine.failure, .endpointUnreachable)
        XCTAssertEqual(engine.conversation.messages.last?.text, "partial")
        XCTAssertEqual(engine.conversation.messages.last?.failure, .endpointUnreachable)
        XCTAssertEqual(engine.unreadCount, 1)
        engine.markRead()
        XCTAssertEqual(engine.unreadCount, 0)

        var cancelled = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(cancelled.beginTurn(prompt: "hola", now: start))
        cancelled.apply(.delta("partial"), now: start.addingTimeInterval(0.2))
        cancelled.cancelTurn(now: start.addingTimeInterval(0.5), active: false)
        XCTAssertNil(cancelled.failure)
        XCTAssertEqual(cancelled.conversation.messages.last?.text, "partial")
        XCTAssertNil(cancelled.conversation.messages.last?.failure)
        XCTAssertEqual(cancelled.conversation.messages.last?.finishReason, "cancelled")
        XCTAssertEqual(cancelled.conversation.messages.last?.metrics?.finishReason, "cancelled")
        XCTAssertFalse(cancelled.conversation.messages.last?.metrics?.failed ?? true)
        XCTAssertEqual(cancelled.unreadCount, 1)
        XCTAssertFalse(cancelled.isGenerating)
    }

    func testRequestMessagesDedupeCapNoPendingAndRetry() {
        var engine = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(engine.beginTurn(prompt: "  hola  ", now: start))
        XCTAssertEqual(engine.requestMessages(), [LocalChatRequestMessage(role: "user", content: "hola")])
        engine.apply(.delta("listo"), now: start.addingTimeInterval(0.1))
        engine.finishTurn(now: start.addingTimeInterval(1), active: true)
        XCTAssertEqual(engine.requestMessages().map(\.content), ["hola", "listo"])

        var recovery = LocalChatEngine(conversation: conversation([
            LocalMessage(role: .user, text: "sin respuesta", createdAt: start)
        ]))
        XCTAssertTrue(recovery.needsRecovery)
        XCTAssertTrue(recovery.retryPending(now: start.addingTimeInterval(2)))
        XCTAssertEqual(recovery.conversation.messages.count, 1)
        XCTAssertEqual(recovery.conversation.messages.first?.text, "sin respuesta")
        XCTAssertEqual(recovery.pendingPrompt, "sin respuesta")
        XCTAssertFalse(recovery.retryPending(now: start.addingTimeInterval(3)))
        XCTAssertEqual(recovery.requestMessages(), [LocalChatRequestMessage(role: "user", content: "sin respuesta")])

        var finished = LocalChatEngine(conversation: conversation([
            LocalMessage(role: .user, text: "hola", createdAt: start),
            LocalMessage(role: .assistant, text: "listo", createdAt: start)
        ]))
        XCTAssertFalse(finished.needsRecovery)
        XCTAssertFalse(finished.retryPending(now: start))
        XCTAssertEqual(finished.requestMessages().map(\.content), ["hola", "listo"])

        var long = LocalChatEngine(conversation: conversation((0..<45).map { index in
            LocalMessage(role: index % 2 == 0 ? .user : .assistant, text: "m\(index)", createdAt: start)
        }))
        XCTAssertTrue(long.beginTurn(prompt: "final", now: start))
        let capped = long.requestMessages()
        XCTAssertEqual(capped.count, 40)
        XCTAssertEqual(capped.last?.content, "final")
        XCTAssertEqual(capped.first?.content, "m6")
    }

    func testCancelWithoutPartialWithEarlierAssistantKeepsRecoveryAndTurnEndNone() throws {
        let earlier = LocalMessage(role: .assistant, text: "earlier", createdAt: start)
        var engine = LocalChatEngine(conversation: conversation([
            LocalMessage(role: .user, text: "old", createdAt: start),
            earlier
        ]))
        XCTAssertTrue(engine.beginTurn(prompt: "new", now: start.addingTimeInterval(10)))
        engine.cancelTurn(now: start.addingTimeInterval(11), active: true)
        XCTAssertTrue(engine.needsRecovery)
        XCTAssertEqual(engine.conversation.messages.last?.role, .user)
        XCTAssertEqual(engine.conversation.messages.last?.text, "new")
        let metrics = try XCTUnwrap(engine.currentMetrics)
        let end = LocalTurnEnd.make(conversation: engine.conversation, outcome: .stopped, metrics: metrics)
        XCTAssertNil(end.assistantMessageID)
        XCTAssertEqual(end.assistantText, "")
        XCTAssertEqual(end.outcome, .stopped)
        XCTAssertEqual(end.finishReason, "cancelled")
        XCTAssertEqual(end.userPrompt, "new")
        XCTAssertTrue(end.turnKey.hasSuffix(":none"))
        XCTAssertNotEqual(end.assistantMessageID, earlier.id)
        XCTAssertFalse(end.metrics.failed)
    }

    func testTurnEndPayloadCompletedEmptyStreamAndUsageOnly() {
        var completed = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(completed.beginTurn(prompt: "hola", now: start, origin: LocalMessageOrigin(isHandoff: true, hop: 1)))
        completed.apply(.delta("respuesta"), now: start.addingTimeInterval(0.1))
        completed.apply(.finish(reason: "stop"), now: start.addingTimeInterval(0.2))
        completed.finishTurn(now: start.addingTimeInterval(1), active: true)
        let completedMessage = completed.conversation.messages.last!
        let completedEnd = LocalTurnEnd.make(
            conversation: completed.conversation,
            outcome: .completed,
            metrics: completed.currentMetrics!
        )
        XCTAssertEqual(completedEnd.assistantMessageID, completedMessage.id)
        XCTAssertEqual(completedEnd.assistantText, "respuesta")
        XCTAssertEqual(completedEnd.userPrompt, "hola")
        XCTAssertEqual(completedEnd.origin, LocalMessageOrigin(isHandoff: true, hop: 1))
        XCTAssertEqual(completedEnd.outcome, .completed)
        XCTAssertEqual(completedEnd.finishReason, "stop")
        XCTAssertFalse(completedEnd.metrics.failed)
        XCTAssertEqual(completedEnd.turnKey, "local:\(completed.conversation.id.uuidString):\(completedMessage.id.uuidString)")

        var empty = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(empty.beginTurn(prompt: "nada", now: start))
        empty.finishTurn(now: start.addingTimeInterval(1), active: true)
        let emptyMessage = empty.conversation.messages.last!
        let emptyEnd = LocalTurnEnd.make(conversation: empty.conversation, outcome: .failed, metrics: empty.currentMetrics!)
        XCTAssertEqual(emptyEnd.assistantMessageID, emptyMessage.id)
        XCTAssertEqual(emptyEnd.assistantText, "")
        XCTAssertTrue(emptyEnd.metrics.failed)

        var usageOnly = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(usageOnly.beginTurn(prompt: "solo uso", now: start))
        usageOnly.apply(.usage(promptTokens: 5, completionTokens: 2, totalTokens: 7), now: start.addingTimeInterval(0.1))
        usageOnly.finishTurn(now: start.addingTimeInterval(1), active: true)
        let usageMessage = usageOnly.conversation.messages.last!
        XCTAssertEqual(usageMessage.role, .assistant)
        XCTAssertEqual(usageMessage.text, "")
        XCTAssertNotNil(usageMessage.id)
        let usageEnd = LocalTurnEnd.make(conversation: usageOnly.conversation, outcome: .completed, metrics: usageOnly.currentMetrics!)
        XCTAssertEqual(usageEnd.assistantMessageID, usageMessage.id)
        XCTAssertEqual(usageEnd.outcome, .completed)
        XCTAssertFalse(usageEnd.metrics.failed)
        XCTAssertEqual(usageOnly.requestMessages().map(\.content), ["solo uso"])
    }

    func testLoadedSampleSeedAndLiveMetrics() {
        let sample = DemoLocalFixtures.sampleConversation()
        var engine = LocalChatEngine(conversation: sample)
        XCTAssertEqual(engine.currentMetrics, sample.messages.last?.metrics)
        XCTAssertEqual(engine.currentMetrics?.generationTokensPerSecond, 28.4)

        XCTAssertTrue(engine.beginTurn(prompt: "nueva", now: start.addingTimeInterval(50)))
        XCTAssertEqual(engine.currentMetrics?.startedAt, start.addingTimeInterval(50))
        XCTAssertNil(engine.currentMetrics?.finishedAt)
        XCTAssertNil(engine.currentMetrics?.firstTokenAt)

        engine.apply(.delta("a"), now: start.addingTimeInterval(50.5))
        XCTAssertNotNil(engine.currentMetrics?.firstTokenAt)
        XCTAssertEqual(engine.currentMetrics?.firstTokenSeconds ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertNil(engine.currentMetrics?.finishedAt)

        engine.apply(.finish(reason: "stop"), now: start.addingTimeInterval(51))
        engine.apply(.timings(LocalServerTimings(promptTokens: 10, promptPerSecond: 20, predictedTokens: 4, predictedPerSecond: 30, promptMilliseconds: nil, predictedMilliseconds: nil)), now: start.addingTimeInterval(51.1))
        engine.apply(.usage(promptTokens: 8, completionTokens: 3, totalTokens: 11), now: start.addingTimeInterval(51.2))
        engine.apply(.done, now: start.addingTimeInterval(51.3))
        XCTAssertNil(engine.currentMetrics?.finishedAt)
        XCTAssertNil(engine.currentMetrics?.elapsedSeconds)
        XCTAssertNil(engine.currentMetrics?.finishReason)
        XCTAssertEqual(engine.currentMetrics?.promptTokens, 8)
        XCTAssertEqual(engine.currentMetrics?.completionTokens, 3)
        XCTAssertEqual(engine.currentMetrics?.generationTokensPerSecond, 30)

        engine.finishTurn(now: start.addingTimeInterval(52), active: true)
        XCTAssertEqual(engine.currentMetrics?.finishedAt, start.addingTimeInterval(52))
        XCTAssertEqual(engine.currentMetrics?.finishReason, "stop")
        XCTAssertEqual(engine.currentMetrics?.elapsedSeconds ?? -1, 2, accuracy: 0.0001)
    }

    func testTitleCapSetModelAndPreflightAndErrorMapping() {
        var engine = LocalChatEngine(conversation: conversation())
        let longPrompt = String(repeating: "a", count: 60)
        XCTAssertTrue(engine.beginTurn(prompt: longPrompt, now: start))
        XCTAssertEqual(engine.conversation.title.count, 48)
        engine.finishTurn(now: start.addingTimeInterval(1), active: true)
        XCTAssertTrue(engine.beginTurn(prompt: "segundo", now: start.addingTimeInterval(2)))
        XCTAssertEqual(engine.conversation.title, String(repeating: "a", count: 48))
        engine.setModel(id: "other", displayName: "Other")
        XCTAssertEqual(engine.conversation.modelID, "other")
        XCTAssertEqual(engine.conversation.modelDisplayName, "Other")

        let endpoint = LocalEndpoint(name: "Test", kind: .ollama, baseURL: "http://127.0.0.1:11434")
        let catalogue = LocalProbeOutcome(
            kind: .ollama,
            models: [LocalModel(id: "qwen2.5:7b", displayName: "Qwen")],
            contextLengthOverride: nil
        )
        XCTAssertNil(LocalChatPreflight.failure(endpoint: endpoint, modelID: "qwen2.5:7b", catalogue: nil, isDemo: false))
        XCTAssertNil(LocalChatPreflight.failure(endpoint: endpoint, modelID: "qwen2.5:7b", catalogue: catalogue, isDemo: false))
        XCTAssertEqual(LocalChatPreflight.failure(endpoint: endpoint, modelID: "missing", catalogue: catalogue, isDemo: false), .modelMissing)
        XCTAssertEqual(LocalChatPreflight.failure(endpoint: nil, modelID: "qwen2.5:7b", catalogue: nil, isDemo: false), .endpointMissing)
        XCTAssertEqual(LocalChatPreflight.failure(endpoint: endpoint, modelID: "  ", catalogue: nil, isDemo: false), .modelMissing)

        XCTAssertEqual(LocalChatFailure(endpointError: .unreachable), .endpointUnreachable)
        XCTAssertEqual(LocalChatFailure(endpointError: .unauthorized), .unauthorized)
        XCTAssertEqual(LocalChatFailure(endpointError: .loading), .loading)
        XCTAssertEqual(LocalChatFailure(endpointError: .http(404)), .modelMissing)
        XCTAssertEqual(LocalChatFailure(endpointError: .http(500)), .http(500))
        XCTAssertEqual(LocalChatFailure(endpointError: .malformed), .malformedResponse)
        XCTAssertEqual(LocalChatFailure(endpointError: .notLocalModelServer), .malformedResponse)
        XCTAssertEqual(LocalChatFailure(endpointError: .userInfoInURL), .malformedResponse)
        XCTAssertEqual(LocalChatFailure(endpointError: .invalidURL), .endpointUnreachable)
        XCTAssertNil(LocalChatFailure(endpointError: .cancelled))
    }

    func testTurnEndPendingStreamErrorFailTurnAndDemoPreflight() throws {
        var pending = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(pending.beginTurn(prompt: "hola", now: start))
        pending.apply(.delta("parcial"), now: start.addingTimeInterval(0.1))
        pending.apply(.error("boom"), now: start.addingTimeInterval(0.2))
        pending.finishTurn(now: start.addingTimeInterval(1), active: true)
        let pendingAssistant = try XCTUnwrap(pending.conversation.messages.last)
        XCTAssertEqual(pendingAssistant.failure, .stream("boom"))
        XCTAssertEqual(pendingAssistant.text, "parcial")
        let pendingEnd = LocalTurnEnd.make(
            conversation: pending.conversation,
            outcome: .failed,
            metrics: try XCTUnwrap(pending.currentMetrics)
        )
        XCTAssertEqual(pendingEnd.assistantMessageID, pendingAssistant.id)
        XCTAssertEqual(pendingEnd.assistantText, "parcial")
        XCTAssertEqual(pendingEnd.outcome, .failed)
        XCTAssertTrue(pendingEnd.metrics.failed)

        var direct = LocalChatEngine(conversation: conversation())
        XCTAssertTrue(direct.beginTurn(prompt: "hola", now: start))
        direct.apply(.delta("cortado"), now: start.addingTimeInterval(0.1))
        direct.failTurn(.stream("cut"), now: start.addingTimeInterval(1), active: true)
        let directAssistant = try XCTUnwrap(direct.conversation.messages.last)
        let directEnd = LocalTurnEnd.make(
            conversation: direct.conversation,
            outcome: .failed,
            metrics: try XCTUnwrap(direct.currentMetrics)
        )
        XCTAssertEqual(directAssistant.failure, .stream("cut"))
        XCTAssertEqual(directEnd.assistantMessageID, directAssistant.id)
        XCTAssertEqual(directEnd.assistantText, "cortado")
        XCTAssertTrue(directEnd.metrics.failed)

        let demo = LocalEndpoint(
            id: DemoLocalFixtures.demoEndpointID,
            name: "",
            kind: .openAICompatible,
            baseURL: "http://127.0.0.1:60000",
            isDemo: true
        )
        XCTAssertNil(LocalChatPreflight.failure(
            endpoint: demo,
            modelID: DemoLocalFixtures.modelID,
            catalogue: nil,
            isDemo: true
        ))
        XCTAssertEqual(LocalChatPreflight.failure(
            endpoint: demo,
            modelID: "missing",
            catalogue: nil,
            isDemo: true
        ), .modelMissing)
        XCTAssertNil(LocalChatPreflight.failure(
            endpoint: demo,
            modelID: DemoLocalFixtures.modelID,
            catalogue: LocalProbeOutcome(
                kind: .openAICompatible,
                models: DemoLocalFixtures.models(),
                contextLengthOverride: nil
            ),
            isDemo: true
        ))
        XCTAssertEqual(LocalChatPreflight.failure(
            endpoint: demo,
            modelID: DemoLocalFixtures.modelID,
            catalogue: LocalProbeOutcome(
                kind: .openAICompatible,
                models: [],
                contextLengthOverride: nil
            ),
            isDemo: true
        ), .modelMissing)
    }

    func testFailureDescriptionsAreBilingual() {
        let cases: [(LocalChatFailure, String, String)] = [
            (.endpointMissing, "El servidor local de esta conversación ya no está guardado.", "This conversation's local server is no longer saved."),
            (.endpointUnreachable, "No se pudo conectar con el servidor local.", "Could not connect to the local server."),
            (.unauthorized, "El servidor local pide una clave API.", "The local server asks for an API key."),
            (.loading, "El servidor está cargando el modelo. Inténtalo en un momento.", "The server is loading the model. Try again in a moment."),
            (.http(500), "El servidor local respondió 500.", "The local server answered 500."),
            (.malformedResponse, "El servidor local devolvió una respuesta inesperada.", "The local server returned an unexpected response."),
            (.emptyResponse, "El modelo no devolvió texto.", "The model returned no text."),
            (.streamInterrupted, "Se cortó la respuesta del modelo.", "The model's answer was cut off."),
            (.stream("boom"), "El modelo falló: boom", "The model failed: boom"),
            (.modelMissing, "El modelo ya no está disponible en ese servidor.", "The model is no longer available on that server.")
        ]
        for (failure, spanish, english) in cases {
            withLanguage(.spanish) { XCTAssertEqual(failure.errorDescription, spanish) }
            withLanguage(.english) { XCTAssertEqual(failure.errorDescription, english) }
        }
    }
}
