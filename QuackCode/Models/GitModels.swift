import Foundation

/// A Git hosting provider QuackCode can talk to.
enum GitProvider: String, Codable, CaseIterable, Sendable {
    case github
    case gitlab

    var displayName: String {
        switch self {
        case .github:
            return "GitHub"
        case .gitlab:
            return "GitLab"
        }
    }
}

/// Pure parsing, normalization and API-base rules for Git host addresses.
enum GitHostURL {
    /// Adds `https://` when missing, lowercases the host, strips trailing `/`,
    /// query and fragment, keeps a valid port and the path, and rejects invalid
    /// schemes, whitespace, userinfo, missing hosts and ports outside 1...65535.
    static func normalize(_ raw: String) -> String? {
        guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace }) else { return nil }

        let scheme: String
        let candidate: String
        if let separator = raw.range(of: "://") {
            scheme = raw[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { return nil }
            candidate = raw
        } else {
            scheme = "https"
            candidate = "https://" + raw
        }

        guard let components = URLComponents(string: candidate),
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty
        else {
            return nil
        }
        if let port = components.port, !(1...65535).contains(port) {
            return nil
        }

        let normalizedHost = bracketedHost(host)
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

    /// Like `normalize`, but distinguishes userinfo in the address from other
    /// invalid addresses.
    static func validate(_ raw: String) -> Result<String, GitError> {
        guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace }) else {
            return .failure(.invalidURL)
        }

        if let separator = raw.range(of: "://") {
            let scheme = raw[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else {
                return .failure(.invalidURL)
            }
        }

        let candidate = raw.contains("://") ? raw : "https://" + raw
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

    /// `host[:port]` for compact rows; IPv6 keeps exactly one pair of brackets.
    static func displayHost(_ baseURL: String) -> String {
        let normalized = normalize(baseURL) ?? baseURL
        guard let components = URLComponents(string: normalized),
              let host = components.host,
              !host.isEmpty
        else {
            return baseURL
        }
        let normalizedHost = bracketedHost(host)
        if let port = components.port {
            return "\(normalizedHost):\(port)"
        }
        return normalizedHost
    }

    /// API base for the provider: public GitHub → api.github.com, other GitHub
    /// → `<base>/api/v3`, GitLab → `<base>/api/v4`.
    static func apiBaseURL(baseURL: String, provider: GitProvider) -> URL? {
        guard let normalized = normalize(baseURL),
              let schemeRange = normalized.range(of: "://")
        else {
            return nil
        }
        let scheme = normalized[..<schemeRange.lowerBound]
        let rest = normalized[schemeRange.upperBound...]
        let authority: Substring
        let path: Substring
        if let slash = rest.firstIndex(of: "/") {
            authority = rest[..<slash]
            path = rest[slash...]
        } else {
            authority = rest
            path = ""
        }
        guard !authority.isEmpty else { return nil }

        let host: Substring
        let hasPort: Bool
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            host = authority[authority.startIndex...close]
            hasPort = authority.index(after: close) < authority.endIndex
        } else if let colon = authority.firstIndex(of: ":") {
            host = authority[..<colon]
            hasPort = true
        } else {
            host = authority
            hasPort = false
        }
        let plainHost = host.hasPrefix("[") ? host.dropFirst().dropLast() : host

        switch provider {
        case .github:
            if (plainHost == "github.com" || plainHost == "www.github.com"), !hasPort, path.isEmpty {
                return URL(string: "https://api.github.com")
            }
            return URL(string: "\(scheme)://\(authority)\(path)/api/v3")
        case .gitlab:
            return URL(string: "\(normalized)/api/v4")
        }
    }

    /// Comparison and upsert key: provider plus the normalized base URL.
    static func hostKey(baseURL: String, provider: GitProvider) -> String? {
        guard let normalized = normalize(baseURL) else { return nil }
        return "\(provider.rawValue)|\(normalized)"
    }

    /// Exactly one pair of brackets around an IPv6 host on every platform.
    private static func bracketedHost(_ host: String) -> String {
        let lower = host.lowercased()
        if lower.hasPrefix("[") && lower.hasSuffix("]") {
            return lower
        }
        return lower.contains(":") ? "[\(lower)]" : lower
    }
}

