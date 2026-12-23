import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

final class LocalChatRequestBuilderTests: XCTestCase {
    private let endpointID = UUID()

    private func conversation(_ messages: [LocalMessage]) -> LocalConversation {
        LocalConversation(
            endpointID: endpointID,
            modelID: "qwen2.5:7b",
            messages: messages,
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    func testMessagesAppendsPendingAndDedupesTrimmedPrompt() {
        let chat = conversation([
            LocalMessage(role: .user, text: "old", createdAt: Date()),
            LocalMessage(role: .assistant, text: "answer", createdAt: Date()),
            LocalMessage(role: .assistant, text: "", createdAt: Date(), failure: .emptyResponse),
            LocalMessage(role: .assistant, text: "bad", createdAt: Date(), failure: .stream("x")),
            LocalMessage(role: .user, text: "   \n", createdAt: Date())
        ])
        let messages = LocalChatRequestBuilder.messages(from: chat, pendingPrompt: "  new prompt \n")
        XCTAssertEqual(messages.map(\.content), ["old", "answer", "new prompt"])
        XCTAssertEqual(messages.last?.role, "user")

        let trailing = conversation([LocalMessage(role: .user, text: "hola", createdAt: Date())])
        let deduped = LocalChatRequestBuilder.messages(from: trailing, pendingPrompt: "  hola \n")
        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.content, "hola")

        let noPending = LocalChatRequestBuilder.messages(
            from: conversation([
                LocalMessage(role: .user, text: "loaded", createdAt: Date()),
                LocalMessage(role: .assistant, text: "done", createdAt: Date())
            ]),
            pendingPrompt: "   \n"
        )
        XCTAssertEqual(noPending.map(\.content), ["loaded", "done"])
    }

    func testMessagesCapsAt40KeepingNewest() {
        let many = (0..<45).map { index in
            LocalMessage(
                role: index % 2 == 0 ? .user : .assistant,
                text: "m\(index)",
                createdAt: Date()
            )
        }
        let messages = LocalChatRequestBuilder.messages(from: conversation(many), pendingPrompt: "final")
        XCTAssertEqual(messages.count, 40)
        XCTAssertEqual(messages.last?.content, "final")
        XCTAssertEqual(messages.first?.content, "m6")
    }

    func testRequestURLMethodHeadersAndBody() throws {
        let messages = [
            LocalChatRequestMessage(role: "user", content: "line1\nline2"),
            LocalChatRequestMessage(role: "assistant", content: "ok")
        ]
        for base in ["http://127.0.0.1:11434", "http://127.0.0.1:1234/v1/"] {
            let request = try XCTUnwrap(LocalChatRequestBuilder.request(
                baseURL: base,
                model: "qwen2.5:7b",
                messages: messages,
                apiKey: "k"
            ))
            let expected = base.contains(":1234")
                ? "http://127.0.0.1:1234/v1/chat/completions"
                : "http://127.0.0.1:11434/v1/chat/completions"
            XCTAssertEqual(request.url?.absoluteString, expected)
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "text/event-stream")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer k")

            let body = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(request.httpBody)))
            XCTAssertEqual(body["model"]?.stringValue, "qwen2.5:7b")
            XCTAssertEqual(body["stream"]?.boolValue, true)
            XCTAssertEqual(body["stream_options"]?["include_usage"]?.boolValue, true)
            let sent = try XCTUnwrap(body["messages"]?.arrayValue)
            XCTAssertEqual(sent.count, 2)
            XCTAssertEqual(sent[0]["role"]?.stringValue, "user")
            XCTAssertEqual(sent[0]["content"]?.stringValue, "line1\nline2")
        }

        let withoutKey = try XCTUnwrap(LocalChatRequestBuilder.request(
            baseURL: "http://127.0.0.1:11434",
            model: "m",
            messages: messages,
            apiKey: ""
        ))
        XCTAssertNil(withoutKey.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(LocalChatRequestBuilder.request(
            baseURL: "ftp://127.0.0.1",
            model: "m",
            messages: messages,
            apiKey: ""
        ))
    }

    func testRequestNeverContainsAPIKeyInURLOrBody() throws {
        let key = "sk-secret-123"
        let request = try XCTUnwrap(LocalChatRequestBuilder.request(
            baseURL: "http://127.0.0.1:11434",
            model: "m",
            messages: [LocalChatRequestMessage(role: "user", content: "hola")],
            apiKey: key
        ))
        XCTAssertFalse(request.url?.absoluteString.contains(key) ?? false)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(key)")
        let bodyText = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertFalse(bodyText.contains(key))
    }

    func testRequestTrimsTheKeyAndKeepsTheV1BaseURL() throws {
        let request = try XCTUnwrap(LocalChatRequestBuilder.request(
            baseURL: "http://192.168.1.198:8000/v1",
            model: "m",
            messages: [LocalChatRequestMessage(role: "user", content: "hola")],
            apiKey: "  sk-strata-secret\n"
        ))
        XCTAssertEqual(request.url?.absoluteString, "http://192.168.1.198:8000/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-strata-secret")
    }
}
