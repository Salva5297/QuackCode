import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct LocalHTTPResponse: Sendable, Equatable {
    var status: Int
    var contentType: String?
    var body: Data
}

protocol LocalHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> LocalHTTPResponse
    func stream(_ request: URLRequest) -> AsyncThrowingStream<Data, Error>
}

/// Live transport for local model servers. `send` uses `data(for:)` on both
/// platforms; `stream` uses `bytes(for:)` on Apple and a single-chunk fallback
/// on Linux, where FoundationNetworking has no `AsyncBytes`.
struct URLSessionLocalTransport: LocalHTTPTransport {
    init() {}

    func send(_ request: URLRequest) async throws -> LocalHTTPResponse {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return LocalHTTPResponse(
            status: http.statusCode,
            contentType: http.value(forHTTPHeaderField: "Content-Type"),
            body: data
        )
    }

    func stream(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    #if canImport(Darwin)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        continuation.finish(throwing: LocalEndpointError.malformed)
                        return
                    }
                    if !(200..<300).contains(http.statusCode) {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count >= 2048 { break }
                        }
                        let failure = LocalEndpointError.streamFailure(status: http.statusCode, body: body)
                            ?? .http(http.statusCode)
                        continuation.finish(throwing: failure)
                        return
                    }
                    var buffer = Data()
                    for try await byte in bytes {
                        buffer.append(byte)
                        if buffer.count >= 4096 {
                            continuation.yield(buffer)
                            buffer.removeAll(keepingCapacity: true)
                        }
                    }
                    if !buffer.isEmpty {
                        continuation.yield(buffer)
                    }
                    #else
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        continuation.finish(throwing: LocalEndpointError.malformed)
                        return
                    }
                    if !(200..<300).contains(http.statusCode) {
                        let failure = LocalEndpointError.streamFailure(status: http.statusCode, body: data)
                            ?? .http(http.statusCode)
                        continuation.finish(throwing: failure)
                        return
                    }
                    if !data.isEmpty {
                        continuation.yield(data)
                    }
                    #endif
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: LocalEndpointError.streamMapped(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension LocalEndpointError {
    /// Maps a non-2xx stream response to the status-bearing error used by
    /// local chat; nil for 2xx. Probes keep using `send`.
    static func streamFailure(status: Int, body: Data) -> LocalEndpointError? {
        if (200..<300).contains(status) { return nil }
        if status == 401 || status == 403 { return .unauthorized }
        if status == 503 {
            let text = String(decoding: body.prefix(2048), as: UTF8.self).lowercased()
            if text.contains("loading") { return .loading }
        }
        return .http(status)
    }

    /// Maps a failed stream request to the error local chat understands: a
    /// cancellation stays cancelled, any other URL failure is unreachable and
    /// anything else is malformed.
    static func streamMapped(_ error: Error) -> LocalEndpointError {
        if error is CancellationError { return .cancelled }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? .cancelled : .unreachable
        }
        if let local = error as? LocalEndpointError { return local }
        return .malformed
    }
}

/// Pure HTTP client for an endpoint: probe/detect, catalogue, model details
/// and Ollama load/unload. All requests carry JSON headers and the bearer key
/// when present; the key never travels in the URL.
struct LocalEndpointClient: Sendable {
    let endpoint: LocalEndpoint
    let apiKey: String
    let transport: any LocalHTTPTransport

    init(
        endpoint: LocalEndpoint,
        apiKey: String = "",
        transport: any LocalHTTPTransport = URLSessionLocalTransport()
    ) {
        self.endpoint = endpoint
        // A key pasted from a terminal or a file can carry a line end or
        // spaces around it, which no server sees in a header: it is sent as the
        // key itself, without them.
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport
    }

    private static let timeout: TimeInterval = 5

