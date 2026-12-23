import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private struct DemoComment {
    var id: Int
    var author: String
    var body: String
    var createdAt: String
}

private struct DemoIssue {
    var number: Int
    var title: String
    var state: String
    var body: String
    var author: String
    var assignees: [String]
    var labels: [String]
    var repo: String
    var url: String
    var updatedAt: String
    var comments: [DemoComment]
}

private struct DemoChangeRequest {
    var number: Int
    var title: String
    var state: String
    var body: String
    var author: String
    var assignees: [String]
    var sourceBranch: String
    var targetBranch: String
    var repo: String
    var url: String
    var draft: Bool
    var merged: Bool
    var updatedAt: String
    var comments: [DemoComment]
}

enum GitDemoFixtures {
    static func host(provider: GitProvider, id: UUID = UUID()) -> GitHost {
        GitHost(
            id: id,
            name: provider == .github ? "Demo GitHub" : "Demo GitLab",
            provider: provider,
            baseURL: provider == .github ? "https://github.com" : "https://gitlab.com",
            account: "demo",
            accountName: "Demo",
            isDemo: true
        )
    }

    static func transport(provider: GitProvider) -> GitDemoTransport {
        GitDemoTransport(provider: provider)
    }
}

final class GitDemoTransport: GitHTTPTransport, @unchecked Sendable {
    private let provider: GitProvider
    private let lock = NSLock()
    private var issuesByRepo: [String: [DemoIssue]] = [:]
    private var changeRequestsByRepo: [String: [DemoChangeRequest]] = [:]

    init(provider: GitProvider) {
        self.provider = provider
        seed()
    }

    func send(_ request: URLRequest) async throws -> GitHTTPResponse {
        lockedHandle(request)
    }

    private func lockedHandle(_ request: URLRequest) -> GitHTTPResponse {
        lock.lock()
        defer { lock.unlock() }
        return handle(request)
    }

    // MARK: - Seeding

