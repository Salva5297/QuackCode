import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Raw HTTP response used by the Git provider client.
struct GitHTTPResponse: Sendable, Equatable {
    var status: Int
    var headers: [String: String]
    var body: Data

    /// Case-insensitive header lookup.
    func header(_ name: String) -> String? {
        if let exact = headers[name] { return exact }
        let lower = name.lowercased()
        return headers.first { $0.key.lowercased() == lower }?.value
    }
}

protocol GitHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> GitHTTPResponse
}

/// Live transport for GitHub/GitLab. The token only travels in the request
/// headers; the conditional FoundationNetworking import keeps the package
/// building on Linux.
struct URLSessionGitHTTPTransport: GitHTTPTransport {
    init() {}

    func send(_ request: URLRequest) async throws -> GitHTTPResponse {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let name = key as? String {
                headers[name] = "\(value)"
            }
        }
        return GitHTTPResponse(status: http.statusCode, headers: headers, body: data)
    }
}

/// Pure API client for a saved Git host. The token is kept in the request
/// header only, never in URLs, logs or error text.
struct GitAPIClient: Sendable {
    static let timeout: TimeInterval = 20

    let host: GitHost
    let token: String
    let transport: any GitHTTPTransport

    init(
        host: GitHost,
        token: String,
        transport: any GitHTTPTransport = URLSessionGitHTTPTransport()
    ) {
        self.host = host
        self.token = token
        self.transport = transport
    }

    func check() async -> Result<GitAccount, GitError> {
        guard let base = host.apiBaseURL(),
              let url = URL(string: base.absoluteString + "/user")
        else {
            return .failure(.invalidURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = Self.timeout
        switch host.provider {
        case .github:
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            request.setValue("QuackCode", forHTTPHeaderField: "User-Agent")
        case .gitlab:
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
        }

        do {
            let response = try await transport.send(request)
            if Task.isCancelled { return .failure(.cancelled) }
            switch response.status {
            case 200..<300:
                guard let account = GitAccount.parse(response.body, provider: host.provider) else {
                    return .failure(.malformed)
                }
                return .success(account)
            case 401:
                return .failure(.unauthorized)
            case 403:
                if Self.isRateLimited(response) {
                    return .failure(.rateLimited(reset: Self.rateLimitReset(response)))
                }
                return .failure(.unauthorized)
            case 429:
                return .failure(.rateLimited(reset: Self.rateLimitReset(response)))
            case 404:
                return .failure(.notFound)
            default:
                return .failure(.server(response.status, Self.detail(from: response.body, token: token)))
            }
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let error as URLError where error.code == .cancelled {
            return .failure(.cancelled)
        } catch {
            return .failure(.unreachable)
        }
    }

    /// Sanitized, whitespace-collapsed and truncated (≤ 200 characters) HTTP
    /// body excerpt for `.server` errors. The token is redacted before truncation.
    static func detail(from body: Data, token: String) -> String {
        let raw = String(decoding: body, as: UTF8.self)
        let text: String
        if let value = JSONValue.parse(body) {
            if let message = value["message"]?.stringValue {
                text = message
            } else if let error = value["error"]?.stringValue {
                text = error
            } else {
                text = raw
            }
        } else {
            text = raw
        }

        var sanitized = text
        if !token.isEmpty {
            sanitized = sanitized.replacingOccurrences(of: token, with: "***")
        }
        sanitized = sanitized.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if sanitized.count > 200 {
            sanitized = String(sanitized.prefix(199)) + "…"
        }
        return sanitized
    }

    private static func isRateLimited(_ response: GitHTTPResponse) -> Bool {
        let remaining = response.header("X-RateLimit-Remaining")
            ?? response.header("RateLimit-Remaining")
        return remaining?.trimmingCharacters(in: .whitespacesAndNewlines) == "0"
    }

    private static func rateLimitReset(_ response: GitHTTPResponse) -> Date? {
        let raw = response.header("X-RateLimit-Reset")
            ?? response.header("RateLimit-Reset")
        guard let raw,
              let seconds = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            return nil
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }
}
