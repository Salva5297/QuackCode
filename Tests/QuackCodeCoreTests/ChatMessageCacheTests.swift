import XCTest
@testable import QuackCodeCore

final class ChatMessageCacheTests: XCTestCase {
    private func directory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuackCodeChatCache-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    func testRoundTripAndRemove() throws {
        let cache = ChatMessageCache(directory: directory())
        let messages: [JSONValue] = [
            Fixture.json(#"{"id":"u1","type":"user","text":"hola"}"#),
            Fixture.json(#"{"id":"m1","type":"assistant","content":[{"type":"text","text":"respuesta"}]}"#)
        ]

        XCTAssertTrue(cache.load(sessionID: "ses_1").isEmpty)

        cache.save(messages, sessionID: "ses_1")
        XCTAssertEqual(cache.load(sessionID: "ses_1"), messages)

        cache.remove(sessionID: "ses_1")
        XCTAssertTrue(cache.load(sessionID: "ses_1").isEmpty)
    }

    func testSavingEmptyRemovesTheOldReading() {
        let cache = ChatMessageCache(directory: directory())
        cache.save([Fixture.json(#"{"id":"u1"}"#)], sessionID: "ses_1")
        cache.save([], sessionID: "ses_1")
        XCTAssertTrue(cache.load(sessionID: "ses_1").isEmpty)
    }

    func testCorruptCacheIsIgnored() throws {
        let root = directory()
        let cache = ChatMessageCache(directory: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("no es json".utf8).write(to: root.appendingPathComponent("ses_1.json"))
        XCTAssertTrue(cache.load(sessionID: "ses_1").isEmpty)
    }

    func testSessionIDWithSlashesDoesNotLeaveTheCacheFolder() {
        let cache = ChatMessageCache(directory: directory())
        let message = Fixture.json(#"{"id":"u1"}"#)
        cache.save([message], sessionID: "ses/with:chars")
        XCTAssertEqual(cache.load(sessionID: "ses/with:chars"), [message])
        XCTAssertEqual(cache.load(sessionID: "ses_other"), [])
    }
}