/// A normalized repository path (without leading/trailing slash or `.git`).
struct GitRepo: Equatable, Sendable {
    let path: String        // "owner/repo" (GitHub) or "group/sub/project" (GitLab)
    let host: String?       // lowercased hostname from a URL or git@ form; nil for a bare path
    var segments: [String] { path.split(separator: "/").map(String.init) }
}

extension GitHostURL {
    /// Parses `--repo`: bare path (GitHub exactly 2 segments, GitLab >= 2),
    /// `http(s)://host[:port]/path[.git]`, or `git@host:path[.git]`.
    /// Rejected input is always sanitized through `redactedRepoInput`.
    static func parseRepoURL(
        _ raw: String,
        provider: GitProvider,
        hostBaseURL: String
    ) -> Result<GitRepo, GitError> {
        let invalid: GitError = .usage(.invalidRepo(redactedRepoInput(raw)))
        guard !raw.isEmpty,
              !raw.contains(where: { $0.isWhitespace || isControlCharacter($0) }),
              !raw.contains("?"),
              !raw.contains("#")
        else {
            return .failure(invalid)
        }

        let hostBase = GitHostURL.normalize(hostBaseURL) ?? hostBaseURL
        let baseComponents = URLComponents(string: hostBase)
        let hostHostname = plainHostname(baseComponents?.host) ?? ""
        var basePath = baseComponents?.percentEncodedPath ?? ""
        while basePath.hasSuffix("/") {
            basePath.removeLast()
        }

        if raw.contains("://") {
            guard let components = URLComponents(string: raw),
                  let scheme = components.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = components.host,
                  !host.isEmpty,
                  components.user == nil,
                  components.password == nil
            else {
                return .failure(invalid)
            }
            let repoHostname = plainHostname(host) ?? ""
            guard !hostHostname.isEmpty, repoHostname == hostHostname else {
                return .failure(.usage(.repoHostMismatch(repoHost: repoHostname, host: hostHostname)))
            }
            var encodedPath = components.percentEncodedPath
            if !basePath.isEmpty, encodedPath.hasPrefix(basePath + "/") {
                encodedPath = String(encodedPath.dropFirst(basePath.count))
            }
            if encodedPath.hasPrefix("/") {
                encodedPath.removeFirst()
            }
            guard let path = validatedRepoPath(encodedPath, provider: provider) else {
                return .failure(invalid)
            }
            return .success(GitRepo(path: path, host: repoHostname))
        }

        if raw.lowercased().hasPrefix("git@") {
            let body = String(raw.dropFirst(4))
            guard let colon = body.firstIndex(of: ":") else { return .failure(invalid) }
            let hostPart = String(body[..<colon])
            let pathPart = String(body[body.index(after: colon)...])
            guard !hostPart.isEmpty,
                  !hostPart.contains("/"),
                  !pathPart.contains(":")
            else {
                return .failure(invalid)
            }
            let repoHostname = plainHostname(hostPart) ?? ""
            guard !repoHostname.isEmpty, !hostHostname.isEmpty, repoHostname == hostHostname else {
                return .failure(.usage(.repoHostMismatch(repoHost: repoHostname, host: hostHostname)))
            }
            guard let path = validatedRepoPath(pathPart, provider: provider) else {
                return .failure(invalid)
            }
            return .success(GitRepo(path: path, host: repoHostname))
        }

        if raw.contains("@") || raw.contains(":") {
            return .failure(invalid)
        }
        guard let path = validatedRepoPath(raw, provider: provider) else {
            return .failure(invalid)
        }
        return .success(GitRepo(path: path, host: nil))
    }

    /// GitHub: `repo.path` as typed. GitLab: each segment percent-encoded
    /// (letters/digits/`-._~` kept), joined with `%2F`.
    static func repoPath(_ repo: GitRepo, provider: GitProvider) -> String {
        switch provider {
        case .github:
            return repo.path
        case .gitlab:
            return repo.segments.map(encodeRepoComponent).joined(separator: "%2F")
        }
    }

