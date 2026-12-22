import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

final class HandoffLogTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func record(
        id: UUID = UUID(),
        failure: HandoffFailureCode? = nil,
        status: HandoffStatus = .delivered,
        characters: Int = 42
    ) -> HandoffRecord {
        HandoffRecord(
            id: id,
            createdAt: start,
            sourceLabel: "OpenCode · Mac",
            targetLabel: "Box · Qwen",
            reason: .manual,
            status: status,
            failure: failure,
            truncated: false,
            characters: characters
        )
    }

    func testAppendPrependCapRecentAndClear() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(HandoffLog.storageKey, "opencode.handoffs.v1")
        XCTAssertEqual(HandoffLog.maxRecords, 50)
        XCTAssertTrue(HandoffLog.load(defaults: defaults).isEmpty)

        let first = record(characters: 1)
        var records: [HandoffRecord] = []
        records = HandoffLog.append(first, to: records)
        let second = record(id: UUID(), failure: .busy, status: .failed, characters: 2)
        records = HandoffLog.append(second, to: records)
        XCTAssertEqual(records.map(\.id), [second.id, first.id])

        var many: [HandoffRecord] = []
        for index in 0..<55 {
            many = HandoffLog.append(record(characters: index), to: many)
        }
        XCTAssertEqual(many.count, 50)
        XCTAssertEqual(many.first?.characters, 54)
        XCTAssertEqual(many.last?.characters, 5)

        XCTAssertEqual(HandoffLog.recent(records).map(\.id), [second.id, first.id])
        XCTAssertEqual(HandoffLog.recent(many).count, 5)
        XCTAssertEqual(HandoffLog.recent(many).map(\.characters), [54, 53, 52, 51, 50])
        XCTAssertEqual(HandoffLog.recent(many, limit: 3).count, 3)
        XCTAssertTrue(HandoffLog.recent(many, limit: 0).isEmpty)
        XCTAssertTrue(HandoffLog.recent(many, limit: -1).isEmpty)
        XCTAssertEqual(HandoffLog.clear(), [])

        HandoffLog.save(records, defaults: defaults)
        XCTAssertEqual(HandoffLog.load(defaults: defaults), records)
    }

    func testEncodedRecordShapesAndNoBodyOrKey() throws {
        let delivered = record(id: UUID(), failure: nil, status: .delivered)
        let deliveredData = try JSONEncoder().encode(delivered)
        let deliveredObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: deliveredData) as? [String: Any]
        )
        XCTAssertEqual(
            Set(deliveredObject.keys),
            Set(["id", "createdAt", "sourceLabel", "targetLabel", "reason", "status", "truncated", "characters"])
        )
        XCTAssertEqual(deliveredObject.count, 8)
        XCTAssertEqual(try JSONDecoder().decode(HandoffRecord.self, from: deliveredData), delivered)

        let failed = record(
            id: UUID(),
            failure: .http(503),
            status: .failed,
            characters: 7
        )
        let failedData = try JSONEncoder().encode(failed)
        let failedObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: failedData) as? [String: Any]
        )
        XCTAssertEqual(
            Set(failedObject.keys),
            Set([
                "id", "createdAt", "sourceLabel", "targetLabel", "reason",
                "status", "failure", "truncated", "characters"
            ])
        )
        XCTAssertEqual(failedObject.count, 9)
        let failedDecoded = try JSONDecoder().decode(HandoffRecord.self, from: failedData)
        XCTAssertEqual(failedDecoded, failed)
        XCTAssertEqual(failedDecoded.id, failed.id)

        let body = "cuerpo privado y clave sk-secret"
        let encodedText = String(decoding: failedData, as: UTF8.self)
        XCTAssertFalse(encodedText.contains(body))
        XCTAssertFalse(encodedText.contains("sk-secret"))
    }

    func testCodableRoundTripsForSourceTargetAndFailure() throws {
        let sourceDefaults = HandoffSource(
            kind: .openCode,
            label: "OpenCode · Mac",
            title: "Revisar"
        )
        XCTAssertEqual(sourceDefaults.serverID, nil)
        XCTAssertEqual(sourceDefaults.sessionID, nil)
        XCTAssertEqual(sourceDefaults.endpointID, nil)
        XCTAssertEqual(sourceDefaults.conversationID, nil)
        XCTAssertEqual(sourceDefaults.hop, 0)
        let sourceData = try JSONEncoder().encode(sourceDefaults)
        XCTAssertEqual(try JSONDecoder().decode(HandoffSource.self, from: sourceData), sourceDefaults)

        let serverID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let endpointID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let conversationID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
        let sourceFull = HandoffSource(
            kind: .localModel,
            label: "Local · Ollama · Box",
            title: "Local",
            serverID: serverID,
            sessionID: "s1",
            endpointID: endpointID,
            conversationID: conversationID,
            hop: 2
        )
        let fullData = try JSONEncoder().encode(sourceFull)
        XCTAssertEqual(try JSONDecoder().decode(HandoffSource.self, from: fullData), sourceFull)

        let targets: [HandoffTarget] = [
            .openCodeSession(serverID: serverID, sessionID: "s1", label: "Mac · Uno"),
            .openCodeNewSession(serverID: serverID, label: "Mac · Nueva sesión"),
            .localConversation(endpointID: endpointID, conversationID: conversationID, label: "Box · Qwen"),
            .localNewConversation(endpointID: endpointID, modelID: "qwen", label: "Box · Qwen")
        ]
        for target in targets {
            let data = try JSONEncoder().encode(target)
            let decoded = try JSONDecoder().decode(HandoffTarget.self, from: data)
            XCTAssertEqual(decoded, target)
            XCTAssertEqual(decoded.label, target.label)
        }

        let failures: [HandoffFailureCode] = [
            .unreachable, .unauthorized, .http(503), .notFound,
            .localEndpointMissing, .localModelMissing, .busy, .cancelled
        ]
        for failure in failures {
            let data = try JSONEncoder().encode(failure)
            XCTAssertEqual(try JSONDecoder().decode(HandoffFailureCode.self, from: data), failure)
        }
    }

    func testFailureMessagesBilingual() {
        let cases: [HandoffFailureCode] = [
            .unreachable, .unauthorized, .http(503), .notFound,
            .localEndpointMissing, .localModelMissing, .busy, .cancelled
        ]
        let english = [
            "Could not connect to the target.",
            "The target asks for authentication.",
            "The target answered 503.",
            "The target session no longer exists.",
            "The target local server is no longer saved.",
            "The target model is no longer available.",
            "The target local conversation is busy.",
            "The handoff was cancelled."
        ]
        let spanish = [
            "No se pudo conectar con el destino.",
            "El destino pide autenticación.",
            "El destino respondió 503.",
            "La sesión de destino ya no existe.",
            "El servidor local de destino ya no está guardado.",
            "El modelo de destino ya no está disponible.",
            "La conversación local de destino está ocupada.",
            "El envío se canceló."
        ]
        withLanguage(.english) {
            XCTAssertEqual(cases.map(\.message), english)
        }
        withLanguage(.spanish) {
            XCTAssertEqual(cases.map(\.message), spanish)
        }
    }

    func testFailureMapperOpenCodeAndLocalReceive() {
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.invalidConfiguration("x")), .unreachable)
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.http(401, "x")), .unauthorized)
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.http(403, "")), .unauthorized)
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.http(404, "")), .notFound)
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.http(500, "")), .http(500))
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.transport("x")), .unreachable)
        XCTAssertEqual(
            HandoffFailureMapper.openCode(OpenCodeClientError.network(URLError(.cancelled))),
            .cancelled
        )
        XCTAssertEqual(
            HandoffFailureMapper.openCode(OpenCodeClientError.network(URLError(.timedOut))),
            .unreachable
        )
        XCTAssertEqual(HandoffFailureMapper.openCode(OpenCodeClientError.malformed("x")), .unreachable)
        XCTAssertEqual(
            HandoffFailureMapper.openCode(URLError(.cancelled)),
            .cancelled
        )
        XCTAssertEqual(
            HandoffFailureMapper.openCode(URLError(.notConnectedToInternet)),
            .unreachable
        )
        XCTAssertEqual(HandoffFailureMapper.openCode(CancellationError()), .cancelled)
        XCTAssertEqual(
            HandoffFailureMapper.openCode(NSError(domain: "test", code: 1)),
            .unreachable
        )

        XCTAssertEqual(
            HandoffFailureMapper.localReceive(
                endpointPresent: false,
                sessionFailure: nil,
                isGenerating: false
            ),
            .localEndpointMissing
        )
        XCTAssertEqual(
            HandoffFailureMapper.localReceive(
                endpointPresent: true,
                sessionFailure: .endpointMissing,
                isGenerating: true
            ),
            .localEndpointMissing
        )
        XCTAssertEqual(
            HandoffFailureMapper.localReceive(
                endpointPresent: true,
                sessionFailure: .modelMissing,
                isGenerating: true
            ),
            .localModelMissing
        )
        XCTAssertEqual(
            HandoffFailureMapper.localReceive(
                endpointPresent: true,
                sessionFailure: nil,
                isGenerating: true
            ),
            .busy
        )
        XCTAssertEqual(
            HandoffFailureMapper.localReceive(
                endpointPresent: true,
                sessionFailure: nil,
                isGenerating: false
            ),
            .localModelMissing
        )
        XCTAssertEqual(
            HandoffFailureMapper.localReceive(
                endpointPresent: true,
                sessionFailure: .streamInterrupted,
                isGenerating: false
            ),
            .localModelMissing
        )
    }
}
