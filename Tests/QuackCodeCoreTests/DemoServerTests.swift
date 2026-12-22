import XCTest
@testable import QuackCodeCore

/// The built-in demo server: its HTTP and WebSocket framing, its demo
/// project and the endpoints the app talks to, all on the loopback interface.
final class DemoServerTests: XCTestCase {
    func testHTTPRequestParsesMethodTargetHeadersAndBody() {
        let body = Data(#"{"text":"hola"}"#.utf8)
        var data = Data("""
        POST /api/session/ses_1/prompt?limit=200&location%5Bdirectory%5D=%2FDemo HTTP/1.1\r
        Host: 127.0.0.1:4096\r
        Content-Type: application/json\r
        Content-Length: \(body.count)\r
        \r

        """.utf8)
        data.append(body)

        guard let parsed = DemoHTTPRequest.parse(data) else {
            return XCTFail("the request did not parse")
        }

        XCTAssertEqual(parsed.consumed, data.count)
        XCTAssertEqual(parsed.request.method, "POST")
        XCTAssertEqual(parsed.request.path, "/api/session/ses_1/prompt")
        XCTAssertEqual(parsed.request.query["limit"], "200")
        XCTAssertEqual(parsed.request.query["location[directory]"], "/Demo")
        XCTAssertEqual(parsed.request.headers["content-type"], "application/json")
        XCTAssertEqual(parsed.request.body, body)
    }

    func testHTTPRequestWaitsForTheWholeBody() {
        let body = Data(#"{"text":"hola"}"#.utf8)
        let head = Data("""
        POST /api/session/ses_1/prompt HTTP/1.1\r
        Content-Length: \(body.count)\r
        \r

        """.utf8)

        XCTAssertNil(DemoHTTPRequest.parse(head))
        XCTAssertNil(DemoHTTPRequest.parse(head + body.prefix(3)))

        let complete = head + body
        let parsed = DemoHTTPRequest.parse(complete)
        XCTAssertEqual(parsed?.consumed, complete.count)
        XCTAssertEqual(parsed?.request.body, body)
    }

    func testWebSocketAcceptKeyMatchesTheStandardExample() {
        XCTAssertEqual(
            DemoWebSocket.acceptKey(for: "dGhlIHNhbXBsZSBub25jZQ=="),
            "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
        )
    }

    func testWebSocketServerFrameRoundTrip() {
        for payload in [Data("hola".utf8), Data(repeating: 0x41, count: 300)] {
            let frame = DemoWebSocket.frame(opcode: 0x2, payload: payload)
            let parsed = DemoWebSocket.parseFrames(frame)
            XCTAssertEqual(parsed.consumed, frame.count)
            XCTAssertEqual(parsed.frames, [DemoWebSocket.Frame(opcode: 0x2, payload: payload)])
        }
    }

    func testWebSocketMaskedFrameIsUnmasked() {
        // A masked "hola" frame from a client: FIN + binary, mask bit,
        // length 4, the mask 0x12 0x34 0x56 0x78 and the masked bytes.
        let mask: [UInt8] = [0x12, 0x34, 0x56, 0x78]
        let text = Array("hola".utf8)
        var bytes: [UInt8] = [0x82, 0x80 | UInt8(text.count)]
        bytes.append(contentsOf: mask)
        bytes.append(contentsOf: zip(text, 0..<text.count).map { $0 ^ mask[$1 % 4] })

        let parsed = DemoWebSocket.parseFrames(Data(bytes))
        XCTAssertEqual(parsed.consumed, bytes.count)
        XCTAssertEqual(parsed.frames.first?.opcode, 0x2)
        XCTAssertEqual(parsed.frames.first?.payload, Data(text))
    }

    func testWebSocketPartialFrameIsAwaited() {
        let frame = DemoWebSocket.frame(opcode: 0x1, payload: Data("listo".utf8))
        let partial = DemoWebSocket.parseFrames(frame.prefix(frame.count - 2))
        XCTAssertEqual(partial.consumed, 0)
        XCTAssertTrue(partial.frames.isEmpty)
    }

    func testDemoProjectTreeAndFiles() throws {
        let root = try XCTUnwrap(DemoServer.listing(folder: "", in: "/Demo"))
        XCTAssertTrue(root.contains { $0.name == "README.md" && !$0.isDirectory })
        XCTAssertTrue(root.contains { $0.name == "QuackCode" && $0.isDirectory })
        XCTAssertTrue(root.contains { $0.name == "web" && $0.isDirectory })

        let sources = try XCTUnwrap(DemoServer.listing(folder: "QuackCode/Files", in: "/Demo"))
        XCTAssertEqual(sources.map(\.name), ["FilePane.swift", "FileTree.swift"])

        let serverRoot = try XCTUnwrap(DemoServer.listing(folder: "", in: "/"))
        XCTAssertEqual(serverRoot, [FileEntry(path: "Demo/", isDirectory: true)])

        let nested = try XCTUnwrap(DemoServer.listing(folder: "Demo/QuackCode", in: "/"))
        XCTAssertEqual(nested.map(\.name), ["Files", "Tests"])

        let pane = try XCTUnwrap(DemoServer.file(path: "QuackCode/Files/FilePane.swift", in: "/Demo"))
        XCTAssertTrue(pane.contains("UIPasteboard.general.string = document.text"))
        XCTAssertTrue(pane.contains("Haptics.success()"))

        XCTAssertNil(DemoServer.listing(folder: "No existe", in: "/Demo"))
        XCTAssertNil(DemoServer.file(path: "No existe.swift", in: "/Demo"))
    }

    func testSeededWelcomeChatIsAFinishedTurnWithAToolAndAnAnswer() throws {
        let messages = DemoServer.seedMessages(for: DemoServer.welcomeSessionID)
        XCTAssertFalse(messages.isEmpty)

        let data = try JSONSerialization.data(withJSONObject: ["data": messages])
        let parsed = ChatMessageParser.messages(from: data)

        XCTAssertEqual(parsed.first?.role, .user)
        let assistant = try XCTUnwrap(parsed.last)
        XCTAssertEqual(assistant.role, .assistant)
        XCTAssertTrue(assistant.isFinished)
        XCTAssertTrue(assistant.blocks.contains { $0.kind == .tool })
        XCTAssertTrue(assistant.blocks.contains { $0.kind == .text })
        XCTAssertTrue(assistant.answer.contains("```swift"))
        XCTAssertTrue(ChatRunState.isFinished(parsed))
        XCTAssertTrue(ChatRunState.hasResult(parsed))
    }

    func testSeededCatalogueParses() throws {
        let models = DemoServer.modelsForTests()
        XCTAssertEqual(models.count, 1)
        XCTAssertEqual(models.first?.contextLimit, 200_000)
        XCTAssertEqual(models.first?.variants, ["low", "medium", "high"])

        let agents = DemoServer.agentsForTests()
        XCTAssertTrue(agents.contains { $0.id == "build" && $0.isSelectable })
        XCTAssertTrue(agents.contains { $0.id == "explore" && $0.isSubagent && !$0.isSelectable })

        let commands = DemoServer.commandsForTests()
        XCTAssertEqual(commands.map(\.name), ["init"])
    }

    func testDemoServerAnswersTheAppAPI() async throws {
        let server = DemoServer()
        let url = try await server.start()
        defer { server.stop() }

        let settings = ConnectionSettings(
            baseURL: url.absoluteString,
            defaultDirectory: DemoServer.projectDirectory,
            username: "demo",
            filesDirectory: DemoServer.projectDirectory
        )
        let client = try XCTUnwrap(OpenCodeClient(settings: settings, password: ""))

        let info = try await client.serverInfo()
        XCTAssertEqual(info["version"]?.stringValue, "1.0-demo")
        XCTAssertEqual(info["capabilities"]?["persistentPty"]?.boolValue, true)

        let (page, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let html = String(decoding: page, as: UTF8.self)
        XCTAssertTrue(html.contains("Demo local") || html.contains("Local demo"))
        XCTAssertTrue(html.contains("<title>QuackCode"))
        XCTAssertTrue(html.contains("id=\"probar\""), "the page is cut: \(html.count) bytes")
        XCTAssertTrue(html.contains("</html>"), "the page is cut: \(html.count) bytes")

        let directory = try await client.defaultDirectory()
        XCTAssertEqual(directory, DemoServer.projectDirectory)

        let sessions = try await client.sessions()
        XCTAssertTrue(sessions.contains { $0.id == DemoServer.welcomeSessionID })
        let welcome = try await client.session(id: DemoServer.welcomeSessionID)
        XCTAssertEqual(welcome.id, DemoServer.welcomeSessionID)
        XCTAssertFalse(welcome.title?.isEmpty ?? true)

        let thread = try await client.messages(sessionID: DemoServer.welcomeSessionID)
        let parsed = ChatMessageParser.messages(from: thread)
        XCTAssertTrue(ChatRunState.isFinished(parsed))
        XCTAssertTrue(parsed.last?.answer.contains("```swift") == true)

        let models = try await client.models(directory: DemoServer.projectDirectory)
        XCTAssertEqual(models.first?.contextLimit, 200_000)
        let agents = try await client.agents(directory: DemoServer.projectDirectory)
        XCTAssertTrue(agents.contains { $0.id == "revisor" })
        let commands = try await client.commands(directory: DemoServer.projectDirectory)
        XCTAssertEqual(commands.map(\.name), ["init"])

        let files = try await client.listFiles(path: "", directory: DemoServer.projectDirectory)
        XCTAssertTrue(files.contains { $0.name == "README.md" })
        let source = try await client.readFile(
            path: "QuackCode/Files/FilePane.swift",
            directory: DemoServer.projectDirectory
        )
        XCTAssertTrue(source.contains("UIPasteboard"))

        let created = try await client.createSession(title: nil, directory: DemoServer.projectDirectory)
        let terminal = try await client.createPersistentPTY(
            sessionID: created.id,
            directory: DemoServer.projectDirectory,
            title: "Demo"
        )
        XCTAssertTrue(terminal.isRunning)
        XCTAssertEqual(terminal.cwd, DemoServer.projectDirectory)
        let ticket = await client.persistentPTYTicket(id: terminal.id)
        XCTAssertNotNil(ticket)

        try await client.sendPrompt(sessionID: created.id, text: "Hola")

        var permission: PermissionRequest?
        for _ in 0..<60 {
            if let first = try await client.pendingPermissions(sessionID: created.id).first {
                permission = first
                break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let request = try XCTUnwrap(permission)
        XCTAssertEqual(request.action, "bash")
        XCTAssertTrue(request.resources.contains("swift test"))

        try await client.replyPermission(sessionID: created.id, requestID: request.id, reply: "once")

        var finished = false
        for _ in 0..<120 {
            let values = try await client.messages(sessionID: created.id)
            let messages = ChatMessageParser.messages(from: values)
            if ChatRunState.isFinished(messages), messages.count >= 2 {
                finished = true
                break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertTrue(finished, "the demo turn did not finish")
    }

    func testDemoServerLocalModelRoutes() async throws {
        let server = DemoServer()
        let url = try await server.start()
        defer { server.stop() }

        let (modelsData, modelsResponse) = try await URLSession.shared.data(
            from: url.appendingPathComponent("v1/models")
        )
        XCTAssertEqual((modelsResponse as? HTTPURLResponse)?.statusCode, 200)
        let modelsJSON = try XCTUnwrap(JSONValue.parse(modelsData))
        let first = try XCTUnwrap(modelsJSON["data"]?.arrayValue?.first)
        XCTAssertEqual(first["id"]?.stringValue, DemoLocalFixtures.modelID)
        XCTAssertNil(first["meta"])
        XCTAssertNil(first["architecture"])

        var chat = URLRequest(url: url.appendingPathComponent("v1/chat/completions"))
        chat.httpMethod = "POST"
        chat.setValue("application/json", forHTTPHeaderField: "Content-Type")
        chat.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": DemoLocalFixtures.modelID,
            "messages": [["role": "user", "content": "hola"]],
            "stream": true
        ])
        let (sseData, sseResponse) = try await URLSession.shared.data(for: chat)
        XCTAssertEqual((sseResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(
            ((sseResponse as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "")
                .contains("text/event-stream")
        )
        let sseText = String(decoding: sseData, as: UTF8.self)
        XCTAssertTrue(sseText.contains("data: [DONE]"))
        var decoder = LocalChatStreamDecoder()
        let events = decoder.consume(sseData) + decoder.finish()
        XCTAssertTrue(events.contains { if case .delta = $0 { return true } else { return false } })
        XCTAssertTrue(events.contains { if case .timings = $0 { return true } else { return false } })
        XCTAssertTrue(events.contains { if case .usage = $0 { return true } else { return false } })
        XCTAssertEqual(events.last, .done)

        var bad = chat
        bad.httpBody = Data("not json".utf8)
        let (_, badResponse) = try await URLSession.shared.data(for: bad)
        XCTAssertEqual((badResponse as? HTTPURLResponse)?.statusCode, 400)

        var unknown = chat
        unknown.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "missing-model",
            "messages": [["role": "user", "content": "hola"]]
        ])
        let (_, unknownResponse) = try await URLSession.shared.data(for: unknown)
        XCTAssertEqual((unknownResponse as? HTTPURLResponse)?.statusCode, 404)
    }

    func testDemoTerminalAnswersOverItsWebSocket() async throws {
        let server = DemoServer()
        let url = try await server.start()
        defer { server.stop() }

        let settings = ConnectionSettings(
            baseURL: url.absoluteString,
            defaultDirectory: DemoServer.projectDirectory,
            username: "demo",
            filesDirectory: DemoServer.projectDirectory
        )
        let client = try XCTUnwrap(OpenCodeClient(settings: settings, password: ""))
        let terminal = try await client.createPersistentPTY(
            sessionID: DemoServer.welcomeSessionID,
            directory: DemoServer.projectDirectory,
            title: "Demo"
        )
        let ticket = await client.persistentPTYTicket(id: terminal.id)
        let request = try XCTUnwrap(
            client.persistentPTYSocketRequest(id: terminal.id, cursor: nil, ticket: ticket)
        )

        let task = URLSession.shared.webSocketTask(with: request)
        task.resume()
        defer { task.cancel(with: .normalClosure, reason: nil) }

        // The first message is the control frame that attaches the terminal.
        let attached = try await receiveText(task, timeout: 5)
        XCTAssertTrue(attached.contains("\"type\":\"attached\""))

        // The banner arrives as a binary frame and ends with the prompt.
        let banner = try await receiveData(task, timeout: 5)
        let text = String(decoding: banner, as: UTF8.self)
        XCTAssertTrue(text.contains("help"))

        try await task.send(.data(Data("help\r".utf8)))

        var output = ""
        for _ in 0..<24 {
            let data = try await receiveData(task, timeout: 5)
            output += String(decoding: data, as: UTF8.self)
            if output.contains("swift test") { break }
        }
        XCTAssertTrue(output.contains("Comandos de la demo") || output.contains("Demo commands"))
        XCTAssertTrue(output.contains("swift test"))
    }

    // MARK: - WebSocket helpers

    private func receiveText(
        _ task: URLSessionWebSocketTask,
        timeout: TimeInterval
    ) async throws -> String {
        let message = try await withTimeout(timeout) { try await task.receive() }
        switch message {
        case .string(let text):
            return text
        case .data(let data):
            return String(decoding: data, as: UTF8.self)
        @unknown default:
            return ""
        }
    }

    private func receiveData(
        _ task: URLSessionWebSocketTask,
        timeout: TimeInterval
    ) async throws -> Data {
        let message = try await withTimeout(timeout) { try await task.receive() }
        switch message {
        case .data(let data):
            return data
        case .string(let text):
            return Data(text.utf8)
        @unknown default:
            return Data()
        }
    }

    private func withTimeout<T>(
        _ seconds: TimeInterval,
        _ operation: @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw DemoServerTestsError.timeout
            }
            guard let first = try await group.next() else {
                throw DemoServerTestsError.timeout
            }
            group.cancelAll()
            return first
        }
    }
}

private enum DemoServerTestsError: Error {
    case timeout
}

private extension DemoServer {
    static func parsed(_ value: Any) -> JSONValue? {
        guard let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return JSONValue.parse(data)
    }

    static func modelsForTests() -> [ModelInfo] {
        (parsed(models())?.arrayValue ?? []).compactMap(ModelInfo.parse)
    }

    static func agentsForTests() -> [AgentInfo] {
        (parsed(agents())?.arrayValue ?? []).compactMap(AgentInfo.parse)
    }

    static func commandsForTests() -> [SlashCommand] {
        (parsed(commands())?.arrayValue ?? []).compactMap(SlashCommand.parse)
    }
}
