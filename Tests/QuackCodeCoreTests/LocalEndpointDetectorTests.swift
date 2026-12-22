import XCTest
@testable import QuackCodeCore

final class LocalEndpointDetectorTests: XCTestCase {
    private let failed = LocalProbeResponse(status: nil, contentType: nil, body: Data(), transportFailed: true)

    private let ollamaTags = """
    {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","size":4683075271,
     "details":{"format":"gguf","family":"qwen2","parameter_size":"7.6B","quantization_level":"Q4_K_M"}}]}
    """

    private let ollamaPS = """
    {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","expires_at":"2026-12-22T14:38:31.83753-07:00"}]}
    """

    private let lmStudioV1 = """
    {"data":[{"id":"qwen/qwen3-8b","object":"model","type":"llm","arch":"qwen3",
     "quantization":"Q4_K_M","state":"loaded","max_context_length":32768,
     "loaded_instances":[{"id":"qwen/qwen3-8b","config":{"context_length":16384}}],
     "capabilities":{"trained_for_tool_use":true,"vision":false}}]}
    """

    private let lmStudioV0 = """
    {"data":[{"id":"qwen3-8b","object":"model","type":"llm","state":"not-loaded","max_context_length":32768}]}
    """

    private let llamaModels = """
    {"object":"list","data":[{"id":"qwen3-8b-q4.gguf","object":"model",
     "meta":{"n_ctx_train":32768,"n_params":8030261248,"size":4683075271},
     "architecture":{"input_modalities":["text"],"output_modalities":["text"]}}]}
    """

    private let llamaProps = """
    {"default_generation_settings":{"n_ctx":8192,"n_predict":-1},"total_slots":1}
    """

    private let generic = """
    {"object":"list","data":[{"id":"llama3.2:latest","object":"model","created":1700000000,"owned_by":"library"}]}
    """

    private func response(
        _ status: Int?,
        _ body: String = "",
        contentType: String? = "application/json"
    ) -> LocalProbeResponse {
        LocalProbeResponse(
            status: status,
            contentType: contentType,
            body: Data(body.utf8),
            transportFailed: status == nil
        )
    }

    private func transcript(
        _ responses: [String: LocalProbeResponse],
        baseURL: String = "http://127.0.0.1:11434"
    ) -> LocalProbeTranscript {
        LocalProbeTranscript(baseURL: baseURL, responses: responses)
    }

    private func outcome(_ result: LocalProbeResult, file: StaticString = #filePath, line: UInt = #line) -> LocalProbeOutcome? {
        guard case .success(let value) = result else {
            XCTFail("Se esperaba éxito, llegó \(result)", file: file, line: line)
            return nil
        }
        return value
    }

    private func failure(_ result: LocalProbeResult, file: StaticString = #filePath, line: UInt = #line) -> LocalEndpointError? {
        guard case .failure(let error) = result else {
            XCTFail("Se esperaba fallo, llegó \(result)", file: file, line: line)
            return nil
        }
        return error
    }

    func testProbePlanOrderAutoAndForced() {
        XCTAssertEqual(
            LocalEndpointDetector.probePlan(baseURL: "http://h:11434", forcedKind: nil),
            ["/api/tags", "/api/v1/models", "/api/v0/models", "/v1/models", "/props"]
        )
        XCTAssertEqual(LocalEndpointDetector.probePlan(baseURL: "http://h:11434", forcedKind: .ollama), ["/api/tags", "/api/ps"])
        XCTAssertEqual(LocalEndpointDetector.probePlan(baseURL: "http://h:1234", forcedKind: .lmStudio), ["/api/v1/models", "/api/v0/models"])
        XCTAssertEqual(LocalEndpointDetector.probePlan(baseURL: "http://h:8080", forcedKind: .llamaCpp), ["/v1/models", "/props"])
        XCTAssertEqual(LocalEndpointDetector.probePlan(baseURL: "http://h:8080", forcedKind: .openAICompatible), ["/v1/models"])
    }

