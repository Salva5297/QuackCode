import Foundation

/// An event of the `/api/event` stream. Every session event carries at least
/// its `sessionID` at some level; routing is what feeds each chat tab.
struct ServerEvent {
    let type: String
    let sessionID: String?
    let payload: JSONValue

    init?(json: String) {
        guard let data = json.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data)
        else {
            return nil
        }
        self.init(value: value)
    }

    /// An event read from the SSE stream. The name of the event can travel in
    /// the `event:` field instead of inside the JSON: if the payload does not
    /// carry its `type`, that name is used.
    init?(sse message: SSEMessage) {
        guard let data = message.data.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data)
        else {
            return nil
        }
        self.init(value: value, event: message.event)
    }

    init?(value: JSONValue, event: String? = nil) {
        let fromPayload = value["type"]?.stringValue
        let fromStream = event.flatMap { name -> String? in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "message" else { return nil }
            return trimmed
        }
        guard let type = fromPayload ?? fromStream else { return nil }
        self.type = type
        self.payload = value
        self.sessionID = EventRouter.sessionID(in: value)
    }
}

enum EventRouter {
    static func sessionID(in event: JSONValue) -> String? {
        if let direct = event["sessionID"]?.stringValue { return direct }

        let data = event["data"]
        if let value = data?["sessionID"]?.stringValue { return value }
        if let value = data?["form"]?["sessionID"]?.stringValue { return value }
        if let value = data?["session"]?["id"]?.stringValue { return value }
        if let value = data?["info"]?["id"]?.stringValue { return value }
        if let value = data?["session"]?["info"]?["id"]?.stringValue { return value }

        if let value = event["properties"]?["sessionID"]?.stringValue { return value }
        return nil
    }

    /// The parent of a child session, in `session.created` and `session.forked`
    /// events. Subagents are child sessions that run in the background and
    /// report back to their parent when they go idle.
    static func parentID(in event: JSONValue) -> String? {
        if let direct = event["parentID"]?.stringValue { return direct }

        let data = event["data"]
        if let value = data?["parentID"]?.stringValue { return value }
        if let value = data?["parent"]?.stringValue { return value }
        if let value = data?["session"]?["parentID"]?.stringValue { return value }
        if let value = data?["info"]?["parentID"]?.stringValue { return value }
        if let value = data?["session"]?["info"]?["parentID"]?.stringValue { return value }

        return nil
    }

    static func ptyID(in event: JSONValue) -> String? {
        if let direct = event["ptyID"]?.stringValue { return direct }

        let data = event["data"]
        if let value = data?["ptyID"]?.stringValue { return value }
        if let value = data?["pty"]?["id"]?.stringValue { return value }
        if let value = data?["info"]?["id"]?.stringValue { return value }

        return nil
    }
}

// MARK: - Server-sent events

/// One complete event of a `text/event-stream`.
struct SSEMessage: Equatable {
    var event: String?
    var data: String
    var id: String?
}

/// Incremental parser of `text/event-stream`, byte by byte.
///
/// `AsyncLineSequence` (`bytes.lines`) drops the empty lines, and an SSE event
/// ends precisely with an empty line: read with it the parser never saw the
/// end of any event and the app received no real-time event at all. It was
/// left with the thread polling alone, which runs behind and stops when the
/// server closes a step. This parser keeps the line endings and the blank
/// lines, and decodes every line when it is complete so a UTF-8 character
/// split between two network chunks is not lost.
struct SSEParser {
    private var line: [UInt8] = []
    private var data: [String] = []
    private var event: String?
    private var lastID: String?
    private var skipLineFeed = false
    private var isFirstLine = true

    /// Consumes one byte and returns the event it completes, if any.
    mutating func consume(_ byte: UInt8) -> SSEMessage? {
        if skipLineFeed {
            skipLineFeed = false
            if byte == 0x0A { return nil }
        }

        switch byte {
        case 0x0A: // \n
            return endLine()
        case 0x0D: // \r
            skipLineFeed = true
            return endLine()
        default:
            line.append(byte)
            return nil
        }
    }

    /// The stream ended. A last event that arrived without its closing blank
    /// line is still delivered instead of being thrown away.
    mutating func finish() -> SSEMessage? {
        if !line.isEmpty, let message = endLine() {
            return message
        }
        return dispatch()
    }

    private mutating func endLine() -> SSEMessage? {
        var text = String(decoding: line, as: UTF8.self)
        line.removeAll(keepingCapacity: true)

        if isFirstLine {
            isFirstLine = false
            if text.hasPrefix("\u{FEFF}") {
                text.removeFirst()
            }
        }

        return process(line: text)
    }

