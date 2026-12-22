import CryptoKit
import Foundation
import Network

/// The built-in demo server.
///
/// QuackCode is a client for an OpenCode server that the user runs on their
/// own computer. So every feature used to need a computer before it could be
/// seen, and a reviewer trying the app alone only met the pairing screen.
/// This server runs inside the app, on the loopback interface, and speaks the
/// same HTTP, SSE and WebSocket endpoints the app uses for a real OpenCode
/// server: a scripted agent with a permission request, a terminal that answers
/// commands, the demo project's files and a web page for the browser.
///
/// Everything it serves is invented (`/Demo` is not a folder on the phone)
/// and nothing leaves the device. The app adds it as an ordinary saved server
/// marked as the demo, so switching to it, its tabs and its password rules
/// are the same as any other server's.
final class DemoServer: @unchecked Sendable {
    /// The folder the demo project lives in. It is what the files section
    /// opens and the folder the terminal starts in.
    static let projectDirectory = "/Demo"
    /// The chat that opens the first time the demo is tried.
    static let welcomeSessionID = "ses_demo_release"
    static let readmeSessionID = "ses_demo_readme"
    static let subagentSessionID = "ses_demo_subagents"

    private static let terminalHostID = "ses_demo_terminal_host"
    private static let modelID = "quack-demo-1"
    private static let providerID = "quackcode"
    private static let defaultModel: [String: Any] = [
        "id": modelID,
        "providerID": providerID,
        "variant": "medium"
    ]
    private static let chatAgent = "build"

    private let queue = DispatchQueue(label: "com.salva.QuackCode.demo-server")
    private var listener: NWListener?
    private var baseURL: URL?
    private var ready = false
    private var stopped = false
    private var pendingStarts: [CheckedContinuation<URL, Error>] = []

    private var clients: [UUID: Client] = [:]
    private var eventClients: [UUID: Client] = [:]
    private var terminalSockets: [String: Client] = [:]

    private var sessions: [DemoSession] = []
    private var pendingPermissions: [String: [[String: Any]]] = [:]
    private var runs: [String: DemoRun] = [:]
    private var terminals: [String: DemoTerminal] = [:]
    private var sessionCounter = 0
    private var messageCounter = 0
    private var permissionCounter = 0

    init() {
        sessions = Self.seedSessions()
        sessions.insert(Self.terminalHostSession(), at: 0)
        messageCounter = 100
    }

    // MARK: - Lifecycle

