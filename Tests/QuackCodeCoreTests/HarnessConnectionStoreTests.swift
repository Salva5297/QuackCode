import Foundation
import XCTest
@testable import QuackCodeCore

final class HarnessConnectionStoreTests: XCTestCase {
    private func sampleConnection(id: UUID) -> HarnessConnection {
        HarnessConnection(
            id: id,
            name: "Work",
            kind: .claudeCode,
            host: "mac.local",
            port: 2222,
            username: "ana",
            directory: "/tmp/project",
            command: "claude",
            model: "claude-sonnet-4-5",
            posture: .workspaceWrite,
            isDemo: false,
            lastChecked: Date(timeIntervalSince1970: 1_700_000_000),
            lastVersion: "1.2.3"
        )
    }

    // MARK: - 1. Round-trip, tolerance and no secrets

    func testStorageKeyRoundTripAndNoPassword() throws {
        XCTAssertEqual(HarnessConnectionStore.storageKey, "opencode.harness.connections.v1")
        let defaults = Fixture.defaults(function: #function)
        XCTAssertEqual(HarnessConnectionStore.load(defaults: defaults), [])

        let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000C1")!
        let connection = sampleConnection(id: id)
        HarnessConnectionStore.save([connection], defaults: defaults)
        XCTAssertEqual(HarnessConnectionStore.load(defaults: defaults), [connection])

        let data = try XCTUnwrap(defaults.data(forKey: HarnessConnectionStore.storageKey))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("\"password\""))
        XCTAssertFalse(json.contains("apiKey"))
        XCTAssertFalse(json.contains("keychainAccount"))

        let tolerant = Data(#"{"id":"\#(id.uuidString)","kind":"claudeCode","extra":"ignored"}"#.utf8)
        let decoded = try JSONDecoder().decode(HarnessConnection.self, from: tolerant)
        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.kind, .claudeCode)
        XCTAssertEqual(decoded.name, "")
        XCTAssertEqual(decoded.host, "")
        XCTAssertEqual(decoded.port, 22)
        XCTAssertEqual(decoded.username, "")
        XCTAssertEqual(decoded.directory, "")
        XCTAssertEqual(decoded.command, "claude")
        XCTAssertNil(decoded.model)
        XCTAssertEqual(decoded.posture, .readOnly)
        XCTAssertFalse(decoded.isDemo)
        XCTAssertNil(decoded.lastChecked)
        XCTAssertNil(decoded.lastVersion)

        let mixed = Data("""
        [{"id":"\(id.uuidString)","kind":"openCode"},{"id":"\(UUID().uuidString)","kind":"localModel"},{"id":"\(UUID().uuidString)","kind":"codex"}]
        """.utf8)
        defaults.set(mixed, forKey: HarnessConnectionStore.storageKey)
        let loaded = HarnessConnectionStore.load(defaults: defaults)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded.map(\.kind), [.openCode, .codex])

