import XCTest
@testable import QuackCodeCore

final class LocalModelCatalogTests: XCTestCase {
    private func data(_ string: String) -> Data { Data(string.utf8) }

    private let ollamaTags = """
    {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","modified_at":"2025-05-10T08:06:48-07:00","size":4683075271,
     "digest":"0a8c","details":{"parent_model":"","format":"gguf","family":"qwen2","families":["qwen2"],
     "parameter_size":"7.6B","quantization_level":"Q4_K_M"}}]}
    """

    private let ollamaPS = """
    {"models":[{"name":"qwen2.5:7b","model":"qwen2.5:7b","size":5137025024,"digest":"0a8c",
     "details":{"format":"gguf","family":"qwen2","parameter_size":"7.6B","quantization_level":"Q4_K_M"},
     "expires_at":"2026-12-22T14:38:31.83753-07:00","size_vram":5137025024}]}
    """

    private let ollamaShow = """
    {"details":{"format":"gguf","family":"llama","parameter_size":"8.0B","quantization_level":"Q4_0"},
     "model_info":{"general.architecture":"llama","llama.context_length":32768,"general.parameter_count":8030261248},
     "capabilities":["completion","tools","vision","thinking"]}
    """

    private let lmStudioV1 = """
    {"data":[{"id":"qwen/qwen3-8b","object":"model","type":"llm","publisher":"qwen","arch":"qwen3",
     "quantization":"Q4_K_M","state":"loaded","max_context_length":32768,
     "loaded_instances":[{"id":"qwen/qwen3-8b","config":{"context_length":16384}}],
     "capabilities":{"trained_for_tool_use":true,"vision":false}}]}
    """

    private let lmStudioV0 = """
    {"data":[{"id":"qwen3-8b","object":"model","type":"llm","publisher":"qwen","arch":"qwen3",
     "compatibility_type":"gguf","quantization":"Q4_K_M","state":"not-loaded","max_context_length":32768}]}
    """

    private let lmStudioEmbedding = """
    {"data":[{"id":"text-embedding-nomic","object":"model","type":"embeddings","state":"not-loaded","max_context_length":8192}]}
    """

    private let llamaModels = """
    {"object":"list","data":[{"id":"qwen3-8b-q4.gguf","object":"model","created":1700000000,"owned_by":"llamacpp",
     "meta":{"n_vocab":151936,"n_ctx_train":32768,"n_embd":4096,"n_params":8030261248,"size":4683075271},
     "architecture":{"input_modalities":["text"],"output_modalities":["text"]}}]}
    """

    private let llamaProps = """
    {"default_generation_settings":{"n_ctx":8192,"n_predict":-1},"total_slots":1,"model_path":"/models/qwen3-8b-q4.gguf"}
    """

    private let generic = """
    {"object":"list","data":[{"id":"llama3.2:latest","object":"model","created":1700000000,"owned_by":"library"}]}
    """