    /// Credential-free display form for rejected `--repo` input, used in `.invalidRepo`.
    static func redactedRepoInput(_ raw: String) -> String {
        var text = raw
        if let cut = text.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            text = String(text[..<cut])
        }
        if text.contains("://") {
            if let components = URLComponents(string: text),
               let host = components.host,
               !host.isEmpty {
                let scheme = components.scheme ?? "https"
                let port = components.port.map { ":\($0)" } ?? ""
                text = "\(scheme)://\(host)\(port)\(components.percentEncodedPath)"
            } else if let at = text.firstIndex(of: "@") {
                text = "***" + text[at...]
            }
        } else if text.lowercased().hasPrefix("git@") {
            // Fixed git user, nothing to redact.
        } else if let at = text.firstIndex(of: "@") {
            text = "***" + text[at...]
        }
        text = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if text.count > 120 {
            text = String(text.prefix(119)) + "…"
        }
        return text
    }

    private static func isControlCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    private static func plainHostname(_ host: String?) -> String? {
        guard let host else { return nil }
        var value = host.lowercased()
        if value.hasPrefix("[") && value.hasSuffix("]") {
            value = String(value.dropFirst().dropLast())
        }
        return value.isEmpty ? nil : value
    }

    private static func validatedRepoPath(_ rawPath: String, provider: GitProvider) -> String? {
        var path = rawPath
        if path.lowercased().hasSuffix(".git") {
            path = String(path.dropLast(4))
        }
        guard !path.isEmpty else { return nil }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for segment in segments {
            guard !segment.isEmpty, segment != ".", segment != ".." else { return nil }
            for character in segment {
                if character.isWhitespace || isControlCharacter(character) {
                    return nil
                }
                if "\\:@?#%".contains(character) {
                    return nil
                }
            }
        }
        switch provider {
        case .github:
            guard segments.count == 2 else { return nil }
        case .gitlab:
            guard segments.count >= 2 else { return nil }
        }
        return segments.joined(separator: "/")
    }

    private static func encodeRepoComponent(_ segment: String) -> String {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
    }
}

/// A saved Git host. The personal access token is never a field here: it lives
/// in the Keychain under `git-<uuid>`.
struct GitHost: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var provider: GitProvider
    /// Normalized web base: no credentials, no trailing slash.
    var baseURL: String
    /// Login or username returned by `/user` after a check.
    var account: String?
    /// Display name returned by `/user`.
    var accountName: String?
    var isDemo: Bool
    var lastUsed: Date?

    init(
        id: UUID = UUID(),
        name: String = "",
        provider: GitProvider,
        baseURL: String,
        account: String? = nil,
        accountName: String? = nil,
        isDemo: Bool = false,
        lastUsed: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.baseURL = baseURL
        self.account = account
        self.accountName = accountName
        self.isDemo = isDemo
        self.lastUsed = lastUsed
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, provider, baseURL, account, accountName, isDemo, lastUsed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        provider = try container.decodeIfPresent(GitProvider.self, forKey: .provider) ?? .github
        baseURL = try container.decode(String.self, forKey: .baseURL)
        account = try container.decodeIfPresent(String.self, forKey: .account)
        accountName = try container.decodeIfPresent(String.self, forKey: .accountName)
        isDemo = try container.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
        lastUsed = try container.decodeIfPresent(Date.self, forKey: .lastUsed)
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return GitHostURL.displayHost(baseURL)
    }

    /// Entry of this host's token in the Keychain.
    var keychainAccount: String {
        "git-\(id.uuidString)"
    }

    func apiBaseURL() -> URL? {
        GitHostURL.apiBaseURL(baseURL: baseURL, provider: provider)
    }
}

/// The signed-in account returned by `GET /user`.
struct GitAccount: Equatable, Sendable {
    let id: String
    let login: String
    let name: String?

