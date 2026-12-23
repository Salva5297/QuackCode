import Foundation

/// Tolerant parsers for the local runtimes' catalogues.
enum LocalModelCatalog {
    private static func int64(_ value: JSONValue?) -> Int64? {
        guard let value,
              let double = value.doubleValue,
              double.isFinite,
              let converted = Int64(exactly: double)
        else {
            return nil
        }
        return converted
    }

    private static func orderedCapabilities(_ capabilities: Set<LocalModelCapability>) -> [LocalModelCapability] {
        LocalModelCapability.allCases.filter { capabilities.contains($0) }
    }

    private static func isoDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    // MARK: - Ollama

    static func parseOllamaTags(_ data: Data) -> [LocalModel]? {
        guard let root = JSONValue.parse(data), let items = root["models"]?.arrayValue else {
            return nil
        }
        var models: [LocalModel] = []
        for item in items {
            guard let id = item["name"]?.stringValue ?? item["model"]?.stringValue, !id.isEmpty else {
                continue
            }
            let details = item["details"]
            models.append(LocalModel(
                id: id,
                displayName: id,
                parameterSize: details?["parameter_size"]?.stringValue,
                quantization: details?["quantization_level"]?.stringValue,
                sizeBytes: int64(item["size"]),
                family: details?["family"]?.stringValue,
                format: details?["format"]?.stringValue,
                capabilities: [],
                isLoaded: false
            ))
        }
        return models
    }

    static func applyOllamaPS(_ data: Data, to models: [LocalModel]) -> [LocalModel] {
        guard let root = JSONValue.parse(data), let items = root["models"]?.arrayValue else {
            return models
        }
        var loaded: [String: Date?] = [:]
        for item in items {
            if let id = item["name"]?.stringValue ?? item["model"]?.stringValue, !id.isEmpty {
                loaded[id] = isoDate(item["expires_at"]?.stringValue)
            }
        }
        guard !loaded.isEmpty else { return models }

        return models.map { model in
            guard loaded.keys.contains(model.id) else { return model }
            var updated = model
            updated.isLoaded = true
            updated.loadedExpiresAt = loaded[model.id] ?? nil
            return updated
        }
    }

    static func parseOllamaShow(_ data: Data, modelID: String) -> LocalModelDetails? {
        guard let root = JSONValue.parse(data), root.objectValue != nil else { return nil }
        let info = root["model_info"]?.objectValue

        var context: Int?
        if let info {
            for key in info.keys.sorted() where key.hasSuffix(".context_length") {
                if let value = info[key]?.intValue, value > 0 {
                    context = value
                    break
                }
            }
        }

        var parameterCount: Int64?
        if let count = int64(info?["general.parameter_count"]) {
            parameterCount = count
        }

        var capabilities: Set<LocalModelCapability> = []
        for raw in root["capabilities"]?.arrayValue?.compactMap(\.stringValue) ?? [] {
            switch raw.lowercased() {
            case "completion":
                capabilities.insert(.completion)
            case "tools":
                capabilities.insert(.tools)
            case "vision":
                capabilities.insert(.vision)
            case "thinking", "reasoning":
                capabilities.insert(.reasoning)
            case "embedding", "embeddings":
                capabilities.insert(.embedding)
            default:
                break
            }
        }

        return LocalModelDetails(
            modelID: modelID,
            contextLength: context,
            capabilities: orderedCapabilities(capabilities),
            parameterCount: parameterCount
        )
    }

    /// Updates context and capabilities from `/api/show` without erasing the
    /// other metadata parsed from `/api/tags`.
    static func applyOllamaShow(_ details: LocalModelDetails, to model: LocalModel) -> LocalModel {
        var updated = model
        if let context = details.contextLength {
            updated.contextLength = context
        }
        if !details.capabilities.isEmpty {
            let merged = Set(model.capabilities).union(details.capabilities)
            updated.capabilities = orderedCapabilities(merged)
        }
        return updated
    }

    // MARK: - LM Studio

    static func parseLMStudioV1(_ data: Data) -> [LocalModel]? {
        guard let root = JSONValue.parse(data), let items = root["data"]?.arrayValue else {
            return nil
        }
        return items.compactMap { parseLMStudioItem($0, v1: true) }
    }

    static func parseLMStudioV0(_ data: Data) -> [LocalModel]? {
        guard let root = JSONValue.parse(data), let items = root["data"]?.arrayValue else {
            return nil
        }
        return items.compactMap { parseLMStudioItem($0, v1: false) }
    }

