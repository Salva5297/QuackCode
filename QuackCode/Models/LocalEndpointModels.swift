import Foundation

/// A local model runtime kind QuackCode can talk to.
enum LocalRuntimeKind: String, Codable, CaseIterable, Sendable {
    case ollama
    case lmStudio
    case llamaCpp
    case openAICompatible

    var displayName: String {
        switch self {
        case .ollama:
            return "Ollama"
        case .lmStudio:
            return "LM Studio"
        case .llamaCpp:
            return "llama.cpp"
        case .openAICompatible:
            return L("Compatible con OpenAI", "OpenAI-compatible")
        }
    }
}

/// Pure parsing and joining rules for local endpoint addresses.
enum LocalEndpointURL {
    /// Adds `http://` when missing, strips trailing slash, query and fragment,
    /// keeps the path, and rejects invalid schemes, spaces and userinfo.
    static func normalize(_ raw: String) -> String? {
        guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace }) else { return nil }

        let scheme: String
        let candidate: String
        if let separator = raw.range(of: "://") {
            scheme = raw[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { return nil }
            candidate = raw
        } else {
            scheme = "http"
            candidate = "http://" + raw
        }

        guard let components = URLComponents(string: candidate),
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty
        else {
            return nil
        }

        let normalizedHost = host.contains(":") ? "[\(host)]" : host
        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }

        var result = "\(scheme)://\(normalizedHost)"
        if let port = components.port {
            result += ":\(port)"
        }
        if !path.isEmpty {
            if !path.hasPrefix("/") { path = "/" + path }
            result += path
        }
        return result
    }

    /// Distinguishes userinfo in the address from other invalid addresses.
    static func validate(_ raw: String) -> Result<String, LocalEndpointError> {
        guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace }) else {
            return .failure(.invalidURL)
        }

        if let separator = raw.range(of: "://") {
            let scheme = raw[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else {
                return .failure(.invalidURL)
            }
        }

        let candidate = raw.contains("://") ? raw : "http://" + raw
        if let components = URLComponents(string: candidate),
           components.user != nil || components.password != nil
        {
            return .failure(.userInfoInURL)
        }

        guard let normalized = normalize(raw) else {
            return .failure(.invalidURL)
        }
        return .success(normalized)
    }

    /// Joins a base URL and an API path without duplicating `/v1` or `/api`.
    ///
    /// A base URL that names the OpenAI API (`http://host:8080/v1`, as Strata
    /// and llama-server document it) keeps the server's own routes (`/props`,
    /// `/api/tags`, `/api/v1/models`…) at its root: those are joined to the
    /// base without the `/v1`, so they are not looked for under it.
    static func resolve(baseURL: String, path: String) -> URL? {
        guard let normalized = normalize(baseURL),
              var components = URLComponents(string: normalized)
        else {
            return nil
        }

        var basePath = components.path
        let requested = path.hasPrefix("/") ? path : "/" + path
        if !requested.hasPrefix("/v1/"),
           basePath == "/v1" || basePath.hasSuffix("/v1")
        {
            basePath.removeLast(3)
        }
        let joined: String
        if basePath.isEmpty {
            joined = requested
        } else if requested.hasPrefix("/v1/"), basePath == "/v1" || basePath.hasSuffix("/v1") {
            joined = basePath + String(requested.dropFirst(3))
        } else if requested.hasPrefix("/api/"), basePath == "/api" || basePath.hasSuffix("/api") {
            joined = basePath + String(requested.dropFirst(4))
        } else {
            joined = basePath + requested
        }
        components.path = joined
        return components.url
    }

    /// `host:port` or `host` for the compact endpoint rows.
    static func displayHost(_ baseURL: String) -> String {
        let normalized = normalize(baseURL) ?? baseURL
        guard let components = URLComponents(string: normalized),
              let host = components.host,
              !host.isEmpty
        else {
            return baseURL
        }
        let normalizedHost = host.contains(":") ? "[\(host)]" : host
        if let port = components.port {
            return "\(normalizedHost):\(port)"
        }
        return normalizedHost
    }
}

