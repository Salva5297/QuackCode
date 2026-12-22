import Foundation

/// Finds which local runtime answers at a base URL and parses its model list.
enum LocalEndpointDetector {
    private enum JSONResponse {
        case json(JSONValue)
        case malformed
        case unusable
    }

    static func probePlan(baseURL: String, forcedKind: LocalRuntimeKind?) -> [String] {
        _ = baseURL
        if let forcedKind {
            switch forcedKind {
            case .ollama:
                return ["/api/tags", "/api/ps"]
            case .lmStudio:
                return ["/api/v1/models", "/api/v0/models"]
            case .llamaCpp:
                return ["/v1/models", "/props"]
            case .openAICompatible:
                return ["/v1/models"]
            }
        }
        return ["/api/tags", "/api/v1/models", "/api/v0/models", "/v1/models", "/props"]
    }

    static func detect(
        transcript: LocalProbeTranscript,
        forcedKind: LocalRuntimeKind?
    ) -> LocalProbeResult {
        let plan = probePlan(baseURL: transcript.baseURL, forcedKind: forcedKind)

        let plannedResponses: [LocalProbeResponse?] = plan.map { path in
            guard let response = transcript.responses[path], !response.transportFailed else {
                return nil
            }
            return response
        }
        if plannedResponses.allSatisfy({ $0 == nil }) {
            return .failure(.unreachable)
        }

        let responses = Array(transcript.responses.values).filter { !$0.transportFailed }
        if responses.contains(where: { $0.status == 401 || $0.status == 403 }) {
            return .failure(.unauthorized)
        }
        if responses.contains(where: { response in
            response.status == 503 && bodyContainsLoading(response.body)
        }) {
            return .failure(.loading)
        }

        let has200 = plan.contains { path in
            guard let response = transcript.responses[path], !response.transportFailed else {
                return false
            }
            return response.status == 200
        }
        if !has200 {
            let firstNon200 = plan.compactMap { path -> Int? in
                guard let response = transcript.responses[path],
                      !response.transportFailed,
                      let status = response.status,
                      status != 200
                else {
                    return nil
                }
                return status
            }.first
            if let firstNon200 {
                return .failure(.http(firstNon200))
            }
        }

        if let forcedKind {
            return detectForced(forcedKind, transcript: transcript)
        }
        return detectAuto(transcript: transcript)
    }

    // MARK: - Forced runtime

    private static func detectForced(
        _ kind: LocalRuntimeKind,
        transcript: LocalProbeTranscript
    ) -> LocalProbeResult {
        switch kind {
        case .ollama:
            return detectForcedOllama(transcript)
        case .lmStudio:
            return detectForcedLMStudio(transcript)
        case .llamaCpp:
            return detectForcedLlamaCpp(transcript)
        case .openAICompatible:
            return detectForcedOpenAI(transcript)
        }
    }

    private static func detectForcedOllama(_ transcript: LocalProbeTranscript) -> LocalProbeResult {
        guard let tags = transcript.responses["/api/tags"] else {
            return .failure(.notLocalModelServer)
        }
        switch classify(tags) {
        case .malformed:
            return .failure(.malformed)
        case .unusable:
            return .failure(.notLocalModelServer)
        case .json:
            guard let models = LocalModelCatalog.parseOllamaTags(tags.body) else {
                return .failure(.notLocalModelServer)
            }
            let merged: [LocalModel]
            if let ps = transcript.responses["/api/ps"],
               case .json = classify(ps)
            {
                merged = LocalModelCatalog.applyOllamaPS(ps.body, to: models)
            } else {
                merged = models
            }
            return .success(LocalProbeOutcome(kind: .ollama, models: merged, contextLengthOverride: nil))
        }
    }

    private static func detectForcedLMStudio(_ transcript: LocalProbeTranscript) -> LocalProbeResult {
        var sawMalformed = false
        for path in ["/api/v1/models", "/api/v0/models"] {
            guard let response = transcript.responses[path] else { continue }
            switch classify(response) {
            case .malformed:
                sawMalformed = true
            case .unusable:
                continue
            case .json:
                let parsed = path == "/api/v1/models"
                    ? LocalModelCatalog.parseLMStudioV1(response.body)
                    : LocalModelCatalog.parseLMStudioV0(response.body)
                if let parsed {
                    return .success(LocalProbeOutcome(kind: .lmStudio, models: parsed, contextLengthOverride: nil))
                }
            }
        }
        return .failure(sawMalformed ? .malformed : .notLocalModelServer)
    }

    private static func detectForcedLlamaCpp(_ transcript: LocalProbeTranscript) -> LocalProbeResult {
        guard let modelsResponse = transcript.responses["/v1/models"] else {
            return .failure(.notLocalModelServer)
        }
        switch classify(modelsResponse) {
        case .malformed:
            return .failure(.malformed)
        case .unusable:
            return .failure(.notLocalModelServer)
        case .json:
            guard let models = LocalModelCatalog.parseLlamaCppModels(modelsResponse.body) else {
                return .failure(.notLocalModelServer)
            }
            var updated = models
            var override: Int?
            if let props = transcript.responses["/props"],
               let value = propsValue(props),
               let nctx = value["default_generation_settings"]?["n_ctx"]?.intValue,
               nctx > 0
            {
                updated = LocalModelCatalog.applyLlamaCppProps(props.body, to: updated)
                override = nctx
            }
            return .success(LocalProbeOutcome(kind: .llamaCpp, models: updated, contextLengthOverride: override))
        }
    }