    func testOllamaTagsFields() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseOllamaTags(data(ollamaTags)))
        XCTAssertEqual(models.count, 1)
        let model = models[0]
        XCTAssertEqual(model.id, "qwen2.5:7b")
        XCTAssertEqual(model.displayName, "qwen2.5:7b")
        XCTAssertEqual(model.sizeBytes, 4_683_075_271)
        XCTAssertEqual(model.family, "qwen2")
        XCTAssertEqual(model.format, "gguf")
        XCTAssertEqual(model.parameterSize, "7.6B")
        XCTAssertEqual(model.quantization, "Q4_K_M")
        XCTAssertNil(model.contextLength)
        XCTAssertEqual(model.capabilities, [])
        XCTAssertEqual(model.isLoaded, false)
    }

    func testOllamaPSMergesLoadedAndExpiry() throws {
        let tags = try XCTUnwrap(LocalModelCatalog.parseOllamaTags(data(ollamaTags)))
        let merged = LocalModelCatalog.applyOllamaPS(data(ollamaPS), to: tags)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].isLoaded, true)
        let expiry = try XCTUnwrap(merged[0].loadedExpiresAt)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let expected = try XCTUnwrap(formatter.date(from: "2026-12-22T14:38:31.83753-07:00"))
        XCTAssertEqual(expiry.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 1)
    }

    func testOllamaShowFieldsAndCapabilityOrder() throws {
        let details = try XCTUnwrap(LocalModelCatalog.parseOllamaShow(data(ollamaShow), modelID: "qwen2.5:7b"))
        XCTAssertEqual(details.modelID, "qwen2.5:7b")
        XCTAssertEqual(details.contextLength, 32768)
        XCTAssertEqual(details.capabilities, [.completion, .tools, .vision, .reasoning])
        XCTAssertEqual(details.parameterCount, 8_030_261_248)
    }

    func testOllamaShowContextFallbackAndMissing() throws {
        let fallback = data(#"{"model_info":{"qwen.context_length":16384},"capabilities":[]}"#)
        XCTAssertEqual(LocalModelCatalog.parseOllamaShow(fallback, modelID: "m")?.contextLength, 16384)

        let missing = data(#"{"model_info":{"general.architecture":"llama"},"capabilities":[]}"#)
        let details = try XCTUnwrap(LocalModelCatalog.parseOllamaShow(missing, modelID: "m"))
        XCTAssertNil(details.contextLength)
        XCTAssertNil(details.parameterCount)
        XCTAssertEqual(details.capabilities, [])
    }

    func testOllamaShowUnknownCapabilitiesIgnored() throws {
        let unknown = data(#"{"model_info":{"llama.context_length":32768},"capabilities":["tools","unknown","embedding"]}"#)
        let details = try XCTUnwrap(LocalModelCatalog.parseOllamaShow(unknown, modelID: "m"))
        XCTAssertEqual(details.capabilities, [.tools, .embedding])
    }

    func testApplyOllamaShowMergesWithoutErasing() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseOllamaTags(data(ollamaTags)))
        let model = try XCTUnwrap(models.first)
        let details = try XCTUnwrap(LocalModelCatalog.parseOllamaShow(data(ollamaShow), modelID: model.id))
        let updated = LocalModelCatalog.applyOllamaShow(details, to: model)
        XCTAssertEqual(updated.contextLength, 32768)
        XCTAssertEqual(updated.capabilities, [.completion, .tools, .vision, .reasoning])
        XCTAssertEqual(updated.family, "qwen2")
        XCTAssertEqual(updated.format, "gguf")
        XCTAssertEqual(updated.sizeBytes, 4_683_075_271)
        XCTAssertEqual(updated.quantization, "Q4_K_M")
    }

    func testOllamaMalformedAndMissingReturnsNil() {
        XCTAssertNil(LocalModelCatalog.parseOllamaTags(data("garbage")))
        XCTAssertNil(LocalModelCatalog.parseOllamaTags(data(#"{"data":[]}"#)))
        XCTAssertNil(LocalModelCatalog.parseOllamaShow(data("garbage"), modelID: "m"))
        XCTAssertNil(LocalModelCatalog.parseOllamaShow(data("[]"), modelID: "m"))
    }

    func testLMStudioV1Metadata() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseLMStudioV1(data(lmStudioV1)))
        XCTAssertEqual(models.count, 1)
        let model = models[0]
        XCTAssertEqual(model.id, "qwen/qwen3-8b")
        XCTAssertEqual(model.contextLength, 16384)
        XCTAssertEqual(model.isLoaded, true)
        XCTAssertEqual(model.quantization, "Q4_K_M")
        XCTAssertEqual(model.capabilities, [.tools])
        XCTAssertTrue(model.isChatCapable)

        let loadedWithoutInstances = data("""
        {"data":[{"id":"m","type":"llm","state":"loaded","max_context_length":32768}]}
        """)
        let loadedModels = try XCTUnwrap(LocalModelCatalog.parseLMStudioV1(loadedWithoutInstances))
        let loaded = try XCTUnwrap(loadedModels.first)
        XCTAssertEqual(loaded.isLoaded, true)
        XCTAssertEqual(loaded.contextLength, 32768)
    }

    func testLMStudioV0NotLoaded() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseLMStudioV0(data(lmStudioV0)))
        XCTAssertEqual(models.count, 1)
        let model = models[0]
        XCTAssertEqual(model.id, "qwen3-8b")
        XCTAssertEqual(model.contextLength, 32768)
        XCTAssertEqual(model.isLoaded, false)
        XCTAssertEqual(model.quantization, "Q4_K_M")
        XCTAssertEqual(model.capabilities, [])
    }

    func testLMStudioEmbeddingsNotChatCapable() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseLMStudioV1(data(lmStudioEmbedding)))
        XCTAssertEqual(models.count, 1)
        let model = models[0]
        XCTAssertEqual(model.contextLength, 8192)
        XCTAssertEqual(model.capabilities, [.embedding])
        XCTAssertFalse(model.isChatCapable)
        XCTAssertEqual(model.isLoaded, false)
    }

    func testLMStudioMissingFieldsAndGarbage() throws {
        let minimal = try XCTUnwrap(LocalModelCatalog.parseLMStudioV1(data(#"{"data":[{"id":"m"}]}"#)))
        XCTAssertEqual(minimal.count, 1)
        XCTAssertNil(minimal[0].contextLength)
        XCTAssertNil(minimal[0].isLoaded)
        XCTAssertEqual(minimal[0].capabilities, [])
        XCTAssertNil(LocalModelCatalog.parseLMStudioV1(data("garbage")))
        XCTAssertNil(LocalModelCatalog.parseLMStudioV1(data(#"{"object":"list"}"#)))
        XCTAssertNil(LocalModelCatalog.parseLMStudioV0(data("garbage")))
    }

    func testLlamaCppMetaFieldsAndVision() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(data(llamaModels)))
        XCTAssertEqual(models.count, 1)
        let model = models[0]
        XCTAssertEqual(model.id, "qwen3-8b-q4.gguf")
        XCTAssertEqual(model.parameterSize, "8.0B")
        XCTAssertEqual(model.sizeBytes, 4_683_075_271)
        XCTAssertEqual(model.contextLength, 32768)
        XCTAssertEqual(model.capabilities, [])
        XCTAssertNil(model.isLoaded)

        let visionFixture = llamaModels.replacingOccurrences(
            of: #""input_modalities":["text"]"#,
            with: #""input_modalities":["text","image"]"#
        )
        let visionModels = try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(data(visionFixture)))
        let vision = try XCTUnwrap(visionModels.first)
        XCTAssertEqual(vision.capabilities, [.vision])
    }

    func testLlamaCppNullMetaTolerated() throws {
        let nullMeta = data("""
        {"object":"list","data":[{"id":"m","object":"model","meta":null}]}
        """)
        let models = try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(nullMeta))
        XCTAssertEqual(models.count, 1)
        XCTAssertEqual(models[0].id, "m")
        XCTAssertNil(models[0].sizeBytes)
        XCTAssertNil(models[0].parameterSize)
        XCTAssertNil(models[0].contextLength)
        XCTAssertNil(models[0].isLoaded)
        XCTAssertEqual(models[0].capabilities, [])
    }

    func testLlamaCppGarbageReturnsNil() {
        XCTAssertNil(LocalModelCatalog.parseLlamaCppModels(data("garbage")))
        XCTAssertNil(LocalModelCatalog.parseLlamaCppModels(data(#"{"object":"list"}"#)))
    }

    func testStrataV1ModelsPublishesItsContextAndVision() throws {
        let strata = data("""
        {"object":"list","data":[{"id":"qwen4-35b-a3b-custom","object":"model","created":1700000000,
         "owned_by":"strata","status":{"value":"loaded"},"max_model_len":1048576,
         "context_length":1048576,"max_context_length":1048576,
         "meta":{"n_ctx":1048576},
         "architecture":{"input_modalities":["text","image"],"output_modalities":["text"]}}]}
        """)
        let models = try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(strata))
        XCTAssertEqual(models.count, 1)
        XCTAssertEqual(models[0].id, "qwen4-35b-a3b-custom")
        XCTAssertEqual(models[0].contextLength, 1048576)
        XCTAssertEqual(models[0].capabilities, [.vision])
        XCTAssertNil(models[0].sizeBytes)
        XCTAssertNil(models[0].parameterSize)

        let runningOnly = data("""
        {"object":"list","data":[{"id":"m","meta":{"n_ctx":8192}}]}
        """)
        XCTAssertEqual(
            try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(runningOnly)).first?.contextLength,
            8192
        )

        let trainedWins = data("""
        {"object":"list","data":[{"id":"m","max_model_len":4096,"meta":{"n_ctx":2048,"n_ctx_train":32768}}]}
        """)
        XCTAssertEqual(
            try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(trainedWins)).first?.contextLength,
            32768
        )
    }

    func testOutOfRangeNumbersAreTolerated() throws {
        let hugeTags = data("""
        {"models":[{"name":"m","size":1e30,"details":{"parameter_size":"7B"}}]}
        """)
        let tags = try XCTUnwrap(LocalModelCatalog.parseOllamaTags(hugeTags))
        XCTAssertEqual(tags.count, 1)
        XCTAssertNil(tags[0].sizeBytes)

        let hugeShow = data("""
        {"model_info":{"llama.context_length":1e30,"general.parameter_count":1e30},"capabilities":[]}
        """)
        let details = try XCTUnwrap(LocalModelCatalog.parseOllamaShow(hugeShow, modelID: "m"))
        XCTAssertNil(details.contextLength)
        XCTAssertNil(details.parameterCount)

        let hugeLlama = data("""
        {"data":[{"id":"m","meta":{"n_params":1e30,"size":1e30,"n_ctx_train":1e30}}]}
        """)
        let llama = try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(hugeLlama))
        XCTAssertNil(llama[0].sizeBytes)
        XCTAssertNil(llama[0].parameterSize)
        XCTAssertNil(llama[0].contextLength)

        XCTAssertNil(JSONValue.parse(Data("1e30".utf8))?.intValue)
    }

    func testApplyLlamaCppPropsOverridesFirstModel() throws {
        var models = try XCTUnwrap(LocalModelCatalog.parseLlamaCppModels(data(llamaModels)))
        models.append(LocalModel(id: "second", displayName: "second", contextLength: 4096))
        let updated = LocalModelCatalog.applyLlamaCppProps(data(llamaProps), to: models)
        XCTAssertEqual(updated[0].contextLength, 8192)
        XCTAssertEqual(updated[1].contextLength, 4096)
        XCTAssertEqual(LocalModelCatalog.applyLlamaCppProps(data("garbage"), to: models), models)
    }

    func testGenericOpenAIListingAndGarbage() throws {
        let models = try XCTUnwrap(LocalModelCatalog.parseOpenAIModels(data(generic), kind: .openAICompatible))
        XCTAssertEqual(models.count, 1)
        let model = models[0]
        XCTAssertEqual(model.id, "llama3.2:latest")
        XCTAssertEqual(model.displayName, "llama3.2:latest")
        XCTAssertNil(model.contextLength)
        XCTAssertNil(model.parameterSize)
        XCTAssertNil(model.quantization)
        XCTAssertNil(model.sizeBytes)
        XCTAssertEqual(model.capabilities, [])
        XCTAssertNil(model.isLoaded)

        XCTAssertNil(LocalModelCatalog.parseOpenAIModels(data("garbage"), kind: .openAICompatible))
        XCTAssertNil(LocalModelCatalog.parseOpenAIModels(data(#"{"object":"list"}"#), kind: .openAICompatible))
        XCTAssertEqual(LocalModelCatalog.parseOpenAIModels(data(#"{"data":[]}"#), kind: .openAICompatible), [])
    }
}