    private func seed() {
        switch provider {
        case .github:
            let repo = "octo/demo"
            issuesByRepo[repo] = [
                DemoIssue(
                    number: 1,
                    title: "Bug de ejemplo",
                    state: "open",
                    body: "Los pasos para reproducirlo.",
                    author: "demo",
                    assignees: ["demo"],
                    labels: ["bug"],
                    repo: repo,
                    url: "https://github.com/\(repo)/issues/1",
                    updatedAt: "2026-12-20T10:00:00Z",
                    comments: [
                        DemoComment(
                            id: 1,
                            author: "ana",
                            body: "Gracias, lo reviso.",
                            createdAt: "2026-12-20T12:00:00Z"
                        )
                    ]
                ),
                DemoIssue(
                    number: 2,
                    title: "Mejora de ejemplo",
                    state: "closed",
                    body: "",
                    author: "ana",
                    assignees: [],
                    labels: ["enhancement"],
                    repo: repo,
                    url: "https://github.com/\(repo)/issues/2",
                    updatedAt: "2026-12-19T09:00:00Z",
                    comments: []
                )
            ]
            changeRequestsByRepo[repo] = [
                DemoChangeRequest(
                    number: 3,
                    title: "Añadir función",
                    state: "open",
                    body: "Cambios propuestos.",
                    author: "demo",
                    assignees: ["demo"],
                    sourceBranch: "feat/demo",
                    targetBranch: "main",
                    repo: repo,
                    url: "https://github.com/\(repo)/pull/3",
                    draft: false,
                    merged: false,
                    updatedAt: "2026-12-20T11:00:00Z",
                    comments: [
                        DemoComment(
                            id: 1,
                            author: "ana",
                            body: "LGTM",
                            createdAt: "2026-12-20T13:00:00Z"
                        )
                    ]
                ),
                DemoChangeRequest(
                    number: 4,
                    title: "Arreglo antiguo",
                    state: "merged",
                    body: "",
                    author: "ana",
                    assignees: [],
                    sourceBranch: "fix/old",
                    targetBranch: "main",
                    repo: repo,
                    url: "https://github.com/\(repo)/pull/4",
                    draft: false,
                    merged: true,
                    updatedAt: "2026-12-18T08:00:00Z",
                    comments: []
                )
            ]
        case .gitlab:
            let repo = "demo/app"
            issuesByRepo[repo] = [
                DemoIssue(
                    number: 1,
                    title: "Bug de ejemplo",
                    state: "opened",
                    body: "Los pasos para reproducirlo.",
                    author: "demo",
                    assignees: ["demo"],
                    labels: ["bug"],
                    repo: repo,
                    url: "https://gitlab.com/\(repo)/-/issues/1",
                    updatedAt: "2026-12-20T10:00:00Z",
                    comments: [
                        DemoComment(
                            id: 1,
                            author: "ana",
                            body: "Gracias, lo reviso.",
                            createdAt: "2026-12-20T12:00:00Z"
                        )
                    ]
                ),
                DemoIssue(
                    number: 2,
                    title: "Mejora de ejemplo",
                    state: "closed",
                    body: "",
                    author: "ana",
                    assignees: [],
                    labels: ["enhancement"],
                    repo: repo,
                    url: "https://gitlab.com/\(repo)/-/issues/2",
                    updatedAt: "2026-12-19T09:00:00Z",
                    comments: []
                )
            ]
            changeRequestsByRepo[repo] = [
                DemoChangeRequest(
                    number: 3,
                    title: "Añadir función",
                    state: "opened",
                    body: "Cambios propuestos.",
                    author: "demo",
                    assignees: ["demo"],
                    sourceBranch: "feat/demo",
                    targetBranch: "main",
                    repo: repo,
                    url: "https://gitlab.com/\(repo)/-/merge_requests/3",
                    draft: false,
                    merged: false,
                    updatedAt: "2026-12-20T11:00:00Z",
                    comments: [
                        DemoComment(
                            id: 1,
                            author: "ana",
                            body: "LGTM",
                            createdAt: "2026-12-20T13:00:00Z"
                        )
                    ]
                ),
                DemoChangeRequest(
                    number: 4,
                    title: "Arreglo antiguo",
                    state: "merged",
                    body: "",
                    author: "ana",
                    assignees: [],
                    sourceBranch: "fix/old",
                    targetBranch: "main",
                    repo: repo,
                    url: "https://gitlab.com/\(repo)/-/merge_requests/4",
                    draft: false,
                    merged: true,
                    updatedAt: "2026-12-18T08:00:00Z",
                    comments: []
                )
            ]
        }
    }

    // MARK: - Routing

