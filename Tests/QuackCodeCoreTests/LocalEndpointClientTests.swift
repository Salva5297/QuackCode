import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

private final class StubLocalTransport: LocalHTTPTransport, @unchecked Sendable {
    var requests: [URLRequest] = []
    var responses: [String: Result<LocalHTTPResponse, Error>]
    var defaultResponse: Result<LocalHTTPResponse, Error>

    init(
        responses: [String: Result<LocalHTTPResponse, Error>] = [:],
        defaultResponse: Result<LocalHTTPResponse, Error> = .failure(URLError(.cannotConnectToHost))
    ) {
        self.responses = responses
        self.defaultResponse = defaultResponse
    }

    func send(_ request: URLRequest) async throws -> LocalHTTPResponse {
        requests.append(request)
        let path = request.url?.path ?? ""
        return try (responses[path] ?? defaultResponse).get()
    }

    func stream(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish()
        }
    }
}

final class LocalEndpointClientTests: XCTestCase {
    private let ollamaTags = """
    {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","size":4683075271,
     "details":{"format":"gguf","family":"qwen2","parameter_size":"7.6B","quantization_level":"Q4_K_M"}}]}
    """
    private let ollamaPS = """
    {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","expires_at":"2026-12-22T14:38:31.83753-07:00"}]}
    """
    private let ollamaShow = """
    {"model_info":{"llama.context_length":32768,"general.parameter_count":8030261248},
     "capabilities":["completion","tools","vision","thinking"]}
    """
    private let generic = """
    {"object":"list","data":[{"id":"llama3.2:latest","object":"model","created":1700000000,"owned_by":"library"}]}
    """
    private let llamaProps = """
    {"default_generation_settings":{"n_ctx":8192,"n_predict":-1},"total_slots":1}
    """
    private let lmStudioV0 = """
    {"data":[{"id":"qwen3-8b","object":"model","type":"llm","arch":"qwen3",
     "quantization":"Q4_K_M","state":"not-loaded","max_context_length":32768}]}
    """
    private let llamaFull = """
    {"object":"list","data":[{"id":"qwen3-8b-q4.gguf","object":"model","owned_by":"llamacpp",
     "meta":{"n_ctx_train":32768,"n_params":8030261248,"size":4683075271},
     "architecture":{"input_modalities":["text"],"output_modalities":["text"]}}]}
    """
    private let loadingBody = #"{"error":{"code":503,"message":"Loading model","type":"unavailable_error"}}"#

    private func success(_ status: Int, _ body: String = "", contentType: String? = "application/json") -> Result<LocalHTTPResponse, Error> {
        .success(LocalHTTPResponse(status: status, contentType: contentType, body: Data(body.utf8)))
    }

    private func endpoint(
        _ kind: LocalRuntimeKind,
        baseURL: String = "http://127.0.0.1:11434"
    ) -> LocalEndpoint {
        LocalEndpoint(name: "Test", kind: kind, baseURL: baseURL)
    }

    private func client(
        _ kind: LocalRuntimeKind = .ollama,
        baseURL: String = "http://127.0.0.1:11434",
        key: String = "",
        stub: StubLocalTransport
    ) -> LocalEndpointClient {
        LocalEndpointClient(endpoint: endpoint(kind, baseURL: baseURL), apiKey: key, transport: stub)
    }

    private func requestBody(_ request: URLRequest) throws -> JSONValue {
        let data = try XCTUnwrap(request.httpBody, "La petición no lleva cuerpo")
        return try XCTUnwrap(JSONValue.parse(data), "El cuerpo no es JSON")
    }

    private func assertJSONHeaders(
        _ request: URLRequest,
        key: String?,
        expectsBody: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json", file: file, line: line)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), key.map { "Bearer \($0)" }, file: file, line: line)
        XCTAssertEqual(request.timeoutInterval, 5, accuracy: 0.001, file: file, line: line)
        if expectsBody {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json", file: file, line: line)
        }
        if let key {
            XCTAssertFalse(request.url?.absoluteString.contains(key) ?? false, "La clave no debe viajar en la URL", file: file, line: line)
        }
    }

    func testProbeRequestsPathsHeadersAndNoKeyInURL() async throws {
        let stub = StubLocalTransport(responses: [
            "/api/tags": success(200, ollamaTags),
            "/api/ps": success(200, ollamaPS)
        ])
        let result = await client(key: "secret", stub: stub).check(forcedKind: nil)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .ollama)
        XCTAssertEqual(outcome.models.first?.isLoaded, true)

