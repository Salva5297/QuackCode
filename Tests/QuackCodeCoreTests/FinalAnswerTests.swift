import XCTest
@testable import QuackCodeCore

final class FinalAnswerTests: XCTestCase {
    func testOnlyClosedAnswerAfterToolsQualifiesAcrossTurns() {
        var thread: [ChatMessage] = []
        for turn in 1...3 {
            thread.append(ChatMessage(id: "u\(turn)", role: .user, text: "Go"))
            XCTAssertFalse(ChatRunState.hasFinalAnswer(thread))
            let tool = ChatBlock(id: "t", kind: .tool, title: "Run", body: "OK")
            let text = ChatBlock(id: "a", kind: .text, title: "", body: "Done")
            var reply = ChatMessage(id: "a\(turn)", role: .assistant, text: "", blocks: [tool])
            XCTAssertFalse(ChatRunState.hasFinalAnswer(thread + [reply]))
            reply.blocks = [text, tool]
            XCTAssertFalse(ChatRunState.hasFinalAnswer(thread + [reply]))
            reply.blocks = [tool, text]
            reply.isFinished = false
            XCTAssertFalse(ChatRunState.hasFinalAnswer(thread + [reply]))
            reply.isFinished = true
            thread.append(reply)
            XCTAssertTrue(ChatRunState.hasFinalAnswer(thread))
        }
    }
}