    private mutating func process(line: String) -> SSEMessage? {
        if line.isEmpty {
            return dispatch()
        }

        // A comment (`: keepalive`): the stream is alive, it carries no event.
        if line.hasPrefix(":") {
            return nil
        }

        let field: String
        var value: String
        if let colon = line.firstIndex(of: ":") {
            field = String(line[..<colon])
            value = String(line[line.index(after: colon)...])
            // The spec removes a single space after the colon, not all of them.
            if value.hasPrefix(" ") {
                value.removeFirst()
            }
        } else {
            field = line
            value = ""
        }

        switch field {
        case "data":
            data.append(value)
        case "event":
            event = value
        case "id":
            if !value.contains("\u{0000}") {
                lastID = value
            }
        default:
            break
        }

        return nil
    }

    private mutating func dispatch() -> SSEMessage? {
        guard !data.isEmpty else {
            event = nil
            return nil
        }

        let message = SSEMessage(
            event: event,
            data: data.joined(separator: "\n"),
            id: lastID
        )
        data.removeAll(keepingCapacity: true)
        event = nil
        return message
    }
}

#if canImport(Darwin)
/// A single SSE connection for the whole app. If it drops, it retries with
/// exponential backoff; on reconnect the model resynchronises the open tabs.
@MainActor
final class EventStream {
    /// One session for every stream: the cookies live in the shared storage
    /// and the connection waits for connectivity instead of failing while the
    /// phone changes networks or wakes from the background.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        configuration.httpCookieStorage = .shared
        configuration.httpShouldSetCookies = true
        return URLSession(configuration: configuration)
    }()

    private var task: Task<Void, Never>?

    /// Starts the stream. `fallback` is the request without a filter, used once
    /// if the server refuses the filtered one: a `types` value it does not know
    /// answers 400 and, without the fallback, the app was left with no events
    /// at all ("No se pudo abrir el flujo de eventos").
    func start(
        request: URLRequest,
        fallback: URLRequest? = nil,
        onEvent: @escaping @MainActor (ServerEvent) -> Void,
        onState: @escaping @MainActor (Bool, Error?) -> Void
    ) {
        stop()

        task = Task {
            await Self.run(
                request: request,
                fallback: fallback,
                onEvent: onEvent,
                onState: onState
            )
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// Reads the stream outside the main actor: it arrives byte by byte and
    /// the main thread is drawing the answer at the same time. Only each
    /// complete event and each state change come back to the main actor.
    private nonisolated static func run(
        request: URLRequest,
        fallback: URLRequest?,
        onEvent: @escaping @MainActor (ServerEvent) -> Void,
        onState: @escaping @MainActor (Bool, Error?) -> Void
    ) async {
        var attempt = 0
        var current = request
        var usingFallback = false

        while !Task.isCancelled {
            var cleanEnd = true
            var connectedAt: Date?

            do {
                let (bytes, response) = try await Self.session.bytes(for: current)

                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0

                    // El servidor no acepta la lista de `types`: se abre
                    // el flujo con todos los eventos, que la app ya
                    // ordena al recibirlos.
                    if code == 400, !usingFallback, let fallback {
                        usingFallback = true
                        current = fallback
                        continue
                    }

                    throw OpenCodeClientError.http(
                        code,
                        L("No se pudo abrir el flujo de eventos.", "Could not open the event stream.")
                    )
                }
                await onState(true, nil)
                // A 200 that closes at once is not a healthy connection: the
                // retry counter is only reset once the stream has lasted.
                connectedAt = Date()

                // `bytes.lines` descarta las líneas vacías y con ellas el
                // final de cada evento: se leen los bytes y el parser
                // entrega cada evento al llegar su línea en blanco.
                var parser = SSEParser()
                for try await byte in bytes {
                    if Task.isCancelled { break }
                    if let message = parser.consume(byte),
                       let event = ServerEvent(sse: message) {
                        await onEvent(event)
                    }
                }

                if !Task.isCancelled, let message = parser.finish(),
                   let event = ServerEvent(sse: message) {
                    await onEvent(event)
                }
            } catch is CancellationError {
                break
            } catch {
                cleanEnd = false
                if Task.isCancelled { break }

                if case let OpenCodeClientError.http(code, _) = error,
                   code == 401 || code == 403
                {
                    await onState(false, OpenCodeClientError.http(code, ""))
                    break
                }

                await onState(false, error)
            }

            if Task.isCancelled { break }
            if cleanEnd {
                await onState(false, nil)
            }

            attempt = EventStreamBackoff.nextAttempt(
                attempt: attempt,
                connectedFor: connectedAt.map { Date().timeIntervalSince($0) }
            )
            let delay = EventStreamBackoff.delay(forAttempt: attempt)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }
}
#endif
