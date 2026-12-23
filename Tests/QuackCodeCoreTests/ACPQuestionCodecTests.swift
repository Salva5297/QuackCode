import Foundation
import XCTest
@testable import QuackCodeCore

final class ACPQuestionCodecTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 0)

    private func a7Parameters() -> JSONValue {
        .object([
            "sessionId": .string("sess_1"),
            "mode": .string("form"),
            "message": .string("Configura el release"),
            "requestedSchema": .object([
                "type": .string("object"),
                "properties": .object([
                    "strategy": .object([
                        "type": .string("string"),
                        "title": .string("Estrategia"),
                        "description": .string("Cómo publicar"),
                        "enum": .array([
                            .string("conservative"),
                            .string("balanced"),
                            .string("aggressive")
                        ])
                    ]),
                    "channels": .object([
                        "type": .string("array"),
                        "title": .string("Canales"),
                        "description": .string("Puedes elegir varios"),
                        "items": .object([
                            "type": .string("string"),
                            "enum": .array([.string("TestFlight"), .string("App Store")])
                        ])
                    ]),
                    "notes": .object([
                        "type": .string("string"),
                        "title": .string("Notas"),
                        "description": .string("Detalles opcionales")
                    ])
                ]),
                "required": .array([.string("strategy")])
            ])
        ])
    }

    private func a7Batch(id: JSONValue = .number(43)) throws -> HarnessQuestionBatch {
        let outcome = ACPQuestionCodec.parseElicitation(id: id, params: a7Parameters(), now: epoch)
        guard case .question(let batch) = outcome else {
            throw NSError(domain: "ACPQuestionCodecTests", code: 1)
        }
        return batch
    }

    private func batch(
        properties: [String: JSONValue],
        required: JSONValue? = nil,
        id: JSONValue = .number(7),
        message: JSONValue? = nil
    ) throws -> HarnessQuestionBatch {
        var params: [String: JSONValue] = [
            "mode": .string("form"),
            "requestedSchema": .object([
                "type": .string("object"),
                "properties": .object(properties)
            ])
        ]
        if let required {
            params["requestedSchema"] = .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": required
            ])
        }
        if let message {
            params["message"] = message
        }
        let outcome = ACPQuestionCodec.parseElicitation(id: id, params: .object(params), now: epoch)
        guard case .question(let batch) = outcome else {
            throw NSError(domain: "ACPQuestionCodecTests", code: 2)
        }
        return batch
    }

    private func parsedLine(_ data: Data) throws -> JSONValue {
        XCTAssertTrue(data.last == 0x0A)
        XCTAssertNotEqual(data.dropLast().last, 0x0A)
        return try XCTUnwrap(JSONValue.parse(data))
    }

    private func sourceID(_ batch: HarnessQuestionBatch) -> JSONValue? {
        guard case .acpElicitation(let id, _, _, _, _) = batch.source else { return nil }
        return id
    }

    private func nonACPBatch() -> HarnessQuestionBatch {
        HarnessQuestionBatch(
            id: "codex:req_1",
            source: .codexServerRequest(
                id: .string("req_1"),
                threadID: "thr_1",
                turnID: "turn_1",
                itemID: "item_1"
            ),
            questions: [HarnessQuestion(id: "q1", header: "Q", question: "Q", allowsOther: true)],
            createdAt: epoch
        )
    }

    // MARK: - 1. A.7 mapping and sorted properties

    func testAppendixAElicitationMapsBatchAndSortedQuestions() throws {
        let raw = #"{"jsonrpc":"2.0","id":43,"method":"elicitation/create","params":{"sessionId":"sess_1","mode":"form","message":"Configura el release","requestedSchema":{"type":"object","properties":{"strategy":{"type":"string","title":"Estrategia","description":"Cómo publicar","enum":["conservative","balanced","aggressive"]},"channels":{"type":"array","title":"Canales","description":"Puedes elegir varios","items":{"type":"string","enum":["TestFlight","App Store"]}},"notes":{"type":"string","title":"Notas","description":"Detalles opcionales"}},"required":["strategy"]}}}"#
        let value = try XCTUnwrap(JSONValue.parse(Data(raw.utf8)))
        let message = try XCTUnwrap(ACPCodec.decode(value))
        let outcome = ACPQuestionCodec.parseElicitation(message, now: epoch)
        guard case .question(let batch) = outcome else {
            return XCTFail("Expected question outcome")
        }
        XCTAssertEqual(batch.id, "acp:43")
        XCTAssertEqual(batch.source, .acpElicitation(
            id: .number(43),
            sessionID: "sess_1",
            toolCallID: nil,
            message: "Configura el release",
            requestedSchema: a7Parameters()["requestedSchema"] ?? .null
        ))
        XCTAssertEqual(batch.source.requestID, "43")
        XCTAssertEqual(batch.message, "Configura el release")
        XCTAssertEqual(batch.createdAt, epoch)
        XCTAssertEqual(batch.questions.map(\.id), ["channels", "notes", "strategy"])

        let channels = batch.questions[0]
        XCTAssertEqual(channels.header, "Canales")
        XCTAssertEqual(channels.question, "Puedes elegir varios")
        XCTAssertEqual(channels.options.map(\.id), ["0", "1"])
        XCTAssertEqual(channels.options.map(\.label), ["TestFlight", "App Store"])
        XCTAssertEqual(channels.options.map(\.description), [nil, nil])
        XCTAssertTrue(channels.allowsMultiple)
        XCTAssertFalse(channels.allowsOther)
        XCTAssertFalse(channels.isSecret)
        XCTAssertFalse(channels.isRequired)

        let notes = batch.questions[1]
        XCTAssertEqual(notes.header, "Notas")
        XCTAssertEqual(notes.question, "Detalles opcionales")
        XCTAssertTrue(notes.options.isEmpty)
        XCTAssertFalse(notes.allowsMultiple)
        XCTAssertTrue(notes.allowsOther)
        XCTAssertFalse(notes.isSecret)
        XCTAssertFalse(notes.isRequired)

        let strategy = batch.questions[2]
        XCTAssertEqual(strategy.header, "Estrategia")
        XCTAssertEqual(strategy.question, "Cómo publicar")
        XCTAssertEqual(strategy.options.map(\.id), ["0", "1", "2"])
        XCTAssertEqual(strategy.options.map(\.label), ["conservative", "balanced", "aggressive"])
        XCTAssertFalse(strategy.allowsMultiple)
        XCTAssertFalse(strategy.allowsOther)
        XCTAssertFalse(strategy.isSecret)
        XCTAssertTrue(strategy.isRequired)

        let stringBatch = try a7Batch(id: .string("el_1"))
        XCTAssertEqual(stringBatch.id, "acp:el_1")
        XCTAssertEqual(stringBatch.source, .acpElicitation(
            id: .string("el_1"),
            sessionID: "sess_1",
            toolCallID: nil,
            message: "Configura el release",
            requestedSchema: a7Parameters()["requestedSchema"] ?? .null
        ))
        XCTAssertEqual(stringBatch.source.requestID, "el_1")
    }

    // MARK: - 2. Property mapping details

    func testStringEnumFreeTextBooleanNumericPasswordRequiredAndMessage() throws {
        let properties: [String: JSONValue] = [
            "choice": .object([
                "type": .string("string"),
                "title": .string("  Elige  "),
                "description": .string("  Descripción  "),
                "enum": .array([.string("  uno  "), .string("dos")]),
                "enumDescriptions": .array([.string("  Primera  "), .string(" ")]),
                "enumNames": .array([.string("Nombre uno"), .string("  Nombre dos  ")])
            ]),
            "free": .object([
                "type": .string("string"),
                "description": .string("  Libre  ")
            ]),
            "flag": .object([
                "type": .string("boolean"),
                "title": .string("  Activo  "),
                "format": .string("password")
            ]),
            "count": .object([
                "type": .string("integer"),
                "title": .string("Cuántos")
            ]),
            "ratio": .object([
                "type": .string("number"),
                "title": .string("Proporción")
            ]),
            "secret": .object([
                "type": .string("string"),
                "title": .string("Clave"),
                "format": .string("password")
            ]),
            "fallbackTitle": .object([
                "type": .string("string"),
                "title": .string("  Solo título  "),
                "description": .string("  ")
            ]),
            "fallbackKey": .object([
                "type": .string("string")
            ]),
            "extraUnknown": .object([
                "type": .string("string"),
                "title": .string("Extra"),
                "additional": .string("ignored")
            ])
        ]

        let parsed = try batch(
            properties: properties,
            required: .array([.string("choice"), .number(7), .string("missing")]),
            id: .number(9),
            message: .string("  Hola  ")
        )
        XCTAssertEqual(parsed.message, "Hola")
        XCTAssertEqual(parsed.questions.map(\.id).sorted(), [
            "choice", "count", "extraUnknown", "fallbackKey", "fallbackTitle",
            "flag", "free", "ratio", "secret"
        ])
        let byID = Dictionary(uniqueKeysWithValues: parsed.questions.map { ($0.id, $0) })

        let choice = try XCTUnwrap(byID["choice"])
        XCTAssertEqual(choice.header, "Elige")
        XCTAssertEqual(choice.question, "Descripción")
        XCTAssertEqual(choice.options.map(\.label), ["uno", "dos"])
        XCTAssertEqual(choice.options.map(\.description), ["Primera", "Nombre dos"])
        XCTAssertFalse(choice.allowsMultiple)
        XCTAssertFalse(choice.allowsOther)
        XCTAssertTrue(choice.isRequired)

        let free = try XCTUnwrap(byID["free"])
        XCTAssertEqual(free.header, "free")
        XCTAssertEqual(free.question, "Libre")
        XCTAssertTrue(free.options.isEmpty)
        XCTAssertTrue(free.allowsOther)
        XCTAssertFalse(free.allowsMultiple)
        XCTAssertFalse(free.isRequired)

        let flag = try XCTUnwrap(byID["flag"])
        XCTAssertEqual(flag.options.map(\.id), ["true", "false"])
        XCTAssertEqual(flag.options.map(\.label).count, 2)
        XCTAssertFalse(flag.allowsMultiple)
        XCTAssertFalse(flag.allowsOther)
        XCTAssertFalse(flag.isSecret)
        XCTAssertFalse(flag.isRequired)

        withLanguage(.spanish) {
            let spanish = try? self.batch(properties: ["flag": properties["flag"] ?? .null])
            XCTAssertEqual(spanish?.questions.first?.options.map(\.label), ["Sí", "No"])
        }
        withLanguage(.english) {
            let english = try? self.batch(properties: ["flag": properties["flag"] ?? .null])
            XCTAssertEqual(english?.questions.first?.options.map(\.label), ["Yes", "No"])
        }

        let count = try XCTUnwrap(byID["count"])
        XCTAssertTrue(count.options.isEmpty)
        XCTAssertTrue(count.allowsOther)
        XCTAssertEqual(ACPQuestionCodec.numericRule(for: "count", in: parsed), .integer)
        let ratio = try XCTUnwrap(byID["ratio"])
        XCTAssertTrue(ratio.options.isEmpty)
        XCTAssertTrue(ratio.allowsOther)
        XCTAssertEqual(ACPQuestionCodec.numericRule(for: "ratio", in: parsed), .number)
        XCTAssertNil(ACPQuestionCodec.numericRule(for: "choice", in: parsed))

        XCTAssertTrue(try XCTUnwrap(byID["secret"]).isSecret)
        XCTAssertFalse(try XCTUnwrap(byID["free"]).isSecret)

        let fallbackTitle = try XCTUnwrap(byID["fallbackTitle"])
        XCTAssertEqual(fallbackTitle.header, "Solo título")
        XCTAssertEqual(fallbackTitle.question, "Solo título")
        let fallbackKey = try XCTUnwrap(byID["fallbackKey"])
        XCTAssertEqual(fallbackKey.header, "fallbackKey")
        XCTAssertEqual(fallbackKey.question, "fallbackKey")

        let nonArrayRequired = try batch(
            properties: [
                "a": .object(["type": .string("string")]),
                "b": .object(["type": .string("string")])
            ],
            required: .string("a")
        )
        XCTAssertTrue(nonArrayRequired.questions.allSatisfy { !$0.isRequired })

        let missingRequired = try batch(properties: [
            "a": .object(["type": .string("string")])
        ])
        XCTAssertFalse(missingRequired.questions[0].isRequired)

        let trimmed = try batch(
            properties: ["a": .object(["type": .string("string")])],
            message: .string("   ")
        )
        XCTAssertNil(trimmed.message)

        for properties in [
            ["bad": JSONValue.object(["type": .string("string"), "enum": .array([])])],
            ["bad": .object(["type": .string("string"), "enum": .array([.string("ok"), .number(1)])])],
            ["bad": .object(["type": .string("string"), "enum": .array([.string(" ")])])],
            ["bad": .object(["type": .string("array"), "items": .object(["type": .string("string")])])],
            ["bad": .object(["type": .string("array"), "items": .object(["type": .string("number"), "enum": .array([.string("x")])])])]
        ] {
            let outcome = ACPQuestionCodec.parseElicitation(
                id: .number(1),
                params: .object([
                    "mode": .string("form"),
                    "requestedSchema": .object([
                        "type": .string("object"),
                        "properties": .object(properties)
                    ])
                ])
            )
            guard case .decline(_, let response, let notice) = outcome else {
                XCTFail("Expected decline for invalid enum/items")
                continue
            }
            XCTAssertEqual(try parsedLine(response)["result"]?["action"], .string("decline"))
            XCTAssertEqual(notice, L(ACPClientCopy.unsupportedSchemaES, ACPClientCopy.unsupportedSchemaEN))
        }
    }

    // MARK: - 3. Unsupported schemas, URL mode and malformed params

    func testUnsupportedSchemasDeclineWithNoticeAndURLModeError() throws {
        let unsupportedNotice = L(ACPClientCopy.unsupportedSchemaES, ACPClientCopy.unsupportedSchemaEN)
        let urlNotice = L(ACPClientCopy.urlModeES, ACPClientCopy.urlModeEN)
        let invalidNotice = L(ACPClientCopy.invalidRequestES, ACPClientCopy.invalidRequestEN)

        let unsupportedSchemas: [JSONValue] = [
            .object(["type": .string("object")]),
            .object(["type": .string("object"), "properties": .object([:])]),
            .object(["type": .string("array"), "properties": .object(["a": .object(["type": .string("string")])])]),
            .object(["type": .string("object"), "properties": .object(["cfg": .object(["type": .string("object")])])]),
            .object(["type": .string("object"), "properties": .object(["a": .object(["oneOf": .array([])])])]),
            .object(["type": .string("object"), "properties": .object(["a": .object(["anyOf": .array([])])])]),
            .object(["type": .string("object"), "properties": .object(["a": .object(["type": .string("date")])])]),
            .object(["type": .string("object"), "properties": .object(["a": .object(["title": .string("sin tipo")])])]),
            .object(["type": .number(1), "properties": .object(["a": .object(["type": .string("string")])])]),
            .string("not an object")
        ]
        for schema in unsupportedSchemas {
            let outcome = ACPQuestionCodec.parseElicitation(
                id: .number(5),
                params: .object(["mode": .string("form"), "requestedSchema": schema])
            )
            guard case .decline(let id, let response, let notice) = outcome else {
                XCTFail("Expected decline for unsupported schema")
                continue
            }
            XCTAssertEqual(id, .number(5))
            XCTAssertEqual(try parsedLine(response), .object([
                "jsonrpc": .string("2.0"),
                "id": .number(5),
                "result": .object(["action": .string("decline")])
            ]))
            XCTAssertEqual(notice, unsupportedNotice)
        }

        for params in [
            JSONValue.object(["sessionId": .string("sess_1"), "mode": .string("url"), "requestedSchema": .object([:])]),
            .object(["sessionId": .string("sess_1"), "requestedSchema": .object([:])]),
            .object(["mode": .string("embedded"), "requestedSchema": .object([:])])
        ] {
            let outcome = ACPQuestionCodec.parseElicitation(id: .string("req_url"), params: params)
            guard case .invalidParams(let id, let response, let notice) = outcome else {
                XCTFail("Expected invalidParams for URL or missing mode")
                continue
            }
            XCTAssertEqual(id, .string("req_url"))
            XCTAssertEqual(try parsedLine(response), .object([
                "jsonrpc": .string("2.0"),
                "id": .string("req_url"),
                "error": .object([
                    "code": .number(-32602),
                    "message": .string("Invalid params")
                ])
            ]))
            XCTAssertEqual(notice, urlNotice)
        }

        for params in [
            JSONValue.string("form"),
            .array([]),
            .number(1),
            .null
        ] {
            let outcome = ACPQuestionCodec.parseElicitation(id: .number(8), params: params)
            guard case .invalidParams(let id, let response, let notice) = outcome else {
                XCTFail("Expected invalidParams for non-object params")
                continue
            }
            XCTAssertEqual(id, .number(8))
            XCTAssertEqual(try parsedLine(response)["error"]?["code"], .number(-32602))
            XCTAssertEqual(notice, invalidNotice)
        }

        let request = ACPMessage.request(
            id: .number(1),
            method: "elicitation/create",
            params: a7Parameters()
        )
        let notification = ACPMessage.notification(method: "elicitation/create", params: a7Parameters())
        let otherMethod = ACPMessage.request(id: .number(1), method: "other", params: a7Parameters())
        XCTAssertEqual(ACPQuestionCodec.parseElicitation(notification, now: epoch), .ignored)
        XCTAssertEqual(ACPQuestionCodec.parseElicitation(otherMethod, now: epoch), .ignored)
        if case .question = ACPQuestionCodec.parseElicitation(request, now: epoch) {
            // expected
        } else {
            XCTFail("Expected question for valid request")
        }

        let malformed = ACPQuestionCodec.parseElicitation(
            id: .number(1),
            params: .object(["mode": .string("form"), "requestedSchema": .object(["type": .string("object"), "properties": .object(["x": .string("bad")])])])
        )
        guard case .decline(_, let malformedResponse, _) = malformed else {
            return XCTFail("Expected decline for malformed property schema")
        }
        XCTAssertEqual(try parsedLine(malformedResponse)["result"]?["action"], .string("decline"))
    }

    // MARK: - 4. Accept content encoding

    func testAcceptContentExactForStringArrayBoolAndNumber() throws {
        let a7 = try a7Batch()
        let response = HarnessQuestionResponse(batchID: a7.id, answers: [
            HarnessQuestionAnswer(questionID: "strategy", selectedOptionIDs: ["1"]),
            HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: ["1", "0"]),
            HarnessQuestionAnswer(questionID: "notes", otherText: "  Solo iOS  ")
        ])
        let accept = ACPQuestionCodec.encodeResponse(batch: a7, response: response)
        XCTAssertEqual(try parsedLine(accept), .object([
            "jsonrpc": .string("2.0"),
            "id": .number(43),
            "result": .object([
                "action": .string("accept"),
                "content": .object([
                    "channels": .array([.string("TestFlight"), .string("App Store")]),
                    "notes": .string("Solo iOS"),
                    "strategy": .string("balanced")
                ])
            ])
        ]))

        let emptyChannels = ACPQuestionCodec.encodeResponse(
            batch: a7,
            response: HarnessQuestionResponse(batchID: a7.id, answers: [
                HarnessQuestionAnswer(questionID: "channels", selectedOptionIDs: []),
                HarnessQuestionAnswer(questionID: "unknown", otherText: "ignored")
            ])
        )
        let emptyContent = try parsedLine(emptyChannels)["result"]?["content"]?.objectValue
        XCTAssertEqual(emptyContent?["channels"], .array([]))
        XCTAssertNil(emptyContent?["unknown"])
        XCTAssertEqual(Set(emptyContent?.keys.map { $0 } ?? []), ["channels"])

        let properties: [String: JSONValue] = [
            "flagTrue": .object(["type": .string("boolean")]),
            "flagFalse": .object(["type": .string("boolean")]),
            "count": .object(["type": .string("integer")]),
            "ratio": .object(["type": .string("number")]),
            "free": .object(["type": .string("string")]),
            "optional": .object(["type": .string("string")]),
            "secret": .object(["type": .string("string"), "format": .string("password")])
        ]
        let rich = try batch(properties: properties, id: .string("rich_1"))
        let richResponse = HarnessQuestionResponse(batchID: rich.id, answers: [
            HarnessQuestionAnswer(questionID: "flagTrue", selectedOptionIDs: ["true"]),
            HarnessQuestionAnswer(questionID: "flagFalse", selectedOptionIDs: ["false"]),
            HarnessQuestionAnswer(questionID: "count", otherText: " 42 "),
            HarnessQuestionAnswer(questionID: "ratio", otherText: "3.5"),
            HarnessQuestionAnswer(questionID: "free", otherText: "  hola  "),
            HarnessQuestionAnswer(questionID: "secret", otherText: "raw-secret")
        ])
        let richValue = try parsedLine(ACPQuestionCodec.encodeResponse(batch: rich, response: richResponse))
        XCTAssertEqual(richValue["id"], .string("rich_1"))
        XCTAssertEqual(richValue["result"]?["action"], .string("accept"))
        let richContent = try XCTUnwrap(richValue["result"]?["content"]?.objectValue)
        XCTAssertEqual(richContent["flagTrue"], .bool(true))
        XCTAssertEqual(richContent["flagFalse"], .bool(false))
        XCTAssertEqual(richContent["count"], .number(42))
        XCTAssertEqual(richContent["ratio"], .number(3.5))
        XCTAssertEqual(richContent["free"], .string("hola"))
        XCTAssertEqual(richContent["secret"], .string("raw-secret"))
        XCTAssertNil(richContent["optional"])

        let invalidResponse = HarnessQuestionResponse(batchID: rich.id, answers: [
            HarnessQuestionAnswer(questionID: "count", otherText: "1.5"),
            HarnessQuestionAnswer(questionID: "ratio", otherText: "nan"),
            HarnessQuestionAnswer(questionID: "flagTrue", selectedOptionIDs: ["maybe"])
        ])
        let invalidContent = try parsedLine(ACPQuestionCodec.encodeResponse(batch: rich, response: invalidResponse))
        XCTAssertEqual(invalidContent["result"]?["content"], .object([:]))

        XCTAssertTrue(ACPQuestionCodec.encodeResponse(batch: nonACPBatch(), response: HarnessQuestionResponse(batchID: "codex:req_1")).isEmpty)
    }

    // MARK: - 5. Decline and cancel

    func testDeclineCancelSkipAndContentOmission() throws {
        for id in [JSONValue.number(43), .string("req_u")] {
            let parsedBatch = try a7Batch(id: id)
            let decline = ACPQuestionCodec.encodeDecline(batch: parsedBatch)
            XCTAssertEqual(try parsedLine(decline), .object([
                "jsonrpc": .string("2.0"),
                "id": id,
                "result": .object(["action": .string("decline")])
            ]))
            let cancel = ACPQuestionCodec.encodeCancel(batch: parsedBatch)
            XCTAssertEqual(try parsedLine(cancel), .object([
                "jsonrpc": .string("2.0"),
                "id": id,
                "result": .object(["action": .string("cancel")])
            ]))
            let declineValue = try parsedLine(decline)
            let cancelValue = try parsedLine(cancel)
            XCTAssertNil(declineValue["result"]?["content"])
            XCTAssertNil(cancelValue["result"]?["content"])
            XCTAssertNotEqual(declineValue["result"]?["action"], .string("accept"))
            XCTAssertNotEqual(cancelValue["result"]?["action"], .string("accept"))
        }
        let nonACP = nonACPBatch()
        XCTAssertTrue(ACPQuestionCodec.encodeDecline(batch: nonACP).isEmpty)
        XCTAssertTrue(ACPQuestionCodec.encodeCancel(batch: nonACP).isEmpty)
        XCTAssertEqual(sourceID(try a7Batch(id: .string("req_u"))), .string("req_u"))
    }

    // MARK: - 6. Malformed ids and numeric validation

    func testMalformedUnknownAndNumericValidation() throws {
        XCTAssertEqual(ACPQuestionCodec.requestIDString(.string("req_9")), "req_9")
        XCTAssertEqual(ACPQuestionCodec.requestIDString(.number(7)), "7")
        XCTAssertEqual(ACPQuestionCodec.requestIDString(.number(-7)), "-7")
        XCTAssertNil(ACPQuestionCodec.requestIDString(.string("")))
        XCTAssertNil(ACPQuestionCodec.requestIDString(.number(1.5)))
        XCTAssertNil(ACPQuestionCodec.requestIDString(.number(1e30)))
        XCTAssertNil(ACPQuestionCodec.requestIDString(.bool(true)))
        XCTAssertNil(ACPQuestionCodec.requestIDString(.null))
        XCTAssertNil(ACPQuestionCodec.requestIDString(.object([:])))
        XCTAssertNil(ACPQuestionCodec.requestIDString(.array([])))

        let invalidIDs: [JSONValue] = [
            .string(""), .number(1.5), .number(1e30), .bool(true), .null, .object([:]), .array([])
        ]
        for invalidID in invalidIDs {
            let outcome = ACPQuestionCodec.parseElicitation(id: invalidID, params: a7Parameters(), now: epoch)
            XCTAssertEqual(outcome, .ignored)
        }

        let numeric = try batch(
            properties: [
                "count": .object(["type": .string("integer")]),
                "ratio": .object(["type": .string("number")]),
                "note": .object(["type": .string("string")])
            ],
            id: .number(12)
        )
        XCTAssertEqual(ACPQuestionCodec.numericRule(for: "count", in: numeric), .integer)
        XCTAssertEqual(ACPQuestionCodec.numericRule(for: "ratio", in: numeric), .number)
        XCTAssertNil(ACPQuestionCodec.numericRule(for: "note", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericRule(for: "missing", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericRule(for: "count", in: nonACPBatch()))
        XCTAssertNil(ACPQuestionCodec.numericError(for: "count", text: "1", in: nonACPBatch()))

        XCTAssertNil(ACPQuestionCodec.numericError(for: "count", text: "-42", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericError(for: "count", text: "0", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericError(for: "count", text: "  7  ", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericError(for: "count", text: "   ", in: numeric))
        XCTAssertNotNil(ACPQuestionCodec.numericError(for: "count", text: "1.5", in: numeric))
        XCTAssertNotNil(ACPQuestionCodec.numericError(for: "count", text: "abc", in: numeric))

        XCTAssertNil(ACPQuestionCodec.numericError(for: "ratio", text: "3.5", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericError(for: "ratio", text: "-0.5", in: numeric))
        XCTAssertNotNil(ACPQuestionCodec.numericError(for: "ratio", text: "nan", in: numeric))
        XCTAssertNotNil(ACPQuestionCodec.numericError(for: "ratio", text: "inf", in: numeric))
        XCTAssertNotNil(ACPQuestionCodec.numericError(for: "ratio", text: "abc", in: numeric))
        XCTAssertNil(ACPQuestionCodec.numericError(for: "ratio", text: "", in: numeric))

        withLanguage(.spanish) {
            XCTAssertEqual(
                ACPQuestionCodec.numericError(for: "count", text: "1.5", in: numeric),
                ACPClientCopy.integerErrorES
            )
            XCTAssertEqual(
                ACPQuestionCodec.numericError(for: "ratio", text: "abc", in: numeric),
                ACPClientCopy.numberErrorES
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                ACPQuestionCodec.numericError(for: "count", text: "1.5", in: numeric),
                ACPClientCopy.integerErrorEN
            )
            XCTAssertEqual(
                ACPQuestionCodec.numericError(for: "ratio", text: "abc", in: numeric),
                ACPClientCopy.numberErrorEN
            )
        }

        let withExtras = ACPQuestionCodec.parseElicitation(
            id: .number(4),
            params: .object([
                "mode": .string("form"),
                "unknown": .array([.object(["x": .bool(true)])]),
                "requestedSchema": .object([
                    "type": .string("object"),
                    "extra": .string("ignored"),
                    "properties": .object([
                        "note": .object(["type": .string("string"), "extra": .number(1)])
                    ])
                ])
            ])
        )
        guard case .question(let extracted) = withExtras else {
            return XCTFail("Expected tolerant extra fields")
        }
        XCTAssertEqual(extracted.questions.map(\.id), ["note"])
    }
}
