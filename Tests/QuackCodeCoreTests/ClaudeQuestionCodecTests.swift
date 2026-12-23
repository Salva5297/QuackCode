import Foundation
import XCTest
@testable import QuackCodeCore

final class ClaudeQuestionCodecTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func fixtureValue() -> JSONValue {
        Fixture.json(#"""
        {
          "type": "control_request",
          "request_id": "r7",
          "request": {
            "subtype": "can_use_tool",
            "tool_name": "AskUserQuestion",
            "input": {
              "questions": [
                {
                  "question": "¿Qué formato de salida prefieres?",
                  "header": "Formato",
                  "options": [
                    {"label": "Resumen", "description": "Solo los puntos clave"},
                    {"label": "Detalle", "description": "Explicación completa"}
                  ],
                  "multiSelect": false
                },
                {
                  "question": "¿Qué secciones incluyo?",
                  "header": "Secciones",
                  "options": [
                    {"label": "Introducción", "description": "Contexto"},
                    {"label": "Conclusión", "description": "Siguientes pasos"}
                  ],
                  "multiSelect": true
                }
              ]
            }
          }
        }
        """#)
    }

    private func fixtureBatch() -> HarnessQuestionBatch {
        guard case .question(let batch) = ClaudeQuestionCodec.parseControlRequest(fixtureValue()) else {
            fatalError("Fixture must parse as a Claude question batch")
        }
        return batch
    }

    private func value(_ object: [String: Any]) -> JSONValue {
        let data = try! JSONSerialization.data(withJSONObject: object)
        return JSONValue.parse(data)!
    }

    private func requestValue(
        requestID: Any = "r7",
        toolName: String = ClaudeQuestionCodec.askUserQuestionToolName,
        questions: [[String: Any]]? = nil,
        extraRequest: [String: Any] = [:]
    ) -> JSONValue {
        var request: [String: Any] = [
            "subtype": "can_use_tool",
            "tool_name": toolName
        ]
        if let questions {
            request["input"] = ["questions": questions]
        }
        for (key, entryValue) in extraRequest {
            request[key] = entryValue
        }
        return value([
            "type": "control_request",
            "request_id": requestID,
            "request": request
        ])
    }

    private func questionObject(
        _ question: String,
        header: Any? = nil,
        options: [Any]? = nil,
        multiSelect: Any? = nil
    ) -> [String: Any] {
        var object: [String: Any] = ["question": question]
        if let header { object["header"] = header }
        if let options { object["options"] = options }
        if let multiSelect { object["multiSelect"] = multiSelect }
        return object
    }

    func testFixtureControlRequestParsesBatch() {
        let inputValue = Fixture.json(#"""
        {"questions":[{"question":"¿Qué formato de salida prefieres?","header":"Formato","options":[{"label":"Resumen","description":"Solo los puntos clave"},{"label":"Detalle","description":"Explicación completa"}],"multiSelect":false},{"question":"¿Qué secciones incluyo?","header":"Secciones","options":[{"label":"Introducción","description":"Contexto"},{"label":"Conclusión","description":"Siguientes pasos"}],"multiSelect":true}]}
        """#)
        guard case .question(let batch) = ClaudeQuestionCodec.parseControlRequest(fixtureValue()) else {
            return XCTFail("Expected question outcome")
        }
        XCTAssertEqual(batch.id, "claude:r7")
        XCTAssertEqual(batch.source, .claudeControlRequest(requestID: "r7", originalInput: inputValue))
        XCTAssertEqual(batch.createdAt, epoch)
        XCTAssertNil(batch.message)
        XCTAssertEqual(batch.questions.count, 2)

        let first = batch.questions[0]
        XCTAssertEqual(first.id, "¿Qué formato de salida prefieres?")
        XCTAssertEqual(first.question, "¿Qué formato de salida prefieres?")
        XCTAssertEqual(first.header, "Formato")
        XCTAssertEqual(first.options, [
            HarnessQuestionOption(id: "0", label: "Resumen", description: "Solo los puntos clave"),
            HarnessQuestionOption(id: "1", label: "Detalle", description: "Explicación completa")
        ])
        XCTAssertFalse(first.allowsMultiple)
        XCTAssertTrue(first.allowsOther)
        XCTAssertFalse(first.isSecret)
        XCTAssertTrue(first.isRequired)

        let second = batch.questions[1]
        XCTAssertEqual(second.id, "¿Qué secciones incluyo?")
        XCTAssertEqual(second.header, "Secciones")
        XCTAssertEqual(second.options.map(\.id), ["0", "1"])
        XCTAssertEqual(second.options.map(\.label), ["Introducción", "Conclusión"])
        XCTAssertTrue(second.allowsMultiple)
        XCTAssertTrue(second.allowsOther)
    }

    func testAllowResponseExactJSONAndAnswerCombinations() throws {
        let batch = fixtureBatch()
        guard case .claudeControlRequest(_, let originalInput) = batch.source else {
            return XCTFail("Expected Claude source")
        }
        let first = batch.questions[0]
        let second = batch.questions[1]
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["0"])), "Resumen")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["1"])), "Detalle")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: second, answer: HarnessQuestionAnswer(questionID: second.id, selectedOptionIDs: ["1", "0"])), "Introducción, Conclusión")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: second, answer: HarnessQuestionAnswer(questionID: second.id, selectedOptionIDs: ["1", "0"], otherText: "  Pruebas  ")), "Introducción, Conclusión, Pruebas")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: HarnessQuestionAnswer(questionID: first.id, otherText: "  Otro  ")), "Otro")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: second, answer: HarnessQuestionAnswer(questionID: second.id, selectedOptionIDs: ["0", "0"])), "Introducción")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["9"])), "")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: nil), "")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: HarnessQuestionAnswer(questionID: first.id)), "")
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: first, answer: HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["unknown"])), "")
        let secretQuestion = HarnessQuestion(
            id: "secret",
            header: nil,
            question: "secret",
            options: [HarnessQuestionOption(id: "0", label: "Secreto")],
            allowsMultiple: false,
            allowsOther: true,
            isSecret: true,
            isRequired: true
        )
        XCTAssertEqual(ClaudeQuestionCodec.answerValue(question: secretQuestion, answer: HarnessQuestionAnswer(questionID: "secret", selectedOptionIDs: ["0"])), "Secreto")

        let response = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["0"]),
            HarnessQuestionAnswer(questionID: second.id, selectedOptionIDs: ["0"], otherText: "  Pruebas  ")
        ])
        let data = ClaudeQuestionCodec.encodeAllow(batch: batch, response: response)
        XCTAssertEqual(data.last, 0x0A)
        XCTAssertNotEqual(data.dropLast().last, 0x0A)
        var expectedInput = try XCTUnwrap(originalInput.objectValue)
        expectedInput["answers"] = .object([
            "¿Qué formato de salida prefieres?": .string("Resumen"),
            "¿Qué secciones incluyo?": .string("Introducción, Pruebas")
        ])
        let expected: JSONValue = .object([
            "type": .string("control_response"),
            "response": .object([
                "subtype": .string("success"),
                "request_id": .string("r7"),
                "response": .object([
                    "behavior": .string("allow"),
                    "updatedInput": .object(expectedInput)
                ])
            ])
        ])
        XCTAssertEqual(JSONValue.parse(data), expected)

        let customOnly = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: first.id, otherText: "Otro"),
            HarnessQuestionAnswer(questionID: second.id, selectedOptionIDs: ["1", "0"], otherText: "Pruebas")
        ])
        let customData = ClaudeQuestionCodec.encodeAllow(batch: batch, response: customOnly)
        let customParsed = try XCTUnwrap(JSONValue.parse(customData))
        let customAnswers = customParsed["response"]?["response"]?["updatedInput"]?["answers"]
        XCTAssertEqual(customAnswers?["¿Qué formato de salida prefieres?"]?.stringValue, "Otro")
        XCTAssertEqual(customAnswers?["¿Qué secciones incluyo?"]?.stringValue, "Introducción, Conclusión, Pruebas")

        let emptyResponse = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["9"])
        ])
        let emptyData = ClaudeQuestionCodec.encodeAllow(batch: batch, response: emptyResponse)
        let emptyParsed = try XCTUnwrap(JSONValue.parse(emptyData))
        let emptyAnswers = emptyParsed["response"]?["response"]?["updatedInput"]?["answers"]
        XCTAssertEqual(emptyAnswers?["¿Qué formato de salida prefieres?"]?.stringValue, "")
        XCTAssertEqual(emptyAnswers?["¿Qué secciones incluyo?"]?.stringValue, "")

        var original = try XCTUnwrap(originalInput.objectValue)
        original["extra"] = .string("keep")
        original["answers"] = .object(["old": .string("value")])
        let extraBatch = HarnessQuestionBatch(
            id: batch.id,
            source: .claudeControlRequest(requestID: "r7", originalInput: .object(original)),
            questions: batch.questions,
            createdAt: epoch
        )
        let extraResponse = HarnessQuestionResponse(batchID: batch.id, answers: [
            HarnessQuestionAnswer(questionID: first.id, selectedOptionIDs: ["0"]),
            HarnessQuestionAnswer(questionID: "unknown", selectedOptionIDs: ["0"])
        ])
        let extraData = ClaudeQuestionCodec.encodeAllow(batch: extraBatch, response: extraResponse)
        let extraParsed = try XCTUnwrap(JSONValue.parse(extraData))
        let updated = extraParsed["response"]?["response"]?["updatedInput"]
        XCTAssertEqual(updated?["extra"]?.stringValue, "keep")
        let answers = updated?["answers"]?.objectValue
        XCTAssertNil(answers?["old"])
        XCTAssertEqual(answers?["¿Qué formato de salida prefieres?"]?.stringValue, "Resumen")
        XCTAssertEqual(answers?["¿Qué secciones incluyo?"]?.stringValue, "")
    }

    func testDenyAutoDenyAndCancellationOutcomes() throws {
        let batch = fixtureBatch()
        let denyData = ClaudeQuestionCodec.encodeDeny(batch: batch)
        XCTAssertEqual(denyData.last, 0x0A)
        XCTAssertNotEqual(denyData.dropLast().last, 0x0A)
        let denyExpected: JSONValue = .object([
            "type": .string("control_response"),
            "response": .object([
                "subtype": .string("success"),
                "request_id": .string("r7"),
                "response": .object([
                    "behavior": .string("deny"),
                    "message": .string("The user declined to answer.")
                ])
            ])
        ])
        XCTAssertEqual(JSONValue.parse(denyData), denyExpected)

        let autoDenyData = ClaudeQuestionCodec.encodeAutoDeny(requestID: "r8")
        XCTAssertEqual(autoDenyData.last, 0x0A)
        let autoDenyExpected: JSONValue = .object([
            "type": .string("control_response"),
            "response": .object([
                "subtype": .string("success"),
                "request_id": .string("r8"),
                "response": .object([
                    "behavior": .string("deny"),
                    "message": .string("Tool approval is not available in this client.")
                ])
            ])
        ])
        XCTAssertEqual(JSONValue.parse(autoDenyData), autoDenyExpected)

        let bashValue = value([
            "type": "control_request",
            "request_id": "r8",
            "request": ["subtype": "can_use_tool", "tool_name": "Bash", "input": ["command": "ls"]]
        ])
        let expectedNotice = L(HarnessQuestionCopy.permissionDeniedNoticeES, HarnessQuestionCopy.permissionDeniedNoticeEN)
        guard case .autoDeny(let requestID, let response, let notice) = ClaudeQuestionCodec.parseControlRequest(bashValue) else {
            return XCTFail("Expected autoDeny")
        }
        XCTAssertEqual(requestID, "r8")
        XCTAssertEqual(JSONValue.parse(response), autoDenyExpected)
        XCTAssertEqual(notice, expectedNotice)

        let cancelValue = value(["type": "control_cancel_request", "request_id": "r7"])
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(cancelValue), .cancel(requestID: "r7"))
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_request", "request_id": "r1", "request": ["subtype": "unknown"]])), .ignored)
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_request", "request_id": "r1", "request": ["subtype": "can_use_tool"]])), .ignored)
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_cancel_request"])), .ignored)

        let codexBatch = HarnessQuestionBatch(
            id: "codex:1",
            source: .codexServerRequest(id: .number(1), threadID: "t", turnID: "u", itemID: "i"),
            questions: batch.questions
        )
        XCTAssertEqual(ClaudeQuestionCodec.encodeAllow(batch: codexBatch, response: HarnessQuestionResponse(batchID: codexBatch.id)), Data())
        XCTAssertEqual(ClaudeQuestionCodec.encodeDeny(batch: codexBatch), Data())
    }

    func testMalformedAndTolerantParsing() {
        let ignoredValues: [JSONValue] = [
            .null,
            .string("text"),
            .object([:]),
            value(["type": "control_request"]),
            value(["type": "control_request", "request_id": "r1"]),
            value(["type": "control_request", "request_id": "r1", "request": "bad"]),
            value(["type": "control_request", "request_id": "r1", "request": ["subtype": "other"]]),
            requestValue(toolName: "AskUserQuestion", questions: nil),
            requestValue(toolName: "AskUserQuestion", questions: []),
            value(["type": "control_cancel_request", "request_id": ""]),
            value(["type": "control_cancel_request", "request_id": ["bad"]]),
            value(["type": "control_cancel_request", "request_id": 7.5]),
            value(["type": "control_request", "request_id": 7.5, "request": ["subtype": "can_use_tool", "tool_name": "Bash"]])
        ]
        for candidate in ignoredValues {
            XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(candidate), .ignored)
        }

        let malformedQuestions: [[String: Any]] = [
            ["question": "  "],
            ["question": 5],
            ["options": [["label": "Sin pregunta"]]],
            questionObject(" Válida 1 ", header: "  Formato  ", options: [
                ["label": "  Resumen  ", "description": "  Breve  "],
                ["label": "   "],
                ["label": "   ", "description": "ignored"],
                "not-an-object",
                ["description": "missing label"],
                ["label": "Detalle", "description": "   "]
            ], multiSelect: "yes"),
            questionObject("Segunda", header: "", options: [
                ["label": "Repetida"],
                ["label": "Repetida"]
            ]),
            questionObject("Tercera", header: "123456789012345", options: [
                ["label": "A", "description": 7]
            ]),
            questionObject("Cuarta"),
            questionObject("Quinta")
        ]
        let parsed = requestValue(questions: malformedQuestions)
        guard case .question(let batch) = ClaudeQuestionCodec.parseControlRequest(parsed) else {
            return XCTFail("Expected tolerant batch")
        }
        XCTAssertEqual(batch.questions.map(\.question), [" Válida 1 ", "Segunda", "Tercera", "Cuarta", "Quinta"])
        XCTAssertEqual(batch.questions[0].id, " Válida 1 ")
        XCTAssertEqual(batch.questions[0].header, "Formato")
        XCTAssertEqual(batch.questions[0].options.map(\.id), ["0", "1"])
        XCTAssertEqual(batch.questions[0].options.map(\.label), ["Resumen", "Detalle"])
        XCTAssertEqual(batch.questions[0].options[0].description, "Breve")
        XCTAssertNil(batch.questions[0].options[1].description)
        XCTAssertEqual(batch.questions[1].header, nil)
        XCTAssertEqual(batch.questions[1].options.map(\.id), ["0", "1"])
        XCTAssertEqual(batch.questions[1].options.map(\.label), ["Repetida", "Repetida"])
        XCTAssertEqual(batch.questions[2].header, "123456789012")
        XCTAssertEqual(batch.questions[2].options.count, 1)
        XCTAssertEqual(batch.questions[3].options, [])
        XCTAssertEqual(batch.questions[0].allowsMultiple, false)
        XCTAssertEqual(batch.source.requestID, "r7")

        let integerRequest = requestValue(requestID: 7, questions: [questionObject("Q")])
        guard case .question(let integerBatch) = ClaudeQuestionCodec.parseControlRequest(integerRequest) else {
            return XCTFail("Integer request_id must parse")
        }
        XCTAssertEqual(integerBatch.id, "claude:7")
        XCTAssertEqual(integerBatch.source.requestID, "7")
        let integerCancel = value(["type": "control_cancel_request", "request_id": 7])
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(integerCancel), .cancel(requestID: "7"))
    }

    func testInteractiveCommandBuilderAndInitialUserMessage() throws {
        let connection = HarnessConnection(
            id: UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!,
            name: "Claude",
            kind: .claudeCode,
            host: "mac.local",
            port: 22,
            username: "ana",
            directory: "/Users/ana/proyecto",
            command: "/usr/local/bin/claude",
            model: "claude-sonnet-4-5",
            posture: .readOnly,
            isDemo: false,
            lastChecked: nil,
            lastVersion: nil
        )
        let resume = "11111111-1111-4111-8111-111111111111"
        let nonce = "0123456789abcdef"
        let script = ClaudeInteractiveCommandBuilder.interactiveRun(
            connection: connection,
            resumeSessionID: resume,
            nonce: nonce
        )
        let expected = [
            "# qc:claude-interactive",
            "cd '/Users/ana/proyecto' && '/usr/local/bin/claude' -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages --model 'claude-sonnet-4-5' --permission-mode plan --resume '\(resume)'; printf '\\n__QC_DONE_\(nonce) %d\\n' $?"
        ].joined(separator: "\n")
        XCTAssertEqual(script, expected)
        XCTAssertEqual(script.split(separator: "\n").count, 2)
        XCTAssertFalse(script.contains("--permission-prompt-tool"))
        XCTAssertFalse(script.contains("--dangerously-skip-permissions"))
        XCTAssertFalse(script.contains("--allow-dangerously-skip-permissions"))
        XCTAssertFalse(script.contains("--allowedTools"))
        XCTAssertFalse(script.contains("--continue"))
        XCTAssertFalse(script.contains("-- '"))
        XCTAssertFalse(script.contains("Revisa"))

        var writeConnection = connection
        writeConnection.posture = .workspaceWrite
        let writeScript = ClaudeInteractiveCommandBuilder.interactiveRun(connection: writeConnection, resumeSessionID: nil, nonce: nonce)
        XCTAssertTrue(writeScript.contains("--permission-mode acceptEdits"))
        XCTAssertFalse(writeScript.contains("--resume"))

        var noModel = connection
        noModel.model = nil
        XCTAssertFalse(ClaudeInteractiveCommandBuilder.interactiveRun(connection: noModel, resumeSessionID: nil, nonce: nonce).contains("--model"))
        noModel.model = "   "
        XCTAssertFalse(ClaudeInteractiveCommandBuilder.interactiveRun(connection: noModel, resumeSessionID: nil, nonce: nonce).contains("--model"))
        XCTAssertFalse(ClaudeInteractiveCommandBuilder.interactiveRun(connection: connection, resumeSessionID: "bad\nid", nonce: nonce).contains("--resume"))
        XCTAssertFalse(ClaudeInteractiveCommandBuilder.interactiveRun(connection: connection, resumeSessionID: "bad\u{7F}id", nonce: nonce).contains("--resume"))

        let prompt = "Revisa \"esto\"\n- y ñ"
        let message = ClaudeInteractiveInput.userMessage(prompt: prompt)
        XCTAssertEqual(message.last, 0x0A)
        XCTAssertNotEqual(message.dropLast().last, 0x0A)
        let expectedMessage: JSONValue = .object([
            "type": .string("user"),
            "message": .object([
                "role": .string("user"),
                "content": .array([
                    .object([
                        "type": .string("text"),
                        "text": .string(prompt)
                    ])
                ])
            ]),
            "parent_tool_use_id": .null,
            "session_id": .string("")
        ])
        XCTAssertEqual(JSONValue.parse(message), expectedMessage)

        let oneShot = ClaudeHarnessCommandBuilder.run(prompt: "Revisa", connection: connection, resumeSessionID: nil, nonce: nonce)
        XCTAssertTrue(oneShot.contains("-- 'Revisa'"))
        XCTAssertTrue(oneShot.contains("# qc:claude-run"))
    }

    func testFallbackPolicyAndCopy() {
        XCTAssertTrue(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: 1, failed: false, cancelled: false, askedQuestion: false, alreadyFellBack: false))
        XCTAssertTrue(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: nil, failed: true, cancelled: false, askedQuestion: false, alreadyFellBack: false))
        XCTAssertTrue(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: 0, failed: false, cancelled: false, askedQuestion: false, alreadyFellBack: false))
        XCTAssertFalse(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: true, exitCode: 1, failed: false, cancelled: false, askedQuestion: false, alreadyFellBack: false))
        XCTAssertFalse(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: 1, failed: false, cancelled: true, askedQuestion: false, alreadyFellBack: false))
        XCTAssertFalse(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: 1, failed: false, cancelled: false, askedQuestion: true, alreadyFellBack: false))
        XCTAssertFalse(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: false, exitCode: 1, failed: false, cancelled: false, askedQuestion: false, alreadyFellBack: true))
        XCTAssertFalse(ClaudeInteractiveFallback.shouldUseOneShot(sawInit: true, exitCode: nil, failed: true, cancelled: true, askedQuestion: true, alreadyFellBack: true))

        XCTAssertEqual(HarnessQuestionCopy.secretMask, "••••")
        XCTAssertEqual(HarnessQuestionCopy.declinedMessage, "The user declined to answer.")
        XCTAssertEqual(HarnessQuestionCopy.toolApprovalUnavailableMessage, "Tool approval is not available in this client.")
        XCTAssertEqual(HarnessQuestionCopy.permissionDeniedNoticeES, "La aprobación de herramientas no está disponible; se denegó la petición.")
        XCTAssertEqual(HarnessQuestionCopy.permissionDeniedNoticeEN, "Tool approval is not available; the request was denied.")
        XCTAssertEqual(HarnessQuestionCopy.questionsUnavailableES, "Preguntas no disponibles en esta versión; usando el modo de un solo paso.")
        XCTAssertEqual(HarnessQuestionCopy.questionsUnavailableEN, "Questions unavailable in this version; using one-shot mode.")
        XCTAssertEqual(HarnessQuestionCopy.writeFailedES, "No se pudo enviar la respuesta. Inténtalo de nuevo.")
        XCTAssertEqual(HarnessQuestionCopy.writeFailedEN, "Could not send the answer. Try again.")
        XCTAssertEqual(HarnessQuestionCopy.sendFailedES, "No se pudo enviar la respuesta.")
        XCTAssertEqual(HarnessQuestionCopy.sendFailedEN, "Could not send the answer.")
        XCTAssertEqual(ClaudeQuestionCodec.askUserQuestionToolName, "AskUserQuestion")
        XCTAssertNotEqual(HarnessQuestionCopy.questionsUnavailableES, HarnessQuestionCopy.questionsUnavailableEN)
    }

    func testControlRequestOutcomeAndOptionOrdering() {
        let questions = [
            questionObject("¿Pregunta con espacios?  ", options: [
                ["label": "  "],
                ["label": "A"],
                ["label": "A", "description": " dup"],
                ["label": "B"]
            ]),
            questionObject("Otra", options: [["label": "Uno"], ["label": "Dos"], ["label": "Tres"]])
        ]
        let parsedValue = requestValue(requestID: "r10", questions: questions)
        guard case .question(let batch) = ClaudeQuestionCodec.parseControlRequest(parsedValue) else {
            return XCTFail("Expected batch")
        }
        XCTAssertEqual(batch.id, "claude:r10")
        XCTAssertEqual(batch.questions[0].question, "¿Pregunta con espacios?  ")
        XCTAssertEqual(batch.questions[0].id, "¿Pregunta con espacios?  ")
        XCTAssertEqual(batch.questions[0].options.map(\.id), ["0", "1", "2"])
        XCTAssertEqual(batch.questions[0].options.map(\.label), ["A", "A", "B"])
        XCTAssertEqual(batch.questions[1].options.map(\.id), ["0", "1", "2"])

        let integerRequest = requestValue(requestID: 8, toolName: ClaudeQuestionCodec.askUserQuestionToolName, questions: [questionObject("Q")])
        guard case .question(let integerBatch) = ClaudeQuestionCodec.parseControlRequest(integerRequest) else {
            return XCTFail("Expected integer request batch")
        }
        XCTAssertEqual(integerBatch.id, "claude:8")
        XCTAssertEqual(integerBatch.source.requestID, "8")

        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_request", "request_id": "r7", "request": ["subtype": "can_use_tool", "tool_name": "AskUserQuestion"]])), .ignored)
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "unknown_event"])), .ignored)
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_cancel_request", "request_id": 0])), .cancel(requestID: "0"))
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_cancel_request", "request_id": ""])), .ignored)
        XCTAssertEqual(ClaudeQuestionCodec.parseControlRequest(value(["type": "control_request", "request_id": 7.5, "request": ["subtype": "can_use_tool", "tool_name": "Bash"]])), .ignored)
    }
}