    /// Starts listening on a free loopback port. Calling it again returns the
    /// same address while the listener is alive.
    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: DemoServerError.stopped)
                    return
                }

                if let url = self.baseURL, self.listener != nil, self.ready {
                    continuation.resume(returning: url)
                    return
                }

                if self.listener != nil {
                    self.pendingStarts.append(continuation)
                    return
                }

                self.baseURL = nil
                self.ready = false
                self.stopped = false
                let parameters = NWParameters.tcp
                parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)

                let listener: NWListener
                do {
                    listener = try NWListener(using: parameters)
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                self.listener = listener
                self.pendingStarts = [continuation]

                listener.newConnectionHandler = { [weak self] connection in
                    self?.accept(connection)
                }

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }

                    switch state {
                    case .ready:
                        guard self.listener === listener else { return }
                        guard let port = listener.port?.rawValue,
                              let url = URL(string: "http://127.0.0.1:\(port)")
                        else {
                            self.listener = nil
                            self.baseURL = nil
                            self.ready = false
                            let waiters = self.pendingStarts
                            self.pendingStarts.removeAll()
                            for waiter in waiters {
                                waiter.resume(throwing: DemoServerError.noPort)
                            }
                            return
                        }
                        self.baseURL = url
                        self.ready = true
                        let waiters = self.pendingStarts
                        self.pendingStarts.removeAll()
                        for waiter in waiters {
                            waiter.resume(returning: url)
                        }

                    case .failed(let error):
                        guard self.listener === listener else { return }
                        self.listener = nil
                        self.baseURL = nil
                        self.ready = false
                        let waiters = self.pendingStarts
                        self.pendingStarts.removeAll()
                        for waiter in waiters {
                            waiter.resume(throwing: error)
                        }

                    case .cancelled:
                        guard self.listener === listener else { return }
                        self.listener = nil
                        self.baseURL = nil
                        self.ready = false
                        let waiters = self.pendingStarts
                        self.pendingStarts.removeAll()
                        for waiter in waiters {
                            waiter.resume(throwing: DemoServerError.stopped)
                        }

                    default:
                        break
                    }
                }

                listener.start(queue: self.queue)
            }
        }
    }

    /// Closes every connection and the listener. The demo project and the
    /// chats are kept so starting it again in the same launch continues
    /// where it was.
    func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func stopLocked() {
        stopped = true
        listener?.cancel()
        listener = nil
        baseURL = nil
        ready = false
        let waiters = pendingStarts
        pendingStarts.removeAll()
        for waiter in waiters {
            waiter.resume(throwing: DemoServerError.stopped)
        }

        for client in clients.values {
            client.connection.cancel()
        }
        clients.removeAll()
        eventClients.removeAll()
        terminalSockets.removeAll()
        pendingPermissions.removeAll()
        runs.removeAll()
    }

    private func accept(_ connection: NWConnection) {
        let client = Client(connection: connection)
        clients[client.id] = client

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receive(client)
            case .failed, .cancelled:
                self.close(client)
            default:
                break
            }
        }

        connection.start(queue: queue)
    }

    private func receive(_ client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            if let data, !data.isEmpty {
                if client.isWebSocket {
                    client.socketBuffer.append(data)
                    self.readSocketFrames(client)
                } else if client.isEventStream {
                    // The event stream has no request body to read; the
                    // connection only stays open until the app closes it.
                } else {
                    client.buffer.append(data)
                    self.process(client)
                }
            }

            if isComplete || error != nil {
                self.close(client)
                return
            }

            if !client.closed {
                self.receive(client)
            }
        }
    }

    private func close(_ client: Client) {
        guard !client.closed else { return }
        client.closed = true

        client.connection.cancel()
        clients[client.id] = nil
        eventClients[client.id] = nil
        if let ptyID = client.ptyID, terminalSockets[ptyID]?.id == client.id {
            terminalSockets[ptyID] = nil
        }
    }

    private func process(_ client: Client) {
        while !client.closed, !client.isEventStream, !client.isWebSocket {
            switch DemoHTTPRequest.parseResult(client.buffer) {
            case .incomplete:
                return
            case .malformed:
                sendJSON(client, status: 400, value: ["error": "bad request"])
                return
            case .complete(let request, let consumed):
                client.buffer.removeFirst(consumed)
                route(request, client: client)
            }
        }

        if client.isWebSocket, !client.closed, !client.buffer.isEmpty {
            client.socketBuffer.append(client.buffer)
            client.buffer.removeAll()
            readSocketFrames(client)
        }
    }

    // MARK: - Routing

    private func route(_ request: DemoHTTPRequest, client: Client) {
        let method = request.method
        let path = request.path
        let segments = path.split(separator: "/").map(String.init)

        if method == "GET", path == "/" || path == "/index.html" || path == "/demo" {
            sendHTML(client, Self.webPage())
            return
        }

        if method == "GET", path == "/v1/models" {
            sendJSON(client, value: [
                "object": "list",
                "data": [[
                    "id": DemoLocalFixtures.modelID,
                    "object": "model",
                    "created": 1_700_000_000,
                    "owned_by": "quackcode"
                ]]
            ])
            return
        }

        if method == "POST", path == "/v1/chat/completions" {
            handleLocalChatCompletion(request: request, client: client)
            return
        }

        guard segments.first == "api" else {
            sendText(client, status: 404, text: L("No encontrado", "Not found"))
            return
        }

        let parts = Array(segments.dropFirst())

        switch (method, parts.first ?? "") {
        case ("GET", "info"):
            sendJSON(client, value: [
                "version": "1.0-demo",
                "capabilities": ["persistentPty": true]
            ])
        case ("GET", "health"):
            sendJSON(client, value: ["ok": true])
        case ("GET", "location"):
            sendJSON(client, value: ["directory": Self.projectDirectory])
        case ("GET", "model"):
            sendJSON(client, value: ["data": Self.models()])
        case ("GET", "agent"):
            sendJSON(client, value: ["data": Self.agents()])
        case ("GET", "command"):
            sendJSON(client, value: ["data": Self.commands()])
        case ("GET", "event"):
            openEventStream(client, request: request)
        case ("GET", "session") where parts.count == 1:
            listSessions(request: request, client: client)
        case ("POST", "session") where parts.count == 1:
            createSession(request: request, client: client)
        case ("GET", "session") where parts.count == 2 && parts[1] == "active":
            sendJSON(client, value: ["data": activeSessions()])
        case (_, "session") where parts.count >= 2:
            routeSession(method: method, parts: Array(parts.dropFirst()), request: request, body: request.body, client: client)
        case (_, "fs"):
            routeFiles(method: method, parts: Array(parts.dropFirst()), request: request, client: client)
        case (_, "pty"):
            routePTY(method: method, parts: Array(parts.dropFirst()), request: request, client: client)
        case (_, "experimental"):
            routeExperimental(method: method, parts: Array(parts.dropFirst()), request: request, client: client)
        default:
            sendJSON(client, status: 404, value: ["error": "not found"])
        }
    }

    private func handleLocalChatCompletion(request: DemoHTTPRequest, client: Client) {
        guard let root = JSONValue.parse(request.body),
              let object = root.objectValue,
              let messages = object["messages"]?.arrayValue,
              !messages.isEmpty,
              let lastUser = messages.last(where: { $0["role"]?.stringValue == "user" }),
              let prompt = lastUser["content"]?.stringValue
        else {
            sendJSON(client, status: 400, value: [
                "error": ["message": L("Faltan los mensajes.", "Messages are required.")]
            ])
            return
        }

        let model = object["model"]?.stringValue ?? DemoLocalFixtures.modelID
        guard model == DemoLocalFixtures.modelID else {
            sendJSON(client, status: 404, value: [
                "error": ["message": L("Modelo no encontrado.", "Model not found.")]
            ])
            return
        }

        let chunks = DemoLocalFixtures.sseChunks(for: prompt)
        let headers = "HTTP/1.1 200 OK\r\n" +
            "Content-Type: text/event-stream\r\n" +
            "Cache-Control: no-cache\r\n" +
            "Connection: close\r\n\r\n"
        client.connection.send(
            content: Data(headers.utf8),
            isComplete: false,
            completion: .contentProcessed { _ in }
        )

        for (index, chunk) in chunks.enumerated() {
            queue.asyncAfter(deadline: .now() + 0.08 * Double(index + 1)) { [weak self] in
                guard let self, !client.closed else { return }
                client.connection.send(
                    content: Data(chunk.utf8),
                    isComplete: false,
                    completion: .contentProcessed { [weak self] _ in
                        guard index == chunks.count - 1 else { return }
                        self?.queue.async { self?.close(client) }
                    }
                )
            }
        }
    }

    private func routeSession(
        method: String,
        parts: [String],
        request: DemoHTTPRequest,
        body: Data,
        client: Client
    ) {
        guard let sessionID = parts.first, !sessionID.isEmpty else {
            sendJSON(client, status: 404, value: ["error": "session not found"])
            return
        }

        if parts.count == 1 {
            switch method {
            case "GET":
                guard let session = existingSession(sessionID) else {
                    sendJSON(client, status: 404, value: ["error": "session not found"])
                    return
                }
                sendJSON(client, value: ["data": sessionJSON(session)])
            case "PATCH":
                var session = ensureSession(sessionID)
                let object = jsonObject(body)
                if let title = object["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    session.title = title
                }
                session.updated = Self.now()
                store(session)
                broadcast("session.renamed", ["sessionID": sessionID, "title": session.title])
                sendJSON(client, value: ["data": sessionJSON(session)])
            case "DELETE":
                deleteSession(sessionID)
                sendEmpty(client)
            default:
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
            }
            return
        }

        let action = parts[1]

        switch action {
        case "message":
            guard method == "GET" else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
                return
            }
            let session = ensureSession(sessionID)
            sendJSON(client, value: ["data": Array(session.messages.reversed())])

        case "prompt":
            guard method == "POST" else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
                return
            }
            let object = jsonObject(body)
            let text = (object["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            startTurn(sessionID: sessionID, prompt: text.isEmpty ? L("Hola", "Hello") : text, askPermission: true)
            sendJSON(client, value: ["data": ["accepted": true]])

        case "interrupt":
            guard method == "POST" else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
                return
            }
            interrupt(sessionID: sessionID)
            sendJSON(client, value: ["data": ["stopped": true]])

        case "permission":
            if parts.count >= 4, parts[3] == "reply", method == "POST" {
                let requestID = parts[2]
                let object = jsonObject(body)
                let decision = object["decision"] as? String ?? "once"
                replyPermission(sessionID: sessionID, requestID: requestID, decision: decision)
                sendJSON(client, value: ["data": ["replied": true]])
            } else if method == "GET" {
                sendJSON(client, value: ["data": pendingPermissions[sessionID] ?? []])
            } else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
            }

        case "model":
            var session = ensureSession(sessionID)
            let object = jsonObject(body)
            if let model = object["model"] as? [String: Any], let id = model["id"] as? String, !id.isEmpty {
                session.model = model
                store(session)
            }
            sendJSON(client, value: ["data": sessionJSON(session)])

        case "agent":
            var session = ensureSession(sessionID)
            let object = jsonObject(body)
            if let agent = object["agent"] as? String, !agent.isEmpty {
                session.agent = agent
                store(session)
            }
            sendJSON(client, value: ["data": sessionJSON(session)])

        case "compact":
            guard method == "POST" else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
                return
            }
            compact(sessionID: sessionID)
            sendJSON(client, value: ["data": ["compacted": true]])

        case "command":
            guard method == "POST" else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
                return
            }
            let object = jsonObject(body)
            let name = object["name"] as? String ?? ""
            let text = object["text"] as? String ?? ""
            if name.lowercased() == "compact" {
                compact(sessionID: sessionID)
            } else {
                let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
                startTurn(
                    sessionID: sessionID,
                    prompt: prompt.isEmpty ? "/" + name : prompt,
                    askPermission: false
                )
            }
            sendJSON(client, value: ["data": ["ok": true]])

        default:
            sendJSON(client, status: 404, value: ["error": "not found"])
        }
    }

    private func routeFiles(
        method: String,
        parts: [String],
        request: DemoHTTPRequest,
        client: Client
    ) {
        guard method == "GET" else {
            sendJSON(client, status: 405, value: ["error": "method not allowed"])
            return
        }

        let directory = request.query["location[directory]"] ?? ""
        let location = directory.isEmpty ? Self.projectDirectory : directory

        if parts.first == "list" {
            let folder = request.query["path"] ?? ""
            guard let entries = Self.listing(folder: folder, in: location) else {
                sendJSON(client, status: 404, value: ["error": "folder not found"])
                return
            }
            sendJSON(client, value: [
                "data": entries.map { entry in
                    ["path": entry.path, "type": entry.isDirectory ? "directory" : "file"]
                }
            ])
            return
        }

        if parts.first == "read" {
            let path = parts.dropFirst().joined(separator: "/")
            guard let text = Self.file(path: path, in: location) else {
                sendJSON(client, status: 404, value: ["error": "file not found"])
                return
            }
            sendText(client, text: text)
            return
        }

        sendJSON(client, status: 404, value: ["error": "not found"])
    }

    private func routePTY(
        method: String,
        parts: [String],
        request: DemoHTTPRequest,
        client: Client
    ) {
        if parts.isEmpty {
            switch method {
            case "GET":
                sendJSON(client, value: ["data": terminals.values.map(ptyJSON)])
            case "POST":
                let info = ensureTerminal(id: "pty_demo_1")
                sendJSON(client, value: ["data": ptyJSON(info)])
            default:
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
            }
            return
        }

        let ptyID = parts[0]

        if parts.count == 1 {
            switch method {
            case "GET":
                sendJSON(client, value: ["data": ptyJSON(ensureTerminal(id: ptyID))])
            case "DELETE":
                terminals[ptyID] = nil
                sendEmpty(client)
            case "PUT":
                sendJSON(client, value: ["data": ptyJSON(ensureTerminal(id: ptyID))])
            default:
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
            }
            return
        }

        switch parts[1] {
        case "connect-token":
            guard method == "POST" else {
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
                return
            }
            sendJSON(client, value: ["data": ["ticket": "demo-\(ptyID)"]])
        case "connect":
            openTerminalSocket(client, request: request, ptyID: ptyID, persistent: false)
        default:
            sendJSON(client, status: 404, value: ["error": "not found"])
        }
    }

    private func routeExperimental(
        method: String,
        parts rawParts: [String],
        request: DemoHTTPRequest,
        client: Client
    ) {
        let parts = rawParts
        guard let kind = parts.first else {
            sendJSON(client, status: 404, value: ["error": "not found"])
            return
        }

        if kind == "session", parts.count == 3, parts[2] == "terminal" {
            let sessionID = parts[1]
            switch method {
            case "GET":
                let values = terminals.values.filter { $0.sessionID == sessionID }.map(ptyJSON)
                sendJSON(client, value: ["data": values])
            case "POST":
                let id = nextTerminalID()
                let info = ensureTerminal(id: id, sessionID: sessionID)
                sendJSON(client, value: ["data": ptyJSON(info)])
            default:
                sendJSON(client, status: 405, value: ["error": "method not allowed"])
            }
            return
        }

        if kind == "persistent-pty", parts.count >= 2 {
            let ptyID = parts[1]

            if parts.count == 2 {
                switch method {
                case "GET":
                    sendJSON(client, value: ["data": ptyJSON(ensureTerminal(id: ptyID))])
                case "DELETE":
                    terminals[ptyID] = nil
                    sendEmpty(client)
                case "PUT":
                    sendJSON(client, value: ["data": ptyJSON(ensureTerminal(id: ptyID))])
                default:
                    sendJSON(client, status: 405, value: ["error": "method not allowed"])
                }
                return
            }

            if parts.count == 3, parts[2] == "connect-token" {
                sendJSON(client, value: ["data": ["ticket": "demo-\(ptyID)"]])
                return
            }

            if parts.count == 3, parts[2] == "connect" {
                openTerminalSocket(client, request: request, ptyID: ptyID, persistent: true)
                return
            }
        }

        sendJSON(client, status: 404, value: ["error": "not found"])
    }

    // MARK: - Sessions

    private func listSessions(request: DemoHTTPRequest, client: Client) {
        let parentID = request.query["parentID"]
        let visible = sessions
            .filter { session in
                if let parentID, !parentID.isEmpty { return session.parentID == parentID }
                return true
            }
            .sorted { $0.updated > $1.updated }
            .map(sessionJSON)

        sendJSON(client, value: ["data": visible])
    }

    private func createSession(request: DemoHTTPRequest, client: Client) {
        let object = jsonObject(request.body)
        let metadata = object["metadata"] as? [String: Any]
        let isTerminalHost = metadata?["kind"] as? String == "terminal"

        sessionCounter += 1
        let suffix = UUID().uuidString.prefix(6).lowercased()
        let id = "ses_demo_new_\(sessionCounter)_\(suffix)"
        let now = Self.now()
        var session = DemoSession(
            id: id,
            title: isTerminalHost
                ? "Terminal"
                : (object["title"] as? String ?? L("Nueva sesión", "New session")),
            created: now,
            updated: now,
            isTerminalHost: isTerminalHost
        )

        if let agent = object["agent"] as? String, !agent.isEmpty {
            session.agent = agent
        }
        if let model = object["model"] as? [String: Any] {
            session.model = model
        }

        sessions.append(session)
        sendJSON(client, value: ["data": sessionJSON(session)])
    }

    private func existingSession(_ id: String) -> DemoSession? {
        sessions.first { $0.id == id }
    }

    /// A chat tab restored from the workspace may point at a session the demo
    /// no longer has after the app was launched again: it opens empty rather
    /// than stuck loading.
    private func ensureSession(_ id: String) -> DemoSession {
        if let session = existingSession(id) { return session }

        let now = Self.now()
        let session = DemoSession(
            id: id,
            title: L("Sesión de demo", "Demo session"),
            created: now,
            updated: now
        )
        sessions.append(session)
        return session
    }

    private func store(_ session: DemoSession) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.append(session)
        }
    }

    private func deleteSession(_ id: String) {
        if let run = runs[id] {
            run.cancelled = true
            runs[id] = nil
        }
        pendingPermissions[id] = nil
        sessions.removeAll { $0.id == id || $0.parentID == id }
    }

    private func activeSessions() -> [String: Any] {
        var active: [String: Any] = [:]
        for (id, run) in runs where !run.cancelled {
            active[id] = ["type": "running"]
        }
        for id in pendingPermissions.keys where !(pendingPermissions[id]?.isEmpty ?? true) {
            active[id] = ["type": "running"]
        }
        return active
    }

    private func sessionJSON(_ session: DemoSession) -> [String: Any] {
        var value: [String: Any] = [
            "id": session.id,
            "title": session.title,
            "time": ["created": session.created, "updated": session.updated],
            "agent": session.agent,
            "model": session.model
        ]
        if let parentID = session.parentID {
            value["parentID"] = parentID
        }
        if let metadata = session.metadata {
            value["metadata"] = metadata
        }
        return value
    }

    // MARK: - Turns

    private func startTurn(sessionID: String, prompt: String, askPermission: Bool) {
        var session = ensureSession(sessionID)
        let now = Self.now()

        messageCounter += 1
        let userID = "msg_demo_\(messageCounter)"
        session.messages.append([
            "id": userID,
            "type": "user",
            "text": prompt,
            "time": ["created": now]
        ])

        messageCounter += 1
        let assistantID = "msg_demo_\(messageCounter)"
        session.updated = now
        store(session)

        let run = DemoRun(
            sessionID: sessionID,
            assistantID: assistantID,
            prompt: prompt,
            askPermission: askPermission,
            reasoning: L(
                "Voy a ejecutar las pruebas del proyecto de demostración y resumir lo que vea.",
                "I'll run the demo project's tests and sum up what I see."
            ),
            command: "swift test",
            output: """
            [1/2] Building QuackCodeDemo
            [2/2] Running FilePaneTests
            Test Case 'testCopyUsesTheWholeDocument' passed
            Executed 12 tests, with 0 failures in 0.041 seconds
            """,
            answer: Self.answer(for: prompt, rejected: false)
        )
        run.rejectedAnswer = Self.answer(for: prompt, rejected: true)
        runs[sessionID] = run

        schedule(run, after: 0.18)
    }

    private func schedule(_ run: DemoRun, after seconds: Double) {
        let runID = run.id
        let sessionID = run.sessionID
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.advance(runID: runID, sessionID: sessionID)
        }
    }

    private func advance(runID: UUID, sessionID: String) {
        guard let run = runs[sessionID], run.id == runID, !run.cancelled else { return }

        let model = existingSession(sessionID)?.model ?? Self.defaultModel
        let agent = existingSession(sessionID)?.agent ?? Self.chatAgent

        switch run.phase {
        case 0:
            broadcast("session.status", [
                "sessionID": sessionID,
                "status": ["type": "busy"]
            ])
            broadcast("session.execution.started", [
                "sessionID": sessionID,
                "agent": agent,
                "model": model
            ])
            run.phase = 1
            schedule(run, after: 0.18)

        case 1:
            broadcast("session.step.started", [
                "sessionID": sessionID,
                "agent": agent,
                "model": model
            ])
            run.phase = 2
            schedule(run, after: 0.18)

        case 2:
            broadcast("session.reasoning.started", [
                "sessionID": sessionID,
                "assistantMessageID": run.assistantID,
                "partID": run.reasoningID
            ])
            broadcast("session.reasoning.delta", [
                "sessionID": sessionID,
                "assistantMessageID": run.assistantID,
                "partID": run.reasoningID,
                "text": run.reasoning
            ])
            broadcast("session.reasoning.ended", [
                "sessionID": sessionID,
                "assistantMessageID": run.assistantID,
                "partID": run.reasoningID,
                "text": run.reasoning
            ])
            run.phase = 3
            schedule(run, after: 0.22)

        case 3:
            broadcast("session.tool.input.started", [
                "sessionID": sessionID,
                "tool": "bash",
                "callID": run.toolID
            ])
            broadcast("session.tool.called", [
                "sessionID": sessionID,
                "tool": "bash",
                "callID": run.toolID,
                "input": ["command": run.command]
            ])
            if run.askPermission {
                run.phase = 4
                requestPermission(run)
            } else {
                run.phase = 5
                schedule(run, after: 0.28)
            }

        case 4:
            // Waiting for the answer to the permission card.
            break

        case 5:
            if run.rejected {
                let failure = L(
                    "La orden no se ha ejecutado: permiso rechazado.",
                    "The command did not run: permission rejected."
                )
                broadcast("session.tool.failed", [
                    "sessionID": sessionID,
                    "callID": run.toolID,
                    "error": ["message": failure]
                ])
            } else {
                broadcast("session.tool.progress", [
                    "sessionID": sessionID,
                    "callID": run.toolID,
                    "progress": L("Ejecutando las pruebas…", "Running the tests…")
                ])
                broadcast("session.tool.success", [
                    "sessionID": sessionID,
                    "callID": run.toolID,
                    "output": ["content": run.output]
                ])
            }
            run.answer = run.rejected ? run.rejectedAnswer : run.answer
            run.chunks = Self.chunks(of: run.answer)
            run.phase = 6
            schedule(run, after: 0.25)

        case 6:
            if run.chunkIndex == 0 {
                broadcast("session.text.started", [
                    "sessionID": sessionID,
                    "assistantMessageID": run.assistantID,
                    "partID": run.textID
                ])
            }
            if run.chunkIndex < run.chunks.count {
                let chunk = run.chunks[run.chunkIndex]
                run.chunkIndex += 1
                broadcast("session.text.delta", [
                    "sessionID": sessionID,
                    "assistantMessageID": run.assistantID,
                    "partID": run.textID,
                    "delta": chunk
                ])
                schedule(run, after: 0.055)
            } else {
                broadcast("session.text.ended", [
                    "sessionID": sessionID,
                    "assistantMessageID": run.assistantID,
                    "partID": run.textID,
                    "text": run.answer
                ])
                run.phase = 7
                schedule(run, after: 0.16)
            }

        case 7:
            broadcast("session.step.ended", [
                "sessionID": sessionID,
                "tokens": ["input": 1280, "output": 220, "cache": ["read": 1024]],
                "files": ["QuackCode/Files/FilePane.swift"]
            ])
            run.phase = 8
            schedule(run, after: 0.16)

        case 8:
            complete(run)

        case 9:
            broadcast("session.status", [
                "sessionID": sessionID,
                "status": ["type": "idle"]
            ])
            broadcast("session.idle", ["sessionID": sessionID])
            runs[sessionID] = nil

        default:
            break
        }
    }

    private func requestPermission(_ run: DemoRun) {
        permissionCounter += 1
        let id = "perm_demo_\(permissionCounter)"
        let permission: [String: Any] = [
            "id": id,
            "sessionID": run.sessionID,
            "action": "bash",
            "resources": [run.command],
            "message": L(
                "¿Permito ejecutar «\(run.command)» en la demo?",
                "Allow me to run “\(run.command)” in the demo?"
            )
        ]

        run.waitingPermission = id
        pendingPermissions[run.sessionID] = [permission]
        broadcast("permission.asked", permission)
    }

    private func replyPermission(sessionID: String, requestID: String, decision: String) {
        pendingPermissions[sessionID] = pendingPermissions[sessionID]?.filter {
            ($0["id"] as? String) != requestID
        }
        broadcast("permission.replied", [
            "sessionID": sessionID,
            "id": requestID,
            "decision": decision
        ])

        guard let run = runs[sessionID], run.waitingPermission == requestID else { return }
        run.waitingPermission = nil
        run.rejected = decision.lowercased() == "reject"
        run.phase = 5
        schedule(run, after: 0.12)
    }

    private func interrupt(sessionID: String) {
        guard let run = runs[sessionID] else { return }
        run.cancelled = true
        runs[sessionID] = nil

        if let requestID = run.waitingPermission {
            pendingPermissions[sessionID] = nil
            broadcast("permission.replied", [
                "sessionID": sessionID,
                "id": requestID,
                "decision": "reject"
            ])
        }

        broadcast("session.execution.interrupted", [
            "sessionID": sessionID,
            "message": L("El turno se ha detenido.", "The turn was stopped.")
        ])
        broadcast("session.status", [
            "sessionID": sessionID,
            "status": ["type": "idle"]
        ])
        broadcast("session.idle", ["sessionID": sessionID])
    }

    private func complete(_ run: DemoRun) {
        guard var session = existingSession(run.sessionID) else {
            runs[run.sessionID] = nil
            return
        }

        let started = Self.millis(run.startedAt)
        let completed = Self.now()

        let toolState: [String: Any]
        if run.rejected {
            toolState = [
                "status": "error",
                "input": ["command": run.command],
                "error": ["message": L("Permiso rechazado.", "Permission rejected.")],
                "time": ["start": started, "end": completed]
            ]
        } else {
            toolState = [
                "status": "completed",
                "input": ["command": run.command],
                "output": run.output,
                "time": ["start": started, "end": completed]
            ]
        }

        let assistant: [String: Any] = [
            "id": run.assistantID,
            "type": "assistant",
            "time": ["created": started, "completed": completed],
            "content": [
                ["id": run.reasoningID, "type": "reasoning", "text": run.reasoning],
                ["id": run.toolID, "type": "tool", "tool": "bash", "state": toolState],
                ["id": run.textID, "type": "text", "text": run.answer]
            ]
        ]

        session.messages.append(assistant)
        session.updated = completed
        if session.title == L("Nueva sesión", "New session") || session.title.isEmpty {
            session.title = Self.title(for: run.prompt)
            broadcast("session.renamed", ["sessionID": session.id, "title": session.title])
        }
        store(session)

        broadcast("session.execution.succeeded", [
            "sessionID": run.sessionID,
            "assistantMessageID": run.assistantID
        ])

        run.phase = 9
        schedule(run, after: 0.12)
    }

    private func compact(sessionID: String) {
        var session = ensureSession(sessionID)
        let now = Self.now()
        messageCounter += 1

        session.messages.append([
            "id": "msg_demo_\(messageCounter)",
            "type": "compaction",
            "status": "completed",
            "summary": L(
                "La conversación trata de preparar la versión 1.0 de QuackCode y de probar su demo integrada.",
                "The conversation is about preparing QuackCode's 1.0 release and trying its built-in demo."
            ),
            "time": ["created": now]
        ])
        session.updated = now
        store(session)

        broadcast("session.compaction.started", ["sessionID": sessionID])
        queue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.broadcast("session.compaction.ended", ["sessionID": sessionID])
        }
    }

    // MARK: - Event stream

    private func openEventStream(_ client: Client, request: DemoHTTPRequest) {
        let headers = "HTTP/1.1 200 OK\r\n" +
            "Content-Type: text/event-stream\r\n" +
            "Cache-Control: no-cache\r\n" +
            "Connection: keep-alive\r\n\r\n"

        client.isEventStream = true
        eventClients[client.id] = client
        client.connection.send(content: Data((headers + ": demo\n\n").utf8), isComplete: false, completion: .contentProcessed { _ in })
    }

    private func broadcast(_ type: String, _ data: [String: Any]) {
        guard !eventClients.isEmpty else { return }
        let payload: [String: Any] = ["type": type, "data": data]
        guard let json = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            return
        }

        let message = Data(("data: " + String(decoding: json, as: UTF8.self) + "\n\n").utf8)
        for client in eventClients.values {
            client.connection.send(content: message, isComplete: false, completion: .contentProcessed { [weak self, client = client.id] error in
                guard error != nil else { return }
                self?.queue.async { self?.eventClients[client] = nil }
            })
        }
    }

    // MARK: - Terminal

    private func nextTerminalID() -> String {
        // The prefix is what tells the app this is a persistent terminal;
        // the suffix keeps a terminal restored from a previous launch from
        // sharing its identifier with a new one.
        "pty_persistent_demo_\(UUID().uuidString.prefix(8).lowercased())"
    }

    private func ensureTerminal(id: String, sessionID: String? = nil) -> DemoTerminal {
        if let terminal = terminals[id] { return terminal }

        let terminal = DemoTerminal(
            id: id,
            sessionID: sessionID ?? Self.terminalHostID,
            cwd: Self.projectDirectory
        )
        terminals[id] = terminal
        return terminal
    }

    private func ptyJSON(_ terminal: DemoTerminal) -> [String: Any] {
        var value: [String: Any] = [
            "id": terminal.id,
            "title": L("Terminal de demo", "Demo terminal"),
            "cwd": terminal.cwd,
            "status": terminal.exited ? "exited" : "running"
        ]
        if let code = terminal.exitCode {
            value["exitCode"] = code
        }
        return value
    }

    private func openTerminalSocket(
        _ client: Client,
        request: DemoHTTPRequest,
        ptyID: String,
        persistent: Bool
    ) {
        guard let key = request.headers["sec-websocket-key"], !key.isEmpty else {
            sendJSON(client, status: 400, value: ["error": "websocket key missing"])
            return
        }

        let accept = DemoWebSocket.acceptKey(for: key)
        let response = "HTTP/1.1 101 Switching Protocols\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: \(accept)\r\n\r\n"

        client.isWebSocket = true
        client.ptyID = ptyID
        client.ptyPersistent = persistent
        terminalSockets[ptyID] = client

        let terminal = ensureTerminal(id: ptyID)
        let info = ptyJSON(terminal)

        client.connection.send(content: Data(response.utf8), isComplete: false, completion: .contentProcessed { [weak self] error in
            guard error == nil, let self else { return }
            if persistent {
                self.sendSocketJSON([
                    "type": "attached",
                    "info": info,
                    "replay": ["endOffset": 0]
                ], to: client)
            } else {
                self.sendSocketData(Data([0x00]), to: client)
            }

            let banner = L(
                "QuackCode · terminal de demo\r\nEscribe «help» para ver lo que puedes probar.\r\n",
                "QuackCode · demo terminal\r\nType “help” to see what you can try.\r\n"
            )
            self.sendTerminalOutput(banner + Self.prompt, to: client)
        })
    }

    private func readSocketFrames(_ client: Client) {
        let (frames, consumed) = DemoWebSocket.parseFrames(client.socketBuffer)
        guard consumed > 0 else { return }
        client.socketBuffer.removeFirst(consumed)

        for frame in frames {
            switch frame.opcode {
            case 0x8:
                sendSocketRaw(DemoWebSocket.frame(opcode: 0x8, payload: Data()), to: client)
                queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.close(client)
                }
                return

            case 0x9:
                sendSocketRaw(DemoWebSocket.frame(opcode: 0xA, payload: frame.payload), to: client)

            case 0x1, 0x2:
                if let ptyID = client.ptyID {
                    handleTerminalInput(frame.payload, ptyID: ptyID, client: client)
                }

            default:
                break
            }
        }
    }

    private func handleTerminalInput(_ data: Data, ptyID: String, client: Client) {
        let terminal = ensureTerminal(id: ptyID)
        guard !terminal.exited else { return }

        for byte in data {
            if terminal.escape {
                // An arrow key or another escape sequence: its final byte
                // ends it and the terminal ignores it.
                if (0x40...0x7E).contains(byte) {
                    terminal.escape = false
                }
                continue
            }

            switch byte {
            case 0x1B:
                terminal.escape = true

            case 0x03: // Ctrl+C
                terminal.line = ""
                sendTerminalOutput("^C\r\n", to: client)
                showPrompt(to: client)

            case 0x04: // Ctrl+D
                if terminal.line.isEmpty {
                    closeTerminal(terminal, client: client)
                    return
                }

            case 0x08, 0x7F: // Backspace
                if !terminal.line.isEmpty {
                    terminal.line.removeLast()
                    sendTerminalOutput("\u{8} \u{8}", to: client)
                }

            case 0x09: // Tab
                break

            case 0x0A, 0x0D: // Return
                let command = terminal.line.trimmingCharacters(in: .whitespacesAndNewlines)
                terminal.line = ""
                sendTerminalOutput("\r\n", to: client)
                if command.isEmpty {
                    showPrompt(to: client)
                } else if command == "exit" {
                    closeTerminal(terminal, client: client)
                } else {
                    let output = Self.terminalOutput(for: command)
                    sendTerminalOutput(output, to: client)
                    showPrompt(to: client)
                }

            case 0x20...0x7E:
                terminal.line.append(Character(UnicodeScalar(byte)))
                sendTerminalOutput(String(UnicodeScalar(byte)), to: client)

            default:
                break
            }
        }

        terminal.cursor += data.count
    }

    private func closeTerminal(_ terminal: DemoTerminal, client: Client) {
        terminal.exited = true
        terminal.exitCode = 0
        sendTerminalOutput(L("Hasta luego.\r\n", "Bye.\r\n"), to: client)
        if client.ptyPersistent {
            sendSocketJSON(["type": "exited", "exitCode": 0], to: client)
        } else {
            sendSocketRaw(DemoWebSocket.frame(opcode: 0x8, payload: Data()), to: client)
        }
        queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.close(client)
        }
    }

    private func showPrompt(to client: Client) {
        sendTerminalOutput(Self.prompt, to: client)
    }

    private func sendTerminalOutput(_ text: String, to client: Client) {
        guard let data = text.data(using: .utf8) else { return }
        if client.ptyPersistent {
            sendSocketData(data, to: client)
        } else {
            sendSocketText(text, to: client)
        }
    }

    // MARK: - Socket frames

    private func sendSocketJSON(_ object: [String: Any], to client: Client) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        sendSocketText(String(decoding: data, as: UTF8.self), to: client)
    }

    private func sendSocketText(_ text: String, to client: Client) {
        guard let data = text.data(using: .utf8) else { return }
        sendSocketRaw(DemoWebSocket.frame(opcode: 0x1, payload: data), to: client)
    }

    private func sendSocketData(_ data: Data, to client: Client) {
        sendSocketRaw(DemoWebSocket.frame(opcode: 0x2, payload: data), to: client)
    }

    private func sendSocketRaw(_ data: Data, to client: Client) {
        guard !client.closed else { return }
        client.connection.send(content: data, isComplete: false, completion: .contentProcessed { _ in })
    }

    // MARK: - Responses

    private func sendJSON(_ client: Client, status: Int = 200, value: Any) {
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])) ?? Data("{}".utf8)
        sendResponse(client, status: status, contentType: "application/json; charset=utf-8", body: data, close: true)
    }

    private func sendText(_ client: Client, status: Int = 200, text: String) {
        sendResponse(
            client,
            status: status,
            contentType: "text/plain; charset=utf-8",
            body: Data(text.utf8),
            close: true
        )
    }

    private func sendHTML(_ client: Client, _ html: String) {
        sendResponse(
            client,
            status: 200,
            contentType: "text/html; charset=utf-8",
            body: Data(html.utf8),
            close: true
        )
    }

    private func sendEmpty(_ client: Client) {
        sendResponse(client, status: 204, contentType: nil, body: Data(), close: true)
    }

    private func sendResponse(
        _ client: Client,
        status: Int,
        contentType: String?,
        body: Data,
        close: Bool
    ) {
        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        if let contentType {
            head += "Content-Type: \(contentType)\r\n"
        }
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"

        var packet = Data(head.utf8)
        packet.append(body)

        client.connection.send(content: packet, isComplete: true, completion: .contentProcessed { [weak self] _ in
            guard close else { return }
            self?.queue.async { self?.close(client) }
        })
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 101: return "Switching Protocols"
        case 200: return "OK"
        case 201: return "Created"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 500: return "Internal Server Error"
        default: return "OK"
        }
    }

    private func jsonObject(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    // MARK: - Time and text

    private static func now() -> Double {
        (Date().timeIntervalSince1970 * 1000).rounded()
    }

    private static func millis(_ date: Date) -> Double {
        (date.timeIntervalSince1970 * 1000).rounded()
    }

    private static func chunks(of text: String, limit: Int = 26) -> [String] {
        var chunks: [String] = []
        var current = ""

        for character in text {
            current.append(character)
            if current.count >= limit, character == " " || character == "\n" {
                chunks.append(current)
                current = ""
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    private static func title(for prompt: String) -> String {
        let collapsed = prompt
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        if collapsed.isEmpty { return L("Nueva sesión", "New session") }
        let limit = 42
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit - 1)) + "…"
    }

    private static func answer(for prompt: String, rejected: Bool) -> String {
        let quoted = prompt.split(whereSeparator: \.isWhitespace).prefix(12).joined(separator: " ")
        if rejected {
            return L(
                """
                No he ejecutado la orden porque has rechazado el permiso. La demo sigue respondiendo: el chat, la terminal, los archivos y el navegador funcionan sin ordenador.

                Pulsa el botón de **parar** o envía otro mensaje para probar un turno nuevo.
                """,
                """
                I did not run the command because you rejected the permission. The demo keeps answering: the chat, the terminal, the files and the browser work with no computer.

                Tap the **stop** button or send another message to try a new turn.
                """
            )
        }

        return L(
            """
            Hecho. La demo ha recibido tu mensaje «\(quoted)» y ha ejecutado `swift test`: 12 pruebas pasan.

            - El **chat** enseña cada paso mientras el agente trabaja.
            - La **terminal** responde a `help`, `ls`, `cat` y `swift test`.
            - Los **archivos** se abren en el visor, con sintaxis y números de línea, y el Markdown en la vista previa.
            - El **navegador** abre la página de la demo.

            ```swift
            UIPasteboard.general.string = document.text
            Haptics.success()
            ```

            Pulsa **Archivos**, **Servidor** o **+** para probar el resto de la app. Nada de esto sale del iPhone.
            """,
            """
            Done. The demo received your message “\(quoted)” and ran `swift test`: 12 tests pass.

            - The **chat** shows every step while the agent works.
            - The **terminal** answers `help`, `ls`, `cat` and `swift test`.
            - The **files** open in the viewer, with syntax highlighting and line numbers, and Markdown in the preview.
            - The **browser** opens the demo page.

            ```swift
            UIPasteboard.general.string = document.text
            Haptics.success()
            ```

            Tap **Files**, **Server** or **+** to try the rest of the app. Nothing here leaves the iPhone.
            """
        )
    }

    // MARK: - Catalogue

    static func models() -> [[String: Any]] {
        [
            [
                "id": modelID,
                "modelID": modelID,
                "providerID": providerID,
                "name": L("Quack Demo 1.0", "Quack Demo 1.0"),
                "variants": [["id": "low"], ["id": "medium"], ["id": "high"]],
                "status": "active",
                "enabled": true,
                "limit": ["context": 200_000]
            ]
        ]
    }

    static func agents() -> [[String: Any]] {
        [
            [
                "id": "build",
                "name": "build",
                "description": L("Escribe y cambia código en el proyecto.", "Writes and changes code in the project."),
                "mode": "primary"
            ],
            [
                "id": "plan",
                "name": "plan",
                "description": L("Planifica antes de tocar nada.", "Plans before changing anything."),
                "mode": "primary"
            ],
            [
                "id": "revisor",
                "name": "revisor",
                "description": L("Revisa el código antes de publicarlo.", "Reviews the code before shipping it."),
                "mode": "primary"
            ],
            [
                "id": "general",
                "name": "general",
                "description": L("Subagente para tareas sueltas.", "Subagent for one-off tasks."),
                "mode": "subagent"
            ],
            [
                "id": "explore",
                "name": "explore",
                "description": L("Subagente que explora el proyecto.", "Subagent that explores the project."),
                "mode": "subagent"
            ]
        ]
    }

    static func commands() -> [[String: Any]] {
        [
            [
                "name": "init",
                "description": L("Analiza el proyecto y escribe AGENTS.md", "Analyse the project and write AGENTS.md")
            ]
        ]
    }

    // MARK: - Demo data

    private static func terminalHostSession() -> DemoSession {
        let now = now()
        return DemoSession(
            id: terminalHostID,
            title: "Terminal",
            created: now,
            updated: now,
            isTerminalHost: true
        )
    }

    private static func seedSessions() -> [DemoSession] {
        let now = now()
        var result: [DemoSession] = []

        // The chat that opens the first time: the same finished turn the App
        // Store captures show, so the reviewer sees the chat with a tool step,
        // an answer and a code block at once.
        let releaseAssistantID = "msg_demo_welcome"
        let releaseMessages: [[String: Any]] = [
            [
                "id": "msg_demo_welcome_user",
                "type": "user",
                "text": L("Añade copiar al visor de archivos.", "Add copying to the file viewer."),
                "time": ["created": now - 64_000]
            ],
            [
                "id": releaseAssistantID,
                "type": "assistant",
                "time": ["created": now - 60_000, "completed": now - 54_000],
                "content": [
                    [
                        "id": "\(releaseAssistantID)-0",
                        "type": "tool",
                        "tool": "edit",
                        "state": [
                            "status": "completed",
                            "input": ["path": "QuackCode/Files/FilePane.swift"],
                            "output": "ok",
                            "time": ["start": now - 60_000, "end": now - 56_000]
                        ]
                    ],
                    [
                        "id": "\(releaseAssistantID)-1",
                        "type": "text",
                        "text": L(
                            """
                            Hecho: el visor ya copia el archivo con un toque y avisa con un háptico. `swift test` pasa.

                            ```swift
                            UIPasteboard.general.string = document.text
                            Haptics.success()
                            ```

                            Abre **Archivos** y toca `QuackCode/Files/FilePane.swift` para ver el visor con ese mismo código.
                            """,
                            """
                            Done: the viewer now copies the file with one tap and confirms with haptics. `swift test` passes.

                            ```swift
                            UIPasteboard.general.string = document.text
                            Haptics.success()
                            ```

                            Open **Files** and tap `QuackCode/Files/FilePane.swift` to see the viewer with that same code.
                            """
                        )
                    ]
                ]
            ]
        ]

        result.append(DemoSession(
            id: welcomeSessionID,
            title: L("Preparar la release 1.0", "Prepare the 1.0 release"),
            created: now - 70_000,
            updated: now - 54_000,
            messages: releaseMessages
        ))

        let readmeAssistantID = "msg_demo_readme"
        let readmeMessages: [[String: Any]] = [
            [
                "id": "msg_demo_readme_user",
                "type": "user",
                "text": L("Resume el README en tres puntos.", "Summarise the README in three points."),
                "time": ["created": now - 240_000]
            ],
            [
                "id": readmeAssistantID,
                "type": "assistant",
                "time": ["created": now - 236_000, "completed": now - 230_000],
                "content": [
                    [
                        "id": "\(readmeAssistantID)-0",
                        "type": "tool",
                        "tool": "read",
                        "state": [
                            "status": "completed",
                            "input": ["path": "README.md"],
                            "output": "ok",
                            "time": ["start": now - 236_000, "end": now - 231_000]
                        ]
                    ],
                    [
                        "id": "\(readmeAssistantID)-1",
                        "type": "text",
                        "text": L(
                            """
                            El README dice, en tres puntos:

                            1. La demo corre dentro de la app y no necesita ordenador.
                            2. El proyecto de ejemplo vive en `/Demo`.
                            3. Nada de lo que prueba sale del iPhone.

                            > Abre `README.md` en **Archivos** para ver la vista previa en Markdown.
                            """,
                            """
                            The README says, in three points:

                            1. The demo runs inside the app and needs no computer.
                            2. The sample project lives in `/Demo`.
                            3. Nothing you try leaves the iPhone.

                            > Open `README.md` in **Files** to see the Markdown preview.
                            """
                        )
                    ]
                ]
            ]
        ]

        result.append(DemoSession(
            id: readmeSessionID,
            title: L("Revisar el README", "Review the README"),
            created: now - 250_000,
            updated: now - 230_000,
            messages: readmeMessages
        ))

        let subagentAssistantID = "msg_demo_subagent"
        let subagentMessages: [[String: Any]] = [
            [
                "id": "msg_demo_subagent_user",
                "type": "user",
                "text": L("Revisa el proyecto en paralelo.", "Review the project in parallel."),
                "time": ["created": now - 420_000]
            ],
            [
                "id": subagentAssistantID,
                "type": "assistant",
                "time": ["created": now - 416_000, "completed": now - 400_000],
                "content": [
                    [
                        "id": "\(subagentAssistantID)-0",
                        "type": "tool",
                        "tool": "subagent",
                        "state": [
                            "status": "completed",
                            "input": ["description": "Revisar el proyecto", "agent": "explore"],
                            "output": L(
                                "El subagente ha revisado el árbol y no ha encontrado nada roto.",
                                "The subagent reviewed the tree and found nothing broken."
                            ),
                            "time": ["start": now - 416_000, "end": now - 402_000]
                        ]
                    ],
                    [
                        "id": "\(subagentAssistantID)-1",
                        "type": "text",
                        "text": L(
                            """
                            El subagente ha revisado el proyecto en segundo plano y me ha pasado su informe. El chat no ha terminado hasta que he dado esta respuesta final.

                            La notificación de fin de turno solo llega aquí, no cuando acaba un subagente.
                            """,
                            """
                            The subagent reviewed the project in the background and sent its report back. The chat did not finish until I gave this final answer.

                            The end-of-turn notification only arrives here, not when a subagent ends.
                            """
                        )
                    ]
                ]
            ]
        ]

        result.append(DemoSession(
            id: subagentSessionID,
            title: L("Revisar en paralelo", "Review in parallel"),
            created: now - 430_000,
            updated: now - 400_000,
            messages: subagentMessages
        ))

        return result
    }

    /// The messages of a demo session, for the checks in `SelfCheck` and the
    /// tests: the chat that opens the first time has a finished turn with a
    /// tool step and an answer.
    static func seedMessages(for sessionID: String) -> [[String: Any]] {
        seedSessions().first { $0.id == sessionID }?.messages ?? []
    }

    // MARK: - Files

    static func listing(folder: String, in location: String) -> [FileEntry]? {
        let rawLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if rawLocation == "/" {
            if target.isEmpty {
                return [FileEntry(path: "Demo/", isDirectory: true)]
            }
            guard target == "Demo" || target.hasPrefix("Demo/") else { return nil }
            let folder = target == "Demo" ? "" : String(target.dropFirst("Demo/".count))
            return demoEntries(folder: folder, outputPrefix: target)
        }

        // The demo project is the location (or the server's default one):
        // its entries are relative to it.
        return demoEntries(folder: target, outputPrefix: target)
    }

    private static func demoEntries(folder: String, outputPrefix: String) -> [FileEntry]? {
        let files = demoFiles()
        let allPaths = Set(files.keys)
        var directories: Set<String> = []

        for path in allPaths {
            let parts = path.split(separator: "/").map(String.init)
            var current = ""
            for part in parts.dropLast() {
                current = current.isEmpty ? part : current + "/" + part
                directories.insert(current)
            }
        }

        if !folder.isEmpty, !directories.contains(folder) {
            return nil
        }

        var names: [String: Bool] = [:]

        if folder.isEmpty {
            for path in allPaths {
                let name = path.split(separator: "/").first.map(String.init) ?? path
                names[name] = path.contains("/")
            }
            for directory in directories where !directory.contains("/") {
                names[directory] = true
            }
        } else {
            let prefix = folder + "/"
            for path in allPaths where path.hasPrefix(prefix) {
                let rest = String(path.dropFirst(prefix.count))
                let name = rest.split(separator: "/").first.map(String.init) ?? rest
                names[name] = rest.contains("/")
            }
            for directory in directories where directory.hasPrefix(prefix) {
                let rest = String(directory.dropFirst(prefix.count))
                if !rest.contains("/") { names[rest] = true }
            }
        }

        if names.isEmpty, folder.isEmpty {
            // The demo project always has its files; an empty answer means
            // the root does not exist.
            return nil
        }

        let entries = names.map { name, isDirectory -> FileEntry in
            let base = outputPrefix.isEmpty ? name : outputPrefix + "/" + name
            return FileEntry(path: base + (isDirectory ? "/" : ""), isDirectory: isDirectory)
        }

        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static func file(path: String, in location: String) -> String? {
        let rawLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if rawLocation == "/" {
            guard value.hasPrefix("Demo/") else { return nil }
            value = String(value.dropFirst("Demo/".count))
        }

        return demoFiles()[value]
    }

    static func demoFiles() -> [String: String] {
        [
            "README.md": readmeFile(),
            "opencode.json": configFile,
            "QuackCode/Files/FilePane.swift": filePaneSource,
            "QuackCode/Files/FileTree.swift": fileTreeSource,
            "QuackCode/Tests/FilePaneTests.swift": filePaneTests,
            "web/index.html": webPage()
        ]
    }

    private static var configFile: String {
        """
        {
          "$schema": "https://opencode.ai/config.json",
          "agent": {
            "revisor": {
              "description": "Revisa el código antes de publicarlo",
              "mode": "primary"
            }
          }
        }
        """
    }

    private static var filePaneSource: String {
        """
        import SwiftUI

        /// El visor de archivos: muestra el fichero del servidor con sus
        /// números de línea y resaltado, y copia el archivo entero.
        struct FilePane: View {
            @ObservedObject var document: FileDocument
            @State private var copied = false

            var body: some View {
                VStack(spacing: 0) {
                    header

                    OCDivider()

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(document.lines) { line in
                                LineRow(line: line)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
                .background(OCTheme.canvas)
            }

            private var header: some View {
                HStack(spacing: 8) {
                    Text(document.fileName)
                        .font(OCTheme.mono(13, weight: .medium))
                        .lineLimit(1)

                    Spacer()

                    Button(copied ? "Copiado" : "Copiar") {
                        UIPasteboard.general.string = document.text
                        Haptics.success()
                        copied = true
                    }
                    .buttonStyle(OCGhostButtonStyle())
                    .disabled(document.text == nil)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        """
    }

    private static var fileTreeSource: String {
        """
        import SwiftUI

        /// El árbol del servidor: cada carpeta pide sus hijos al abrirse, así
        /// una carpeta enorme no detiene al resto.
        struct FileTree: View {
            @ObservedObject var tree: FilesTreeModel
            let client: OpenCodeClient?

            var body: some View {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(tree.rows) { row in
                        Button {
                            if row.isDirectory {
                                Task { await tree.toggle(row.path, client: client) }
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: row.isDirectory ? "folder" : "doc.text")
                                Text(row.name)
                                    .font(OCTheme.mono(12))
                                Spacer()
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        """
    }

    private static var filePaneTests: String {
        """
        import XCTest
        @testable import QuackCode

        final class FilePaneTests: XCTestCase {
            func testCopyUsesTheWholeDocument() {
                let document = FileDocument(
                    path: "QuackCode/Files/FilePane.swift",
                    directory: "/Demo"
                )
                XCTAssertEqual(document.fileName, "FilePane.swift")
                XCTAssertEqual(document.title, "FilePane.swift")
                XCTAssertFalse(document.isMarkdown)
            }
        }
        """
    }

    private static func readmeFile() -> String {
        L(
            """
            # Proyecto de demostración

            Esta carpeta es la que sirve la **demo integrada** de QuackCode: un servidor
            OpenCode de mentira que corre dentro de la propia app para que puedas probar
            todas sus funciones sin ordenador.

            - `QuackCode/Files/FilePane.swift`: el visor de archivos, con su botón de copiar.
            - `QuackCode/Files/FileTree.swift`: el árbol que carga las carpetas al abrirlas.
            - `QuackCode/Tests/FilePaneTests.swift`: una prueba de ese visor.
            - `web/index.html`: la página que abre el navegador de la app.

            Nada de esto sale del iPhone: los datos son de ejemplo.
            """,
            """
            # Demo project

            This folder is what **QuackCode's built-in demo** serves: a make-believe
            OpenCode server that runs inside the app so you can try every feature with
            no computer.

            - `QuackCode/Files/FilePane.swift`: the file viewer, with its copy button.
            - `QuackCode/Files/FileTree.swift`: the tree that loads folders as they open.
            - `QuackCode/Tests/FilePaneTests.swift`: a test of that viewer.
            - `web/index.html`: the page the app's browser opens.

            Nothing here leaves the iPhone: the data is sample data.
            """
        )
    }

    private static func webPage() -> String {
        let heading = L("Demo local", "Local demo")
        let intro = L(
            "Estás viendo esta página en el navegador integrado de QuackCode. La sirve la demo que corre dentro de la app, sin ordenador y sin conexión.",
            "You are seeing this page in QuackCode's built-in browser. It is served by the demo running inside the app, with no computer and no connection."
        )
        let featuresTitle = L("Lo que puedes probar", "What you can try")
        let features = L(
            "<li><strong>Chat</strong>: escribe un mensaje y responde el agente de ejemplo, con razón, orden y respuesta en Markdown.</li><li><strong>Terminal</strong>: escribe <code>help</code>, <code>ls</code> o <code>swift test</code>.</li><li><strong>Archivos</strong>: abre el código con sintaxis y el Markdown en la vista previa.</li><li><strong>Navegador</strong>: esta página, servida por la propia demo.</li>",
            "<li><strong>Chat</strong>: send a message and the sample agent answers, with reasoning, a command and a Markdown answer.</li><li><strong>Terminal</strong>: type <code>help</code>, <code>ls</code> or <code>swift test</code>.</li><li><strong>Files</strong>: open code with syntax highlighting and Markdown in the preview.</li><li><strong>Browser</strong>: this page, served by the demo itself.</li>"
        )
        let buttonTitle = L("Probar el botón", "Try the button")
        let buttonBefore = L(
            "Pulsa el botón para comprobar que la página responde.",
            "Tap the button to check that the page answers."
        )
        let buttonResult = L("Botón pulsado", "Button tapped")
        let footer = L(
            "QuackCode · demo integrada en el iPhone",
            "QuackCode · demo built into the iPhone"
        )

        return """
        <!doctype html>
        <html lang="es">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>QuackCode · \(heading)</title>
        <style>
        :root { color-scheme: dark; }
        * { box-sizing: border-box; }
        body { margin: 0; background: #0a0a0a; color: #fafafa; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; line-height: 1.6; }
        main { max-width: 640px; margin: 0 auto; padding: 28px 20px 40px; }
        .eyebrow { color: #737373; font-size: 10px; letter-spacing: 1.3px; text-transform: uppercase; margin: 0 0 8px; }
        h1 { font-size: 26px; font-weight: 500; margin: 0 0 12px; }
        h2 { font-size: 12px; letter-spacing: 1px; text-transform: uppercase; color: #a3a3a3; margin: 28px 0 10px; }
        p { font-size: 13px; color: #a3a3a3; margin: 0 0 14px; }
        ul { padding-left: 18px; color: #d4d4d4; font-size: 13px; }
        li { margin-bottom: 8px; }
        code { background: #171717; border: 1px solid #262626; border-radius: 3px; padding: 1px 5px; font-size: 12px; color: #fafafa; }
        button { appearance: none; background: #2563eb; color: white; border: 0; border-radius: 4px; padding: 10px 14px; font: inherit; font-size: 12px; font-weight: 600; }
        button:active { opacity: .8; }
        #result { color: #a3a3a3; font-size: 12px; margin-top: 10px; }
        footer { margin-top: 32px; padding-top: 14px; border-top: 1px solid #262626; color: #525252; font-size: 10px; }
        </style>
        </head>
        <body>
        <main>
          <p class="eyebrow">QuackCode</p>
          <h1>\(heading)</h1>
          <p>\(intro)</p>
          <h2>\(featuresTitle)</h2>
          <ul>\(features)</ul>
          <p><button id="probar" type="button">\(buttonTitle)</button></p>
          <p id="result" aria-live="polite">\(buttonBefore)</p>
          <footer>\(footer)</footer>
        </main>
        <script>
        (function () {
          var count = 0;
          var button = document.getElementById('probar');
          var result = document.getElementById('result');
          button.addEventListener('click', function () {
            count += 1;
            result.textContent = '\(buttonResult) ' + count + '.';
          });
        })();
        </script>
        </body>
        </html>
        """
    }

    private static let prompt = "demo@quackcode:/Demo$ "

    private static func terminalOutput(for command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).map(String.init)
        let name = parts.first?.lowercased() ?? ""
        let argument = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""

        switch name {
        case "help":
            return L(
                """
                Comandos de la demo:
                  help            esta ayuda
                  ls              lista /Demo
                  cat README.md   muestra un fichero
                  pwd             carpeta actual
                  whoami          usuario de la demo
                  echo texto      repite el texto
                  swift test      salida de ejemplo de las pruebas
                  date            hora del iPhone
                  clear           limpia la pantalla
                  exit            cierra la terminal
                """,
                """
                Demo commands:
                  help            this help
                  ls              list /Demo
                  cat README.md   show a file
                  pwd             current folder
                  whoami          demo user
                  echo text       repeat the text
                  swift test      sample test output
                  date            iPhone time
                  clear           clear the screen
                  exit            close the terminal
                """
            ) + "\r\n"

        case "ls":
            return "QuackCode  README.md  opencode.json  web\r\n"

        case "pwd":
            return "/Demo\r\n"

        case "whoami":
            return "demo\r\n"

        case "echo":
            return argument + "\r\n"

        case "date":
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
            return formatter.string(from: Date()) + "\r\n"

        case "clear":
            return "\u{1B}[2J\u{1B}[H"

        case "swift":
            if argument.lowercased().hasPrefix("test") {
                return """
                [1/2] Building QuackCodeDemo
                [2/2] Running FilePaneTests
                Test Case 'testCopyUsesTheWholeDocument' passed
                Executed 12 tests, with 0 failures in 0.041 seconds
                """ + "\r\n"
            }
            return L("swift: solo «swift test» está en la demo\r\n", "swift: only “swift test” is in the demo\r\n")

        case "cat":
            let path = argument.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if path.isEmpty {
                return L("uso: cat README.md\r\n", "usage: cat README.md\r\n")
            }
            guard let text = file(path: path, in: projectDirectory) else {
                return L("cat: \(path): no existe\r\n", "cat: \(path): no such file\r\n")
            }
            return text.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n"

        case "cd":
            return L("La terminal de la demo se queda en /Demo.\r\n", "The demo terminal stays in /Demo.\r\n")

        default:
            return L("demo: orden no encontrada: \(name)\r\n", "demo: command not found: \(name)\r\n")
        }
    }
}

enum DemoServerError: Error {
    case stopped
    case noPort
}

// MARK: - Sessions and runs

private struct DemoSession {
    let id: String
    var title: String
    var created: Double
    var updated: Double
    var parentID: String? = nil
    var isTerminalHost = false
    var agent = "build"
    var model: [String: Any] = [
        "id": "quack-demo-1",
        "providerID": "quackcode",
        "variant": "medium"
    ]
    var messages: [[String: Any]] = []

    var metadata: [String: Any]? {
        isTerminalHost ? ["kind": "terminal", "app": "opencode-ios"] : nil
    }
}

private final class DemoRun {
    let id = UUID()
    let sessionID: String
    let assistantID: String
    let prompt: String
    let askPermission: Bool
    let reasoning: String
    let command: String
    let output: String
    var answer: String
    var rejectedAnswer: String = ""
    let startedAt = Date()
    var phase = 0
    var chunks: [String] = []
    var chunkIndex = 0
    var waitingPermission: String?
    var rejected = false
    var cancelled = false

    let reasoningID: String
    let toolID: String
    let textID: String

    init(
        sessionID: String,
        assistantID: String,
        prompt: String,
        askPermission: Bool,
        reasoning: String,
        command: String,
        output: String,
        answer: String
    ) {
        self.sessionID = sessionID
        self.assistantID = assistantID
        self.prompt = prompt
        self.askPermission = askPermission
        self.reasoning = reasoning
        self.command = command
        self.output = output
        self.answer = answer
        self.reasoningID = "\(assistantID)-0"
        self.toolID = "\(assistantID)-1"
        self.textID = "\(assistantID)-2"
    }
}

private final class DemoTerminal {
    let id: String
    let sessionID: String
    let cwd: String
    var line = ""
    var escape = false
    var cursor = 0
    var exited = false
    var exitCode: Int?

    init(id: String, sessionID: String, cwd: String) {
        self.id = id
        self.sessionID = sessionID
        self.cwd = cwd
    }
}

// MARK: - Connection

private final class Client {
    let id = UUID()
    let connection: NWConnection
    var buffer = Data()
    var socketBuffer = Data()
    var isEventStream = false
    var isWebSocket = false
    var closed = false
    var ptyID: String?
    var ptyPersistent = false

    init(connection: NWConnection) {
        self.connection = connection
    }
}

// MARK: - HTTP request

struct DemoHTTPRequest: Equatable {
    let method: String
    let target: String
    let headers: [String: String]
    let body: Data

    enum ParseResult {
        case incomplete
        case malformed
        case complete(DemoHTTPRequest, consumed: Int)
    }

    /// Parses the request at the start of `data`: incomplete while the
    /// headers or the body are still on their way, malformed when the head
    /// cannot be read, or complete with what it takes from the buffer.
    static func parseResult(_ data: Data) -> ParseResult {
        guard let delimiter = data.range(of: Data("\r\n\r\n".utf8)) else {
            return .incomplete
        }

        let headData = data.subdata(in: data.startIndex..<delimiter.lowerBound)
        guard let head = String(data: headData, encoding: .utf8) else {
            return .malformed
        }

        var lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { return .malformed }
        lines.removeFirst()

        let pieces = first.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard pieces.count >= 2 else { return .malformed }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let length = max(0, Int(headers["content-length"] ?? "0") ?? 0)
        let bodyStart = delimiter.upperBound
        guard data.endIndex - bodyStart >= length else {
            return .incomplete
        }

        let bodyEnd = bodyStart + length
        let body = data.subdata(in: bodyStart..<bodyEnd)
        let request = DemoHTTPRequest(
            method: pieces[0].uppercased(),
            target: pieces[1],
            headers: headers,
            body: body
        )
        return .complete(request, consumed: bodyEnd - data.startIndex)
    }

    /// Parses the request at the start of `data`. Returns `nil` while the
    /// headers or the body are still incomplete.
    static func parse(_ data: Data) -> (request: DemoHTTPRequest, consumed: Int)? {
        guard case .complete(let request, let consumed) = parseResult(data) else { return nil }
        return (request, consumed)
    }

    var path: String {
        let raw = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "/"
        let decoded = raw.split(separator: "/", omittingEmptySubsequences: false).map {
            Self.decode(String($0))
        }.joined(separator: "/")
        return decoded.hasPrefix("/") ? decoded : "/" + decoded
    }

    var query: [String: String] {
        guard let mark = target.firstIndex(of: "?") else { return [:] }
        let rest = target[target.index(after: mark)...]
        var result: [String: String] = [:]

        for pair in rest.split(separator: "&") {
            let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = Self.decode(String(pieces[0]))
            let value = pieces.count > 1 ? Self.decode(String(pieces[1])) : ""
            result[key] = value
        }
        return result
    }

    private static func decode(_ value: String) -> String {
        value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value
    }
}

// MARK: - WebSocket framing

enum DemoWebSocket {
    private static let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

    struct Frame: Equatable {
        let opcode: UInt8
        let payload: Data
    }

    /// `Sec-WebSocket-Accept` for the client's key.
    static func acceptKey(for key: String) -> String {
        let hash = Insecure.SHA1.hash(data: Data((key + magic).utf8))
        return Data(hash).base64EncodedString()
    }

    /// A complete server frame (not masked).
    static func frame(opcode: UInt8, payload: Data) -> Data {
        var result = Data([0x80 | (opcode & 0x0F)])
        let count = payload.count

        if count < 126 {
            result.append(UInt8(count))
        } else if count <= 0xFFFF {
            result.append(126)
            result.append(UInt8((count >> 8) & 0xFF))
            result.append(UInt8(count & 0xFF))
        } else {
            result.append(127)
            var length = UInt64(count)
            var bytes = [UInt8](repeating: 0, count: 8)
            for index in stride(from: 7, through: 0, by: -1) {
                bytes[index] = UInt8(length & 0xFF)
                length >>= 8
            }
            result.append(contentsOf: bytes)
        }

        result.append(payload)
        return result
    }

    /// Reads the complete frames at the start of `data`. `consumed` is 0 when
    /// no complete frame is there yet.
    static func parseFrames(_ data: Data) -> (frames: [Frame], consumed: Int) {
        let bytes = [UInt8](data)
        var frames: [Frame] = []
        var offset = 0

        while bytes.count - offset >= 2 {
            let first = bytes[offset]
            let second = bytes[offset + 1]
            let opcode = first & 0x0F
            let masked = second & 0x80 != 0
            var length = Int(second & 0x7F)
            var header = 2

            if length == 126 {
                guard bytes.count - offset >= 4 else { break }
                length = Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
                header += 2
            } else if length == 127 {
                guard bytes.count - offset >= 10 else { break }
                var value: UInt64 = 0
                for index in 0..<8 {
                    value = (value << 8) | UInt64(bytes[offset + 2 + index])
                }
                guard value <= UInt64(Int.max) else { break }
                length = Int(value)
                header += 8
            }

            let maskLength = masked ? 4 : 0
            guard bytes.count - offset >= header + maskLength + length else { break }

            let payloadStart = offset + header + maskLength
            var payload = Array(bytes[payloadStart..<(payloadStart + length)])

            if masked {
                let mask = Array(bytes[(offset + header)..<(offset + header + 4)])
                for index in payload.indices {
                    payload[index] ^= mask[index % 4]
                }
            }

            frames.append(Frame(opcode: opcode, payload: Data(payload)))
            offset = payloadStart + length
        }

        return (frames, offset)
    }
}