    private static func parseLMStudioItem(_ item: JSONValue, v1: Bool) -> LocalModel? {
        guard let id = item["id"]?.stringValue, !id.isEmpty else { return nil }

        let instances = item["loaded_instances"]?.arrayValue ?? []
        let state = item["state"]?.stringValue?.lowercased()
        var isLoaded: Bool?
        if !instances.isEmpty || state == "loaded" {
            isLoaded = true
        } else if state == "not-loaded" || state == "not_loaded" {
            isLoaded = false
        }

        var context = item["max_context_length"]?.intValue
        if v1,
           let first = instances.first,
           let loadedContext = first["config"]?["context_length"]?.intValue,
           loadedContext > 0
        {
            context = loadedContext
        }

        var capabilities: Set<LocalModelCapability> = []
        if let caps = item["capabilities"] {
            if let values = caps.arrayValue?.compactMap(\.stringValue) {
                for raw in values {
                    switch raw.lowercased() {
                    case "completion":
                        capabilities.insert(.completion)
                    case "tools":
                        capabilities.insert(.tools)
                    case "vision":
                        capabilities.insert(.vision)
                    case "reasoning", "thinking":
                        capabilities.insert(.reasoning)
                    case "embedding", "embeddings":
                        capabilities.insert(.embedding)
                    default:
                        break
                    }
                }
            }
            if caps["trained_for_tool_use"]?.boolValue == true {
                capabilities.insert(.tools)
            }
            if caps["vision"]?.boolValue == true {
                capabilities.insert(.vision)
            }
        }

        let type = item["type"]?.stringValue?.lowercased() ?? ""
        let looksEmbedding = type.contains("embed") || id.lowercased().contains("embed")
        if looksEmbedding, capabilities.isEmpty {
            capabilities.insert(.embedding)
        }

        return LocalModel(
            id: id,
            displayName: id,
            contextLength: context,
            quantization: item["quantization"]?.stringValue,
            family: item["arch"]?.stringValue ?? item["architecture"]?.stringValue,
            capabilities: orderedCapabilities(capabilities),
            isLoaded: isLoaded
        )
    }

    // MARK: - llama.cpp and generic OpenAI-compatible

    static func parseLlamaCppModels(_ data: Data) -> [LocalModel]? {
        guard let root = JSONValue.parse(data), let items = root["data"]?.arrayValue else {
            return nil
        }
        return items.compactMap { item in
            guard let id = item["id"]?.stringValue, !id.isEmpty else { return nil }
            let meta = item["meta"]?.objectValue
            var model = LocalModel(id: id, displayName: id)
            if let meta {
                if let size = int64(meta["size"]) {
                    model.sizeBytes = size
                }
                if let parameters = int64(meta["n_params"]) {
                    model.parameterSize = LocalFormat.parameterCount(parameters)
                }
            }
            if let context = modelContext(item) {
                model.contextLength = context
            }
            if let modalities = item["architecture"]?["input_modalities"]?.arrayValue?.compactMap(\.stringValue) {
                let lowered = Set(modalities.map { $0.lowercased() })
                if lowered.contains("image") || lowered.contains("audio") {
                    model.capabilities = [.vision]
                }
            }
            return model
        }
    }

    /// The context a server publishes for a model in `/v1/models`:
    /// llama.cpp's trained context (`meta.n_ctx_train`), or the limit the
    /// server reports while it runs it (`max_model_len`, `context_length`,
    /// `max_context_length`: the names vLLM, llama-swap and Strata use, and
    /// llama.cpp's `meta.n_ctx`).
    private static func modelContext(_ item: JSONValue) -> Int? {
        if let trained = item["meta"]?["n_ctx_train"]?.intValue, trained > 0 {
            return trained
        }
        for key in ["max_model_len", "context_length", "max_context_length"] {
            if let value = item[key]?.intValue, value > 0 { return value }
        }
        if let running = item["meta"]?["n_ctx"]?.intValue, running > 0 {
            return running
        }
        return nil
    }

    /// Overrides the first model's context with llama.cpp's loaded `/props` n_ctx.
    static func applyLlamaCppProps(_ data: Data, to models: [LocalModel]) -> [LocalModel] {
        guard let root = JSONValue.parse(data),
              let context = root["default_generation_settings"]?["n_ctx"]?.intValue,
              context > 0
        else {
            return models
        }
        var updated = models
        if !updated.isEmpty {
            updated[0].contextLength = context
        }
        return updated
    }

    static func parseOpenAIModels(_ data: Data, kind: LocalRuntimeKind) -> [LocalModel]? {
        _ = kind
        guard let root = JSONValue.parse(data), let items = root["data"]?.arrayValue else {
            return nil
        }
        return items.compactMap { item in
            guard let id = item["id"]?.stringValue, !id.isEmpty else { return nil }
            return LocalModel(id: id, displayName: id)
        }
    }
}