        XCTAssertEqual(stub.requests.map { $0.url?.path }, ["/api/tags", "/api/ps"])
        for request in stub.requests {
            assertJSONHeaders(request, key: "secret", expectsBody: false)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
        }
    }

    func testBearerOnlyWhenKeyNonEmpty() async {
        let stub = StubLocalTransport(responses: ["/api/tags": success(200, ollamaTags), "/api/ps": success(200, ollamaPS)])
        let result = await client(key: "", stub: stub).check(forcedKind: .ollama)
        guard case .success = result else { return XCTFail("Se esperaba éxito, llegó \(result)") }
        for request in stub.requests {
            assertJSONHeaders(request, key: nil, expectsBody: false)
        }
    }

    func testModelsUsesForcedRoutesForOllama() async {
        let stub = StubLocalTransport(responses: [
            "/api/tags": success(200, ollamaTags),
            "/api/ps": success(200, ollamaPS)
        ])
        let result = await client(.ollama, stub: stub).models()
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .ollama)
        XCTAssertEqual(stub.requests.map { $0.url?.path }, ["/api/tags", "/api/ps"])
    }

    func testForcedOpenAICompatibleOnlyRequestsModels() async {
        let stub = StubLocalTransport(responses: ["/v1/models": success(200, generic)])
        let result = await client(.openAICompatible, baseURL: "http://127.0.0.1:8080", stub: stub).models()
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .openAICompatible)
        XCTAssertEqual(stub.requests.map { $0.url?.path }, ["/v1/models"])
    }

    func testForcedLMStudioFallsBackFromUnusableV1ToV0() async {
        let stub = StubLocalTransport(responses: [
            "/api/v1/models": success(200, #"{"object":"list"}"#),
            "/api/v0/models": success(200, lmStudioV0)
        ])
        let result = await client(.lmStudio, baseURL: "http://127.0.0.1:1234", stub: stub).check(forcedKind: .lmStudio)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .lmStudio)
        XCTAssertEqual(outcome.models.first?.id, "qwen3-8b")
        XCTAssertEqual(stub.requests.map { $0.url?.path }, ["/api/v1/models", "/api/v0/models"])
    }

    func testForcedOpenAICompatibleNeverFetchesPropsForFullLlamaModels() async {
        let stub = StubLocalTransport(responses: [
            "/v1/models": success(200, llamaFull),
            "/props": success(200, llamaProps)
        ])
        let result = await client(.openAICompatible, baseURL: "http://127.0.0.1:8080", stub: stub)
            .check(forcedKind: .openAICompatible)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .openAICompatible)
        XCTAssertNil(outcome.contextLengthOverride)
        XCTAssertEqual(stub.requests.map { $0.url?.path }, ["/v1/models"])
    }

    func testForcedLlamaCppFetchesPropsAfterMinimalModels() async {
        let stub = StubLocalTransport(responses: [
            "/v1/models": success(200, generic),
            "/props": success(200, llamaProps)
        ])
        let result = await client(.llamaCpp, baseURL: "http://127.0.0.1:8080", stub: stub).check(forcedKind: .llamaCpp)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .llamaCpp)
        XCTAssertEqual(outcome.contextLengthOverride, 8192)
        XCTAssertEqual(outcome.models.first?.contextLength, 8192)
        XCTAssertEqual(stub.requests.map { $0.url?.path }, ["/v1/models", "/props"])
    }

    func testAutoMinimalLlamaModelsFetchesProps() async {
        let notFound = success(404, "{}")
        let stub = StubLocalTransport(responses: [
            "/api/tags": notFound,
            "/api/v1/models": notFound,
            "/api/v0/models": notFound,
            "/v1/models": success(200, generic),
            "/props": success(200, llamaProps)
        ])
        let result = await client(.ollama, baseURL: "http://127.0.0.1:8080", stub: stub).check(forcedKind: nil)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .llamaCpp)
        XCTAssertEqual(outcome.contextLengthOverride, 8192)
        XCTAssertEqual(
            stub.requests.map { $0.url?.path },
            ["/api/tags", "/api/v1/models", "/api/v0/models", "/v1/models", "/props"]
        )
    }

    func testStrataServerOverHTTPWithV1BaseURLAndKey() async throws {
        let strataModels = """
        {"object":"list","data":[{"id":"qwen4-35b-a3b-custom","object":"model","created":1700000000,
         "owned_by":"strata","status":{"value":"loaded"},"max_model_len":1048576,
         "meta":{"n_ctx":1048576},
         "architecture":{"input_modalities":["text"],"output_modalities":["text"]}}]}
        """
        let strataProps = """
        {"default_generation_settings":{"n_ctx":1048576,"n_predict":-1},"total_slots":1}
        """
        let notFound = success(404, #"{"error":{"message":"not found"}}"#)
        let stub = StubLocalTransport(responses: [
            "/api/tags": notFound,
            "/api/v1/models": notFound,
            "/api/v0/models": notFound,
            "/v1/models": success(200, strataModels),
            "/props": success(200, strataProps)
        ])
        let result = await client(
            .openAICompatible,
            baseURL: "http://192.168.1.198:8000/v1",
            key: "  sk-strata-secret\n",
            stub: stub
        ).check(forcedKind: nil)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .llamaCpp)
        XCTAssertEqual(outcome.contextLengthOverride, 1048576)
        XCTAssertEqual(outcome.models.first?.id, "qwen4-35b-a3b-custom")
        XCTAssertEqual(outcome.models.first?.contextLength, 1048576)
        XCTAssertEqual(
            stub.requests.map { $0.url?.path },
            ["/api/tags", "/api/v1/models", "/api/v0/models", "/v1/models", "/props"]
        )
        for request in stub.requests {
            assertJSONHeaders(request, key: "sk-strata-secret", expectsBody: false)
        }
    }

    func testAutoHTMLTagsFallsBackToGeneric() async {
        let notFound = success(404, "{}")
        let stub = StubLocalTransport(responses: [
            "/api/tags": success(200, "<html>hello</html>", contentType: "text/html"),
            "/api/v1/models": notFound,
            "/api/v0/models": notFound,
            "/v1/models": success(200, generic),
            "/props": notFound
        ])
        let result = await client(.openAICompatible, baseURL: "http://127.0.0.1:8080", stub: stub).check(forcedKind: nil)
        guard case .success(let outcome) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(outcome.kind, .openAICompatible)
        XCTAssertEqual(
            stub.requests.map { $0.url?.path },
            ["/api/tags", "/api/v1/models", "/api/v0/models", "/v1/models", "/props"]
        )
    }

    func testDetailsPostsShowWithHeadersAndStructuralBody() async throws {
        let stub = StubLocalTransport(responses: ["/api/show": success(200, ollamaShow)])
        let details = await client(key: "k", stub: stub).details(for: "qwen2.5:7b")
        let value = try XCTUnwrap(details)
        XCTAssertEqual(value.modelID, "qwen2.5:7b")
        XCTAssertEqual(value.contextLength, 32768)
        XCTAssertEqual(value.parameterCount, 8_030_261_248)
        XCTAssertEqual(value.capabilities, [.completion, .tools, .vision, .reasoning])

        let request = try XCTUnwrap(stub.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/api/show")
        assertJSONHeaders(request, key: "k", expectsBody: true)
        let body = try requestBody(request)
        XCTAssertEqual(body["model"]?.stringValue, "qwen2.5:7b")
    }

    func testLoadAndUnloadPostGenerateWithStructuralJSON() async throws {
        let stub = StubLocalTransport(responses: ["/api/generate": success(200, "{}")])
        let api = client(key: "k", stub: stub)

        let loaded = await api.setOllamaLoaded(true, modelID: "qwen2.5:7b")
        XCTAssertTrue(loaded)
        let loadRequest = try XCTUnwrap(stub.requests.first)
        XCTAssertEqual(loadRequest.httpMethod, "POST")
        XCTAssertEqual(loadRequest.url?.path, "/api/generate")
        assertJSONHeaders(loadRequest, key: "k", expectsBody: true)
        let loadBody = try requestBody(loadRequest)
        XCTAssertEqual(loadBody["model"]?.stringValue, "qwen2.5:7b")
        XCTAssertEqual(loadBody["keep_alive"]?.stringValue, "10m")

        let unloaded = await api.setOllamaLoaded(false, modelID: "qwen2.5:7b")
        XCTAssertTrue(unloaded)
        let unloadRequest = try XCTUnwrap(stub.requests.last)
        assertJSONHeaders(unloadRequest, key: "k", expectsBody: true)
        let unloadBody = try requestBody(unloadRequest)
        XCTAssertEqual(unloadBody["model"]?.stringValue, "qwen2.5:7b")
        XCTAssertEqual(unloadBody["keep_alive"]?.doubleValue, 0)
        XCTAssertNil(unloadBody["keep_alive"]?.stringValue)
    }

    func testDetailsAndLoadReturnNilOrFalseOnMalformedNon200AndTransport() async {
        let malformedStub = StubLocalTransport(responses: ["/api/show": success(200, "not json")])
        let malformed = await client(stub: malformedStub).details(for: "m")
        XCTAssertNil(malformed)

        let non200Stub = StubLocalTransport(responses: ["/api/show": success(500, "{}")])
        let non200 = await client(stub: non200Stub).details(for: "m")
        XCTAssertNil(non200)

        let failedDetailsStub = StubLocalTransport(responses: ["/api/show": .failure(URLError(.cannotConnectToHost))])
        let failedDetails = await client(stub: failedDetailsStub).details(for: "m")
        XCTAssertNil(failedDetails)

        let loadNon200 = StubLocalTransport(responses: ["/api/generate": success(500, "{}")])
        let loadedFalse = await client(stub: loadNon200).setOllamaLoaded(true, modelID: "m")
        XCTAssertFalse(loadedFalse)

        let loadFailed = StubLocalTransport(responses: ["/api/generate": .failure(URLError(.cannotConnectToHost))])
        let failedLoad = await client(stub: loadFailed).setOllamaLoaded(true, modelID: "m")
        XCTAssertFalse(failedLoad)
    }

    func testUnauthorizedForbiddenLoadingHTMLAndTransportMapping() async {
        let unauthorizedStub = StubLocalTransport(responses: ["/api/tags": success(401, "{}")])
        let unauthorized = await client(stub: unauthorizedStub).check(forcedKind: .ollama)
        XCTAssertEqual(unauthorized, .failure(.unauthorized))
        XCTAssertEqual(unauthorizedStub.requests.count, 1)

        let forbiddenStub = StubLocalTransport(responses: ["/api/tags": success(403, "{}")])
        let forbidden = await client(stub: forbiddenStub).check(forcedKind: .ollama)
        XCTAssertEqual(forbidden, .failure(.unauthorized))

        let loadingStub = StubLocalTransport(responses: ["/api/tags": success(503, loadingBody)])
        let loading = await client(stub: loadingStub).check(forcedKind: .ollama)
        XCTAssertEqual(loading, .failure(.loading))

        let htmlStub = StubLocalTransport(responses: [
            "/api/tags": success(200, "<html></html>", contentType: "text/html"),
            "/api/ps": success(200, "<html></html>", contentType: "text/html")
        ])
        let html = await client(stub: htmlStub).check(forcedKind: .ollama)
        XCTAssertEqual(html, .failure(.notLocalModelServer))

        let transportStub = StubLocalTransport(responses: [
            "/api/tags": .failure(URLError(.cannotConnectToHost)),
            "/api/ps": .failure(URLError(.cannotConnectToHost))
        ])
        let transport = await client(stub: transportStub).check(forcedKind: .ollama)
        XCTAssertEqual(transport, .failure(.unreachable))
    }

    func testCancellationMapsToCancelled() async {
        let cancellationStub = StubLocalTransport(responses: ["/api/tags": .failure(CancellationError())])
        let cancellation = await client(stub: cancellationStub).check(forcedKind: .ollama)
        XCTAssertEqual(cancellation, .failure(.cancelled))

        let urlCancellationStub = StubLocalTransport(responses: ["/api/tags": .failure(URLError(.cancelled))])
        let urlCancellation = await client(stub: urlCancellationStub).check(forcedKind: .ollama)
        XCTAssertEqual(urlCancellation, .failure(.cancelled))
    }

    func testStreamFailureMapsHTTPStatusAndLoading() {
        XCTAssertNil(LocalEndpointError.streamFailure(status: 200, body: Data()))
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 201, body: Data()), nil)
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 401, body: Data()), .unauthorized)
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 403, body: Data()), .unauthorized)
        XCTAssertEqual(
            LocalEndpointError.streamFailure(status: 503, body: Data(loadingBody.utf8)),
            .loading
        )
        XCTAssertEqual(
            LocalEndpointError.streamFailure(status: 503, body: Data("busy".utf8)),
            .http(503)
        )
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 500, body: Data()), .http(500))
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 404, body: Data()), .http(404))
    }

    func testStreamFailureBadPayloadAndTransport() {
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 400, body: Data("{}".utf8)), .http(400))
        XCTAssertEqual(LocalEndpointError.streamFailure(status: 503, body: Data("loading model".utf8)), .loading)
        XCTAssertEqual(LocalChatFailure(endpointError: .http(404)), .modelMissing)
        XCTAssertEqual(LocalChatFailure(endpointError: .malformed), .malformedResponse)
        XCTAssertNil(LocalChatFailure(endpointError: .cancelled))
    }

    func testStreamMappedKeepsCancellationAndMapsOtherFailures() {
        XCTAssertEqual(LocalEndpointError.streamMapped(CancellationError()), .cancelled)
        XCTAssertEqual(LocalEndpointError.streamMapped(URLError(.cancelled)), .cancelled)
        XCTAssertEqual(LocalEndpointError.streamMapped(URLError(.timedOut)), .unreachable)
        XCTAssertEqual(LocalEndpointError.streamMapped(URLError(.networkConnectionLost)), .unreachable)
        XCTAssertEqual(LocalEndpointError.streamMapped(LocalEndpointError.unauthorized), .unauthorized)
        XCTAssertEqual(LocalEndpointError.streamMapped(LocalEndpointError.loading), .loading)
        XCTAssertEqual(LocalEndpointError.streamMapped(NSError(domain: "test", code: 1)), .malformed)
    }
}