        defaults.set(Data("not json".utf8), forKey: HarnessConnectionStore.storageKey)
        XCTAssertEqual(HarnessConnectionStore.load(defaults: defaults), [])
    }

    // MARK: - 2. Upsert and remove

    func testUpsertByIdAndRemove() {
        let firstID = UUID(uuidString: "00000000-0000-4000-8000-0000000000C2")!
        let secondID = UUID(uuidString: "00000000-0000-4000-8000-0000000000C3")!
        let first = sampleConnection(id: firstID)
        var second = sampleConnection(id: secondID)
        second.name = "Second"
        second.kind = .codex
        second.command = "codex"

        var list = [first]
        list = HarnessConnectionStore.upsert(second, in: list)
        XCTAssertEqual(list.map(\.id), [firstID, secondID])

        var updatedFirst = first
        updatedFirst.name = "Renamed"
        updatedFirst.lastVersion = "2.0"
        list = HarnessConnectionStore.upsert(updatedFirst, in: list)
        XCTAssertEqual(list.map(\.id), [firstID, secondID])
        XCTAssertEqual(list[0].name, "Renamed")
        XCTAssertEqual(list[0].lastVersion, "2.0")

        list = HarnessConnectionStore.remove(id: firstID, from: list)
        XCTAssertEqual(list.map(\.id), [secondID])
        XCTAssertEqual(HarnessConnectionStore.remove(id: UUID(), from: list).map(\.id), [secondID])

        let defaults = Fixture.defaults(function: #function)
        HarnessConnectionStore.save(list, defaults: defaults)
        XCTAssertEqual(HarnessConnectionStore.load(defaults: defaults), list)
        XCTAssertEqual(list[0].keychainAccount, "harness-\(secondID.uuidString)")
    }

    // MARK: - 3. Demo fixtures

    func testDemoFixturesAndConnectionDefaults() {
        let fixedID = UUID(uuidString: "00000000-0000-4000-8000-0000000000C4")!
        for kind in HarnessKind.cliKinds {
            let connection = HarnessDemoFixtures.connection(
                kind: kind,
                posture: .workspaceWrite,
                id: fixedID
            )
            XCTAssertEqual(connection?.id, fixedID)
            XCTAssertEqual(connection?.name, "Demo \(kind.displayName)")
            XCTAssertEqual(connection?.kind, kind)
            XCTAssertEqual(connection?.host, "demo")
            XCTAssertEqual(connection?.port, 22)
            XCTAssertEqual(connection?.username, "demo")
            XCTAssertEqual(connection?.directory, "/demo")
            XCTAssertEqual(connection?.command, kind.defaultCommand)
            XCTAssertNil(connection?.model)
            XCTAssertEqual(connection?.posture, .workspaceWrite)
            XCTAssertEqual(connection?.isDemo, true)
            XCTAssertNil(connection?.lastChecked)
            XCTAssertNil(connection?.lastVersion)
            XCTAssertEqual(connection?.keychainAccount, "harness-\(fixedID.uuidString)")

            let profile = connection?.sshProfile
            XCTAssertEqual(profile?.id, fixedID)
            XCTAssertEqual(profile?.host, "demo")
            XCTAssertEqual(profile?.port, 22)
            XCTAssertEqual(profile?.username, "demo")

            let result = HarnessDemoFixtures.checkResult(kind: kind)
            XCTAssertEqual(result.kind, kind)
            XCTAssertEqual(result.executablePath, "/demo/\(kind.defaultCommand ?? "")")
            XCTAssertEqual(result.version, "demo")
            XCTAssertTrue(result.directoryExists)
            XCTAssertFalse(result.configFound)
            XCTAssertNil(result.failure)
            XCTAssertTrue(result.succeeded)
        }

        let openCodeDemo = try? XCTUnwrap(HarnessDemoFixtures.connection(kind: .openCode))
        XCTAssertEqual(openCodeDemo?.kind, .openCode)
        XCTAssertEqual(openCodeDemo?.command, "opencode")
        XCTAssertNil(HarnessDemoFixtures.connection(kind: .localModel))
        let openCodeCheck = HarnessDemoFixtures.checkResult(kind: .openCode)
        XCTAssertEqual(openCodeCheck.kind, .openCode)
        XCTAssertEqual(openCodeCheck.executablePath, "/demo/opencode")
        XCTAssertEqual(openCodeCheck.version, "demo")
        XCTAssertNil(openCodeCheck.failure)
        XCTAssertTrue(openCodeCheck.succeeded)
        let localResult = HarnessDemoFixtures.checkResult(kind: .localModel)
        XCTAssertEqual(localResult.kind, .localModel)
        XCTAssertNil(localResult.executablePath)
        XCTAssertNil(localResult.version)
        XCTAssertFalse(localResult.directoryExists)
        XCTAssertFalse(localResult.configFound)
        XCTAssertEqual(localResult.failure, .commandNotFound)
        XCTAssertFalse(localResult.succeeded)
    }
}