    private func request(
        path: String,
        method: String = "GET",
        body: Data? = nil
    ) -> URLRequest? {
        guard let url = LocalEndpointURL.resolve(baseURL: endpoint.baseURL, path: path) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = Self.timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func fetch(_ path: String) async -> Result<LocalProbeResponse, LocalEndpointError> {
        guard let request = request(path: path) else {
            return .failure(.invalidURL)
        }
        do {
            let response = try await transport.send(request)
            if Task.isCancelled { return .failure(.cancelled) }
            if response.status == 401 || response.status == 403 {
                return .failure(.unauthorized)
            }
            if response.status == 503, Self.containsLoading(response.body) {
                return .failure(.loading)
            }
            return .success(LocalProbeResponse(
                status: response.status,
                contentType: response.contentType,
                body: response.body,
                transportFailed: false
            ))
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let error as URLError where error.code == .cancelled {
            return .failure(.cancelled)
        } catch {
            return .success(LocalProbeResponse(
                status: nil,
                contentType: nil,
                body: Data(),
                transportFailed: true
            ))
        }
    }

    func check(forcedKind: LocalRuntimeKind? = nil) async -> LocalProbeResult {
        var responses: [String: LocalProbeResponse] = [:]
        let plan = LocalEndpointDetector.probePlan(baseURL: endpoint.baseURL, forcedKind: forcedKind)

        func transcript() -> LocalProbeTranscript {
            LocalProbeTranscript(baseURL: endpoint.baseURL, responses: responses)
        }

        func probe(_ path: String) async -> LocalProbeResult? {
            switch await fetch(path) {
            case .failure(let error):
                return .failure(error)
            case .success(let response):
                responses[path] = response
                return nil
            }
        }

        if let forcedKind {
            switch forcedKind {
            case .ollama:
                if let result = await probe("/api/tags") { return result }
                if let result = await probe("/api/ps") { return result }
            case .lmStudio:
                if let result = await probe("/api/v1/models") { return result }
                if !Self.hasDataArray(responses["/api/v1/models"]) {
                    if let result = await probe("/api/v0/models") { return result }
                }
            case .llamaCpp:
                if let result = await probe("/v1/models") { return result }
                if Self.hasDataArray(responses["/v1/models"]) {
                    if let result = await probe("/props") { return result }
                }
            case .openAICompatible:
                if let result = await probe("/v1/models") { return result }
            }
            return LocalEndpointDetector.detect(transcript: transcript(), forcedKind: forcedKind)
        }

        for path in plan {
            if let result = await probe(path) { return result }
            if path == "/api/tags", Self.hasModelsArray(responses[path]) {
                if let result = await probe("/api/ps") { return result }
                return LocalEndpointDetector.detect(transcript: transcript(), forcedKind: nil)
            }
            if (path == "/api/v1/models" || path == "/api/v0/models"), Self.hasDataArray(responses[path]) {
                return LocalEndpointDetector.detect(transcript: transcript(), forcedKind: nil)
            }
            if path == "/v1/models", Self.hasDataArray(responses[path]) {
                if let result = await probe("/props") { return result }
                return LocalEndpointDetector.detect(transcript: transcript(), forcedKind: nil)
            }
        }
        return LocalEndpointDetector.detect(transcript: transcript(), forcedKind: nil)
    }

    func models() async -> LocalProbeResult {
        await check(forcedKind: endpoint.kind)
    }

    func details(for modelID: String) async -> LocalModelDetails? {
        guard let body = try? JSONValue.data(from: ["model": modelID]),
              let request = request(path: "/api/show", method: "POST", body: body)
        else {
            return nil
        }
        do {
            let response = try await transport.send(request)
            guard response.status == 200,
                  let value = JSONValue.parse(response.body),
                  value.objectValue != nil
            else {
                return nil
            }
            return LocalModelCatalog.parseOllamaShow(response.body, modelID: modelID)
        } catch {
            return nil
        }
    }

    func setOllamaLoaded(_ loaded: Bool, modelID: String) async -> Bool {
        let keepAlive: Any = loaded ? "10m" : 0
        guard let body = try? JSONValue.data(from: ["model": modelID, "keep_alive": keepAlive]),
              let request = request(path: "/api/generate", method: "POST", body: body)
        else {
            return false
        }
        do {
            let response = try await transport.send(request)
            return response.status == 200
        } catch {
            return false
        }
    }

    private static func containsLoading(_ body: Data) -> Bool {
        String(decoding: body, as: UTF8.self).lowercased().contains("loading")
    }

    private static func hasDataArray(_ response: LocalProbeResponse?) -> Bool {
        guard let response, !response.transportFailed, response.status == 200 else { return false }
        return JSONValue.parse(response.body)?["data"]?.arrayValue != nil
    }

    private static func hasModelsArray(_ response: LocalProbeResponse?) -> Bool {
        guard let response, !response.transportFailed, response.status == 200 else { return false }
        return JSONValue.parse(response.body)?["models"]?.arrayValue != nil
    }
}