    private static func detectForcedOpenAI(_ transcript: LocalProbeTranscript) -> LocalProbeResult {
        guard let response = transcript.responses["/v1/models"] else {
            return .failure(.notLocalModelServer)
        }
        switch classify(response) {
        case .malformed:
            return .failure(.malformed)
        case .unusable:
            return .failure(.notLocalModelServer)
        case .json:
            guard let models = LocalModelCatalog.parseOpenAIModels(response.body, kind: .openAICompatible) else {
                return .failure(.notLocalModelServer)
            }
            return .success(LocalProbeOutcome(kind: .openAICompatible, models: models, contextLengthOverride: nil))
        }
    }

    // MARK: - Automatic detection

    private static func detectAuto(transcript: LocalProbeTranscript) -> LocalProbeResult {
        var sawMalformed = false

        if let tags = transcript.responses["/api/tags"] {
            switch classify(tags) {
            case .malformed:
                sawMalformed = true
            case .unusable:
                break
            case .json:
                if let models = LocalModelCatalog.parseOllamaTags(tags.body) {
                    var merged = models
                    if let ps = transcript.responses["/api/ps"], case .json = classify(ps) {
                        merged = LocalModelCatalog.applyOllamaPS(ps.body, to: merged)
                    }
                    return .success(LocalProbeOutcome(kind: .ollama, models: merged, contextLengthOverride: nil))
                }
            }
        }

        for (path, parser) in [
            ("/api/v1/models", LocalModelCatalog.parseLMStudioV1),
            ("/api/v0/models", LocalModelCatalog.parseLMStudioV0)
        ] {
            guard let response = transcript.responses[path] else { continue }
            switch classify(response) {
            case .malformed:
                sawMalformed = true
            case .unusable:
                break
            case .json:
                if let models = parser(response.body) {
                    return .success(LocalProbeOutcome(kind: .lmStudio, models: models, contextLengthOverride: nil))
                }
            }
        }

        if let modelsResponse = transcript.responses["/v1/models"] {
            switch classify(modelsResponse) {
            case .malformed:
                sawMalformed = true
            case .unusable:
                break
            case .json:
                if let raw = JSONValue.parse(modelsResponse.body),
                   let models = LocalModelCatalog.parseOpenAIModels(modelsResponse.body, kind: .openAICompatible)
                {
                    let items = raw["data"]?.arrayValue ?? []
                    let llamaLooking = items.contains { item in
                        if let meta = item["meta"], meta != .null { return true }
                        if let architecture = item["architecture"], architecture != .null { return true }
                        return false
                    }

                    let props = transcript.responses["/props"]
                    let propsJSONValue = props.flatMap { propsValue($0) }
                    let propsIdentifies = propsJSONValue?["default_generation_settings"] != nil
                    let nctx = propsJSONValue?["default_generation_settings"]?["n_ctx"]?.intValue

                    var updated = models
                    var override: Int?
                    if let props, let nctx, nctx > 0 {
                        updated = LocalModelCatalog.applyLlamaCppProps(props.body, to: updated)
                        override = nctx
                    }
                    let kind: LocalRuntimeKind = (llamaLooking || propsIdentifies) ? .llamaCpp : .openAICompatible
                    return .success(LocalProbeOutcome(kind: kind, models: updated, contextLengthOverride: override))
                }
            }
        }

        return .failure(sawMalformed ? .malformed : .notLocalModelServer)
    }

    // MARK: - Response classification

    private static func classify(_ response: LocalProbeResponse) -> JSONResponse {
        guard !response.transportFailed, response.status == 200 else { return .unusable }
        if isHTML(response) { return .unusable }
        if let value = JSONValue.parse(response.body) {
            return .json(value)
        }
        let trimmed = String(decoding: response.body.prefix(256), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let contentType = response.contentType?.lowercased() ?? ""
        if contentType.contains("json") || trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            return .malformed
        }
        return .unusable
    }

    private static func isHTML(_ response: LocalProbeResponse) -> Bool {
        if let contentType = response.contentType?.lowercased(), contentType.contains("text/html") {
            return true
        }
        let trimmed = String(decoding: response.body.prefix(256), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("<")
    }

    private static func bodyContainsLoading(_ body: Data) -> Bool {
        String(decoding: body, as: UTF8.self).lowercased().contains("loading")
    }

    private static func propsValue(_ response: LocalProbeResponse) -> JSONValue? {
        guard !response.transportFailed, response.status == 200, !isHTML(response) else { return nil }
        guard let value = JSONValue.parse(response.body), value.objectValue != nil else { return nil }
        return value
    }
}