/// A saved local model endpoint. The API key is never a field here: it lives
/// in the Keychain under `local-<uuid>`.
struct LocalEndpoint: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var kind: LocalRuntimeKind
    var baseURL: String
    var isDemo: Bool
    var lastUsed: Date?

    init(
        id: UUID = UUID(),
        name: String,
        kind: LocalRuntimeKind,
        baseURL: String,
        isDemo: Bool = false,
        lastUsed: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.baseURL = baseURL
        self.isDemo = isDemo
        self.lastUsed = lastUsed
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, baseURL, isDemo, lastUsed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = try container.decodeIfPresent(LocalRuntimeKind.self, forKey: .kind) ?? .openAICompatible
        baseURL = try container.decode(String.self, forKey: .baseURL)
        isDemo = try container.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
        lastUsed = try container.decodeIfPresent(Date.self, forKey: .lastUsed)
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if isDemo { return L("Demo local", "Local demo") }
        return LocalEndpointURL.displayHost(baseURL)
    }

    var keychainAccount: String {
        "local-\(id.uuidString)"
    }
}

/// A capability a local model advertises. The declaration order is the order
/// used when displaying the capability list.
enum LocalModelCapability: String, Codable, CaseIterable, Sendable {
    case completion
    case tools
    case vision
    case reasoning
    case embedding
}

/// A model advertised by a local runtime.
struct LocalModel: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var displayName: String
    var contextLength: Int? = nil
    var maxOutputTokens: Int? = nil
    var parameterSize: String? = nil
    var quantization: String? = nil
    var sizeBytes: Int64? = nil
    var family: String? = nil
    var format: String? = nil
    var capabilities: [LocalModelCapability] = []
    var isLoaded: Bool? = nil
    var loadedExpiresAt: Date? = nil

    var isChatCapable: Bool {
        guard capabilities.contains(.embedding) else { return true }
        return capabilities.contains { $0 != .embedding }
    }
}

struct LocalModelDetails: Equatable, Sendable {
    var modelID: String
    var contextLength: Int?
    var capabilities: [LocalModelCapability]
    var parameterCount: Int64?
}

/// Errors shown for local endpoint checks in the app's language.
enum LocalEndpointError: Error, Equatable, Sendable, LocalizedError {
    case invalidURL
    case userInfoInURL
    case unreachable
    case unauthorized
    case loading
    case notLocalModelServer
    case http(Int)
    case malformed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L(
                "La dirección no es válida. Usa http:// o https://.",
                "The address is not valid. Use http:// or https://."
            )
        case .userInfoInURL:
            return L(
                "No escribas usuario ni contraseña en la dirección; usa el campo de clave API.",
                "Do not put a user or password in the address; use the API key field."
            )
        case .unreachable:
            return L(
                "No se pudo conectar con el servidor local.",
                "Could not connect to the local server."
            )
        case .unauthorized:
            return L(
                "El servidor local pide una clave API.",
                "The local server asks for an API key."
            )
        case .loading:
            return L(
                "El servidor está cargando el modelo. Inténtalo en un momento.",
                "The server is loading the model. Try again in a moment."
            )
        case .notLocalModelServer:
            return L(
                "Esa dirección no parece un servidor de modelos local.",
                "That address does not look like a local model server."
            )
        case .http(let code):
            return L(
                "El servidor local respondió \(code).",
                "The local server answered \(code)."
            )
        case .malformed:
            return L(
                "El servidor local devolvió una respuesta inesperada.",
                "The local server returned an unexpected response."
            )
        case .cancelled:
            return L(
                "Se canceló la comprobación.",
                "The check was cancelled."
            )
        }
    }
}

enum LocalEndpointSecurity {
    /// `true` when the normalized address is plain HTTP and the key would
    /// travel in the `Authorization` header without encryption. HTTPS, an empty
    /// key and a host reached through the Tailscale VPN (its WireGuard tunnel
    /// encrypts the connection) never warn.
    static func sendsKeyUnencrypted(baseURL: String, hasKey: Bool) -> Bool {
        guard hasKey, let normalized = LocalEndpointURL.normalize(baseURL),
              let components = URLComponents(string: normalized),
              components.scheme?.lowercased() == "http"
        else {
            return false
        }
        return !TailscaleHost.isHost(components.host ?? "")
    }
}

struct LocalProbeResponse: Equatable, Sendable {
    var status: Int?
    var contentType: String?
    var body: Data
    var transportFailed: Bool
}

struct LocalProbeTranscript: Equatable, Sendable {
    var baseURL: String
    var responses: [String: LocalProbeResponse]
}

struct LocalProbeOutcome: Equatable, Sendable {
    var kind: LocalRuntimeKind
    var models: [LocalModel]
    var contextLengthOverride: Int?
}

enum LocalProbeResult: Equatable, Sendable {
    case success(LocalProbeOutcome)
    case failure(LocalEndpointError)
}
