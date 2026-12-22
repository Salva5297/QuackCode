import XCTest
@testable import QuackCodeCore

final class LocalEndpointStoreTests: XCTestCase {
    func testEmptyDefaultAndStorageKey() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(LocalEndpointStore.storageKey, "opencode.local.endpoints.v1")
        XCTAssertTrue(LocalEndpointStore.load(defaults: defaults).isEmpty)
    }

    func testRoundTripAndEncodedJSONHasNoAPIKeyKey() throws {
        let defaults = Fixture.defaults()
        let id = UUID()
        let endpoint = LocalEndpoint(
            id: id,
            name: "Mac",
            kind: .ollama,
            baseURL: "http://127.0.0.1:11434",
            isDemo: false,
            lastUsed: Date(timeIntervalSince1970: 1_700_000_000)
        )
        LocalEndpointStore.save([endpoint], defaults: defaults)

        let loaded = LocalEndpointStore.load(defaults: defaults)
        XCTAssertEqual(loaded, [endpoint])

        let data = try XCTUnwrap(defaults.data(forKey: LocalEndpointStore.storageKey))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("\"apiKey\""), "El JSON guardado no debe tener una clave apiKey")
        XCTAssertTrue(json.contains("\"baseURL\""))
        XCTAssertTrue(json.contains("127.0.0.1:11434"))
    }

    func testUpsertByNormalizedBaseURLKeepsIDAndUpdates() {
        let originalID = UUID()
        let original = LocalEndpoint(
            id: originalID,
            name: "Old",
            kind: .ollama,
            baseURL: "http://127.0.0.1:11434"
        )
        let candidate = LocalEndpoint(
            id: UUID(),
            name: "New",
            kind: .lmStudio,
            baseURL: "http://127.0.0.1:11434/",
            lastUsed: Date(timeIntervalSince1970: 1_700_000_100)
        )

        let result = LocalEndpointStore.upsert(candidate, in: [original])
        XCTAssertEqual(result.id, originalID)
        XCTAssertEqual(result.endpoints.count, 1)
        XCTAssertEqual(result.endpoints[0].id, originalID)
        XCTAssertEqual(result.endpoints[0].name, "New")
        XCTAssertEqual(result.endpoints[0].kind, .lmStudio)
        XCTAssertEqual(result.endpoints[0].baseURL, "http://127.0.0.1:11434")
        XCTAssertEqual(result.endpoints[0].lastUsed, candidate.lastUsed)

        let appended = LocalEndpointStore.upsert(
            LocalEndpoint(name: "Other", kind: .llamaCpp, baseURL: "http://127.0.0.1:8080"),
            in: result.endpoints
        )
        XCTAssertEqual(appended.endpoints.count, 2)
        XCTAssertNotEqual(appended.id, originalID)
    }

    func testRemove() {
        let first = LocalEndpoint(name: "A", kind: .ollama, baseURL: "http://127.0.0.1:11434")
        let second = LocalEndpoint(name: "B", kind: .lmStudio, baseURL: "http://127.0.0.1:1234")
        XCTAssertEqual(LocalEndpointStore.remove(id: first.id, from: [first, second]), [second])
        XCTAssertEqual(LocalEndpointStore.remove(id: UUID(), from: [first, second]), [first, second])
    }

    func testEndpointDisplayNameAndKeychainAccount() {
        let id = UUID()
        let named = LocalEndpoint(id: id, name: "Mac", kind: .ollama, baseURL: "http://127.0.0.1:11434")
        XCTAssertEqual(named.keychainAccount, "local-\(id.uuidString)")
        XCTAssertEqual(named.displayName, "Mac")

        let unnamed = LocalEndpoint(name: "  ", kind: .ollama, baseURL: "http://127.0.0.1:11434")
        XCTAssertEqual(unnamed.displayName, "127.0.0.1:11434")

        let demo = LocalEndpoint(name: "", kind: .ollama, baseURL: "http://127.0.0.1:11434", isDemo: true)
        withLanguage(.spanish) {
            XCTAssertEqual(demo.displayName, "Demo local")
        }
        withLanguage(.english) {
            XCTAssertEqual(demo.displayName, "Local demo")
        }
    }

    func testDecodeToleratesMissingOptionalFields() throws {
        let id = UUID()
        let data = Data(#"{"id":"\#(id.uuidString)","baseURL":"http://127.0.0.1:11434"}"#.utf8)
        let decoded = try JSONDecoder().decode(LocalEndpoint.self, from: data)
        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.name, "")
        XCTAssertEqual(decoded.kind, .openAICompatible)
        XCTAssertFalse(decoded.isDemo)
        XCTAssertNil(decoded.lastUsed)
    }
}