    /// Parses `GET /user` for the provider: GitHub `id` + `login` (+ `name`);
    /// GitLab `id` + `username` (+ `name`). `id` accepts JSON number or string
    /// (bool/other → nil). Login resolution: GitHub uses `login` only; GitLab
    /// uses trimmed non-empty `username`, else trimmed non-empty `login`, else
    /// nil. `name` trimmed; empty/whitespace-only → nil. `login` trimmed.
    static func parse(_ data: Data, provider: GitProvider) -> GitAccount? {
        guard let value = JSONValue.parse(data),
              let object = value.objectValue
        else {
            return nil
        }

        let id: String
        if let text = object["id"]?.stringValue {
            id = text
        } else if let rawID = object["id"], case .number = rawID, let number = rawID.intValue {
            id = String(number)
        } else {
            return nil
        }
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return nil }

        func trimmedLogin(_ key: String) -> String? {
            guard let text = object[key]?.stringValue else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        let login: String?
        switch provider {
        case .github:
            login = trimmedLogin("login")
        case .gitlab:
            login = trimmedLogin("username") ?? trimmedLogin("login")
        }
        guard let login else { return nil }

        var name: String?
        if let rawName = object["name"]?.stringValue {
            let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            name = trimmed.isEmpty ? nil : trimmed
        }
        return GitAccount(id: trimmedID, login: login, name: name)
    }
}

/// Command-line usage errors, bilingual and relocalizable.
enum GitUsageError: Equatable, Sendable {
    case empty
    case unterminatedQuote
    case unknownProgram(String)
    case unknownCommand(String)
    case unknownFlag(String)
    case missingValue(String)
    case unexpectedArgument(String)
    case missingNumber
    case missingRequired(String)
    case invalidNumber(String)
    case invalidValue(flag: String, value: String)
    case conflictingFlags(String, String)
    case reviewEventRequired
    case reviewBodyRequired(String)
    case assigneeNotMe(String)
    case invalidRepo(String)
    case repoHostMismatch(repoHost: String, host: String)

    var message: String {
        switch self {
        case .empty:
            return L("Escribe un comando. Prueba «help».", "Type a command. Try “help”.")
        case .unterminatedQuote:
            return L("Hay una comilla sin cerrar.", "There is an unterminated quote.")
        case .unknownProgram(let name):
            return L(
                "Programa desconocido: \(name). Usa gh o glab.",
                "Unknown program: \(name). Use gh or glab."
            )
        case .unknownCommand(let name):
            return L(
                "Comando desconocido: \(name). Prueba «help».",
                "Unknown command: \(name). Try “help”."
            )
        case .unknownFlag(let flag):
            return L("Opción desconocida: \(flag).", "Unknown flag: \(flag).")
        case .missingValue(let flag):
            return L("Falta el valor de \(flag).", "Missing value for \(flag).")
        case .unexpectedArgument(let argument):
            return L("Argumento inesperado: \(argument).", "Unexpected argument: \(argument).")
        case .missingNumber:
            return L(
                "Falta el número de incidencia o MR/PR.",
                "Missing the issue or PR/MR number."
            )
        case .missingRequired(let name):
            return L("Falta \(name).", "Missing \(name).")
        case .invalidNumber(let raw):
            return L(
                "Número no válido: \(raw). Usa un entero positivo.",
                "Invalid number: \(raw). Use a positive integer."
            )
        case .invalidValue(let flag, let value):
            return L(
                "Valor no válido para \(flag): \(value).",
                "Invalid value for \(flag): \(value)."
            )
        case .conflictingFlags(let first, let second):
            return L(
                "No se pueden usar \(first) y \(second) a la vez.",
                "Cannot use \(first) and \(second) together."
            )
        case .reviewEventRequired:
            return L(
                "Indica una acción de revisión: --approve, --request-changes o --comment.",
                "Choose a review action: --approve, --request-changes, or --comment."
            )
        case .reviewBodyRequired(let flag):
            return L("\(flag) necesita --body.", "\(flag) needs --body.")
        case .assigneeNotMe(let value):
            return L(
                "--assignee solo admite @me (recibido: \(value)).",
                "--assignee only accepts @me (got: \(value))."
            )
        case .invalidRepo(let raw):
            return L(
                "Repositorio no válido: \(raw). Usa owner/repo, group/sub/project o una URL del host.",
                "Invalid repository: \(raw). Use owner/repo, group/sub/project, or a URL of the host."
            )
        case .repoHostMismatch(let repoHost, let host):
            return L(
                "El repositorio es de \(repoHost), pero el host es \(host).",
                "The repository belongs to \(repoHost), but the host is \(host)."
            )
        }
    }
}

