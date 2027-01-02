import XCTest
@testable import QuackCodeCore

final class SessionQuestionTests: XCTestCase {
    func testNestedEventAndInlineReply() throws {
        let event = try XCTUnwrap(ServerEvent(json: #"{"type":"form.created","data":{"form":{"id":"frm_1","sessionID":"s","metadata":{"kind":"question","tool":{"id":"p","messageID":"m"}},"fields":[{"key":"q0","type":"string","options":[{"label":"Main","value":"main"}]},{"key":"q1","type":"multiselect","custom":true,"options":[{"label":"Tests","value":"test"}]}]}}}"#))
        XCTAssertEqual(event.sessionID, "s")
        let raw = try XCTUnwrap(event.payload["data"]?["form"])
        XCTAssertNil(SessionQuestionForm(raw, sessionID: "other"))
        let form = try XCTUnwrap(SessionQuestionForm(raw, sessionID: "s"))
        var rows = [ChatMessage(id: "m", role: .assistant, text: "", blocks: [ChatBlock(id: "p", kind: .tool, title: "question", body: "", status: .running)])]
        form.attach(to: &rows)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.blocks.first?.questionForm, form)
        XCTAssertNil(form.reply(selected: [:], text: [:]))
        let reply = form.reply(selected: ["q0": ["main"], "q1": ["test"]], text: ["q1": " docs "])
        XCTAssertEqual(reply, .object(["answer": .object(["q0": .string("main"), "q1": .array([.string("test"), .string("docs")])])]))
    }
}
