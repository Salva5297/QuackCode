import XCTest
@testable import QuackCodeCore

final class HandoffComposerTests: XCTestCase {
    func testOpenCodeNearestPrecedingUser() {
        let messages: [ChatMessage] = [
            ChatMessage(id: "a0", role: .assistant, text: "sin pregunta"),
            ChatMessage(id: "u1", role: .user, text: "  primero\n"),
            ChatMessage(id: "a1", role: .assistant, text: "uno"),
            ChatMessage(id: "blank", role: .user, text: "  \n\t"),
            ChatMessage(id: "u2", role: .user, text: "segundo"),
            ChatMessage(id: "a2", role: .assistant, text: "dos"),
            ChatMessage(id: "tool", role: .tool, text: "bash"),
            ChatMessage(id: "system", role: .system, text: "nota")
        ]
        XCTAssertEqual(HandoffComposer.prompt(before: "a1", in: messages), "  primero\n")
        XCTAssertEqual(HandoffComposer.prompt(before: "a2", in: messages), "segundo")
        XCTAssertNil(HandoffComposer.prompt(before: "a0", in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: "u1", in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: "u2", in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: "tool", in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: "system", in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: "missing", in: messages))

        let onlyEmpty: [ChatMessage] = [
            ChatMessage(id: "blank", role: .user, text: " \n "),
            ChatMessage(id: "a", role: .assistant, text: "respuesta")
        ]
        XCTAssertNil(HandoffComposer.prompt(before: "a", in: onlyEmpty))
    }

    func testLocalNearestPrecedingUser() {
        let a0 = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let u1 = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let a1 = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        let blank = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
        let u2 = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
        let a2 = UUID(uuidString: "00000000-0000-0000-0000-000000000006")!
        let start = Date(timeIntervalSince1970: 0)
        let messages: [LocalMessage] = [
            LocalMessage(id: a0, role: .assistant, text: "sin pregunta", createdAt: start),
            LocalMessage(id: u1, role: .user, text: "  primero\n", createdAt: start),
            LocalMessage(id: a1, role: .assistant, text: "uno", createdAt: start),
            LocalMessage(id: blank, role: .user, text: "  \n", createdAt: start),
            LocalMessage(id: u2, role: .user, text: "segundo", createdAt: start),
            LocalMessage(id: a2, role: .assistant, text: "dos", createdAt: start)
        ]
        XCTAssertEqual(HandoffComposer.prompt(before: a1, in: messages), "  primero\n")
        XCTAssertEqual(HandoffComposer.prompt(before: a2, in: messages), "segundo")
        XCTAssertNil(HandoffComposer.prompt(before: a0, in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: u1, in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: u2, in: messages))
        XCTAssertNil(HandoffComposer.prompt(before: UUID(), in: messages))

        let onlyEmpty: [LocalMessage] = [
            LocalMessage(id: blank, role: .user, text: "  ", createdAt: start),
            LocalMessage(id: a2, role: .assistant, text: "respuesta", createdAt: start)
        ]
        XCTAssertNil(HandoffComposer.prompt(before: a2, in: onlyEmpty))
    }
}
