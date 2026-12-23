import Foundation
import XCTest
@testable import QuackCodeCore

final class CodexQuestionCodecTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func a5bParams() -> JSONValue {
        .object([
            "threadId": .string("thr_1"),
            "turnId": .string("turn_1"),
            "itemId": .string("item_2"),
            "isBlocking": .bool(true),
            "autoResolutionMs": .null,
            "questions": .array([
                .object([
                    "id": .string("q1"),
                    "header": .string("Rama"),
                    "question": .string("¿Sobre qué rama trabajo?"),
                    "options": .array([
                        .object([
                            "label": .string("main"),
                            "description": .string("Rama principal")
                        ]),
                        .object([
                            "label": .string("feat/x"),
                            "description": .string("Rama de trabajo")
                        ])
                    ]),
                    "isOther": .bool(false),
                    "isSecret": .bool(false)
                ]),
                .object([
                    "id": .string("q2"),
                    "header": .string("Clave"),
                    "question": .string("Escribe el identificador"),
                    "options": .null,
                    "isOther": .bool(true),
                    "isSecret": .bool(true)
                ])
            ])
        ])
    }

    private func a5bBatch(id: JSONValue = .string("req_9")) throws -> HarnessQuestionBatch {
        let outcome = CodexQuestionCodec.parseServerRequest(
            .request(id: id, method: "item/tool/requestUserInput", params: a5bParams()),
            now: epoch
        )
        guard case .question(let batch) = outcome else {
            throw NSError(domain: "CodexQuestionCodecTests", code: 1)
        }
        return batch
    }

    private func parsedLine(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A)
        XCTAssertNotEqual(data.dropLast().last, 0x0A)
        return try XCTUnwrap(JSONValue.parse(data))
    }

    private func sourceID(_ batch: HarnessQuestionBatch) -> JSONValue? {
        guard case .codexServerRequest(let id, _, _, _) = batch.source else { return nil }
        return id
    }

    // MARK: - 1. A.5b fixture and original ids

    func testAppendixARequestUserInputParsesBatch() throws {
        let raw = #"{"jsonrpc":"2.0","id":"req_9","method":"item/tool/requestUserInput","params":{"threadId":"thr_1","turnId":"turn_1","itemId":"item_2","isBlocking":true,"autoResolutionMs":null,"questions":[{"id":"q1","header":"Rama","question":"¿Sobre qué rama trabajo?","options":[{"label":"main","description":"Rama principal"},{"label":"feat/x","description":"Rama de trabajo"}],"isOther":false,"isSecret":false},{"id":"q2","header":"Clave","question":"Escribe el identificador","options":null,"isOther":true,"isSecret":true}]}}"#
        let value = try XCTUnwrap(JSONValue.parse(Data(raw.utf8)))
        let message = try XCTUnwrap(CodexAppServerCodec.decode(value))
        let outcome = CodexQuestionCodec.parseServerRequest(message, now: epoch)
        guard case .question(let batch) = outcome else {
            return XCTFail("Expected question outcome")
        }
        XCTAssertEqual(batch.id, "codex:req_9")
        XCTAssertEqual(batch.source, .codexServerRequest(
            id: .string("req_9"),
            threadID: "thr_1",
            turnID: "turn_1",
            itemID: "item_2"
        ))
        XCTAssertEqual(batch.source.requestID, "req_9")
        XCTAssertNil(batch.message)
        XCTAssertEqual(batch.createdAt, epoch)
        XCTAssertEqual(batch.questions.count, 2)

        let q1 = batch.questions[0]
        XCTAssertEqual(q1.id, "q1")
        XCTAssertEqual(q1.header, "Rama")
        XCTAssertEqual(q1.question, "¿Sobre qué rama trabajo?")
        XCTAssertEqual(q1.options.map(\.id), ["0", "1"])
        XCTAssertEqual(q1.options.map(\.label), ["main", "feat/x"])
        XCTAssertEqual(q1.options.map(\.description), ["Rama principal", "Rama de trabajo"])
        XCTAssertFalse(q1.allowsMultiple)
        XCTAssertFalse(q1.allowsOther)
        XCTAssertFalse(q1.isSecret)
        XCTAssertTrue(q1.isRequired)

        let q2 = batch.questions[1]
        XCTAssertEqual(q2.id, "q2")
        XCTAssertEqual(q2.header, "Clave")
        XCTAssertEqual(q2.question, "Escribe el identificador")
        XCTAssertTrue(q2.options.isEmpty)
        XCTAssertFalse(q2.allowsMultiple)
        XCTAssertTrue(q2.allowsOther)
        XCTAssertTrue(q2.isSecret)
        XCTAssertTrue(q2.isRequired)

        let intBatch = try a5bBatch(id: .number(7))
        XCTAssertEqual(intBatch.id, "codex:7")
        XCTAssertEqual(intBatch.source, .codexServerRequest(
            id: .number(7),
            threadID: "thr_1",
            turnID: "turn_1",
            itemID: "item_2"
        ))
        XCTAssertEqual(intBatch.source.requestID, "7")

        for candidate in [batch, intBatch] {
            let response = HarnessQuestionResponse(batchID: candidate.id, answers: [
                HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
                HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
            ])
            let expectedID = try XCTUnwrap(sourceID(candidate))
            let answerData = CodexQuestionCodec.encodeAnswer(batch: candidate, response: response)
            let answerValue = try parsedLine(answerData)
            XCTAssertEqual(answerValue["id"], expectedID)
            let encodedAnswers = try XCTUnwrap(answerValue["result"]?["answers"]?.objectValue)
            XCTAssertEqual(encodedAnswers["q1"]?["answers"], .array([.string("main")]))
            XCTAssertEqual(encodedAnswers["q2"]?["answers"], .array([.string("abc-123")]))

            let skipValue = try parsedLine(CodexQuestionCodec.encodeSkip(batch: candidate))
            XCTAssertEqual(skipValue["id"], expectedID)

            var queue = HarnessQuestionQueue()
            XCTAssertTrue(queue.enqueue(candidate))
            let cancelled = queue.cancel(requestID: candidate.source.requestID)
            XCTAssertEqual(cancelled?.id, candidate.id)
            XCTAssertTrue(queue.isEmpty)
        }
    }

    // MARK: - 2. Tolerant question parsing

    func testOptionsNullFreeTextIsOtherIsSecretAndMissingFields() throws {
        func parse(_ questions: [JSONValue], autoResolution: JSONValue? = nil) -> HarnessQuestionBatch? {
            var params: [String: JSONValue] = [
                "threadId": .string("thr_1"),
                "turnId": .string("turn_1"),
                "itemId": .string("item_2"),
                "questions": .array(questions)
            ]
            if let autoResolution {
                params["autoResolutionMs"] = autoResolution
            }
            return CodexQuestionCodec.parseRequestUserInput(
                id: .string("r"),
                params: .object(params),
                now: epoch
            )
        }

        let nullOptions = try XCTUnwrap(parse([.object([
            "id": .string("a"),
            "header": .string("  H  "),
            "question": .string("  Pregunta  "),
            "options": .null,
            "isOther": .bool(false)
        ])]))
        XCTAssertEqual(nullOptions.questions[0].header, "H")
        XCTAssertEqual(nullOptions.questions[0].question, "  Pregunta  ")
        XCTAssertTrue(nullOptions.questions[0].options.isEmpty)
        XCTAssertTrue(nullOptions.questions[0].allowsOther)
        XCTAssertFalse(nullOptions.questions[0].isSecret)
        XCTAssertFalse(nullOptions.questions[0].allowsMultiple)

        let missingOptions = try XCTUnwrap(parse([.object([
            "id": .string("a"),
            "header": .string("   "),
            "question": .string("Q")
        ])]))
        XCTAssertNil(missingOptions.questions[0].header)
        XCTAssertTrue(missingOptions.questions[0].options.isEmpty)
        XCTAssertTrue(missingOptions.questions[0].allowsOther)

        let emptyOptions = try XCTUnwrap(parse([.object([
            "id": .string("a"),
            "question": .string("Q"),
            "options": .array([]),
            "isOther": .bool(false)
        ])]))
        XCTAssertTrue(emptyOptions.questions[0].allowsOther)

        let richQuestion = JSONValue.object([
            "id": .string("a"),
            "header": .string("  Header  "),
            "question": .string("Question"),
            "options": .array([
                .object(["label": .string("  Uno  "), "description": .string("  Desc  ")]),
                .object(["label": .string("   ")]),
                .object(["label": .number(1)]),
                .string("bad"),
                .object(["label": .string("Dos"), "description": .string("  ")]),
                .object(["label": .string("Tres"), "description": .bool(true)])
            ]),
            "isOther": .bool(true),
            "isSecret": .bool(true),
            "multiSelect": .bool(true),
            "extra": .string("ignored")
        ])
        let rich = try XCTUnwrap(parse([richQuestion], autoResolution: .number(5000)))
        XCTAssertEqual(rich.questions[0].header, "Header")
        XCTAssertEqual(rich.questions[0].options.map(\.id), ["0", "1", "2"])
        XCTAssertEqual(rich.questions[0].options.map(\.label), ["Uno", "Dos", "Tres"])
        XCTAssertEqual(rich.questions[0].options.map(\.description), ["Desc", nil, nil])
        XCTAssertTrue(rich.questions[0].allowsOther)
        XCTAssertTrue(rich.questions[0].isSecret)
        XCTAssertFalse(rich.questions[0].allowsMultiple)

        let nonOther = try XCTUnwrap(parse([.object([
            "id": .string("a"),
            "question": .string("Q"),
            "options": .array([.object(["label": .string("Uno")])]),
            "isOther": .bool(false)
        ])]))
        XCTAssertFalse(nonOther.questions[0].allowsOther)

        let skipped = try XCTUnwrap(parse([
            .object(["question": .string("missing id")]),
            .object(["id": .string(""), "question": .string("empty id")]),
            .object(["id": .string("bad-q"), "question": .string("   ")]),
            .string("not object"),
            .object(["id": .string("q1"), "question": .string("Q1")]),
            .object(["id": .string("q2"), "question": .string("Q2")]),
            .object(["id": .string("q3"), "question": .string("Q3")]),
            .object(["id": .string("q4"), "question": .string("Q4")])
        ]))
        XCTAssertEqual(skipped.questions.map(\.id), ["q1", "q2", "q3", "q4"])

        XCTAssertNil(parse([]))
        XCTAssertNil(parse([.object(["id": .string("a"), "question": .string(" ")])]))

        let invalid = CodexQuestionCodec.parseServerRequest(
            .request(id: .string("req_9"), method: "item/tool/requestUserInput", params: .object(["questions": .array([])])),
            now: epoch
        )
        guard case .invalidParams(let id, let response, let notice) = invalid else {
            return XCTFail("Expected invalidParams")
        }
        XCTAssertEqual(id, .string("req_9"))
        XCTAssertEqual(try parsedLine(response), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("req_9"),
            "error": .object([
                "code": .number(-32602),
                "message": .string("Invalid params")
            ])
        ]))
        XCTAssertEqual(notice, L(CodexAppServerCopy.invalidRequestNoticeES, CodexAppServerCopy.invalidRequestNoticeEN))
    }

    // MARK: - 3. Answer encoding

    func testAllowResponseExactJSONAndSingleSelectMapping() throws {
        let batch = try a5bBatch()
        let q1 = batch.questions[0]
        let q2 = batch.questions[1]

        XCTAssertEqual(
            CodexQuestionCodec.answerValue(question: q1, answer: HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"])),
            "main"
        )
        XCTAssertEqual(
            CodexQuestionCodec.answerValue(question: q1, answer: HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["1", "0"])),
            "main, feat/x"
        )
        XCTAssertEqual(
            CodexQuestionCodec.answerValue(question: q1, answer: HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0", "0"])),
            "main"
        )
        XCTAssertEqual(
            CodexQuestionCodec.answerValue(question: q1, answer: HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["99"])),
            ""
        )
        XCTAssertEqual(
            CodexQuestionCodec.answerValue(question: q1, answer: HarnessQuestionAnswer(questionID: "q1", otherText: "  custom  ")),
            "custom"
        )
        XCTAssertEqual(
            CodexQuestionCodec.answerValue(
                question: q1,
                answer: HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"], otherText: "  extra  ")
            ),
            "main, extra"
        )
        XCTAssertEqual(
            CodexQuestionCodec.answerValue(question: q2, answer: HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")),
            "abc-123"
        )
        XCTAssertEqual(CodexQuestionCodec.answerValue(question: q1, answer: nil), "")

        let response = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["0"]),
            HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
        ])
        let data = CodexQuestionCodec.encodeAnswer(batch: batch, response: response)
        XCTAssertEqual(try parsedLine(data), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("req_9"),
            "result": .object([
                "answers": .object([
                    "q1": .object(["answers": .array([.string("main")])]),
                    "q2": .object(["answers": .array([.string("abc-123")])])
                ])
            ])
        ]))

        let custom = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: "q1", otherText: "  escrito  "),
            HarnessQuestionAnswer(questionID: "q2", selectedOptionIDs: ["ignored"])
        ])
        let customValue = try parsedLine(CodexQuestionCodec.encodeAnswer(batch: batch, response: custom))
        XCTAssertEqual(customValue["result"]?["answers"]?["q1"]?["answers"], .array([.string("escrito")]))
        XCTAssertEqual(customValue["result"]?["answers"]?["q2"]?["answers"], .array([]))

        let empty = HarnessQuestionResponse(batchID: batch.id, answers: [])
        let emptyValue = try parsedLine(CodexQuestionCodec.encodeAnswer(batch: batch, response: empty))
        XCTAssertEqual(emptyValue["result"]?["answers"]?["q1"]?["answers"], .array([]))

        let intBatch = try a5bBatch(id: .number(7))
        let intValue = try parsedLine(CodexQuestionCodec.encodeAnswer(batch: intBatch, response: response))
        XCTAssertEqual(intValue["id"], .number(7))

        let claudeBatch = HarnessQuestionBatch(
            id: "claude:r7",
            source: .claudeControlRequest(requestID: "r7", originalInput: .object([:])),
            questions: [q1],
            createdAt: epoch
        )
        XCTAssertTrue(CodexQuestionCodec.encodeAnswer(batch: claudeBatch, response: response).isEmpty)
    }

    // MARK: - 4. Skip encoding

    func testSkipResponseEmptyArraysForEveryQuestion() throws {
        let batch = try a5bBatch()
        XCTAssertEqual(try parsedLine(CodexQuestionCodec.encodeSkip(batch: batch)), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("req_9"),
            "result": .object([
                "answers": .object([
                    "q1": .object(["answers": .array([])]),
                    "q2": .object(["answers": .array([])])
                ])
            ])
        ]))

        let intBatch = try a5bBatch(id: .number(7))
        XCTAssertEqual(try parsedLine(CodexQuestionCodec.encodeSkip(batch: intBatch))["id"], .number(7))

        let response = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: "q1", selectedOptionIDs: ["1"]),
            HarnessQuestionAnswer(questionID: "q2", otherText: "abc-123")
        ])
        let answerValue = try parsedLine(CodexQuestionCodec.encodeAnswer(batch: batch, response: response))
        XCTAssertEqual(answerValue["result"]?["answers"]?["q2"]?["answers"], .array([.string("abc-123")]))

        let claudeBatch = HarnessQuestionBatch(
            id: "claude:r7",
            source: .claudeControlRequest(requestID: "r7", originalInput: .object([:])),
            questions: batch.questions,
            createdAt: epoch
        )
        XCTAssertTrue(CodexQuestionCodec.encodeSkip(batch: claudeBatch).isEmpty)
    }

    // MARK: - 5. Unknown, approvals and id range

    func testMalformedUnknownAndExtraFieldsToleratedWithoutTrap() throws {
        let notice = L(HarnessQuestionCopy.permissionDeniedNoticeES, HarnessQuestionCopy.permissionDeniedNoticeEN)
        let ignoredMessages: [CodexAppServerMessage] = [
            .notification(method: "x", params: nil),
            .response(id: .number(0), result: .null),
            .error(id: .number(0), code: -1, message: "x")
        ]
        for message in ignoredMessages {
            XCTAssertEqual(CodexQuestionCodec.parseServerRequest(message, now: epoch), .ignored)
        }

        let unknown = CodexQuestionCodec.parseServerRequest(
            .request(id: .string("x"), method: "other/method", params: .object([:])),
            now: epoch
        )
        guard case .unknownMethod(let unknownID, let unknownResponse, let unknownNotice) = unknown else {
            return XCTFail("Expected unknownMethod")
        }
        XCTAssertEqual(unknownID, .string("x"))
        XCTAssertEqual(try parsedLine(unknownResponse), .object([
            "jsonrpc": .string("2.0"),
            "id": .string("x"),
            "error": .object([
                "code": .number(-32601),
                "message": .string("Method not found")
            ])
        ]))
        XCTAssertEqual(unknownNotice, L(CodexAppServerCopy.unsupportedRequestNoticeES, CodexAppServerCopy.unsupportedRequestNoticeEN))

        for params in [JSONValue.null, .object([:]), .object(["questions": .array([])]), .object(["questions": .string("x")])] {
            let invalid = CodexQuestionCodec.parseServerRequest(
                .request(id: .string("r"), method: "item/tool/requestUserInput", params: params),
                now: epoch
            )
            guard case .invalidParams(_, let response, let invalidNotice) = invalid else {
                return XCTFail("Expected invalidParams")
            }
            XCTAssertEqual(try parsedLine(response)["error"]?["code"], .number(-32602))
            XCTAssertEqual(invalidNotice, L(CodexAppServerCopy.invalidRequestNoticeES, CodexAppServerCopy.invalidRequestNoticeEN))
        }

        let approvals: [(JSONValue, JSONValue, String)] = [
            (
                .string("req_10"),
                .object(["decision": .string("decline")]),
                "item/commandExecution/requestApproval"
            ),
            (
                .number(7),
                .object(["decision": .string("decline")]),
                "item/fileChange/requestApproval"
            ),
            (
                .string("req_11"),
                .object(["permissions": .object([:]), "scope": .string("turn")]),
                "item/permissions/requestApproval"
            ),
            (
                .number(8),
                .object(["action": .string("decline")]),
                "mcpServer/elicitation/request"
            )
        ]
        for (id, expectedResult, method) in approvals {
            let outcome = CodexQuestionCodec.parseServerRequest(
                .request(id: id, method: method, params: .object([:])),
                now: epoch
            )
            guard case .autoDecline(let outcomeID, let response, let outcomeNotice) = outcome else {
                return XCTFail("Expected autoDecline for \(method)")
            }
            XCTAssertEqual(outcomeID, id)
            XCTAssertEqual(outcomeNotice, notice)
            XCTAssertEqual(try parsedLine(response), .object([
                "jsonrpc": .string("2.0"),
                "id": id,
                "result": expectedResult
            ]))
            if case .question = outcome {
                XCTFail("Approval must never be a question")
            }
        }

        XCTAssertEqual(CodexQuestionCodec.requestIDString(.string("req_9")), "req_9")
        XCTAssertEqual(CodexQuestionCodec.requestIDString(.number(7)), "7")
        XCTAssertEqual(CodexQuestionCodec.requestIDString(.number(-7)), "-7")
        XCTAssertNil(CodexQuestionCodec.requestIDString(.string("")))
        for invalid in [
            JSONValue.number(1.5),
            .number(1e30),
            .number(-1e30),
            .number(9.3e18),
            .bool(true),
            .null,
            .object([:]),
            .array([])
        ] {
            XCTAssertNil(CodexQuestionCodec.requestIDString(invalid))
            XCTAssertNil(CodexQuestionCodec.parseRequestUserInput(id: invalid, params: a5bParams(), now: epoch))
        }
    }
}
