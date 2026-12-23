import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

private final class StubGitTransport: GitHTTPTransport, @unchecked Sendable {
    var requests: [URLRequest] = []
    private var responses: [Result<GitHTTPResponse, Error>]
    private let defaultResponse: Result<GitHTTPResponse, Error>
    private let onSend: (() -> Void)?

    init(
        responses: [Result<GitHTTPResponse, Error>] = [],
        defaultResponse: Result<GitHTTPResponse, Error> = .failure(URLError(.cannotConnectToHost)),
        onSend: (() -> Void)? = nil
    ) {
        self.responses = responses
        self.defaultResponse = defaultResponse
        self.onSend = onSend
    }

    func send(_ request: URLRequest) async throws -> GitHTTPResponse {
        requests.append(request)
        onSend?()
        let result = responses.isEmpty ? defaultResponse : responses.removeFirst()
        return try result.get()
    }
}

private struct StubError: Error {}

final class GitAPIClientTests: XCTestCase {
    private func success(
        _ status: Int,
        _ body: String = "",
        headers: [String: String] = [:]
    ) -> Result<GitHTTPResponse, Error> {
        .success(GitHTTPResponse(status: status, headers: headers, body: Data(body.utf8)))
    }

    private func client(
        provider: GitProvider = .github,
        baseURL: String = "github.com",
        token: String = "tok",
        stub: StubGitTransport
    ) -> GitAPIClient {
        GitAPIClient(
            host: GitHost(provider: provider, baseURL: baseURL),
            token: token,
            transport: stub
        )
    }

