import XCTest
@testable import QuackCodeCore

final class LocalConversationStoreTests: XCTestCase {
    private let endpointID = UUID()
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func conversation(_ id: UUID = UUID(), title: String) -> LocalConversation {
        LocalConversation(
            id: id,
            title: title,
            endpointID: endpointID,
            modelID: "qwen2.5:7b",
            modelDisplayName: "Qwen",
            messages: [
                LocalMessage(role: .user, text: "hola", createdAt: start),
                LocalMessage(role: .assistant, text: "listo", createdAt: start.addingTimeInterval(1))
            ],
            createdAt: start,
            updatedAt: start
        )
    }

    func testRoundTripUpsertMovesFirstAndCap30() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(LocalConversationStore.storageKey, "opencode.local.conversations.v1")
        XCTAssertTrue(LocalConversationStore.load(defaults: defaults).isEmpty)

        let first = conversation(title: "first")
        let second = conversation(title: "second")
        LocalConversationStore.save([first, second], defaults: defaults)
        XCTAssertEqual(LocalConversationStore.load(defaults: defaults), [first, second])

        var updated = first
        updated.title = "updated"
        let list = LocalConversationStore.upsert(updated, in: [first, second])
        XCTAssertEqual(list.map(\.id), [first.id, second.id])
        XCTAssertEqual(list.first?.title, "updated")

        var many: [LocalConversation] = []
        for index in 0..<35 {
            let item = conversation(title: "c\(index)")
            many = LocalConversationStore.upsert(item, in: many)
        }
        XCTAssertEqual(many.count, 30)
        LocalConversationStore.save(many, defaults: defaults)
        XCTAssertEqual(LocalConversationStore.load(defaults: defaults).count, 30)
        XCTAssertEqual(many.first?.title, "c34")
        XCTAssertEqual(many.last?.title, "c5")
    }

    func testRemoveAndSelectionStore() {
        let defaults = Fixture.defaults()
        let first = conversation(title: "first")
        let second = conversation(title: "second")
        XCTAssertEqual(LocalConversationStore.remove(id: first.id, from: [first, second]), [second])
        XCTAssertEqual(LocalConversationStore.remove(id: UUID(), from: [first, second]), [first, second])

        XCTAssertEqual(LocalSelectionStore.storageKey, "opencode.local.selection.v1")
        XCTAssertNil(LocalSelectionStore.load(defaults: defaults))
        let selection = LocalSelection(endpointID: endpointID, modelID: "qwen2.5:7b")
        LocalSelectionStore.save(selection, defaults: defaults)
        XCTAssertEqual(LocalSelectionStore.load(defaults: defaults), selection)
    }

    func testOldJSONWithoutOriginOrMetricsDecodes() throws {
        let defaults = Fixture.defaults()
        let id = UUID()
        let json = """
        [{"id":"\(id.uuidString)","title":"old","endpointID":"\(endpointID.uuidString)",
          "modelID":"m","messages":[{"id":"\(UUID().uuidString)","role":"user","text":"hola",
          "createdAt":0},{"id":"\(UUID().uuidString)","role":"assistant","text":"listo",
          "createdAt":1}],"createdAt":0,"updatedAt":1}]
        """
        defaults.set(Data(json.utf8), forKey: LocalConversationStore.storageKey)
        let loaded = LocalConversationStore.load(defaults: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].id, id)
        XCTAssertNil(loaded[0].messages[0].origin)
        XCTAssertNil(loaded[0].messages[0].metrics)
        XCTAssertNil(loaded[0].messages[0].failure)
        XCTAssertNil(loaded[0].messages[1].origin)
        XCTAssertNil(loaded[0].messages[1].metrics)
    }

    func testHandoffOriginRoundTrips() throws {
        let conversation = LocalConversation(
            id: UUID(),
            title: "Handoff",
            endpointID: endpointID,
            modelID: "qwen2.5:7b",
            modelDisplayName: "Qwen",
            messages: [
                LocalMessage(
                    role: .user,
                    text: "hola",
                    createdAt: start,
                    origin: LocalMessageOrigin(isHandoff: true, hop: 2)
                ),
                LocalMessage(
                    role: .assistant,
                    text: "listo",
                    createdAt: start.addingTimeInterval(1),
                    origin: LocalMessageOrigin(isHandoff: false, hop: 0)
                )
            ],
            createdAt: start,
            updatedAt: start
        )
        let data = try JSONEncoder().encode(conversation)
        let decoded = try JSONDecoder().decode(LocalConversation.self, from: data)
        XCTAssertEqual(decoded, conversation)
        XCTAssertEqual(decoded.messages[0].origin, LocalMessageOrigin(isHandoff: true, hop: 2))
        XCTAssertEqual(decoded.messages[1].origin, LocalMessageOrigin(isHandoff: false, hop: 0))
    }
}
