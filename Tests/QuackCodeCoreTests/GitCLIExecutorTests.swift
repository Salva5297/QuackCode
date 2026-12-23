import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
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

final class GitCLIExecutorTests: XCTestCase {
    private let token = "s3cr3t"

    private func withLanguageAsync(_ language: AppLanguage, _ body: () async -> Void) async {
        let original = AppLanguage.current
        AppLanguage.current = language
        defer { AppLanguage.current = original }
        await body()
    }

    private func ghHost(account: String? = "ana") -> GitHost {
        GitHost(name: "Work", provider: .github, baseURL: "https://github.com", account: account)
    }

    private func glHost(account: String? = "bea") -> GitHost {
        GitHost(name: "GitLab", provider: .gitlab, baseURL: "https://gitlab.example.com/gitlab", account: account)
    }

    private func success(
        _ status: Int,
        _ body: String = "",
        headers: [String: String] = [:]
    ) -> Result<GitHTTPResponse, Error> {
        .success(GitHTTPResponse(status: status, headers: headers, body: Data(body.utf8)))
    }

    private func run(
        _ line: String,
        hosts: [GitHost],
        activeHostID: UUID? = nil,
        stub: StubGitTransport,
        token: String? = nil,
        tokenCalls: UnsafeMutablePointer<Int>? = nil
    ) async -> GitCLIResult {
        let executor = GitCLIExecutor(transport: stub)
        let value = token ?? self.token
        return await executor.execute(
            line: line,
            hosts: hosts,
            activeHostID: activeHostID,
            tokenProvider: { _ in
                tokenCalls?.pointee += 1
                return value
            }
        )
    }

    private func text(_ result: GitCLIResult) -> String {
        result.lines.map(\.text).joined(separator: "\n")
    }

    private func githubIssue(
        _ number: Int,
        title: String = "Bug",
        state: String = "open",
        assignees: [String] = ["ana"],
        repo: String = "owner/repo",
        htmlURL: String? = nil,
        pullRequest: Bool = false
    ) -> String {
        let assigneeJSON = join(assignees.map { "{\"login\":\"\($0)\"}" })
        let urlPart = htmlURL.map { "\"html_url\":\"\($0)\"," } ?? ""
        let prPart = pullRequest ? "\"pull_request\":{\"url\":\"https://api.github.com/x\"}," : ""
        return "{\"number\":\(number),\"title\":\"\(title)\",\"state\":\"\(state)\",\"body\":\"Body\",\"user\":{\"login\":\"ana\"},\"assignees\":[\(assigneeJSON)],\"labels\":[],\"repository_url\":\"https://api.github.com/repos/\(repo)\",\(urlPart)\(prPart)\"updated_at\":\"2026-12-20T10:00:00Z\"}"
    }

    private func gitlabIssue(
        _ iid: Int,
        title: String = "Bug",
        state: String = "opened",
        assignees: [String] = ["bea"],
        repo: String = "group/app",
        webURL: String? = nil
    ) -> String {
        let assigneeJSON = join(assignees.map { "{\"username\":\"\($0)\"}" })
        let urlPart = webURL.map { "\"web_url\":\"\($0)\"," } ?? ""
        return "{\"id\":\(iid),\"iid\":\(iid),\"title\":\"\(title)\",\"state\":\"\(state)\",\"description\":\"Body\",\"author\":{\"username\":\"bea\"},\"assignees\":[\(assigneeJSON)],\"labels\":[\"bug\"],\"references\":{\"full\":\"\(repo)#\(iid)\"},\(urlPart)\"updated_at\":\"2026-12-20T10:00:00Z\"}"
    }

    private func githubPR(
        _ number: Int,
        title: String = "PR",
        state: String = "open",
        htmlURL: String? = nil,
        merged: Bool = false
    ) -> String {
        let urlPart = htmlURL.map { "\"html_url\":\"\($0)\"," } ?? ""
        let mergedAt = merged ? "\"merged_at\":\"2026-12-20T10:00:00Z\"" : "\"merged_at\":null"
        return "{\"number\":\(number),\"title\":\"\(title)\",\"state\":\"\(state)\",\"body\":\"PR body\",\"user\":{\"login\":\"ana\"},\"assignees\":[],\"head\":{\"ref\":\"feat\"},\"base\":{\"ref\":\"main\",\"repo\":{\"full_name\":\"owner/repo\"}},\"draft\":false,\"merged\":\(merged ? "true" : "false"),\(mergedAt),\(urlPart)\"updated_at\":\"2026-12-20T10:00:00Z\"}"
    }

    private func gitlabMR(
        _ iid: Int,
        title: String = "MR",
        state: String = "opened",
        webURL: String? = nil,
        merged: Bool = false
    ) -> String {
        let urlPart = webURL.map { "\"web_url\":\"\($0)\"," } ?? ""
        let mergedAt = merged ? "\"merged_at\":\"2026-12-20T10:00:00Z\"" : "\"merged_at\":null"
        return "{\"id\":\(iid),\"iid\":\(iid),\"title\":\"\(title)\",\"state\":\"\(state)\",\"description\":\"MR body\",\"author\":{\"username\":\"bea\"},\"assignees\":[],\"source_branch\":\"feat\",\"target_branch\":\"main\",\"references\":{\"full\":\"group/app!\(iid)\"},\"draft\":false,\(mergedAt),\(urlPart)\"updated_at\":\"2026-12-20T10:00:00Z\"}"
    }

    private func join(_ items: [String]) -> String {
        items.joined(separator: ",")
    }

    // MARK: - 1. GitHub flows