    func testGitHubCheckRequestsUserWithProviderHeaders() async throws {
        let stub = StubGitTransport(responses: [
            success(200, #"{"id":42,"login":"ana","name":"Ana"}"#)
        ])
        let result = await client(token: "ghp_secret", stub: stub).check()
        guard case .success(let account) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(account.id, "42")
        XCTAssertEqual(account.login, "ana")
        XCTAssertEqual(account.name, "Ana")

        XCTAssertEqual(stub.requests.count, 1)
        let request = try XCTUnwrap(stub.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/user")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.timeoutInterval, 20, accuracy: 0.001)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ghp_secret")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-GitHub-Api-Version"), "2022-11-28")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "QuackCode")
        XCTAssertNil(request.value(forHTTPHeaderField: "PRIVATE-TOKEN"))
        XCTAssertNil(request.httpBody)
        XCTAssertFalse(request.url?.absoluteString.contains("ghp_secret") ?? false, "El token no debe viajar en la URL")
    }

    func testGitLabCheckRequestsUserWithProviderHeaders() async throws {
        let stub = StubGitTransport(responses: [
            success(200, #"{"id":7,"username":"bea","name":null}"#)
        ])
        let result = await client(
            provider: .gitlab,
            baseURL: "https://gitlab.example.com/gitlab",
            token: "glpat_secret",
            stub: stub
        ).check()
        guard case .success(let account) = result else {
            return XCTFail("Se esperaba éxito, llegó \(result)")
        }
        XCTAssertEqual(account.id, "7")
        XCTAssertEqual(account.login, "bea")
        XCTAssertNil(account.name)

        let request = try XCTUnwrap(stub.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://gitlab.example.com/gitlab/api/v4/user")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.timeoutInterval, 20, accuracy: 0.001)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "PRIVATE-TOKEN"), "glpat_secret")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertFalse(request.url?.absoluteString.contains("glpat_secret") ?? false)
    }

    func testSelfHostedAndHTTPURLs() async {
        let gheStub = StubGitTransport(responses: [success(200, #"{"id":1,"login":"ana"}"#)])
        _ = await client(
            provider: .github,
            baseURL: "http://ghe.local:8080",
            token: "t",
            stub: gheStub
        ).check()
        XCTAssertEqual(gheStub.requests.first?.url?.absoluteString, "http://ghe.local:8080/api/v3/user")

        let gitlabStub = StubGitTransport(responses: [success(200, #"{"id":2,"username":"bea"}"#)])
        _ = await client(
            provider: .gitlab,
            baseURL: "http://gitlab.local:8081/sub",
            token: "t",
            stub: gitlabStub
        ).check()
        XCTAssertEqual(gitlabStub.requests.first?.url?.absoluteString, "http://gitlab.local:8081/sub/api/v4/user")

        let ipv6Stub = StubGitTransport(responses: [success(200, #"{"id":3,"username":"ce"}"#)])
        _ = await client(
            provider: .gitlab,
            baseURL: "http://[::1]:8080",
            token: "t",
            stub: ipv6Stub
        ).check()
        XCTAssertEqual(ipv6Stub.requests.first?.url?.absoluteString, "http://[::1]:8080/api/v4/user")
    }

    func testAccountParsingHandlesIDsNamesAndFallbacks() {
        func parse(_ json: String, _ provider: GitProvider = .github) -> GitAccount? {
            GitAccount.parse(Data(json.utf8), provider: provider)
        }

        let numeric = parse(#"{"id":42,"login":" ana ","name":"  Ana  "}"#)
        XCTAssertEqual(numeric?.id, "42")
        XCTAssertEqual(numeric?.login, "ana")
        XCTAssertEqual(numeric?.name, "Ana")

        XCTAssertEqual(parse(#"{"id":"42","login":"ana"}"#)?.id, "42")
        XCTAssertNil(parse(#"{"id":true,"login":"ana"}"#))
        XCTAssertNil(parse(#"{"login":"ana"}"#))
        let whitespaceName = parse(#"{"id":42,"login":"ana","name":"   "}"#)
        XCTAssertEqual(whitespaceName?.login, "ana")
        XCTAssertNil(whitespaceName?.name)
        XCTAssertNil(parse(#"{"id":42,"username":"bea"}"#), "GitHub solo usa login")
        XCTAssertNil(parse(#"{"id":42,"login":""}"#))
        XCTAssertNil(parse(#"{"id":42}"#))

        let gitlab = parse(#"{"id":7,"username":"bea","name":null}"#, .gitlab)
        XCTAssertEqual(gitlab?.id, "7")
        XCTAssertEqual(gitlab?.login, "bea")
        XCTAssertNil(gitlab?.name)
        XCTAssertEqual(parse(#"{"id":7,"username":"bea","login":"other"}"#, .gitlab)?.login, "bea")
        XCTAssertEqual(parse(#"{"id":7,"login":"fallback"}"#, .gitlab)?.login, "fallback")
        XCTAssertEqual(parse(#"{"id":7,"username":"  ","login":"fallback"}"#, .gitlab)?.login, "fallback")
        XCTAssertNil(parse(#"{"id":7,"username":"  ","login":"  "}"#, .gitlab))

        XCTAssertNil(parse("[]"))
        XCTAssertNil(parse("not json"))
        XCTAssertNil(parse("null"))
    }

    func testErrorMapping() async {
        let cases: [(Result<GitHTTPResponse, Error>, GitError)] = [
            (success(401, "{}"), .unauthorized),
            (success(403, "{}"), .unauthorized),
            (success(403, "{}", headers: ["RateLimit-Remaining": "0"]), .rateLimited(reset: nil)),
            (
                success(403, "{}", headers: ["ratelimit-remaining": "0", "ratelimit-reset": "1700000500"]),
                .rateLimited(reset: Date(timeIntervalSince1970: 1_700_000_500))
            ),
            (
                success(403, "{}", headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1700000000"]),
                .rateLimited(reset: Date(timeIntervalSince1970: 1_700_000_000))
            ),
            (
                success(429, "{}", headers: ["RateLimit-Reset": "1700000100"]),
                .rateLimited(reset: Date(timeIntervalSince1970: 1_700_000_100))
            ),
            (success(429, "{}"), .rateLimited(reset: nil)),
            (success(404, "{}"), .notFound),
            (success(500, ""), .server(500, "")),
            (success(422, #"{"message":"Validation failed"}"#), .server(422, "Validation failed"))
        ]

        for (response, expected) in cases {
            let stub = StubGitTransport(responses: [response])
            let result = await client(
                provider: .gitlab,
                baseURL: "https://gitlab.example.com",
                token: "tok",
                stub: stub
            ).check()
            XCTAssertEqual(result, .failure(expected), "Para \(expected)")
        }
    }

    func testErrorBodyTruncatedAndTokenRedacted() async throws {
        let token = "ghp_secret_token"
        let longMessage = String(repeating: "a", count: 150)
            + token
            + String(repeating: "b", count: 150)
        let body = #"{"message":"\#(longMessage)"}"#
        let stub = StubGitTransport(responses: [success(500, body)])
        let result = await client(token: token, stub: stub).check()
        guard case .failure(.server(500, let detail)) = result else {
            return XCTFail("Se esperaba .server(500, detail), llegó \(result)")
        }
        XCTAssertLessThanOrEqual(detail.count, 200)
        XCTAssertFalse(detail.contains(token))
        XCTAssertTrue(detail.contains("***"))
        let description = try XCTUnwrap(GitError.server(500, detail).errorDescription)
        XCTAssertFalse(description.contains(token))

        withLanguage(.spanish) {
            XCTAssertEqual(GitError.server(500, "").errorDescription, "El servidor respondió 500.")
        }
        withLanguage(.english) {
            XCTAssertEqual(GitError.server(500, "").errorDescription, "The server answered 500.")
        }

        let rawStub = StubGitTransport(responses: [success(500, String(repeating: "x", count: 300))])
        let rawResult = await client(token: token, stub: rawStub).check()
        guard case .failure(.server(500, let rawDetail)) = rawResult else {
            return XCTFail("Se esperaba .server(500, detail)")
        }
        XCTAssertEqual(rawDetail.count, 200)
        XCTAssertTrue(rawDetail.hasSuffix("…"))
    }

    func testDetailSanitizerBranches() {
        func detail(_ text: String, token: String = "") -> String {
            GitAPIClient.detail(from: Data(text.utf8), token: token)
        }

        XCTAssertEqual(detail(#"{"message":"Validation failed"}"#), "Validation failed")
        XCTAssertEqual(detail(#"{"message":"m","error":"e"}"#), "m")
        XCTAssertEqual(detail(#"{"error":"bad_credentials"}"#), "bad_credentials")
        XCTAssertEqual(detail(#"{"message":{"x":1}}"#), #"{"message":{"x":1}}"#)
        XCTAssertEqual(detail("plain failure"), "plain failure")
        XCTAssertEqual(detail("  line1\n\t line2  \r\n line3  "), "line1 line2 line3")
        XCTAssertEqual(detail(""), "")
        XCTAssertEqual(detail("   \n\t "), "")

        let exactly200 = String(repeating: "a", count: 200)
        XCTAssertEqual(detail(exactly200), exactly200)
        XCTAssertEqual(detail(exactly200).count, 200)

        let over = String(repeating: "a", count: 201)
        let truncated = detail(over)
        XCTAssertEqual(truncated.count, 200)
        XCTAssertTrue(truncated.hasSuffix("…"))
        XCTAssertEqual(truncated, String(repeating: "a", count: 199) + "…")

        XCTAssertEqual(detail("x SECRET y SECRET z", token: "SECRET"), "x *** y *** z")
        XCTAssertEqual(
            detail(#"{"message":"token SECRET inside"}"#, token: "SECRET"),
            "token *** inside"
        )
        let longWithToken = detail(
            String(repeating: "z", count: 60) + "SECRET" + String(repeating: "y", count: 200),
            token: "SECRET"
        )
        XCTAssertLessThanOrEqual(longWithToken.count, 200)
        XCTAssertFalse(longWithToken.contains("SECRET"))
        XCTAssertTrue(longWithToken.contains("***"))
        XCTAssertEqual(detail("x SECRET y", token: ""), "x SECRET y")
    }

    func testMalformedResponses() async {
        for body in ["not json", "{}", #"{"login":"ana"}"#, #"{"id":42}"#] {
            let stub = StubGitTransport(responses: [success(200, body)])
            let result = await client(stub: stub).check()
            XCTAssertEqual(result, .failure(.malformed), "Para \(body)")
        }
    }

    func testTransportErrorsAndPostSendCancellation() async {
        let unreachable = StubGitTransport(defaultResponse: .failure(URLError(.cannotConnectToHost)))
        let unreachableResult = await client(stub: unreachable).check()
        XCTAssertEqual(unreachableResult, .failure(.unreachable))

        let cancellation = StubGitTransport(defaultResponse: .failure(CancellationError()))
        let cancellationResult = await client(stub: cancellation).check()
        XCTAssertEqual(cancellationResult, .failure(.cancelled))

        let urlCancellation = StubGitTransport(defaultResponse: .failure(URLError(.cancelled)))
        let urlCancellationResult = await client(stub: urlCancellation).check()
        XCTAssertEqual(urlCancellationResult, .failure(.cancelled))

        let generic = StubGitTransport(defaultResponse: .failure(StubError()))
        let genericResult = await client(stub: generic).check()
        XCTAssertEqual(genericResult, .failure(.unreachable))

        let cancellingStub = StubGitTransport(
            responses: [success(200, #"{"id":1,"login":"ana"}"#)],
            onSend: { withUnsafeCurrentTask { $0?.cancel() } }
        )
        let api = client(stub: cancellingStub)
        let task = Task { await api.check() }
        let cancelled = await task.value
        XCTAssertEqual(cancelled, .failure(.cancelled))
    }

    func testInvalidHostFailsWithoutRequest() async {
        let stub = StubGitTransport()
        let host = GitHost(provider: .github, baseURL: "ftp://x")
        let result = await GitAPIClient(host: host, token: "tok", transport: stub).check()
        XCTAssertEqual(result, .failure(.invalidURL))
        XCTAssertTrue(stub.requests.isEmpty)
    }
}