    func testOllamaDetectionMergesPSFromTranscript() throws {
        let result = LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": response(200, ollamaTags),
                "/api/ps": response(200, ollamaPS)
            ]),
            forcedKind: nil
        )
        let value = try XCTUnwrap(outcome(result))
        XCTAssertEqual(value.kind, .ollama)
        XCTAssertEqual(value.models.first?.id, "qwen2.5:7b")
        XCTAssertEqual(value.models.first?.isLoaded, true)
        XCTAssertNotNil(value.models.first?.loadedExpiresAt)
    }

    func testLMStudioV1AndV0Detection() throws {
        let v1 = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript(["/api/v1/models": response(200, lmStudioV1)]),
            forcedKind: nil
        )))
        XCTAssertEqual(v1.kind, .lmStudio)
        XCTAssertEqual(v1.models.first?.contextLength, 16384)

        let v0 = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/v1/models": response(404, "{}"),
                "/api/v0/models": response(200, lmStudioV0)
            ]),
            forcedKind: nil
        )))
        XCTAssertEqual(v0.kind, .lmStudio)
        XCTAssertEqual(v0.models.first?.isLoaded, false)
    }

    func testAutoLlamaCppPreservesMetadataAndArchitecture() throws {
        let llamaWithMeta = """
        {"object":"list","data":[{"id":"qwen3-8b-q4.gguf","object":"model","created":1700000000,"owned_by":"llamacpp",
         "meta":{"n_vocab":151936,"n_ctx_train":32768,"n_embd":4096,"n_params":8030261248,"size":4683075271},
         "architecture":{"input_modalities":["text"],"output_modalities":["text"]}}]}
        """
        let plain = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript(["/v1/models": response(200, llamaWithMeta)]),
            forcedKind: nil
        )))
        XCTAssertEqual(plain.kind, .llamaCpp)
        XCTAssertEqual(plain.models.first?.parameterSize, "8.0B")
        XCTAssertEqual(plain.models.first?.sizeBytes, 4_683_075_271)
        XCTAssertEqual(plain.models.first?.contextLength, 32768)
        XCTAssertNil(plain.contextLengthOverride)
        XCTAssertEqual(plain.models.first?.capabilities, [])

        let visionJSON = llamaWithMeta.replacingOccurrences(
            of: #""input_modalities":["text"]"#,
            with: #""input_modalities":["text","image"]"#
        )
        let vision = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript(["/v1/models": response(200, visionJSON)]),
            forcedKind: nil
        )))
        XCTAssertEqual(vision.kind, .llamaCpp)
        XCTAssertEqual(vision.models.first?.parameterSize, "8.0B")
        XCTAssertEqual(vision.models.first?.sizeBytes, 4_683_075_271)
        XCTAssertEqual(vision.models.first?.contextLength, 32768)
        XCTAssertEqual(vision.models.first?.capabilities, [.vision])
    }

    func testLlamaCppDetectionWithPropsOverride() throws {
        let value = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/v1/models": response(200, llamaModels),
                "/props": response(200, llamaProps)
            ]),
            forcedKind: nil
        )))
        XCTAssertEqual(value.kind, .llamaCpp)
        XCTAssertEqual(value.contextLengthOverride, 8192)
        XCTAssertEqual(value.models.first?.contextLength, 8192)
    }

    func testMinimalV1ModelsIsGenericOrLlamaCppWithProps() throws {
        let genericValue = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript(["/v1/models": response(200, generic)]),
            forcedKind: nil
        )))
        XCTAssertEqual(genericValue.kind, .openAICompatible)
        XCTAssertNil(genericValue.contextLengthOverride)

        let withProps = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/v1/models": response(200, generic),
                "/props": response(200, llamaProps)
            ]),
            forcedKind: nil
        )))
        XCTAssertEqual(withProps.kind, .llamaCpp)
        XCTAssertEqual(withProps.contextLengthOverride, 8192)
        XCTAssertEqual(withProps.models.first?.contextLength, 8192)
    }

    func testForcedKindsUseOnlyTheirRoutes() throws {
        let ollama = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": response(200, ollamaTags),
                "/api/ps": response(200, ollamaPS),
                "/v1/models": response(200, generic)
            ]),
            forcedKind: .ollama
        )))
        XCTAssertEqual(ollama.kind, .ollama)

        let lmFallback = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/v1/models": response(200, #"{"object":"list"}"#),
                "/api/v0/models": response(200, lmStudioV0)
            ]),
            forcedKind: .lmStudio
        )))
        XCTAssertEqual(lmFallback.kind, .lmStudio)

        let forcedLlama = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/v1/models": response(200, generic),
                "/props": response(200, llamaProps)
            ]),
            forcedKind: .llamaCpp
        )))
        XCTAssertEqual(forcedLlama.kind, .llamaCpp)
        XCTAssertEqual(forcedLlama.contextLengthOverride, 8192)

        let forcedOpenAI = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/v1/models": response(200, generic),
                "/props": response(200, llamaProps)
            ]),
            forcedKind: .openAICompatible
        )))
        XCTAssertEqual(forcedOpenAI.kind, .openAICompatible)
        XCTAssertNil(forcedOpenAI.contextLengthOverride)
    }

    func testUnusableRoutesDoNotShortCircuitLaterValidRoute() throws {
        let tagsHTML = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": response(200, "<html>not a model server</html>", contentType: "text/html"),
                "/v1/models": response(200, generic)
            ]),
            forcedKind: nil
        )))
        XCTAssertEqual(tagsHTML.kind, .openAICompatible)

        let lmStudioFallback = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/v1/models": response(200, #"{"object":"list"}"#),
                "/api/v0/models": response(200, lmStudioV0)
            ]),
            forcedKind: nil
        )))
        XCTAssertEqual(lmStudioFallback.kind, .lmStudio)

        let malformedThenValid = try XCTUnwrap(outcome(LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": response(200, "{not json"),
                "/v1/models": response(200, generic)
            ]),
            forcedKind: nil
        )))
        XCTAssertEqual(malformedThenValid.kind, .openAICompatible)
    }

    func testAllTransportFailedAndEmptyTranscriptUnreachable() {
        let allFailed = transcript([
            "/api/tags": failed,
            "/api/v1/models": failed,
            "/api/v0/models": failed,
            "/v1/models": failed,
            "/props": failed
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: allFailed, forcedKind: nil)), .unreachable)
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: transcript([:]), forcedKind: nil)), .unreachable)
    }

    func testUnauthorizedAndLoadingPrecedence() {
        let unauthorized = transcript([
            "/api/tags": response(401, "{}"),
            "/v1/models": response(200, generic)
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: unauthorized, forcedKind: nil)), .unauthorized)

        let forbidden = transcript([
            "/api/tags": response(403, "{}")
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: forbidden, forcedKind: nil)), .unauthorized)

        let loadingBody = #"{"error":{"code":503,"message":"Loading model","type":"unavailable_error"}}"#
        let loading = transcript([
            "/api/tags": response(503, loadingBody)
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: loading, forcedKind: nil)), .loading)
    }

    func testHTMLAtAllRoutesIsNotLocalModelServer() {
        let html = "<!doctype html><html><body>hello</body></html>"
        let result = LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": response(200, html, contentType: "text/html"),
                "/api/v1/models": response(200, html, contentType: "text/html"),
                "/api/v0/models": response(200, html, contentType: "text/html"),
                "/v1/models": response(200, html, contentType: "text/html"),
                "/props": response(200, html, contentType: "text/html")
            ]),
            forcedKind: nil
        )
        XCTAssertEqual(failure(result), .notLocalModelServer)

        let forcedOllama = transcript([
            "/api/tags": response(200, html, contentType: "text/html"),
            "/api/ps": response(200, html, contentType: "text/html")
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: forcedOllama, forcedKind: .ollama)), .notLocalModelServer)
    }

    func testInvalidJSONAtIdentifyingRouteIsMalformed() {
        let result = LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": response(200, "{not json")
            ]),
            forcedKind: nil
        )
        XCTAssertEqual(failure(result), .malformed)
    }

    func testAllNon200UsesFirstAvailableStatusInPlanOrder() {
        let first = transcript([
            "/api/tags": response(404, "{}"),
            "/api/v1/models": response(500, "{}")
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: first, forcedKind: nil)), .http(404))

        let mixed = transcript([
            "/api/tags": failed,
            "/api/v1/models": response(404, "{}")
        ])
        XCTAssertEqual(failure(LocalEndpointDetector.detect(transcript: mixed, forcedKind: nil)), .http(404))
    }

    func testTransportPlusHTMLIsNotLocalModelServer() {
        let result = LocalEndpointDetector.detect(
            transcript: transcript([
                "/api/tags": failed,
                "/api/v1/models": response(200, "<html></html>", contentType: "text/html")
            ]),
            forcedKind: nil
        )
        XCTAssertEqual(failure(result), .notLocalModelServer)
    }
}