    private func handle(_ request: URLRequest) -> GitHTTPResponse {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return notFound()
        }
        var relative = components.percentEncodedPath
        if provider == .gitlab, relative.hasPrefix("/api/v4") {
            relative.removeFirst(7)
        }
        while relative.hasPrefix("/") {
            relative.removeFirst()
        }
        let segments = relative.split(separator: "/").map(String.init)
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] where query[item.name] == nil {
            query[item.name] = item.value ?? ""
        }
        let method = (request.httpMethod ?? "GET").uppercased()
        let bodyObject = request.httpBody.flatMap { JSONValue.parse($0)?.objectValue }

        guard let first = segments.first else { return notFound() }
        if first == "user", segments.count == 1, method == "GET" {
            return userResponse()
        }
        if first == "issues", segments.count == 1, method == "GET" {
            return hostWideIssues(query: query)
        }
        switch provider {
        case .github:
            return handleGitHub(segments: segments, method: method, query: query, body: bodyObject)
        case .gitlab:
            return handleGitLab(segments: segments, method: method, query: query, body: bodyObject)
        }
    }

    private func userResponse() -> GitHTTPResponse {
        let object: JSONValue
        switch provider {
        case .github:
            object = .object([
                "id": .number(1),
                "login": .string("demo"),
                "name": .string("Demo")
            ])
        case .gitlab:
            object = .object([
                "id": .number(1),
                "username": .string("demo"),
                "name": .string("Demo")
            ])
        }
        return Self.response(200, object)
    }

    private func hostWideIssues(query: [String: String]) -> GitHTTPResponse {
        var all = issuesByRepo.values.flatMap { $0 }.sorted { $0.number < $1.number }
        switch provider {
        case .github:
            let filter = query["filter"] ?? "assigned"
            if filter == "assigned" {
                all = all.filter { $0.assignees.contains("demo") }
            }
            all = filterIssues(all, state: query["state"] ?? "open")
        case .gitlab:
            let scope = query["scope"] ?? "assigned_to_me"
            if scope == "assigned_to_me" {
                all = all.filter { $0.assignees.contains("demo") }
            }
            all = filterIssues(all, state: query["state"] ?? "opened")
        }
        return Self.response(200, .array(all.map(issueJSON)))
    }

    private func handleGitHub(
        segments: [String],
        method: String,
        query: [String: String],
        body: [String: JSONValue]?
    ) -> GitHTTPResponse {
        guard segments.first == "repos", segments.count >= 4 else { return notFound() }
        let repo = "\(segments[1])/\(segments[2])"
        let rest = Array(segments.dropFirst(3))
        switch rest.first {
        case "issues":
            return handleGitHubIssues(
                repo: repo,
                rest: Array(rest.dropFirst()),
                method: method,
                query: query,
                body: body
            )
        case "pulls":
            return handleGitHubPulls(
                repo: repo,
                rest: Array(rest.dropFirst()),
                method: method,
                query: query,
                body: body
            )
        default:
            return notFound()
        }
    }

    private func handleGitHubIssues(
        repo: String,
        rest: [String],
        method: String,
        query: [String: String],
        body: [String: JSONValue]?
    ) -> GitHTTPResponse {
        if rest.isEmpty {
            switch method {
            case "GET":
                var list = issuesByRepo[repo] ?? []
                if let assignee = query["assignee"], !assignee.isEmpty {
                    list = list.filter { $0.assignees.contains(assignee) }
                }
                list = filterIssues(list, state: query["state"] ?? "open")
                return Self.response(200, .array(list.map(issueJSON)))
            case "POST":
                let number = nextNumber(repo: repo)
                let title = body?["title"]?.stringValue ?? ""
                let issueBody = body?["body"]?.stringValue ?? ""
                let labels = (body?["labels"]?.arrayValue ?? []).compactMap { $0.stringValue }
                let assignees = (body?["assignees"]?.arrayValue ?? []).compactMap { $0.stringValue }
                let issue = DemoIssue(
                    number: number,
                    title: title,
                    state: "open",
                    body: issueBody,
                    author: "demo",
                    assignees: assignees,
                    labels: labels,
                    repo: repo,
                    url: "https://github.com/\(repo)/issues/\(number)",
                    updatedAt: "2026-12-21T12:00:00Z",
                    comments: []
                )
                issuesByRepo[repo, default: []].append(issue)
                return Self.response(201, issueJSON(issue))
            default:
                return notFound()
            }
        }
        guard let number = Int(rest[0]) else { return notFound() }
        if rest.count == 1 {
            switch method {
            case "GET":
                guard let index = issueIndex(repo: repo, number: number) else { return notFound() }
                return Self.response(200, issueJSON(issuesByRepo[repo]?[index] ?? demoPlaceholderIssue(repo: repo, number: number)))
            case "PATCH":
                guard let index = issueIndex(repo: repo, number: number),
                      var repoIssues = issuesByRepo[repo]
                else {
                    return notFound()
                }
                let state = body?["state"]?.stringValue ?? "open"
                repoIssues[index].state = state == "closed" ? "closed" : "open"
                issuesByRepo[repo] = repoIssues
                return Self.response(200, issueJSON(repoIssues[index]))
            default:
                return notFound()
            }
        }
        if rest.count == 2, rest[1] == "comments" {
            switch method {
            case "GET":
                guard let index = issueIndex(repo: repo, number: number) else { return notFound() }
                let issue = issuesByRepo[repo]?[index]
                let comments = (issue?.comments ?? []).map { commentJSON($0, itemURL: issue?.url ?? "", number: number) }
                return Self.response(200, .array(comments))
            case "POST":
                let commentBody = body?["body"]?.stringValue ?? ""
                if let index = issueIndex(repo: repo, number: number),
                   var repoIssues = issuesByRepo[repo] {
                    let nextID = (repoIssues[index].comments.map(\.id).max() ?? 0) + 1
                    let comment = DemoComment(
                        id: nextID,
                        author: "demo",
                        body: commentBody,
                        createdAt: "2026-12-21T12:00:01Z"
                    )
                    repoIssues[index].comments.append(comment)
                    issuesByRepo[repo] = repoIssues
                    return Self.response(
                        201,
                        commentJSON(comment, itemURL: repoIssues[index].url, number: number)
                    )
                }
                if let index = changeIndex(repo: repo, number: number),
                   var repoChanges = changeRequestsByRepo[repo] {
                    let nextID = (repoChanges[index].comments.map(\.id).max() ?? 0) + 1
                    let comment = DemoComment(
                        id: nextID,
                        author: "demo",
                        body: commentBody,
                        createdAt: "2026-12-21T12:00:01Z"
                    )
                    repoChanges[index].comments.append(comment)
                    changeRequestsByRepo[repo] = repoChanges
                    return Self.response(
                        201,
                        commentJSON(comment, itemURL: repoChanges[index].url, number: number)
                    )
                }
                return notFound()
            default:
                return notFound()
            }
        }
        return notFound()
    }

    private func handleGitHubPulls(
        repo: String,
        rest: [String],
        method: String,
        query: [String: String],
        body: [String: JSONValue]?
    ) -> GitHTTPResponse {
        if rest.isEmpty {
            switch method {
            case "GET":
                let list = filterChanges(
                    changeRequestsByRepo[repo] ?? [],
                    state: query["state"] ?? "open"
                )
                return Self.response(200, .array(list.map(changeRequestJSON)))
            case "POST":
                let number = nextNumber(repo: repo)
                let title = body?["title"]?.stringValue ?? ""
                let head = body?["head"]?.stringValue ?? ""
                let base = body?["base"]?.stringValue ?? ""
                let prBody = body?["body"]?.stringValue ?? ""
                let draft = body?["draft"]?.boolValue ?? false
                let item = DemoChangeRequest(
                    number: number,
                    title: title,
                    state: "open",
                    body: prBody,
                    author: "demo",
                    assignees: [],
                    sourceBranch: head,
                    targetBranch: base,
                    repo: repo,
                    url: "https://github.com/\(repo)/pull/\(number)",
                    draft: draft,
                    merged: false,
                    updatedAt: "2026-12-21T12:00:02Z",
                    comments: []
                )
                changeRequestsByRepo[repo, default: []].append(item)
                return Self.response(201, changeRequestJSON(item))
            default:
                return notFound()
            }
        }
        guard let number = Int(rest[0]) else { return notFound() }
        if rest.count == 1 {
            switch method {
            case "GET":
                guard let index = changeIndex(repo: repo, number: number) else { return notFound() }
                return Self.response(200, changeRequestJSON(changeRequestsByRepo[repo]?[index] ?? demoPlaceholderChange(repo: repo, number: number)))
            case "PATCH":
                guard let index = changeIndex(repo: repo, number: number),
                      var repoChanges = changeRequestsByRepo[repo]
                else {
                    return notFound()
                }
                let state = body?["state"]?.stringValue ?? "open"
                repoChanges[index].state = state == "closed" ? "closed" : "open"
                changeRequestsByRepo[repo] = repoChanges
                return Self.response(200, changeRequestJSON(repoChanges[index]))
            default:
                return notFound()
            }
        }
        if rest.count == 2, rest[1] == "reviews", method == "POST" {
            guard changeIndex(repo: repo, number: number) != nil else { return notFound() }
            let event = body?["event"]?.stringValue ?? ""
            guard ["APPROVE", "REQUEST_CHANGES", "COMMENT"].contains(event) else {
                return Self.response(422, .object(["message": .string("Validation failed")]))
            }
            return Self.response(200, .object([
                "id": .number(1),
                "state": .string(event)
            ]))
        }
        if rest.count == 2, rest[1] == "merge", method == "PUT" {
            guard let index = changeIndex(repo: repo, number: number),
                  var repoChanges = changeRequestsByRepo[repo],
                  !repoChanges[index].merged
            else {
                return notFound()
            }
            repoChanges[index].merged = true
            repoChanges[index].state = "merged"
            changeRequestsByRepo[repo] = repoChanges
            return Self.response(200, .object([
                "merged": .bool(true),
                "message": .string("Pull Request successfully merged")
            ]))
        }
        return notFound()
    }

    private func handleGitLab(
        segments: [String],
        method: String,
        query: [String: String],
        body: [String: JSONValue]?
    ) -> GitHTTPResponse {
        guard segments.first == "projects", segments.count >= 3 else { return notFound() }
        let encoded = segments[1]
        let repo = encoded.removingPercentEncoding ?? encoded
        let rest = Array(segments.dropFirst(2))
        switch rest.first {
        case "issues":
            return handleGitLabIssues(
                repo: repo,
                rest: Array(rest.dropFirst()),
                method: method,
                query: query,
                body: body
            )
        case "merge_requests":
            return handleGitLabChangeRequests(
                repo: repo,
                rest: Array(rest.dropFirst()),
                method: method,
                query: query,
                body: body
            )
        default:
            return notFound()
        }
    }

    private func handleGitLabIssues(
        repo: String,
        rest: [String],
        method: String,
        query: [String: String],
        body: [String: JSONValue]?
    ) -> GitHTTPResponse {
        if rest.isEmpty {
            switch method {
            case "GET":
                var list = issuesByRepo[repo] ?? []
                if let username = query["assignee_username"], !username.isEmpty {
                    list = list.filter { $0.assignees.contains(username) }
                }
                list = filterIssues(list, state: query["state"] ?? "opened")
                return Self.response(200, .array(list.map(issueJSON)))
            case "POST":
                let number = nextNumber(repo: repo)
                let title = body?["title"]?.stringValue ?? ""
                let issueBody = body?["description"]?.stringValue ?? ""
                let labels: [String] = (body?["labels"]?.stringValue ?? "")
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                var assignees: [String] = []
                for value in body?["assignee_ids"]?.arrayValue ?? [] {
                    guard let id = GitResponseParser.strictInt(value), id >= 1 else { continue }
                    assignees.append(id == 1 ? "demo" : "user-\(id)")
                }
                let issue = DemoIssue(
                    number: number,
                    title: title,
                    state: "opened",
                    body: issueBody,
                    author: "demo",
                    assignees: assignees,
                    labels: labels,
                    repo: repo,
                    url: "https://gitlab.com/\(repo)/-/issues/\(number)",
                    updatedAt: "2026-12-21T12:00:00Z",
                    comments: []
                )
                issuesByRepo[repo, default: []].append(issue)
                return Self.response(201, issueJSON(issue))
            default:
                return notFound()
            }
        }
        guard let number = Int(rest[0]) else { return notFound() }
        if rest.count == 1 {
            switch method {
            case "GET":
                guard let index = issueIndex(repo: repo, number: number) else { return notFound() }
                return Self.response(200, issueJSON(issuesByRepo[repo]?[index] ?? demoPlaceholderIssue(repo: repo, number: number)))
            case "PUT":
                guard let index = issueIndex(repo: repo, number: number),
                      var repoIssues = issuesByRepo[repo]
                else {
                    return notFound()
                }
                let event = body?["state_event"]?.stringValue ?? ""
                repoIssues[index].state = event == "close" ? "closed" : "opened"
                issuesByRepo[repo] = repoIssues
                return Self.response(200, issueJSON(repoIssues[index]))
            default:
                return notFound()
            }
        }
        if rest.count == 2, rest[1] == "notes" {
            switch method {
            case "GET":
                guard let index = issueIndex(repo: repo, number: number) else { return notFound() }
                let issue = issuesByRepo[repo]?[index]
                let comments = (issue?.comments ?? []).map {
                    commentJSON($0, itemURL: issue?.url ?? "", number: number)
                }
                return Self.response(200, .array(comments))
            case "POST":
                guard let index = issueIndex(repo: repo, number: number),
                      var repoIssues = issuesByRepo[repo]
                else {
                    return notFound()
                }
                let commentBody = body?["body"]?.stringValue ?? ""
                let nextID = (repoIssues[index].comments.map(\.id).max() ?? 0) + 1
                let comment = DemoComment(
                    id: nextID,
                    author: "demo",
                    body: commentBody,
                    createdAt: "2026-12-21T12:00:01Z"
                )
                repoIssues[index].comments.append(comment)
                issuesByRepo[repo] = repoIssues
                return Self.response(
                    201,
                    commentJSON(comment, itemURL: repoIssues[index].url, number: number)
                )
            default:
                return notFound()
            }
        }
        return notFound()
    }

    private func handleGitLabChangeRequests(
        repo: String,
        rest: [String],
        method: String,
        query: [String: String],
        body: [String: JSONValue]?
    ) -> GitHTTPResponse {
        if rest.isEmpty {
            switch method {
            case "GET":
                var list = changeRequestsByRepo[repo] ?? []
                list = filterChanges(list, state: query["state"] ?? "opened")
                return Self.response(200, .array(list.map(changeRequestJSON)))
            case "POST":
                let number = nextNumber(repo: repo)
                let title = body?["title"]?.stringValue ?? ""
                let description = body?["description"]?.stringValue ?? ""
                let source = body?["source_branch"]?.stringValue ?? ""
                let target = body?["target_branch"]?.stringValue ?? ""
                let lower = title.lowercased()
                let draft = lower.hasPrefix("draft:") || lower.hasPrefix("wip:")
                let item = DemoChangeRequest(
                    number: number,
                    title: title,
                    state: "opened",
                    body: description,
                    author: "demo",
                    assignees: [],
                    sourceBranch: source,
                    targetBranch: target,
                    repo: repo,
                    url: "https://gitlab.com/\(repo)/-/merge_requests/\(number)",
                    draft: draft,
                    merged: false,
                    updatedAt: "2026-12-21T12:00:02Z",
                    comments: []
                )
                changeRequestsByRepo[repo, default: []].append(item)
                return Self.response(201, changeRequestJSON(item))
            default:
                return notFound()
            }
        }
        guard let number = Int(rest[0]) else { return notFound() }
        if rest.count == 1 {
            switch method {
            case "GET":
                guard let index = changeIndex(repo: repo, number: number) else { return notFound() }
                return Self.response(200, changeRequestJSON(changeRequestsByRepo[repo]?[index] ?? demoPlaceholderChange(repo: repo, number: number)))
            case "PUT":
                guard let index = changeIndex(repo: repo, number: number),
                      var repoChanges = changeRequestsByRepo[repo]
                else {
                    return notFound()
                }
                let event = body?["state_event"]?.stringValue ?? ""
                repoChanges[index].state = event == "close" ? "closed" : "opened"
                changeRequestsByRepo[repo] = repoChanges
                return Self.response(200, changeRequestJSON(repoChanges[index]))
            default:
                return notFound()
            }
        }
        if rest.count == 2, rest[1] == "notes" {
            switch method {
            case "GET":
                guard let index = changeIndex(repo: repo, number: number) else { return notFound() }
                let item = changeRequestsByRepo[repo]?[index]
                let comments = (item?.comments ?? []).map {
                    commentJSON($0, itemURL: item?.url ?? "", number: number)
                }
                return Self.response(200, .array(comments))
            case "POST":
                guard let index = changeIndex(repo: repo, number: number),
                      var repoChanges = changeRequestsByRepo[repo]
                else {
                    return notFound()
                }
                let commentBody = body?["body"]?.stringValue ?? ""
                let nextID = (repoChanges[index].comments.map(\.id).max() ?? 0) + 1
                let comment = DemoComment(
                    id: nextID,
                    author: "demo",
                    body: commentBody,
                    createdAt: "2026-12-21T12:00:01Z"
                )
                repoChanges[index].comments.append(comment)
                changeRequestsByRepo[repo] = repoChanges
                return Self.response(
                    201,
                    commentJSON(comment, itemURL: repoChanges[index].url, number: number)
                )
            default:
                return notFound()
            }
        }
        if rest.count == 2, rest[1] == "approve", method == "POST" {
            guard changeIndex(repo: repo, number: number) != nil else { return notFound() }
            return Self.response(200, .object(["approved": .bool(true)]))
        }
        if rest.count == 2, rest[1] == "merge", method == "PUT" {
            guard let index = changeIndex(repo: repo, number: number),
                  var repoChanges = changeRequestsByRepo[repo],
                  !repoChanges[index].merged
            else {
                return notFound()
            }
            repoChanges[index].merged = true
            repoChanges[index].state = "merged"
            changeRequestsByRepo[repo] = repoChanges
            return Self.response(200, changeRequestJSON(repoChanges[index]))
        }
        return notFound()
    }

    // MARK: - Filters and state helpers

    private func filterIssues(_ list: [DemoIssue], state: String) -> [DemoIssue] {
        switch provider {
        case .github:
            switch state {
            case "all": return list
            case "closed": return list.filter { $0.state == "closed" }
            default: return list.filter { $0.state == "open" }
            }
        case .gitlab:
            switch state {
            case "all": return list
            case "closed": return list.filter { $0.state == "closed" }
            default: return list.filter { $0.state == "opened" }
            }
        }
    }

    private func filterChanges(_ list: [DemoChangeRequest], state: String) -> [DemoChangeRequest] {
        switch provider {
        case .github:
            switch state {
            case "all": return list
            case "closed": return list.filter { $0.state == "closed" }
            default: return list.filter { $0.state == "open" }
            }
        case .gitlab:
            switch state {
            case "all": return list
            case "closed": return list.filter { $0.state == "closed" }
            default: return list.filter { $0.state == "opened" }
            }
        }
    }

    private func nextNumber(repo: String) -> Int {
        let issueMax = (issuesByRepo[repo] ?? []).map(\.number).max() ?? 0
        let changeMax = (changeRequestsByRepo[repo] ?? []).map(\.number).max() ?? 0
        return max(issueMax, changeMax) + 1
    }

    private func issueIndex(repo: String, number: Int) -> Int? {
        issuesByRepo[repo]?.firstIndex(where: { $0.number == number })
    }

    private func changeIndex(repo: String, number: Int) -> Int? {
        changeRequestsByRepo[repo]?.firstIndex(where: { $0.number == number })
    }

    private func demoPlaceholderIssue(repo: String, number: Int) -> DemoIssue {
        DemoIssue(
            number: number,
            title: "",
            state: provider == .github ? "open" : "opened",
            body: "",
            author: "",
            assignees: [],
            labels: [],
            repo: repo,
            url: "",
            updatedAt: "",
            comments: []
        )
    }

    private func demoPlaceholderChange(repo: String, number: Int) -> DemoChangeRequest {
        DemoChangeRequest(
            number: number,
            title: "",
            state: provider == .github ? "open" : "opened",
            body: "",
            author: "",
            assignees: [],
            sourceBranch: "",
            targetBranch: "",
            repo: repo,
            url: "",
            draft: false,
            merged: false,
            updatedAt: "",
            comments: []
        )
    }

    // MARK: - JSON shaping

    private func issueJSON(_ issue: DemoIssue) -> JSONValue {
        switch provider {
        case .github:
            return .object([
                "number": .number(Double(issue.number)),
                "title": .string(issue.title),
                "state": .string(issue.state),
                "body": .string(issue.body),
                "user": .object(["login": .string(issue.author)]),
                "assignees": .array(issue.assignees.map { .object(["login": .string($0)]) }),
                "labels": .array(issue.labels.map { .object(["name": .string($0)]) }),
                "repository_url": .string("https://api.github.com/repos/\(issue.repo)"),
                "html_url": .string(issue.url),
                "updated_at": .string(issue.updatedAt)
            ])
        case .gitlab:
            return .object([
                "id": .number(Double(issue.number)),
                "iid": .number(Double(issue.number)),
                "title": .string(issue.title),
                "state": .string(issue.state),
                "description": .string(issue.body),
                "author": .object(["username": .string(issue.author)]),
                "assignees": .array(issue.assignees.map { .object(["username": .string($0)]) }),
                "labels": .array(issue.labels.map { .string($0) }),
                "references": .object(["full": .string("\(issue.repo)#\(issue.number)")]),
                "web_url": .string(issue.url),
                "updated_at": .string(issue.updatedAt)
            ])
        }
    }

    private func changeRequestJSON(_ item: DemoChangeRequest) -> JSONValue {
        switch provider {
        case .github:
            return .object([
                "number": .number(Double(item.number)),
                "title": .string(item.title),
                "state": .string(item.state),
                "body": .string(item.body),
                "user": .object(["login": .string(item.author)]),
                "assignees": .array(item.assignees.map { .object(["login": .string($0)]) }),
                "head": .object(["ref": .string(item.sourceBranch)]),
                "base": .object([
                    "ref": .string(item.targetBranch),
                    "repo": .object(["full_name": .string(item.repo)])
                ]),
                "html_url": .string(item.url),
                "draft": .bool(item.draft),
                "merged": .bool(item.merged),
                "merged_at": item.merged ? .string(item.updatedAt) : .null,
                "updated_at": .string(item.updatedAt)
            ])
        case .gitlab:
            return .object([
                "id": .number(Double(item.number)),
                "iid": .number(Double(item.number)),
                "title": .string(item.title),
                "state": .string(item.state),
                "description": .string(item.body),
                "author": .object(["username": .string(item.author)]),
                "assignees": .array(item.assignees.map { .object(["username": .string($0)]) }),
                "source_branch": .string(item.sourceBranch),
                "target_branch": .string(item.targetBranch),
                "references": .object(["full": .string("\(item.repo)!\(item.number)")]),
                "web_url": .string(item.url),
                "draft": .bool(item.draft),
                "merged_at": item.merged ? .string(item.updatedAt) : .null,
                "updated_at": .string(item.updatedAt)
            ])
        }
    }

    private func commentJSON(_ comment: DemoComment, itemURL: String, number: Int) -> JSONValue {
        switch provider {
        case .github:
            return .object([
                "id": .number(Double(comment.id)),
                "body": .string(comment.body),
                "user": .object(["login": .string(comment.author)]),
                "created_at": .string(comment.createdAt),
                "html_url": .string("\(itemURL)#issuecomment-\(comment.id)")
            ])
        case .gitlab:
            return .object([
                "id": .number(Double(comment.id)),
                "body": .string(comment.body),
                "author": .object(["username": .string(comment.author)]),
                "created_at": .string(comment.createdAt),
                "web_url": .string("\(itemURL)#note_\(comment.id)")
            ])
        }
    }

    private func notFound() -> GitHTTPResponse {
        let message = provider == .github ? "Not Found" : "404 Not Found"
        return Self.response(404, .object(["message": .string(message)]))
    }

    private static func response(_ status: Int, _ value: JSONValue) -> GitHTTPResponse {
        let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
        return GitHTTPResponse(
            status: status,
            headers: ["Content-Type": "application/json"],
            body: data
        )
    }
}