    func testAuthAndIssueFlowsGitHub() async throws {
        let host = ghHost()

        // auth status
        let authStub = StubGitTransport(responses: [success(200, #"{"id":42,"login":"ana","name":"Ana"}"#)])
        let auth = await run("gh auth status", hosts: [host], stub: authStub)
        XCTAssertFalse(auth.isError)
        XCTAssertEqual(auth.host, host)
        XCTAssertEqual(
            auth.lines,
            GitOutputFormatter.authStatus(
                host: host,
                account: GitAccount(id: "42", login: "ana", name: "Ana")
            )
        )
        let authRequest = try XCTUnwrap(authStub.requests.first)
        XCTAssertEqual(authRequest.url?.absoluteString, "https://api.github.com/user")
        XCTAssertEqual(authRequest.httpMethod, "GET")
        XCTAssertEqual(authRequest.value(forHTTPHeaderField: "Authorization"), "Bearer s3cr3t")
        XCTAssertEqual(authRequest.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertEqual(authRequest.value(forHTTPHeaderField: "X-GitHub-Api-Version"), "2022-11-28")
        XCTAssertEqual(authRequest.value(forHTTPHeaderField: "User-Agent"), "QuackCode")
        XCTAssertNil(authRequest.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertNil(authRequest.httpBody)

        // issue list
        let listStub = StubGitTransport(responses: [
            success(200, "[\(githubIssue(1))]")
        ])
        let list = await run("gh issue list --repo owner/repo", hosts: [host], stub: listStub)
        XCTAssertFalse(list.isError)
        XCTAssertEqual(text(list), "#1  open  Bug  owner/repo  @ana")
        XCTAssertFalse(text(list).contains(token))
        let listRequest = try XCTUnwrap(listStub.requests.first)
        XCTAssertEqual(
            listRequest.url?.absoluteString,
            "https://api.github.com/repos/owner/repo/issues?state=open&assignee=ana&per_page=20"
        )
        XCTAssertEqual(listRequest.httpMethod, "GET")

        // issue view
        let viewStub = StubGitTransport(responses: [
            success(200, githubIssue(12, title: "Fix login", htmlURL: "https://github.com/owner/repo/issues/12")),
            success(200, #"[{"id":1,"body":"Hola","user":{"login":"ana"},"created_at":"2026-12-20T12:00:00Z"}]"#)
        ])
        let view = await run("gh issue view 12 --repo owner/repo", hosts: [host], stub: viewStub)
        XCTAssertFalse(view.isError)
        XCTAssertEqual(viewStub.requests.count, 2)
        XCTAssertEqual(viewStub.requests[0].url?.absoluteString, "https://api.github.com/repos/owner/repo/issues/12")
        XCTAssertEqual(
            viewStub.requests[1].url?.absoluteString,
            "https://api.github.com/repos/owner/repo/issues/12/comments?per_page=50"
        )
        XCTAssertTrue(text(view).contains("#12 Fix login"))
        XCTAssertTrue(text(view).contains("Hola"))
        XCTAssertTrue(view.lines.contains { $0.style == .heading && $0.text.contains("(1)") })

        // issue create (response without html_url -> constructed URL)
        let createStub = StubGitTransport(responses: [
            success(201, githubIssue(5, title: "Nueva"))
        ])
        let created = await run(
            "gh issue create --repo owner/repo --title Nueva --body Texto --label bug --assignee @me",
            hosts: [host],
            stub: createStub
        )
        XCTAssertFalse(created.isError)
        XCTAssertTrue(text(created).contains("#5"))
        XCTAssertTrue(text(created).contains("https://github.com/owner/repo/issues/5"))
        let createRequest = try XCTUnwrap(createStub.requests.first)
        XCTAssertEqual(createRequest.httpMethod, "POST")
        XCTAssertEqual(createRequest.url?.absoluteString, "https://api.github.com/repos/owner/repo/issues")
        XCTAssertEqual(createRequest.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let createBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(createRequest.httpBody)))
        XCTAssertEqual(createBody["title"]?.stringValue, "Nueva")
        XCTAssertEqual(createBody["body"]?.stringValue, "Texto")
        XCTAssertEqual(createBody["labels"]?.arrayValue, [.string("bug")])
        XCTAssertEqual(createBody["assignees"]?.arrayValue, [.string("ana")])

        // comment
        let commentStub = StubGitTransport(responses: [success(201, "{}")])
        let comment = await run("gh issue comment 12 --repo owner/repo --body Hola", hosts: [host], stub: commentStub)
        XCTAssertFalse(comment.isError)
        XCTAssertEqual(
            text(comment),
            GitOutputFormatter.commented(number: 12, url: "https://github.com/owner/repo/issues/12").first?.text
        )
        XCTAssertEqual(commentStub.requests.first?.httpMethod, "POST")
        XCTAssertEqual(
            commentStub.requests.first?.url?.absoluteString,
            "https://api.github.com/repos/owner/repo/issues/12/comments"
        )

        // close
        let closeStub = StubGitTransport(responses: [success(200, "{}")])
        let closed = await run("gh issue close 12 --repo owner/repo", hosts: [host], stub: closeStub)
        XCTAssertFalse(closed.isError)
        XCTAssertEqual(
            text(closed),
            GitOutputFormatter.stateChanged(
                number: 12,
                url: "https://github.com/owner/repo/issues/12",
                change: .close
            ).first?.text
        )
        XCTAssertEqual(closeStub.requests.first?.httpMethod, "PATCH")
        let closeBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(closeStub.requests.first?.httpBody)))
        XCTAssertEqual(closeBody["state"]?.stringValue, "closed")

        // reopen
        let reopenStub = StubGitTransport(responses: [success(200, "{}")])
        let reopened = await run("gh issue reopen 12 --repo owner/repo", hosts: [host], stub: reopenStub)
        XCTAssertFalse(reopened.isError)
        XCTAssertEqual(reopened.lines.first?.style, .success)
        XCTAssertTrue(text(reopened).contains("https://github.com/owner/repo/issues/12"))
        let reopenBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(reopenStub.requests.first?.httpBody)))
        XCTAssertEqual(reopenBody["state"]?.stringValue, "open")
    }

    // MARK: - 2. GitLab flows and @me

    func testIssueFlowsGitLab() async throws {
        let host = glHost()

        let listStub = StubGitTransport(responses: [
            success(200, "[\(gitlabIssue(1))]")
        ])
        let list = await run("glab issue list --repo group/app", hosts: [host], stub: listStub)
        XCTAssertFalse(list.isError)
        XCTAssertEqual(list.lines.map(\.text), ["#1  open  Bug  group/app  @bea"])
        let listRequest = try XCTUnwrap(listStub.requests.first)
        XCTAssertEqual(
            listRequest.url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=20"
        )
        XCTAssertEqual(listRequest.value(forHTTPHeaderField: "PRIVATE-TOKEN"), "s3cr3t")
        XCTAssertEqual(listRequest.value(forHTTPHeaderField: "Accept"), "application/json")

        // view
        let viewStub = StubGitTransport(responses: [
            success(200, gitlabIssue(1, webURL: "https://gitlab.example.com/gitlab/group/app/-/issues/1")),
            success(200, #"[{"id":1,"body":"Hola","author":{"username":"ana"},"created_at":"2026-12-20T12:00:00Z"}]"#)
        ])
        let view = await run("glab issue view 1 --repo group/app", hosts: [host], stub: viewStub)
        XCTAssertFalse(view.isError)
        XCTAssertEqual(viewStub.requests[0].url?.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/1")
        XCTAssertEqual(viewStub.requests[1].url?.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/1/notes?per_page=50")
        XCTAssertTrue(text(view).contains("Hola"))

        // create without web_url -> constructed URL
        let createStub = StubGitTransport(responses: [success(201, gitlabIssue(5, title: "Nueva"))])
        let created = await run(
            "glab issue create --repo group/app --title Nueva --body Texto --label bug",
            hosts: [host],
            stub: createStub
        )
        XCTAssertFalse(created.isError)
        XCTAssertTrue(text(created).contains("#5"))
        XCTAssertTrue(text(created).contains("https://gitlab.example.com/gitlab/group/app/-/issues/5"))
        let createdRequest = try XCTUnwrap(createStub.requests.first)
        XCTAssertEqual(createdRequest.url?.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues")
        let createdBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(createdRequest.httpBody)))
        XCTAssertEqual(createdBody["description"]?.stringValue, "Texto")
        XCTAssertEqual(createdBody["labels"]?.stringValue, "bug")

        // GitLab @me: /user then assignee_ids
        let selfStub = StubGitTransport(responses: [
            success(200, #"{"id":7,"username":"bea","name":"Bea"}"#),
            success(201, gitlabIssue(5, title: "Bug"))
        ])
        let selfCreated = await run(
            "glab issue create --repo group/app --title Bug --assignee @me",
            hosts: [host],
            stub: selfStub
        )
        XCTAssertFalse(selfCreated.isError)
        XCTAssertTrue(text(selfCreated).contains("#5"))
        XCTAssertEqual(selfStub.requests.count, 2)
        let userRequest = selfStub.requests[0]
        XCTAssertEqual(userRequest.httpMethod, "GET")
        XCTAssertEqual(userRequest.url?.absoluteString, "https://gitlab.example.com/gitlab/api/v4/user")
        XCTAssertEqual(userRequest.value(forHTTPHeaderField: "PRIVATE-TOKEN"), "s3cr3t")
        XCTAssertNil(userRequest.httpBody)
        let primaryRequest = selfStub.requests[1]
        XCTAssertEqual(primaryRequest.httpMethod, "POST")
        XCTAssertEqual(
            primaryRequest.url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues"
        )
        let primaryBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(primaryRequest.httpBody)))
        XCTAssertEqual(primaryBody["assignee_ids"]?.arrayValue, [.number(7)])
        XCTAssertNil(primaryBody["assignee_username"])
        let rawPrimary = String(decoding: try XCTUnwrap(primaryRequest.httpBody), as: UTF8.self)
        XCTAssertFalse(rawPrimary.contains("assignee_username"))

        // /user 401 -> only one request, no primary
        let userFailStub = StubGitTransport(responses: [success(401, "{}")])
        let userFail = await run(
            "glab issue create --repo group/app --title Bug --assignee @me",
            hosts: [host],
            stub: userFailStub
        )
        XCTAssertTrue(userFail.isError)
        XCTAssertEqual(userFailStub.requests.count, 1)
        XCTAssertEqual(userFail.lines, GitOutputFormatter.error(.unauthorized))

        // /user malformed id -> malformed, no primary request
        for bad in [#"{"id":"abc","username":"bea"}"#, #"{"id":0,"username":"bea"}"#] {
            let badStub = StubGitTransport(responses: [success(200, bad)])
            let result = await run(
                "glab issue create --repo group/app --title Bug --assignee @me",
                hosts: [host],
                stub: badStub
            )
            XCTAssertTrue(result.isError)
            XCTAssertEqual(badStub.requests.count, 1)
            XCTAssertEqual(result.lines, GitOutputFormatter.error(.malformed))
        }

        // GitHub @me uses host.account with a single POST and no /user
        let gh = ghHost()
        let ghStub = StubGitTransport(responses: [success(201, githubIssue(5, title: "Bug"))])
        let ghCreated = await run(
            "gh issue create --repo owner/repo --title Bug --assignee @me",
            hosts: [gh],
            stub: ghStub
        )
        XCTAssertFalse(ghCreated.isError)
        XCTAssertEqual(ghStub.requests.count, 1)
        XCTAssertEqual(ghStub.requests[0].url?.absoluteString, "https://api.github.com/repos/owner/repo/issues")
        let ghBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(ghStub.requests[0].httpBody)))
        XCTAssertEqual(ghBody["assignees"]?.arrayValue, [.string("ana")])

        // comment, close, reopen
        let commentStub = StubGitTransport(responses: [success(201, "{}")])
        let comment = await run("glab issue comment 12 --repo group/app --body Hola", hosts: [host], stub: commentStub)
        XCTAssertFalse(comment.isError)
        XCTAssertEqual(
            commentStub.requests.first?.url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/12/notes"
        )
        XCTAssertTrue(text(comment).contains("https://gitlab.example.com/gitlab/group/app/-/issues/12"))

        let closeStub = StubGitTransport(responses: [success(200, "{}")])
        let closed = await run("glab issue close 12 --repo group/app", hosts: [host], stub: closeStub)
        XCTAssertFalse(closed.isError)
        XCTAssertEqual(closeStub.requests.first?.httpMethod, "PUT")
        let closeBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(closeStub.requests.first?.httpBody)))
        XCTAssertEqual(closeBody["state_event"]?.stringValue, "close")

        let reopenStub = StubGitTransport(responses: [success(200, "{}")])
        _ = await run("glab issue reopen 12 --repo group/app", hosts: [host], stub: reopenStub)
        let reopenBody = try XCTUnwrap(JSONValue.parse(try XCTUnwrap(reopenStub.requests.first?.httpBody)))
        XCTAssertEqual(reopenBody["state_event"]?.stringValue, "reopen")

        // MR merge squash
        let mergeStub = StubGitTransport(responses: [success(200, "{}")])
        let merged = await run("glab mr merge 7 --repo group/app --method squash", hosts: [host], stub: mergeStub)
        XCTAssertFalse(merged.isError)
        XCTAssertEqual(
            mergeStub.requests.first?.url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/merge"
        )
        XCTAssertTrue(text(merged).contains("https://gitlab.example.com/gitlab/group/app/-/merge_requests/7"))

        // review approve + note
        let reviewStub = StubGitTransport(responses: [success(200, #"{"approved":true}"#), success(201, "{}")])
        let reviewed = await run(
            "glab mr review 7 --repo group/app --approve --body LGTM",
            hosts: [host],
            stub: reviewStub
        )
        XCTAssertFalse(reviewed.isError)
        XCTAssertEqual(reviewStub.requests.count, 2)
        XCTAssertEqual(
            reviewStub.requests[0].url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/approve"
        )
        XCTAssertEqual(
            reviewStub.requests[1].url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/notes"
        )
        XCTAssertEqual(
            reviewed.lines,
            GitOutputFormatter.reviewed(
                number: 7,
                url: "https://gitlab.example.com/gitlab/group/app/-/merge_requests/7",
                event: .approve
            )
        )

        // request-changes and rebase are unsupported with no requests
        let unsupportedStub = StubGitTransport()
        let requestChanges = await run(
            "glab mr review 7 --repo group/app --request-changes --body Fix",
            hosts: [host],
            stub: unsupportedStub
        )
        XCTAssertTrue(requestChanges.isError)
        XCTAssertTrue(text(requestChanges).contains("request-changes"))
        XCTAssertTrue(unsupportedStub.requests.isEmpty)
        let rebase = await run(
            "glab mr merge 7 --repo group/app --method rebase",
            hosts: [host],
            stub: unsupportedStub
        )
        XCTAssertTrue(rebase.isError)
        XCTAssertTrue(text(rebase).contains("rebase"))
        XCTAssertTrue(unsupportedStub.requests.isEmpty)
    }

    // MARK: - 3. GitHub Link pagination and security

    func testListPaginationGitHubLinkHeader() async throws {
        let host = ghHost()

        // limit 3: page1 Link next + PR filtered, page2 fills to 3 rows
        let page1 = "[\(githubIssue(1)),\(githubIssue(9, pullRequest: true)),\(githubIssue(2))]"
        let page2 = "[\(githubIssue(3)),\(githubIssue(4))]"
        let pagedStub = StubGitTransport(responses: [
            success(
                200,
                page1,
                headers: ["Link": "<https://api.github.com/repos/owner/repo/issues?page=2&per_page=3>; rel=\"next\""]
            ),
            success(200, page2)
        ])
        let paged = await run("gh issue list --repo owner/repo --limit 3", hosts: [host], stub: pagedStub)
        XCTAssertFalse(paged.isError)
        XCTAssertEqual(pagedStub.requests.count, 2)
        XCTAssertEqual(
            pagedStub.requests[0].url?.absoluteString,
            "https://api.github.com/repos/owner/repo/issues?state=open&assignee=ana&per_page=3"
        )
        XCTAssertEqual(
            pagedStub.requests[1].url?.absoluteString,
            "https://api.github.com/repos/owner/repo/issues?page=2&per_page=3"
        )
        XCTAssertEqual(paged.lines.map(\.text), [
            "#1  open  Bug  owner/repo  @ana",
            "#2  open  Bug  owner/repo  @ana",
            "#3  open  Bug  owner/repo  @ana"
        ])
        XCTAssertFalse(text(paged).contains("#9"))
        XCTAssertFalse(text(paged).contains("#4"))

        // limit 2 stops after page 1
        let earlyStub = StubGitTransport(responses: [
            success(
                200,
                "[\(githubIssue(1)),\(githubIssue(2)),\(githubIssue(3)),\(githubIssue(4)),\(githubIssue(5))]",
                headers: ["Link": "<https://api.github.com/repos/owner/repo/issues?page=2&per_page=2>; rel=\"next\""]
            )
        ])
        let early = await run("gh issue list --repo owner/repo --limit 2", hosts: [host], stub: earlyStub)
        XCTAssertFalse(early.isError)
        XCTAssertEqual(earlyStub.requests.count, 1)
        XCTAssertEqual(early.lines.count, 2)

        // relative Link resolved against current URL and followed
        let relativeStub = StubGitTransport(responses: [
            success(
                200,
                "[\(githubIssue(1)),\(githubIssue(2))]",
                headers: ["Link": "<issues?page=2&per_page=3>; rel=\"next\""]
            ),
            success(200, "[\(githubIssue(3))]")
        ])
        let relative = await run("gh issue list --repo owner/repo --limit 3", hosts: [host], stub: relativeStub)
        XCTAssertFalse(relative.isError)
        XCTAssertEqual(relativeStub.requests.count, 2)
        let secondURL = try XCTUnwrap(relativeStub.requests[1].url)
        XCTAssertEqual(secondURL.host, "api.github.com")
        XCTAssertEqual(secondURL.path, "/repos/owner/repo/issues")
        XCTAssertTrue(secondURL.absoluteString.contains("page=2"))
        XCTAssertEqual(relative.lines.count, 3)

        // malformed non-array page
        let malformedStub = StubGitTransport(responses: [success(200, #"{"message":"oops"}"#)])
        let malformed = await run("gh pr list --repo owner/repo", hosts: [host], stub: malformedStub)
        XCTAssertTrue(malformed.isError)
        XCTAssertEqual(malformed.lines, GitOutputFormatter.error(.malformed))
        XCTAssertEqual(malformedStub.requests.count, 1)

        // Cross-origin Link never followed
        let evilLinks = [
            "https://evil.example/next",
            "http://api.github.com/repos/owner/repo/issues?page=2&per_page=10",
            "https://api.github.com:444/repos/owner/repo/issues?page=2&per_page=10"
        ]
        for link in evilLinks {
            let evilStub = StubGitTransport(responses: [
                success(
                    200,
                    "[\(githubIssue(1)),\(githubIssue(2))]",
                    headers: ["Link": "<\(link)>; rel=\"next\""]
                )
            ])
            let result = await run("gh issue list --repo owner/repo --limit 10", hosts: [host], stub: evilStub)
            XCTAssertFalse(result.isError, "Link \(link) should stop silently")
            XCTAssertEqual(evilStub.requests.count, 1, "Link \(link) must not be followed")
            XCTAssertEqual(result.lines.count, 2)
            let requestURL = try XCTUnwrap(evilStub.requests.first?.url)
            XCTAssertEqual(requestURL.host, "api.github.com")
            XCTAssertEqual(requestURL.scheme, "https")
            XCTAssertNotEqual(requestURL.port, 444)
            let auth = evilStub.requests.first?.value(forHTTPHeaderField: "Authorization") ?? ""
            XCTAssertFalse(auth.contains("evil.example"))
        }
    }

    // MARK: - 4. GitLab X-Next-Page pagination

    func testListPaginationGitLabNextPageHeader() async throws {
        let host = glHost()

        // X-Next-Page: 2 then empty
        let twoPageStub = StubGitTransport(responses: [
            success(200, "[\(gitlabIssue(1)),\(gitlabIssue(2))]", headers: ["X-Next-Page": "2"]),
            success(200, "[\(gitlabIssue(3)),\(gitlabIssue(4))]", headers: ["X-Next-Page": ""])
        ])
        let twoPage = await run("glab issue list --repo group/app --limit 5", hosts: [host], stub: twoPageStub)
        XCTAssertFalse(twoPage.isError)
        XCTAssertEqual(twoPageStub.requests.count, 2)
        XCTAssertEqual(
            twoPageStub.requests[0].url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=5"
        )
        XCTAssertEqual(
            twoPageStub.requests[1].url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=5&page=2"
        )
        XCTAssertEqual(twoPage.lines.count, 4)

        // Invalid next headers stop
        for headerValue in ["", "0", "abc"] {
            let stub = StubGitTransport(responses: [
                success(200, "[\(gitlabIssue(1))]", headers: ["X-Next-Page": headerValue])
            ])
            let result = await run("glab issue list --repo group/app --limit 5", hosts: [host], stub: stub)
            XCTAssertFalse(result.isError)
            XCTAssertEqual(stub.requests.count, 1, "Header \(headerValue) should stop")
        }

        // Max 5 pages
        let fivePageStub = StubGitTransport(responses: [
            success(200, "[\(gitlabIssue(1))]", headers: ["X-Next-Page": "2"]),
            success(200, "[\(gitlabIssue(2))]", headers: ["X-Next-Page": "3"]),
            success(200, "[\(gitlabIssue(3))]", headers: ["X-Next-Page": "4"]),
            success(200, "[\(gitlabIssue(4))]", headers: ["X-Next-Page": "5"]),
            success(200, "[\(gitlabIssue(5))]", headers: ["X-Next-Page": "6"])
        ])
        let fivePage = await run("glab issue list --repo group/app --limit 10", hosts: [host], stub: fivePageStub)
        XCTAssertFalse(fivePage.isError)
        XCTAssertEqual(fivePageStub.requests.count, 5)
        XCTAssertEqual(fivePage.lines.count, 5)

        // Limit reached stops before next page
        let limitStub = StubGitTransport(responses: [
            success(
                200,
                "[\(gitlabIssue(1)),\(gitlabIssue(2)),\(gitlabIssue(3)),\(gitlabIssue(4)),\(gitlabIssue(5))]",
                headers: ["X-Next-Page": "2"]
            )
        ])
        let limited = await run("glab issue list --repo group/app --limit 2", hosts: [host], stub: limitStub)
        XCTAssertFalse(limited.isError)
        XCTAssertEqual(limitStub.requests.count, 1)
        XCTAssertEqual(limited.lines.count, 2)

        // Mixed Link + X-Next-Page; currentPage follows fetched URLs
        let linkPage = "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?page=4&per_page=10"
        let mixedStub = StubGitTransport(responses: [
            success(200, "[\(gitlabIssue(1))]", headers: ["X-Next-Page": "2"]),
            success(
                200,
                "[\(gitlabIssue(2))]",
                headers: ["Link": "<\(linkPage)>; rel=\"next\"", "X-Next-Page": "3"]
            ),
            success(200, "[\(gitlabIssue(3))]", headers: ["X-Next-Page": "5"]),
            success(200, "[\(gitlabIssue(4))]")
        ])
        let mixed = await run("glab issue list --repo group/app --limit 10", hosts: [host], stub: mixedStub)
        XCTAssertFalse(mixed.isError)
        XCTAssertEqual(mixedStub.requests.count, 4)
        let mixedURLs = mixedStub.requests.compactMap { $0.url?.absoluteString }
        XCTAssertEqual(
            mixedURLs[0],
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=10"
        )
        XCTAssertEqual(
            mixedURLs[1],
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=10&page=2"
        )
        XCTAssertEqual(mixedURLs[2], linkPage)
        XCTAssertEqual(
            mixedURLs[3],
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=10&page=5"
        )
        XCTAssertEqual(mixed.lines.count, 4)

        // Link without page leaves currentPage unchanged
        let noPageLink = "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?per_page=10"
        let noPageStub = StubGitTransport(responses: [
            success(200, "[\(gitlabIssue(1))]", headers: ["X-Next-Page": "2"]),
            success(200, "[\(gitlabIssue(2))]", headers: ["Link": "<\(noPageLink)>; rel=\"next\""]),
            success(200, "[\(gitlabIssue(3))]", headers: ["X-Next-Page": "3"]),
            success(200, "[\(gitlabIssue(4))]")
        ])
        let noPage = await run("glab issue list --repo group/app --limit 10", hosts: [host], stub: noPageStub)
        XCTAssertFalse(noPage.isError)
        XCTAssertEqual(noPageStub.requests.count, 4)
        XCTAssertEqual(noPageStub.requests[2].url?.absoluteString, noPageLink)
        XCTAssertEqual(
            noPageStub.requests[3].url?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=10&page=3"
        )
        XCTAssertEqual(noPage.lines.count, 4)
    }

    // MARK: - 5. GitHub PR filtering

    func testGitHubIssueListFiltersPullRequests() async throws {
        let host = ghHost()

        let hostWideStub = StubGitTransport(responses: [
            success(200, "[\(githubIssue(1)),\(githubIssue(9, pullRequest: true))]")
        ])
        let hostWide = await run("gh issue list", hosts: [host], stub: hostWideStub)
        XCTAssertFalse(hostWide.isError)
        XCTAssertEqual(hostWide.lines.map(\.text), ["#1  open  Bug  owner/repo  @ana"])

        let repoStub = StubGitTransport(responses: [
            success(200, "[\(githubIssue(9, pullRequest: true)),\(githubIssue(2))]")
        ])
        let repo = await run("gh issue list --repo owner/repo", hosts: [host], stub: repoStub)
        XCTAssertFalse(repo.isError)
        XCTAssertEqual(repo.lines.map(\.text), ["#2  open  Bug  owner/repo  @ana"])

        let prStub = StubGitTransport(responses: [
            success(200, "[\(githubPR(3)),\(githubPR(4, merged: true))]")
        ])
        let prList = await run("gh pr list --repo owner/repo --state all", hosts: [host], stub: prStub)
        XCTAssertFalse(prList.isError)
        XCTAssertEqual(prList.lines.count, 2)

        let data = Data("[\(githubIssue(1)),\(githubIssue(9, pullRequest: true))]".utf8)
        let filtered = GitResponseParser.issues(data, provider: .github)
        let included = GitResponseParser.issues(data, provider: .github, includePullRequests: true)
        XCTAssertEqual(filtered?.map(\.number), [1])
        XCTAssertEqual(included?.map(\.number), [1, 9])
        XCTAssertEqual(included?.last?.isPullRequest, true)
    }

    // MARK: - 6. Errors and redaction

    func testErrorMappingRedactionAndTruncation() async throws {
        let host = ghHost()

        func errorLine(_ response: Result<GitHTTPResponse, Error>, hosts: [GitHost]? = nil, line: String = "gh issue list") async -> GitCLIResult {
            let stub = StubGitTransport(responses: [response])
            return await run(line, hosts: hosts ?? [host], stub: stub)
        }

        // 401 with exact ES and EN copy
        await withLanguageAsync(.spanish) {
            let stub = StubGitTransport(responses: [self.success(401, "{}")])
            let result = await self.run("gh issue list", hosts: [host], stub: stub)
            XCTAssertTrue(result.isError)
            XCTAssertEqual(result.lines.count, 1)
            XCTAssertEqual(result.lines.first?.style, .error)
            XCTAssertEqual(result.lines.first?.text, "error: El servidor rechazó el token.")
        }
        await withLanguageAsync(.english) {
            let stub = StubGitTransport(responses: [self.success(401, "{}")])
            let result = await self.run("gh issue list", hosts: [host], stub: stub)
            XCTAssertTrue(result.isError)
            XCTAssertEqual(result.lines.first?.text, "error: The server rejected the token.")
        }

        // 403 plain
        let forbidden = await errorLine(success(403, "{}"))
        XCTAssertTrue(forbidden.isError)
        XCTAssertEqual(forbidden.lines, GitOutputFormatter.error(.unauthorized))

        // 403 rate-limited GitHub
        let ghRate = await errorLine(success(
            403,
            "{}",
            headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1700000000"]
        ))
        XCTAssertTrue(ghRate.isError)
        XCTAssertEqual(
            ghRate.lines,
            GitOutputFormatter.error(.rateLimited(reset: Date(timeIntervalSince1970: 1700000000)))
        )

        // 403 rate-limited GitLab
        let glRate = await errorLine(
            success(403, "{}", headers: ["RateLimit-Remaining": "0"]),
            hosts: [glHost()],
            line: "glab issue list"
        )
        XCTAssertTrue(glRate.isError)
        XCTAssertEqual(glRate.lines, GitOutputFormatter.error(.rateLimited(reset: nil)))

        // 429
        let tooMany = await errorLine(success(429, "{}"))
        XCTAssertTrue(tooMany.isError)
        XCTAssertEqual(tooMany.lines, GitOutputFormatter.error(.rateLimited(reset: nil)))

        // 404
        let notFound = await errorLine(success(404, "{}"))
        XCTAssertTrue(notFound.isError)
        XCTAssertEqual(notFound.lines, GitOutputFormatter.error(.notFound))

        // 422
        let unprocessable = await errorLine(success(422, #"{"message":"Validation failed"}"#))
        XCTAssertTrue(unprocessable.isError)
        XCTAssertEqual(
            unprocessable.lines,
            GitOutputFormatter.error(.unprocessable("Validation failed"))
        )

        // 500 with token in a long message
        let longMessage = String(repeating: "a", count: 150) + token + String(repeating: "b", count: 150)
        let serverError = await errorLine(success(500, #"{"message":"\#(longMessage)"}"#))
        XCTAssertTrue(serverError.isError)
        XCTAssertEqual(serverError.lines.count, 1)
        let serverText = try XCTUnwrap(serverError.lines.first?.text)
        XCTAssertTrue(serverText.contains("***"))
        XCTAssertFalse(serverText.contains(token))
        let emptyPrefix = try XCTUnwrap(GitOutputFormatter.error(.server(500, "")).first?.text)
        let detail = String(serverText.dropFirst(emptyPrefix.count))
            .trimmingCharacters(in: .whitespaces)
        XCTAssertLessThanOrEqual(detail.count, 200)
        XCTAssertTrue(detail.hasSuffix("…"))

        // Transport errors
        let unreachable = await errorLine(.failure(URLError(.cannotConnectToHost)))
        XCTAssertTrue(unreachable.isError)
        XCTAssertEqual(unreachable.lines, GitOutputFormatter.error(.unreachable))
        let cancelledError = await errorLine(.failure(CancellationError()))
        XCTAssertTrue(cancelledError.isError)
        XCTAssertEqual(cancelledError.lines, GitOutputFormatter.error(.cancelled))
        let urlCancelled = await errorLine(.failure(URLError(.cancelled)))
        XCTAssertTrue(urlCancelled.isError)
        XCTAssertEqual(urlCancelled.lines, GitOutputFormatter.error(.cancelled))

        // Malformed JSON on view / create
        let malformedView = await errorLine(
            success(200, "not json"),
            line: "gh issue view 12 --repo owner/repo"
        )
        XCTAssertTrue(malformedView.isError)
        XCTAssertEqual(malformedView.lines, GitOutputFormatter.error(.malformed))
        let malformedCreate = await errorLine(
            success(200, "{}"),
            line: "gh issue create --repo owner/repo --title T"
        )
        XCTAssertTrue(malformedCreate.isError)
        XCTAssertEqual(malformedCreate.lines, GitOutputFormatter.error(.malformed))

        // Server echoes token in issue title and URL -> redacted everywhere
        let echoListStub = StubGitTransport(responses: [
            success(200, "[\(githubIssue(1, title: "Leak \(token)", htmlURL: "https://github.com/owner/repo/issues/1?t=\(token)"))]")
        ])
        let echoList = await run("gh issue list --repo owner/repo", hosts: [host], stub: echoListStub)
        XCTAssertFalse(echoList.isError)
        XCTAssertFalse(text(echoList).contains(token))
        XCTAssertTrue(text(echoList).contains("***"))

        let echoViewStub = StubGitTransport(responses: [
            success(200, githubIssue(1, title: "Leak \(token)", htmlURL: "https://github.com/owner/repo/issues/1?t=\(token)")),
            success(200, "[]")
        ])
        let echoView = await run("gh issue view 1 --repo owner/repo", hosts: [host], stub: echoViewStub)
        XCTAssertFalse(echoView.isError)
        XCTAssertFalse(text(echoView).contains(token))
        XCTAssertTrue(text(echoView).contains("***"))
    }

    // MARK: - 7. Parse failures, missing token and help

    func testParseFailuresHostMissingTokenMissingCredentialRedactionAndHelp() async {
        let gh = ghHost()
        let gl = glHost()

        // Provider mismatch
        let mismatchStub = StubGitTransport()
        let mismatch = await run("gh issue list", hosts: [gl], activeHostID: gl.id, stub: mismatchStub)
        XCTAssertTrue(mismatch.isError)
        XCTAssertNil(mismatch.host)
        XCTAssertEqual(
            mismatch.lines,
            GitOutputFormatter.error(.providerMismatch(program: "gh", provider: .gitlab))
        )
        XCTAssertTrue(mismatchStub.requests.isEmpty)

        // Host missing
        let hostMissing = await run("gh issue list", hosts: [], stub: StubGitTransport())
        XCTAssertTrue(hostMissing.isError)
        XCTAssertEqual(hostMissing.lines, GitOutputFormatter.error(.hostMissing))

        // Token missing (real host)
        let noTokenStub = StubGitTransport()
        let noToken = await run("gh issue list", hosts: [gh], stub: noTokenStub, token: "")
        XCTAssertTrue(noToken.isError)
        XCTAssertEqual(noToken.lines, GitOutputFormatter.error(.tokenMissing))
        XCTAssertTrue(noTokenStub.requests.isEmpty)

        // Empty token guard before GitLab @me /user step
        let glNoTokenStub = StubGitTransport()
        let glNoToken = await run(
            "glab issue create --repo group/app --title \"T\" --assignee @me",
            hosts: [gl],
            stub: glNoTokenStub,
            token: ""
        )
        XCTAssertTrue(glNoToken.isError)
        XCTAssertEqual(glNoToken.lines, GitOutputFormatter.error(.tokenMissing))
        XCTAssertTrue(glNoTokenStub.requests.isEmpty)

        // Credential redaction in repo errors
        let urlCredStub = StubGitTransport()
        let urlCred = await run(
            "gh issue view 12 --repo https://user:pass@github.com/owner/repo",
            hosts: [gh],
            stub: urlCredStub
        )
        XCTAssertTrue(urlCred.isError)
        XCTAssertTrue(text(urlCred).contains("https://github.com/owner/repo"))
        XCTAssertFalse(text(urlCred).contains("pass"))
        XCTAssertFalse(text(urlCred).contains("user:pass"))
        XCTAssertTrue(urlCredStub.requests.isEmpty)

        let shortCredStub = StubGitTransport()
        let shortCred = await run("gh issue view 12 --repo user:pass@host", hosts: [gh], stub: shortCredStub)
        XCTAssertTrue(text(shortCred).contains("***@host"))
        XCTAssertFalse(text(shortCred).contains("pass"))

        let queryCredStub = StubGitTransport()
        let queryCred = await run("gh issue view 12 --repo user@host?token=secret", hosts: [gh], stub: queryCredStub)
        XCTAssertTrue(text(queryCred).contains("***@host"))
        XCTAssertFalse(text(queryCred).contains("secret"))

        // Help works with empty hosts, no requests, no tokenProvider call
        for line in ["help", "gh help", "glab help hosts"] {
            var calls = 0
            let helpStub = StubGitTransport()
            let executor = GitCLIExecutor(transport: helpStub)
            let result = await executor.execute(
                line: line,
                hosts: [],
                activeHostID: nil,
                tokenProvider: { _ in
                    calls += 1
                    return "tok"
                }
            )
            XCTAssertFalse(result.isError, "Help should succeed: \(line)")
            XCTAssertNil(result.host)
            XCTAssertTrue(helpStub.requests.isEmpty)
            XCTAssertEqual(calls, 0)
            XCTAssertFalse(result.lines.isEmpty)
        }
    }

    // MARK: - 8. Demo token

    func testDemoHostUsesDemoToken() async throws {
        let demoGH = GitDemoFixtures.host(provider: .github)
        var calls = 0
        let ghStub = StubGitTransport(responses: [
            success(200, #"{"id":1,"login":"demo","name":"Demo"}"#)
        ])
        let executor = GitCLIExecutor(transport: ghStub)
        let ghResult = await executor.execute(
            line: "gh auth status",
            hosts: [demoGH],
            activeHostID: demoGH.id,
            tokenProvider: { _ in
                calls += 1
                return ""
            }
        )
        XCTAssertFalse(ghResult.isError)
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(ghStub.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer demo")
        XCTAssertTrue(text(ghResult).contains("@demo"))
        XCTAssertFalse(text(ghResult).contains("@***"))

        let demoGL = GitDemoFixtures.host(provider: .gitlab)
        let glStub = StubGitTransport(responses: [
            success(200, #"{"id":1,"username":"demo","name":"Demo"}"#)
        ])
        let glExecutor = GitCLIExecutor(transport: glStub)
        let glResult = await glExecutor.execute(
            line: "glab auth status",
            hosts: [demoGL],
            activeHostID: demoGL.id,
            tokenProvider: { _ in
                calls += 1
                return ""
            }
        )
        XCTAssertFalse(glResult.isError)
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(glStub.requests.first?.value(forHTTPHeaderField: "PRIVATE-TOKEN"), "demo")
        XCTAssertTrue(text(glResult).contains("@demo"))
        XCTAssertFalse(text(glResult).contains("@***"))
    }

    // MARK: - 9. Post-send cancellation

    func testPostSendCancellation() async {
        let host = ghHost()
        let stub = StubGitTransport(
            responses: [success(200, #"{"id":1,"login":"ana"}"#)],
            onSend: { withUnsafeCurrentTask { $0?.cancel() } }
        )
        let executor = GitCLIExecutor(transport: stub)
        let task = Task {
            await executor.execute(
                line: "gh auth status",
                hosts: [host],
                tokenProvider: { _ in "tok" }
            )
        }
        let result = await task.value
        XCTAssertTrue(result.isError)
        XCTAssertEqual(result.lines, GitOutputFormatter.error(.cancelled))
    }

    // MARK: - 10. Confirmations

    func testConfirmationsUseResponseOrConstructedURL() async {
        let gh = ghHost()
        let gl = glHost()

        // Create issue with response URL
        let withURLStub = StubGitTransport(responses: [
            success(201, githubIssue(5, htmlURL: "https://github.com/owner/repo/issues/5"))
        ])
        let withURL = await run("gh issue create --repo owner/repo --title T", hosts: [gh], stub: withURLStub)
        XCTAssertTrue(text(withURL).contains("https://github.com/owner/repo/issues/5"))

        // Create issue without URL -> constructed
        let withoutURLStub = StubGitTransport(responses: [success(201, githubIssue(5))])
        let withoutURL = await run("gh issue create --repo owner/repo --title T", hosts: [gh], stub: withoutURLStub)
        XCTAssertTrue(text(withoutURL).contains("https://github.com/owner/repo/issues/5"))

        // GitLab MR create with and without web_url
        let mrWithURLStub = StubGitTransport(responses: [
            success(201, gitlabMR(6, webURL: "https://gitlab.example.com/gitlab/group/app/-/merge_requests/6"))
        ])
        let mrWithURL = await run(
            "glab mr create --repo group/app --title T --source feat --target main",
            hosts: [gl],
            stub: mrWithURLStub
        )
        XCTAssertTrue(text(mrWithURL).contains("https://gitlab.example.com/gitlab/group/app/-/merge_requests/6"), text(mrWithURL))

        let mrWithoutStub = StubGitTransport(responses: [success(201, gitlabMR(6))])
        let mrWithout = await run(
            "glab mr create --repo group/app --title T --source feat --target main",
            hosts: [gl],
            stub: mrWithoutStub
        )
        XCTAssertTrue(text(mrWithout).contains("https://gitlab.example.com/gitlab/group/app/-/merge_requests/6"), text(mrWithout))

        // Comment / state / review / merge confirmations use constructed web URLs
        let ghCommentStub = StubGitTransport(responses: [success(201, "{}")])
        let ghComment = await run("gh issue comment 12 --repo owner/repo --body X", hosts: [gh], stub: ghCommentStub)
        XCTAssertTrue(text(ghComment).contains("https://github.com/owner/repo/issues/12"))

        let ghPRCommentStub = StubGitTransport(responses: [success(201, "{}")])
        let ghPRComment = await run("gh pr comment 7 --repo owner/repo --body X", hosts: [gh], stub: ghPRCommentStub)
        XCTAssertTrue(text(ghPRComment).contains("https://github.com/owner/repo/pull/7"))

        let ghStateStub = StubGitTransport(responses: [success(200, "{}")])
        let ghState = await run("gh pr close 7 --repo owner/repo", hosts: [gh], stub: ghStateStub)
        XCTAssertTrue(text(ghState).contains("https://github.com/owner/repo/pull/7"))

        let ghReviewStub = StubGitTransport(responses: [success(200, "{}")])
        let ghReview = await run("gh pr review 7 --repo owner/repo --approve", hosts: [gh], stub: ghReviewStub)
        XCTAssertTrue(text(ghReview).contains("https://github.com/owner/repo/pull/7"))

        let ghMergeStub = StubGitTransport(responses: [success(200, "{}")])
        let ghMerge = await run("gh pr merge 7 --repo owner/repo", hosts: [gh], stub: ghMergeStub)
        XCTAssertTrue(text(ghMerge).contains("https://github.com/owner/repo/pull/7"))

        let glCommentStub = StubGitTransport(responses: [success(201, "{}")])
        let glComment = await run("glab mr comment 7 --repo group/app --body X", hosts: [gl], stub: glCommentStub)
        XCTAssertTrue(text(glComment).contains("https://gitlab.example.com/gitlab/group/app/-/merge_requests/7"))

        let glMergeStub = StubGitTransport(responses: [success(200, "{}")])
        let glMerge = await run("glab mr merge 7 --repo group/app --method squash", hosts: [gl], stub: glMergeStub)
        XCTAssertTrue(text(glMerge).contains("https://gitlab.example.com/gitlab/group/app/-/merge_requests/7"))
    }
}
