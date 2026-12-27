import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessQuestionModelsTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func option(_ id: String, _ label: String, _ description: String? = nil) -> HarnessQuestionOption {
        HarnessQuestionOption(id: id, label: label, description: description)
    }

    private func question(_ id: String, header: String? = nil, options: [HarnessQuestionOption] = []) -> HarnessQuestion {
        HarnessQuestion(
            id: id,
            header: header,
            question: id,
            options: options,
            allowsMultiple: false,
            allowsOther: true,
            isSecret: false,
            isRequired: true
        )
    }

    private func batch(_ id: String, requestID: String) -> HarnessQuestionBatch {
        HarnessQuestionBatch(
            id: id,
            source: .claudeControlRequest(requestID: requestID, originalInput: .object(["questions": .array([])])),
            questions: [question(id)],
            message: nil,
            createdAt: epoch
        )
    }

    func testQuestionModelsCodableRoundTripAndDefaults() throws {
        let optionValue = HarnessQuestionOption(id: "0", label: "Resumen", description: "Breve")
        let defaultOption = HarnessQuestionOption(id: "1", label: "Detalle")
        XCTAssertEqual(optionValue.id, "0")
        XCTAssertEqual(optionValue.label, "Resumen")
        XCTAssertEqual(optionValue.description, "Breve")
        XCTAssertNil(defaultOption.description)
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionOption.self, from: JSONEncoder().encode(optionValue)), optionValue)

        let plain = HarnessQuestion(id: "q", question: "¿Pregunta?")
        XCTAssertNil(plain.header)
        XCTAssertEqual(plain.options, [])
        XCTAssertFalse(plain.allowsMultiple)
        XCTAssertFalse(plain.allowsOther)
        XCTAssertFalse(plain.isSecret)
        XCTAssertTrue(plain.isRequired)
        let full = HarnessQuestion(
            id: "¿Pregunta?",
            header: "Formato",
            question: "¿Pregunta?",
            options: [optionValue, defaultOption],
            allowsMultiple: true,
            allowsOther: true,
            isSecret: true,
            isRequired: false
        )
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestion.self, from: JSONEncoder().encode(full)), full)

        let claudeSource = HarnessQuestionSource.claudeControlRequest(
            requestID: "r7",
            originalInput: .object(["questions": .array([])])
        )
        XCTAssertEqual(claudeSource.requestID, "r7")
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionSource.self, from: JSONEncoder().encode(claudeSource)), claudeSource)

        let codexSource = HarnessQuestionSource.codexServerRequest(
            id: .number(7),
            threadID: "t1",
            turnID: "turn1",
            itemID: "item1"
        )
        XCTAssertEqual(codexSource.requestID, "7")
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionSource.self, from: JSONEncoder().encode(codexSource)), codexSource)
        let codexStringSource = HarnessQuestionSource.codexServerRequest(
            id: .string("req-1"),
            threadID: "",
            turnID: "",
            itemID: ""
        )
        XCTAssertEqual(codexStringSource.requestID, "req-1")
        let acpSource = HarnessQuestionSource.acpElicitation(
            id: .string("e1"),
            sessionID: "s1",
            toolCallID: nil,
            message: "msg",
            requestedSchema: .object([:])
        )
        XCTAssertEqual(acpSource.requestID, "e1")
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionSource.self, from: JSONEncoder().encode(acpSource)), acpSource)
        let invalidSource = HarnessQuestionSource.codexServerRequest(
            id: .null,
            threadID: "",
            turnID: "",
            itemID: ""
        )
        XCTAssertEqual(invalidSource.requestID, "")

        let batch = HarnessQuestionBatch(id: "claude:r7", source: claudeSource, questions: [full])
        XCTAssertEqual(batch.createdAt, epoch)
        XCTAssertNil(batch.message)
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionBatch.self, from: JSONEncoder().encode(batch)), batch)

        let pending: HarnessPendingQuestion = batch
        XCTAssertEqual(pending, batch)

        let answer = HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"], otherText: "extra")
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionAnswer.self, from: JSONEncoder().encode(answer)), answer)
        let response = HarnessQuestionResponse(batchID: "b1", answers: [answer], isDeclined: false)
        XCTAssertEqual(response.answer(for: "q1"), answer)
        XCTAssertNil(response.answer(for: "missing"))
        XCTAssertEqual(try JSONDecoder().decode(HarnessQuestionResponse.self, from: JSONEncoder().encode(response)), response)
        XCTAssertEqual(HarnessPendingQuestionState.pending.rawValue, "pending")
        XCTAssertEqual(HarnessPendingQuestionState.answered.rawValue, "answered")
        XCTAssertEqual(HarnessPendingQuestionState.skipped.rawValue, "skipped")
        XCTAssertEqual(HarnessPendingQuestionState.expired.rawValue, "expired")
    }

    func testConversationPendingQuestionsCodableDefaultAndTolerance() throws {
        let connection = UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!
        let oldJSON = """
        {"connectionID":"\(connection.uuidString)","kind":"claudeCode","title":"Old","messages":[{"role":"user","text":"hola"}]}
        """
        let old = try JSONDecoder().decode(HarnessConversation.self, from: Data(oldJSON.utf8))
        XCTAssertEqual(old.pendingQuestions, [])
        XCTAssertEqual(HarnessConversation(connectionID: connection).pendingQuestions, [])

        let first = batch("claude:r1", requestID: "r1")
        let second = batch("claude:r2", requestID: "r2")
        let conversation = HarnessConversation(connectionID: connection, pendingQuestions: [first, second])
        let roundTrip = try JSONDecoder().decode(HarnessConversation.self, from: JSONEncoder().encode(conversation))
        XCTAssertEqual(roundTrip.pendingQuestions.map(\.id), ["claude:r1", "claude:r2"])
        XCTAssertEqual(roundTrip.pendingQuestions, [first, second])

        let malformedJSON = """
        {"connectionID":"\(connection.uuidString)","pendingQuestions":"not-an-array"}
        """
        let malformed = try JSONDecoder().decode(HarnessConversation.self, from: Data(malformedJSON.utf8))
        XCTAssertEqual(malformed.pendingQuestions, [])

        let batchData = try JSONEncoder().encode(first)
        let batchObject = try XCTUnwrap(JSONValue.parse(batchData))
        let objectData = try JSONEncoder().encode(JSONValue.object(["batch": batchObject]))
        let objectString = String(decoding: objectData, as: UTF8.self)
        let validObject = String(objectString.dropFirst("{\"batch\":".count).dropLast())
        let mixedJSON = """
        {"connectionID":"\(connection.uuidString)","pendingQuestions":[123,"bad",\(validObject),{"not":"a batch"}]}
        """
        let mixed = try JSONDecoder().decode(HarnessConversation.self, from: Data(mixedJSON.utf8))
        XCTAssertEqual(mixed.pendingQuestions.map(\.id), ["claude:r1"])

        let encoded = String(decoding: try JSONEncoder().encode(conversation), as: UTF8.self)
        XCTAssertFalse(encoded.contains("s3cr3t"))
        XCTAssertFalse(encoded.contains("\"answers\""))
    }

    func testMessageKindNewCasesRoundTripAndTolerance() throws {
        let kinds: [HarnessMessageKind] = [
            .text,
            .tool(name: "Read", detail: "src"),
            .notice("nota"),
            .questionAnswered(header: "Formato", summary: "Resumen", isSecret: false),
            .questionAnswered(header: nil, summary: "••••", isSecret: true),
            .questionSkipped,
            .questionExpired
        ]
        for kind in kinds {
            let data = try JSONEncoder().encode(kind)
            XCTAssertEqual(try JSONDecoder().decode(HarnessMessageKind.self, from: data), kind)
        }
        func typeString(_ kind: HarnessMessageKind) throws -> String? {
            let data = try JSONEncoder().encode(kind)
            return JSONValue.parse(data)?["type"]?.stringValue
        }
        XCTAssertEqual(try typeString(.questionAnswered(header: "H", summary: "S", isSecret: true)), "questionAnswered")
        XCTAssertEqual(try typeString(.questionSkipped), "questionSkipped")
        XCTAssertEqual(try typeString(.questionExpired), "questionExpired")
        XCTAssertEqual(try typeString(.notice("nota")), "notice")
        let answeredData = try JSONEncoder().encode(HarnessMessageKind.questionAnswered(header: "Formato", summary: "Resumen", isSecret: true))
        let answered = try XCTUnwrap(JSONValue.parse(answeredData))
        XCTAssertEqual(answered["header"]?.stringValue, "Formato")
        XCTAssertEqual(answered["summary"]?.stringValue, "Resumen")
        XCTAssertEqual(answered["isSecret"]?.boolValue, true)

        func decode(_ json: String) throws -> HarnessMessageKind {
            try JSONDecoder().decode(HarnessMessageKind.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try decode(#"{"type":"questionAnswered"}"#), .questionAnswered(header: nil, summary: "", isSecret: false))
        XCTAssertEqual(try decode(#"{"type":"questionAnswered","summary":"S"}"#), .questionAnswered(header: nil, summary: "S", isSecret: false))
        XCTAssertEqual(try decode(#"{"type":"questionSkipped"}"#), .questionSkipped)
        XCTAssertEqual(try decode(#"{"type":"questionExpired"}"#), .questionExpired)
        XCTAssertEqual(try decode(#"{"type":"weird"}"#), .text)
        XCTAssertEqual(try decode("{}"), .text)
        XCTAssertEqual(try decode(#"{"type":"notice"}"#), .notice(""))
        XCTAssertEqual(try decode(#"{"type":"tool"}"#), .tool(name: "", detail: nil))
    }

    func testEngineQuestionAskedCancelledSettleAndExpiry() {
        let connection = UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!
        let start = Date(timeIntervalSince1970: 100)
        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: start))
        let first = batch("claude:r1", requestID: "r1")
        let second = batch("claude:r2", requestID: "r2")
        engine.apply(.questionAsked(first), now: start)
        engine.apply(.questionAsked(first), now: start)
        engine.apply(.questionAsked(HarnessQuestionBatch(id: "claude:r1b", source: .claudeControlRequest(requestID: "r1", originalInput: .object([:])), questions: [question("q")])), now: start)
        engine.apply(.questionAsked(second), now: start)
        XCTAssertEqual(engine.pendingQuestionBatches.map(\.id), ["claude:r1", "claude:r2"])
        XCTAssertNil(engine.failure)

        engine.apply(.questionCancelled(requestID: "r2"), now: start)
        XCTAssertEqual(engine.pendingQuestionBatches.map(\.id), ["claude:r1"])
        XCTAssertEqual(engine.conversation.messages.last?.kind, .questionExpired)
        let countAfterCancel = engine.conversation.messages.count
        engine.apply(.questionCancelled(requestID: ""), now: start)
        XCTAssertEqual(engine.conversation.messages.count, countAfterCancel)

        let wrong = HarnessQuestionResponse(batchID: "claude:nope", answers: [])
        XCTAssertNil(engine.settleCurrentQuestion(response: wrong, now: start))
        XCTAssertEqual(engine.pendingQuestionBatches.map(\.id), ["claude:r1"])

        let answered = HarnessQuestionResponse(batchID: "claude:r1", answers: [HarnessQuestionAnswer(questionID: "claude:r1", selectedOptionIDs: [])])
        XCTAssertEqual(engine.settleCurrentQuestion(response: answered, now: start)?.id, "claude:r1")
        XCTAssertTrue(engine.pendingQuestionBatches.isEmpty)
        XCTAssertEqual(
            engine.conversation.messages.last?.kind,
            .questionAnswered(header: nil, summary: L("Sin respuesta", "No answer"), isSecret: false)
        )

        let third = batch("claude:r3", requestID: "r3")
        let fourth = batch("claude:r4", requestID: "r4")
        engine.apply(.questionAsked(third), now: start)
        engine.apply(.questionAsked(fourth), now: start)
        let declined = HarnessQuestionResponse(batchID: "claude:r3", isDeclined: true)
        XCTAssertEqual(engine.settleCurrentQuestion(response: declined, now: start)?.id, "claude:r3")
        XCTAssertEqual(engine.conversation.messages.last?.kind, .questionSkipped)
        XCTAssertEqual(engine.pendingQuestionBatches.map(\.id), ["claude:r4"])

        let pendingConversation = HarnessConversation(connectionID: connection, pendingQuestions: [batch("claude:r5", requestID: "r5")])
        var pendingEngine = HarnessChatEngine(conversation: pendingConversation)
        XCTAssertFalse(pendingEngine.beginTurn(prompt: "nuevo", now: start))

        var finishEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(finishEngine.beginTurn(prompt: "hola", now: start))
        finishEngine.apply(.questionAsked(batch("claude:f1", requestID: "f1")), now: start)
        finishEngine.apply(.questionAsked(batch("claude:f2", requestID: "f2")), now: start)
        _ = finishEngine.finish(exitCode: 0, now: start)
        XCTAssertTrue(finishEngine.pendingQuestionBatches.isEmpty)
        XCTAssertEqual(finishEngine.conversation.messages.filter { $0.kind == .questionExpired }.count, 2)

        var failEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(failEngine.beginTurn(prompt: "hola", now: start))
        failEngine.apply(.questionAsked(batch("claude:e1", requestID: "e1")), now: start)
        _ = failEngine.fail(.cancelled, now: start)
        XCTAssertTrue(failEngine.pendingQuestionBatches.isEmpty)
        XCTAssertEqual(failEngine.conversation.messages.last?.kind, .questionExpired)

        var cancelEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(cancelEngine.beginTurn(prompt: "hola", now: start))
        cancelEngine.apply(.questionAsked(batch("claude:c1", requestID: "c1")), now: start)
        cancelEngine.apply(.questionAsked(batch("claude:c2", requestID: "c2")), now: start)
        let removed = cancelEngine.expirePendingQuestions(now: start)
        XCTAssertEqual(removed.map(\.id), ["claude:c1", "claude:c2"])
        XCTAssertEqual(cancelEngine.conversation.messages.filter { $0.kind == .questionExpired }.count, 2)
        XCTAssertTrue(cancelEngine.expirePendingQuestions(now: start).isEmpty)

        var directCancelEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(directCancelEngine.beginTurn(prompt: "hola", now: start))
        directCancelEngine.apply(.questionAsked(batch("claude:dc1", requestID: "dc1")), now: start)
        XCTAssertTrue(directCancelEngine.cancel(now: start))
        XCTAssertTrue(directCancelEngine.pendingQuestionBatches.isEmpty)
        XCTAssertEqual(directCancelEngine.failure, .cancelled)
        XCTAssertEqual(directCancelEngine.conversation.messages.last?.kind, .questionExpired)
    }

    func testSecretMaskingAndConversationJSONNeverContainsRawSecret() throws {
        let connection = UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!
        let secretQuestion = HarnessQuestion(
            id: "Secret",
            header: "Clave",
            question: "Secret",
            options: [option("0", "Valor")],
            allowsMultiple: false,
            allowsOther: true,
            isSecret: true,
            isRequired: true
        )
        let secretBatch = HarnessQuestionBatch(
            id: "claude:secret",
            source: .claudeControlRequest(requestID: "secret", originalInput: .object([:])),
            questions: [secretQuestion]
        )
        let secretResponse = HarnessQuestionResponse(
            batchID: secretBatch.id,
            answers: [HarnessQuestionAnswer(questionID: "Secret", selectedOptionIDs: ["0"], otherText: "s3cr3t")]
        )
        let summary = HarnessQuestionPersistence.summary(for: secretBatch, response: secretResponse)
        XCTAssertEqual(summary, "Clave: \(HarnessQuestionCopy.secretMask)")
        XCTAssertTrue(summary.contains(HarnessQuestionCopy.secretMask))
        XCTAssertFalse(summary.contains("s3cr3t"))
        XCTAssertFalse(summary.contains("Valor"))
        XCTAssertEqual(HarnessQuestionPersistence.responseState(secretResponse), .answered)

        let answered = HarnessQuestionPersistence.answeredMessage(batch: secretBatch, response: secretResponse, timestamp: epoch)
        XCTAssertEqual(answered.role, .user)
        XCTAssertEqual(answered.kind, .questionAnswered(header: "Clave", summary: summary, isSecret: true))
        XCTAssertFalse(answered.text.contains("s3cr3t"))
        let encoded = String(decoding: try JSONEncoder().encode(answered), as: UTF8.self)
        XCTAssertTrue(encoded.contains("••••"))
        XCTAssertFalse(encoded.contains("s3cr3t"))

        var engine = HarnessChatEngine(conversation: HarnessConversation(connectionID: connection))
        XCTAssertTrue(engine.beginTurn(prompt: "hola", now: epoch))
        engine.apply(.questionAsked(secretBatch), now: epoch)
        _ = engine.settleCurrentQuestion(response: secretResponse, now: epoch)
        let conversationJSON = String(decoding: try JSONEncoder().encode(engine.conversation), as: UTF8.self)
        XCTAssertTrue(conversationJSON.contains("••••"))
        XCTAssertFalse(conversationJSON.contains("s3cr3t"))
        XCTAssertFalse(conversationJSON.contains("Valor"))
        XCTAssertTrue(engine.conversation.pendingQuestions.isEmpty)

        let secretDeclined = HarnessQuestionResponse(batchID: secretBatch.id, isDeclined: true)
        XCTAssertEqual(HarnessQuestionPersistence.summary(for: secretBatch, response: secretDeclined), "Clave: ••••")

        let clearQuestion = HarnessQuestion(
            id: "Formato",
            header: nil,
            question: "Formato",
            options: [option("0", "Resumen"), option("1", "Detalle")],
            allowsMultiple: true,
            allowsOther: true,
            isSecret: false,
            isRequired: true
        )
        let clearBatch = HarnessQuestionBatch(
            id: "claude:clear",
            source: .claudeControlRequest(requestID: "clear", originalInput: .object([:])),
            questions: [clearQuestion]
        )
        let clearResponse = HarnessQuestionResponse(
            batchID: clearBatch.id,
            answers: [HarnessQuestionAnswer(questionID: "Formato", selectedOptionIDs: ["1", "0"], otherText: "  Pruebas  ")]
        )
        XCTAssertEqual(HarnessQuestionPersistence.summary(for: clearBatch, response: clearResponse), "Resumen, Detalle, Pruebas")
        let declined = HarnessQuestionResponse(batchID: clearBatch.id, isDeclined: true)
        XCTAssertEqual(HarnessQuestionPersistence.responseState(declined), .skipped)
        withLanguage(.spanish) {
            XCTAssertEqual(HarnessQuestionPersistence.summary(for: clearBatch, response: declined), "Sin respuesta")
            XCTAssertEqual(HarnessQuestionPersistence.skippedMessage(timestamp: epoch).text, "Pregunta omitida")
            XCTAssertEqual(HarnessQuestionPersistence.skippedMessage(timestamp: epoch).kind, .questionSkipped)
            XCTAssertEqual(HarnessQuestionPersistence.expiredMessage(timestamp: epoch).text, "Pregunta caducada")
            XCTAssertEqual(HarnessQuestionPersistence.expiredMessage(timestamp: epoch).kind, .questionExpired)
        }
        withLanguage(.english) {
            XCTAssertEqual(HarnessQuestionPersistence.summary(for: clearBatch, response: declined), "No answer")
            XCTAssertEqual(HarnessQuestionPersistence.skippedMessage(timestamp: epoch).text, "Question skipped")
            XCTAssertEqual(HarnessQuestionPersistence.expiredMessage(timestamp: epoch).text, "Question expired")
            XCTAssertEqual(HarnessQuestionPersistence.expiredMessage(timestamp: epoch).role, .assistant)
        }
    }

    func testColdLoadExpiryAndLegacyConversation() throws {
        let connection = UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!
        let first = batch("claude:r1", requestID: "r1")
        let second = batch("claude:r2", requestID: "r2")
        let now = Date(timeIntervalSince1970: 500)
        let pendingConversation = HarnessConversation(
            connectionID: connection,
            title: "Pending",
            updatedAt: Date(timeIntervalSince1970: 100),
            pendingQuestions: [first, second]
        )
        let expired = HarnessQuestionPersistence.expireOnLoad(pendingConversation, now: now)
        XCTAssertTrue(expired.pendingQuestions.isEmpty)
        XCTAssertEqual(expired.updatedAt, now)
        XCTAssertEqual(expired.messages.filter { $0.kind == .questionExpired }.count, 2)
        XCTAssertTrue(expired.messages.allSatisfy { $0.role == .assistant })
        withLanguage(.spanish) {
            let spanishExpired = HarnessQuestionPersistence.expireOnLoad(pendingConversation, now: now)
            XCTAssertTrue(spanishExpired.messages.allSatisfy { $0.text == "Pregunta caducada" })
        }
        withLanguage(.english) {
            let englishExpired = HarnessQuestionPersistence.expireOnLoad(pendingConversation, now: now)
            XCTAssertTrue(englishExpired.messages.allSatisfy { $0.text == "Question expired" })
        }
        let unchanged = HarnessConversation(connectionID: connection, updatedAt: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(HarnessQuestionPersistence.expireOnLoad(unchanged, now: now), unchanged)

        let defaults = Fixture.defaults(function: #function)
        HarnessConversationStore.save([pendingConversation], defaults: defaults)
        let rawBeforeLoad = defaults.data(forKey: HarnessConversationStore.storageKey)
        let loaded = HarnessConversationStore.load(defaults: defaults, now: now)
        XCTAssertEqual(defaults.data(forKey: HarnessConversationStore.storageKey), rawBeforeLoad)
        let loadedConversation = try XCTUnwrap(loaded.first)
        XCTAssertTrue(loadedConversation.pendingQuestions.isEmpty)
        XCTAssertEqual(loadedConversation.messages.filter { $0.kind == .questionExpired }.count, 2)
        XCTAssertEqual(loadedConversation.updatedAt, now)
        let reloaded = HarnessConversationStore.load(defaults: defaults, now: now)
        XCTAssertEqual(reloaded.count, loaded.count)
        XCTAssertEqual(reloaded.first?.pendingQuestions, [])
        XCTAssertEqual(reloaded.first?.updatedAt, now)
        XCTAssertEqual(reloaded.first?.messages.filter { $0.kind == .questionExpired }.count, 2)
        XCTAssertEqual(defaults.data(forKey: HarnessConversationStore.storageKey), rawBeforeLoad)
        let loadedJSON = String(decoding: try JSONEncoder().encode(loadedConversation), as: UTF8.self)
        XCTAssertFalse(loadedJSON.contains("s3cr3t"))

        let legacyDefaults = Fixture.defaults(function: #function + "legacy")
        let oldJSON = """
        [{"id":"00000000-0000-4000-8000-0000000000C1","connectionID":"\(connection.uuidString)","kind":"claudeCode","title":"Old","messages":[{"role":"user","text":"hi"}],"createdAt":0,"updatedAt":0}]
        """
        legacyDefaults.set(Data(oldJSON.utf8), forKey: HarnessConversationStore.storageKey)
        let legacy = try XCTUnwrap(HarnessConversationStore.load(defaults: legacyDefaults).first)
        XCTAssertEqual(legacy.title, "Old")
        XCTAssertEqual(legacy.pendingQuestions, [])
        XCTAssertEqual(legacy.messages.count, 1)
        XCTAssertEqual(legacy.messages.first?.text, "hi")

        let roundTripDefaults = Fixture.defaults(function: #function + "roundtrip")
        let plain = HarnessConversation(connectionID: connection, title: "Plain", updatedAt: Date(timeIntervalSince1970: 200))
        HarnessConversationStore.save([plain], defaults: roundTripDefaults)
        XCTAssertEqual(HarnessConversationStore.load(defaults: roundTripDefaults).map(\.title), ["Plain"])
        XCTAssertEqual(HarnessConversationStore.upsert(plain, in: []).map(\.id), [plain.id])
        XCTAssertEqual(HarnessConversationStore.remove(id: plain.id, from: [plain]), [])
        XCTAssertEqual(HarnessConversationStore.removeAll(connectionID: connection, from: [plain]), [])
    }

    func testQuestionNotificationAlertCopyAndIdentifier() {
        let conversationID = UUID(uuidString: "00000000-0000-4000-8000-000000000201")!
        let connectionID = UUID(uuidString: "00000000-0000-4000-8000-000000000202")!
        let notice = HarnessQuestionNotice(
            conversationID: conversationID,
            connectionID: connectionID,
            title: "Refactor",
            header: "Plan",
            question: "¿Sigo con el refactor?"
        )
        XCTAssertEqual(
            HarnessQuestionAlerts.notificationID(forKey: "harness-x"),
            "opencode.turn.question.harness-x"
        )

        withLanguage(.spanish) {
            XCTAssertEqual(HarnessQuestionAlerts.title(notice), "Pregunta · Refactor")
            XCTAssertEqual(HarnessQuestionAlerts.body(notice), "Plan\n¿Sigo con el refactor?")
            let untitled = HarnessQuestionNotice(
                conversationID: conversationID,
                connectionID: connectionID,
                title: "  ",
                header: nil,
                question: "¿Seguir?"
            )
            XCTAssertEqual(HarnessQuestionAlerts.title(untitled), "Pregunta de QuackCode")
            XCTAssertEqual(HarnessQuestionAlerts.body(untitled), "¿Seguir?")
        }
        withLanguage(.english) {
            XCTAssertEqual(HarnessQuestionAlerts.title(notice), "Question · Refactor")
            XCTAssertEqual(HarnessQuestionAlerts.body(notice), "Plan\n¿Sigo con el refactor?")
            let untitled = HarnessQuestionNotice(
                conversationID: conversationID,
                connectionID: connectionID,
                title: "",
                header: " ",
                question: "Continue?"
            )
            XCTAssertEqual(HarnessQuestionAlerts.title(untitled), "QuackCode question")
            XCTAssertEqual(HarnessQuestionAlerts.body(untitled), "Continue?")
        }
    }
}