/// Errors shown for Git hosts and their checks in the app's language.
enum GitError: Error, Equatable, Sendable, LocalizedError {
    case invalidURL
    case userInfoInURL
    case unauthorized
    case rateLimited(reset: Date?)
    case notFound
    case server(Int, String)
    case unreachable
    case malformed
    case cancelled
    case usage(GitUsageError)
    case unsupportedForProvider(String)
    case providerMismatch(program: String, provider: GitProvider)
    case hostMissing
    case tokenMissing
    case accountMissing
    case unprocessable(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L(
                "La dirección no es válida. Usa http:// o https://.",
                "The address is not valid. Use http:// or https://."
            )
        case .userInfoInURL:
            return L(
                "No escribas usuario ni contraseña en la dirección; usa el campo de token.",
                "Do not put a user or password in the address; use the token field."
            )
        case .unauthorized:
            return L(
                "El servidor rechazó el token.",
                "The server rejected the token."
            )
        case .rateLimited:
            return L(
                "Se alcanzó el límite de peticiones del servidor. Inténtalo más tarde.",
                "The server's request limit was reached. Try again later."
            )
        case .notFound:
            return L(
                "El servidor no reconoce esa dirección (404).",
                "The server does not recognise that address (404)."
            )
        case .server(let code, let detail):
            if detail.isEmpty {
                return L(
                    "El servidor respondió \(code).",
                    "The server answered \(code)."
                )
            }
            return L(
                "El servidor respondió \(code). \(detail)",
                "The server answered \(code). \(detail)"
            )
        case .unreachable:
            return L(
                "No se pudo conectar con el servidor Git.",
                "Could not connect to the Git server."
            )
        case .malformed:
            return L(
                "El servidor devolvió una respuesta inesperada.",
                "The server returned an unexpected response."
            )
        case .cancelled:
            return L(
                "Se canceló la comprobación.",
                "The check was cancelled."
            )
        case .usage(let error):
            return error.message
        case .unsupportedForProvider(let feature):
            return L(
                "GitLab no permite «\(feature)» en este comando.",
                "GitLab does not support “\(feature)” in this command."
            )
        case .providerMismatch(let program, let provider):
            let expected = program == "gh" ? "GitHub" : "GitLab"
            return L(
                "«\(program)» necesita un servidor \(expected); el host elegido es \(provider.displayName).",
                "“\(program)” needs a \(expected) host; the selected host is \(provider.displayName)."
            )
        case .hostMissing:
            return L(
                "No hay ningún servidor Git guardado que coincida. Añádelo en Ajustes.",
                "There is no matching saved Git server. Add one in Settings."
            )
        case .tokenMissing:
            return L(
                "El servidor Git no tiene token guardado. Comprueba el host en Ajustes.",
                "The Git server has no saved token. Check the host in Settings."
            )
        case .accountMissing:
            return L(
                "El host no tiene usuario comprobado. Pulsa Comprobar en Ajustes primero.",
                "The host has no checked account. Press Check in Settings first."
            )
        case .unprocessable(let detail):
            if detail.isEmpty {
                return L(
                    "El servidor rechazó la petición (422).",
                    "The server rejected the request (422)."
                )
            }
            return L(
                "El servidor rechazó la petición (422). \(detail)",
                "The server rejected the request (422). \(detail)"
            )
        }
    }
}

enum GitTokenSecurity {
    /// `true` only when a token is present, the normalized base is plain http,
    /// and the host is not reached through the Tailscale VPN (its WireGuard
    /// tunnel encrypts the connection).
    static func sendsTokenUnencrypted(baseURL: String, hasToken: Bool) -> Bool {
        guard hasToken, let normalized = GitHostURL.normalize(baseURL),
              let components = URLComponents(string: normalized),
              components.scheme?.lowercased() == "http"
        else {
            return false
        }
        return !TailscaleHost.isHost(components.host ?? "")
    }
}
