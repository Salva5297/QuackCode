import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum GitRequestRole: Equatable, Sendable {
    case primary
    case paginated
    case comments
    case followUp
}

struct GitRequestStep: Equatable, Sendable {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: Data?
    let role: GitRequestRole
}

struct GitRequestPlan: Equatable, Sendable {
    let host: GitHost
    let provider: GitProvider
    let steps: [GitRequestStep]
    let limit: Int?
}

enum GitRequestPlanner {
    static func plan(
        command: GitCommand,
        host: GitHost,
        program: GitCLIProgram,
        token: String,
        resolvedAccountID: String? = nil
    ) -> Result<GitRequestPlan, GitError> {
        if case .help = command {
            return .failure(.usage(.unknownCommand("help")))
        }
        guard program.provider == host.provider else {
            return .failure(.providerMismatch(
                program: program.rawValue,
                provider: host.provider
            ))
        }
        guard !token.isEmpty else { return .failure(.tokenMissing) }
        guard let api = host.apiBaseURL(),
              let apiComponents = URLComponents(url: api, resolvingAgainstBaseURL: false)
        else {
            return .failure(.invalidURL)
        }
        let apiPath = apiComponents.percentEncodedPath
        let provider = host.provider

        func headers(hasBody: Bool) -> [String: String] {
            var result: [String: String]
            switch provider {
            case .github:
                result = [
                    "Accept": "application/vnd.github+json",
                    "Authorization": "Bearer \(token)",
                    "X-GitHub-Api-Version": "2022-11-28",
                    "User-Agent": "QuackCode"
                ]
            case .gitlab:
                result = [
                    "Accept": "application/json",
                    "PRIVATE-TOKEN": token
                ]
            }
            if hasBody {
                result["Content-Type"] = "application/json"
            }
            return result
        }

        func makeURL(_ encodedPath: String, query: [URLQueryItem] = []) -> URL? {
            var components = apiComponents
            components.percentEncodedPath = encodedPath
            components.queryItems = query.isEmpty ? nil : query
            return components.url
        }

        func repoPrefix(_ repo: GitRepo) -> String {
            switch provider {
            case .github:
                return apiPath + "/repos/" + GitHostURL.repoPath(repo, provider: .github)
            case .gitlab:
                return apiPath + "/projects/" + GitHostURL.repoPath(repo, provider: .gitlab)
            }
        }

        func step(
            _ method: String,
            _ target: URL?,
            body: [String: JSONValue]? = nil,
            role: GitRequestRole
        ) -> GitRequestStep? {
            guard let target else { return nil }
            var data: Data?
            if let body {
                guard let encoded = try? JSONEncoder().encode(JSONValue.object(body)) else {
                    return nil
                }
                data = encoded
            }
            return GitRequestStep(
                method: method,
                url: target,
                headers: headers(hasBody: data != nil),
                body: data,
                role: role
            )
        }

        func accountValue() -> String? {
            guard let raw = host.account else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        func stateValue(_ state: GitCLIState) -> String {
            switch state {
            case .open:
                return provider == .github ? "open" : "opened"
            case .closed:
                return "closed"
            case .all:
                return "all"
            }
        }

        func finish(_ steps: [GitRequestStep], limit: Int? = nil) -> Result<GitRequestPlan, GitError> {
            if steps.isEmpty { return .failure(.malformed) }
            return .success(GitRequestPlan(
                host: host,
                provider: provider,
                steps: steps,
                limit: limit
            ))
        }

        switch command {
        case .help:
            return .failure(.usage(.unknownCommand("help")))

        case .authStatus:
            let path = apiPath + "/user"
            guard let requestURL = makeURL(path),
                  let first = step("GET", requestURL, role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .issueList(let options):
            let perPage = min(options.limit, 100)
            let queryState = stateValue(options.state)
            var query: [URLQueryItem] = []
            let encodedPath: String
            if let repo = options.repo {
                encodedPath = repoPrefix(repo) + "/issues"
                query.append(URLQueryItem(name: "state", value: queryState))
                if options.scope == .assigned {
                    guard let account = accountValue() else {
                        return .failure(.accountMissing)
                    }
                    let name = provider == .github ? "assignee" : "assignee_username"
                    query.append(URLQueryItem(name: name, value: account))
                }
                query.append(URLQueryItem(name: "per_page", value: String(perPage)))
            } else {
                encodedPath = apiPath + "/issues"
                if provider == .github {
                    let filter = options.scope == .assigned ? "assigned" : "all"
                    query.append(URLQueryItem(name: "filter", value: filter))
                    query.append(URLQueryItem(name: "state", value: queryState))
                } else {
                    let scope = options.scope == .assigned ? "assigned_to_me" : "all"
                    query.append(URLQueryItem(name: "scope", value: scope))
                    query.append(URLQueryItem(name: "state", value: queryState))
                }
                query.append(URLQueryItem(name: "per_page", value: String(perPage)))
            }
            guard let requestURL = makeURL(encodedPath, query: query),
                  let first = step("GET", requestURL, role: .paginated)
            else {
                return .failure(.invalidURL)
            }
            return finish([first], limit: options.limit)

        case .issueView(let repo, let number):
            let prefix = repoPrefix(repo)
            let primaryPath = prefix + "/issues/\(number)"
            let commentsPath: String
            var commentsQuery: [URLQueryItem] = []
            switch provider {
            case .github:
                commentsPath = prefix + "/issues/\(number)/comments"
                commentsQuery = [URLQueryItem(name: "per_page", value: "50")]
            case .gitlab:
                commentsPath = prefix + "/issues/\(number)/notes"
                commentsQuery = [URLQueryItem(name: "per_page", value: "50")]
            }
            guard let primaryURL = makeURL(primaryPath),
                  let commentsURL = makeURL(commentsPath, query: commentsQuery),
                  let primary = step("GET", primaryURL, role: .primary),
                  let comments = step("GET", commentsURL, role: .comments)
            else {
                return .failure(.invalidURL)
            }
            return finish([primary, comments])

        case .issueCreate(let repo, let title, let body, let labels, let assignMe):
            let prefix = repoPrefix(repo)
            var payload: [String: JSONValue] = ["title": .string(title)]
            switch provider {
            case .github:
                if let body { payload["body"] = .string(body) }
                if !labels.isEmpty { payload["labels"] = .array(labels.map { .string($0) }) }
                if assignMe {
                    guard let account = accountValue() else {
                        return .failure(.accountMissing)
                    }
                    payload["assignees"] = .array([.string(account)])
                }
            case .gitlab:
                if let body { payload["description"] = .string(body) }
                if !labels.isEmpty { payload["labels"] = .string(labels.joined(separator: ",")) }
                if assignMe {
                    guard let rawID = resolvedAccountID else {
                        return .failure(.accountMissing)
                    }
                    guard let numericID = positiveInteger(rawID) else {
                        return .failure(.malformed)
                    }
                    payload["assignee_ids"] = .array([.number(Double(numericID))])
                }
            }
            guard let requestURL = makeURL(prefix + "/issues"),
                  let first = step("POST", requestURL, body: payload, role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .issueComment(let repo, let number, let body):
            let prefix = repoPrefix(repo)
            let path: String
            switch provider {
            case .github:
                path = prefix + "/issues/\(number)/comments"
            case .gitlab:
                path = prefix + "/issues/\(number)/notes"
            }
            guard let requestURL = makeURL(path),
                  let first = step("POST", requestURL, body: ["body": .string(body)], role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .issueState(let repo, let number, let change):
            let prefix = repoPrefix(repo)
            let path = prefix + "/issues/\(number)"
            let method: String
            let payload: [String: JSONValue]
            switch provider {
            case .github:
                method = "PATCH"
                payload = ["state": .string(change == .close ? "closed" : "open")]
            case .gitlab:
                method = "PUT"
                payload = ["state_event": .string(change == .close ? "close" : "reopen")]
            }
            guard let requestURL = makeURL(path),
                  let first = step(method, requestURL, body: payload, role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .changeRequestList(let repo, let state, let limit):
            let perPage = min(limit, 100)
            let prefix = repoPrefix(repo)
            let path: String
            switch provider {
            case .github:
                path = prefix + "/pulls"
            case .gitlab:
                path = prefix + "/merge_requests"
            }
            let query = [
                URLQueryItem(name: "state", value: stateValue(state)),
                URLQueryItem(name: "per_page", value: String(perPage))
            ]
            guard let requestURL = makeURL(path, query: query),
                  let first = step("GET", requestURL, role: .paginated)
            else {
                return .failure(.invalidURL)
            }
            return finish([first], limit: limit)

        case .changeRequestView(let repo, let number):
            let prefix = repoPrefix(repo)
            let path: String
            switch provider {
            case .github:
                path = prefix + "/pulls/\(number)"
            case .gitlab:
                path = prefix + "/merge_requests/\(number)"
            }
            guard let requestURL = makeURL(path),
                  let first = step("GET", requestURL, role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .changeRequestCreate(let repo, let title, let body, let head, let base, let draft):
            let prefix = repoPrefix(repo)
            let path: String
            var payload: [String: JSONValue] = [:]
            switch provider {
            case .github:
                path = prefix + "/pulls"
                payload["title"] = .string(title)
                payload["head"] = .string(head)
                payload["base"] = .string(base)
                if let body { payload["body"] = .string(body) }
                if draft { payload["draft"] = .bool(true) }
            case .gitlab:
                path = prefix + "/merge_requests"
                let finalTitle: String
                if draft && !title.lowercased().hasPrefix("draft: ") {
                    finalTitle = "Draft: \(title)"
                } else {
                    finalTitle = title
                }
                payload["title"] = .string(finalTitle)
                payload["source_branch"] = .string(head)
                payload["target_branch"] = .string(base)
                if let body { payload["description"] = .string(body) }
            }
            guard let requestURL = makeURL(path),
                  let first = step("POST", requestURL, body: payload, role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .changeRequestComment(let repo, let number, let body):
            let prefix = repoPrefix(repo)
            let path: String
            switch provider {
            case .github:
                path = prefix + "/issues/\(number)/comments"
            case .gitlab:
                path = prefix + "/merge_requests/\(number)/notes"
            }
            guard let requestURL = makeURL(path),
                  let first = step("POST", requestURL, body: ["body": .string(body)], role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])

        case .changeRequestReview(let repo, let number, let event, let body):
            let prefix = repoPrefix(repo)
            switch provider {
            case .github:
                if event == .requestChanges || event == .comment {
                    guard let body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        return .failure(.usage(.reviewBodyRequired(event.rawFlag)))
                    }
                }
                let eventValue: String
                switch event {
                case .approve: eventValue = "APPROVE"
                case .requestChanges: eventValue = "REQUEST_CHANGES"
                case .comment: eventValue = "COMMENT"
                }
                var payload: [String: JSONValue] = ["event": .string(eventValue)]
                if let body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    payload["body"] = .string(body)
                }
                let path = prefix + "/pulls/\(number)/reviews"
                guard let requestURL = makeURL(path),
                      let first = step("POST", requestURL, body: payload, role: .primary)
                else {
                    return .failure(.invalidURL)
                }
                return finish([first])
            case .gitlab:
                switch event {
                case .requestChanges:
                    return .failure(.unsupportedForProvider("request-changes"))
                case .comment:
                    guard let body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        return .failure(.usage(.reviewBodyRequired("--comment")))
                    }
                    let path = prefix + "/merge_requests/\(number)/notes"
                    guard let requestURL = makeURL(path),
                          let first = step("POST", requestURL, body: ["body": .string(body)], role: .primary)
                    else {
                        return .failure(.invalidURL)
                    }
                    return finish([first])
                case .approve:
                    let approvePath = prefix + "/merge_requests/\(number)/approve"
                    guard let approveURL = makeURL(approvePath),
                          let approveStep = step("POST", approveURL, role: .primary)
                    else {
                        return .failure(.invalidURL)
                    }
                    var steps = [approveStep]
                    if let body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let notePath = prefix + "/merge_requests/\(number)/notes"
                        guard let noteURL = makeURL(notePath),
                              let noteStep = step("POST", noteURL, body: ["body": .string(body)], role: .followUp)
                        else {
                            return .failure(.invalidURL)
                        }
                        steps.append(noteStep)
                    }
                    return finish(steps)
                }
            }

        case .changeRequestMerge(let repo, let number, let method):
            let prefix = repoPrefix(repo)
            switch provider {
            case .github:
                let path = prefix + "/pulls/\(number)/merge"
                guard let requestURL = makeURL(path),
                      let first = step(
                          "PUT",
                          requestURL,
                          body: ["merge_method": .string(method.rawValue)],
                          role: .primary
                      )
                else {
                    return .failure(.invalidURL)
                }
                return finish([first])
            case .gitlab:
                if method == .rebase {
                    return .failure(.unsupportedForProvider("rebase"))
                }
                let path = prefix + "/merge_requests/\(number)/merge"
                guard let requestURL = makeURL(path),
                      let first = step(
                          "PUT",
                          requestURL,
                          body: ["squash": .bool(method == .squash)],
                          role: .primary
                      )
                else {
                    return .failure(.invalidURL)
                }
                return finish([first])
            }

        case .changeRequestState(let repo, let number, let change):
            let prefix = repoPrefix(repo)
            let path: String
            let method: String
            let payload: [String: JSONValue]
            switch provider {
            case .github:
                path = prefix + "/pulls/\(number)"
                method = "PATCH"
                payload = ["state": .string(change == .close ? "closed" : "open")]
            case .gitlab:
                path = prefix + "/merge_requests/\(number)"
                method = "PUT"
                payload = ["state_event": .string(change == .close ? "close" : "reopen")]
            }
            guard let requestURL = makeURL(path),
                  let first = step(method, requestURL, body: payload, role: .primary)
            else {
                return .failure(.invalidURL)
            }
            return finish([first])
        }
    }

    private static func positiveInteger(_ raw: String) -> Int? {
        guard !raw.isEmpty,
              raw.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(raw),
              value >= 1
        else {
            return nil
        }
        return value
    }
}

struct GitCLIResult: Equatable, Sendable {
    let host: GitHost?
    let lines: [GitOutputLine]
    let isError: Bool
}

struct GitCLIExecutor: Sendable {
    static let timeout: TimeInterval = 20

    let transport: any GitHTTPTransport

    init(transport: any GitHTTPTransport = URLSessionGitHTTPTransport()) {
        self.transport = transport
    }

    func execute(
        line: String,
        hosts: [GitHost],
        activeHostID: UUID? = nil,
        tokenProvider: (GitHost) -> String
    ) async -> GitCLIResult {
        let invocation: GitInvocation
        switch GitCLIParser.parse(line: line, hosts: hosts, activeHostID: activeHostID) {
        case .success(let value):
            invocation = value
        case .failure(let error):
            return failure(error, host: nil, token: "")
        }

        if case .help(let topic) = invocation.command {
            return GitCLIResult(host: nil, lines: GitOutputFormatter.help(topic), isError: false)
        }
        guard let host = invocation.host, let program = invocation.program else {
            return failure(.hostMissing, host: nil, token: "")
        }
        let token = host.isDemo ? "demo" : tokenProvider(host)
        if token.isEmpty {
            return failure(.tokenMissing, host: host, token: token)
        }

        var resolvedAccountID: String?
        if host.provider == .gitlab, case .issueCreate(_, _, _, _, true) = invocation.command {
            let result = await GitAPIClient(host: host, token: token, transport: transport).check()
            switch result {
            case .success(let account):
                guard Self.isPositiveIntegerString(account.id) else {
                    return failure(.malformed, host: host, token: token)
                }
                resolvedAccountID = account.id
            case .failure(let error):
                return failure(error, host: host, token: token)
            }
        }

        let plan: GitRequestPlan
        switch GitRequestPlanner.plan(
            command: invocation.command,
            host: host,
            program: program,
            token: token,
            resolvedAccountID: resolvedAccountID
        ) {
        case .success(let value):
            plan = value
        case .failure(let error):
            return failure(error, host: host, token: token)
        }

        let outcome: Result<[GitOutputLine], GitError>
        switch invocation.command {
        case .authStatus:
            outcome = await runSingle(plan: plan, token: token) { data in
                guard let account = GitAccount.parse(data, provider: host.provider) else {
                    return .failure(.malformed)
                }
                return .success(GitOutputFormatter.authStatus(host: host, account: account))
            }
        case .issueList:
            outcome = await fetchList(
                plan: plan,
                provider: host.provider,
                apiBase: host.apiBaseURL(),
                token: token,
                kind: .issues
            )
        case .issueView:
            outcome = await runIssueView(plan: plan, provider: host.provider, token: token)
        case .issueCreate(let repo, _, _, _, _):
            outcome = await runSingle(plan: plan, token: token) { data in
                guard let issue = GitResponseParser.issue(data, provider: host.provider) else {
                    return .failure(.malformed)
                }
                let url = issue.url.isEmpty
                    ? GitOutputFormatter.webURL(host: host, repo: repo, number: issue.number, isChangeRequest: false)
                    : issue.url
                return .success(GitOutputFormatter.issueCreated(issue, url: url))
            }
        case .issueComment(let repo, let number, _):
            let url = GitOutputFormatter.webURL(host: host, repo: repo, number: number, isChangeRequest: false)
            outcome = await runSingle(plan: plan, token: token) { _ in
                .success(GitOutputFormatter.commented(number: number, url: url))
            }
        case .issueState(let repo, let number, let change):
            let url = GitOutputFormatter.webURL(host: host, repo: repo, number: number, isChangeRequest: false)
            outcome = await runSingle(plan: plan, token: token) { _ in
                .success(GitOutputFormatter.stateChanged(number: number, url: url, change: change))
            }
        case .changeRequestList:
            outcome = await fetchList(
                plan: plan,
                provider: host.provider,
                apiBase: host.apiBaseURL(),
                token: token,
                kind: .changeRequests
            )
        case .changeRequestView:
            outcome = await runSingle(plan: plan, token: token) { data in
                guard let item = GitResponseParser.changeRequest(data, provider: host.provider) else {
                    return .failure(.malformed)
                }
                return .success(GitOutputFormatter.changeRequestView(item))
            }
        case .changeRequestCreate(let repo, _, _, _, _, _):
            outcome = await runSingle(plan: plan, token: token) { data in
                guard let item = GitResponseParser.changeRequest(data, provider: host.provider) else {
                    return .failure(.malformed)
                }
                let url = item.url.isEmpty
                    ? GitOutputFormatter.webURL(host: host, repo: repo, number: item.number, isChangeRequest: true)
                    : item.url
                return .success(GitOutputFormatter.changeRequestCreated(item, url: url))
            }
        case .changeRequestComment(let repo, let number, _):
            let url = GitOutputFormatter.webURL(host: host, repo: repo, number: number, isChangeRequest: true)
            outcome = await runSingle(plan: plan, token: token) { _ in
                .success(GitOutputFormatter.commented(number: number, url: url))
            }
        case .changeRequestReview(let repo, let number, let event, _):
            let url = GitOutputFormatter.webURL(host: host, repo: repo, number: number, isChangeRequest: true)
            outcome = await runAllSteps(plan: plan, token: token) { _ in
                .success(GitOutputFormatter.reviewed(number: number, url: url, event: event))
            }
        case .changeRequestMerge(let repo, let number, let method):
            let url = GitOutputFormatter.webURL(host: host, repo: repo, number: number, isChangeRequest: true)
            outcome = await runSingle(plan: plan, token: token) { _ in
                .success(GitOutputFormatter.merged(number: number, url: url, method: method))
            }
        case .changeRequestState(let repo, let number, let change):
            let url = GitOutputFormatter.webURL(host: host, repo: repo, number: number, isChangeRequest: true)
            outcome = await runSingle(plan: plan, token: token) { _ in
                .success(GitOutputFormatter.stateChanged(number: number, url: url, change: change))
            }
        case .help:
            outcome = .success(GitOutputFormatter.help(nil))
        }

        switch outcome {
        case .success(let lines):
            return GitCLIResult(
                host: host,
                lines: GitOutputFormatter.redacted(lines, token: token),
                isError: false
            )
        case .failure(let error):
            return failure(error, host: host, token: token)
        }
    }

    // MARK: - Steps

    private enum ListKind {
        case issues
        case changeRequests
    }

    private func failure(_ error: GitError, host: GitHost?, token: String) -> GitCLIResult {
        GitCLIResult(
            host: host,
            lines: GitOutputFormatter.redacted(GitOutputFormatter.error(error), token: token),
            isError: true
        )
    }

    private func send(
        _ step: GitRequestStep,
        token: String
    ) async -> Result<GitHTTPResponse, GitError> {
        var request = URLRequest(url: step.url)
        request.httpMethod = step.method
        request.timeoutInterval = Self.timeout
        for (name, value) in step.headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let body = step.body {
            request.httpBody = body
        }
        do {
            let response = try await transport.send(request)
            if Task.isCancelled { return .failure(.cancelled) }
            if let error = Self.statusError(response, token: token) {
                return .failure(error)
            }
            return .success(response)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let error as URLError where error.code == .cancelled {
            return .failure(.cancelled)
        } catch {
            return .failure(.unreachable)
        }
    }

    private func runSingle(
        plan: GitRequestPlan,
        token: String,
        transform: (Data) -> Result<[GitOutputLine], GitError>
    ) async -> Result<[GitOutputLine], GitError> {
        guard let step = plan.steps.first else { return .failure(.malformed) }
        switch await send(step, token: token) {
        case .failure(let error):
            return .failure(error)
        case .success(let response):
            return transform(response.body)
        }
    }

    private func runAllSteps(
        plan: GitRequestPlan,
        token: String,
        transform: (Data) -> Result<[GitOutputLine], GitError>
    ) async -> Result<[GitOutputLine], GitError> {
        guard !plan.steps.isEmpty else { return .failure(.malformed) }
        var lastBody = Data()
        for step in plan.steps {
            switch await send(step, token: token) {
            case .failure(let error):
                return .failure(error)
            case .success(let response):
                lastBody = response.body
            }
        }
        return transform(lastBody)
    }

    private func runIssueView(
        plan: GitRequestPlan,
        provider: GitProvider,
        token: String
    ) async -> Result<[GitOutputLine], GitError> {
        guard plan.steps.count >= 2 else { return .failure(.malformed) }
        let issueBody: Data
        switch await send(plan.steps[0], token: token) {
        case .failure(let error):
            return .failure(error)
        case .success(let response):
            issueBody = response.body
        }
        guard let issue = GitResponseParser.issue(issueBody, provider: provider) else {
            return .failure(.malformed)
        }
        let commentsBody: Data
        switch await send(plan.steps[1], token: token) {
        case .failure(let error):
            return .failure(error)
        case .success(let response):
            commentsBody = response.body
        }
        guard let comments = GitResponseParser.comments(commentsBody, provider: provider) else {
            return .failure(.malformed)
        }
        return .success(GitOutputFormatter.issueView(issue, comments: Array(comments.prefix(50))))
    }

    private func fetchList(
        plan: GitRequestPlan,
        provider: GitProvider,
        apiBase: URL?,
        token: String,
        kind: ListKind
    ) async -> Result<[GitOutputLine], GitError> {
        guard let firstStep = plan.steps.first else { return .failure(.malformed) }
        let limit = plan.limit ?? 20
        var issues: [GitIssue] = []
        var changeRequests: [GitChangeRequest] = []
        var currentURL: URL? = firstStep.url
        var currentPage = 1
        var pagesFetched = 0

        while let url = currentURL, pagesFetched < 5 {
            let pageStep = GitRequestStep(
                method: firstStep.method,
                url: url,
                headers: firstStep.headers,
                body: firstStep.body,
                role: firstStep.role
            )
            let response: GitHTTPResponse
            switch await send(pageStep, token: token) {
            case .failure(let error):
                return .failure(error)
            case .success(let value):
                response = value
            }

            switch kind {
            case .issues:
                guard let parsed = GitResponseParser.issues(
                    response.body,
                    provider: provider,
                    includePullRequests: false
                ) else {
                    return .failure(.malformed)
                }
                issues.append(contentsOf: parsed)
            case .changeRequests:
                guard let parsed = GitResponseParser.changeRequests(
                    response.body,
                    provider: provider
                ) else {
                    return .failure(.malformed)
                }
                changeRequests.append(contentsOf: parsed)
            }

            pagesFetched += 1
            if let page = Self.pageNumber(in: url) {
                currentPage = page
            }
            let collected = kind == .issues ? issues.count : changeRequests.count
            if collected >= limit { break }
            if pagesFetched == 5 { break }

            var nextURL: URL?
            if let linkNext = Self.nextLink(from: response.header("Link"), relativeTo: url) {
                guard let apiBase, Self.isSameOrigin(linkNext, as: apiBase) else {
                    break
                }
                nextURL = linkNext
            } else if provider == .gitlab,
                      let rawNext = response.header("X-Next-Page")?
                          .trimmingCharacters(in: .whitespacesAndNewlines),
                      let headerPage = Int(rawNext),
                      headerPage > currentPage {
                let nextPage = max(currentPage + 1, headerPage)
                nextURL = Self.replacingPage(on: firstStep.url, page: nextPage)
                if nextURL != nil {
                    currentPage = nextPage
                }
            }
            currentURL = nextURL
        }

        switch kind {
        case .issues:
            return .success(GitOutputFormatter.issueList(Array(issues.prefix(limit))))
        case .changeRequests:
            return .success(GitOutputFormatter.changeRequestList(Array(changeRequests.prefix(limit))))
        }
    }

    // MARK: - Status and pagination helpers

    private static func statusError(_ response: GitHTTPResponse, token: String) -> GitError? {
        if (200..<300).contains(response.status) { return nil }
        switch response.status {
        case 401:
            return .unauthorized
        case 403:
            let remaining = response.header("X-RateLimit-Remaining")
                ?? response.header("RateLimit-Remaining")
            if remaining?.trimmingCharacters(in: .whitespacesAndNewlines) == "0" {
                return .rateLimited(reset: rateLimitReset(response))
            }
            return .unauthorized
        case 429:
            return .rateLimited(reset: rateLimitReset(response))
        case 404:
            return .notFound
        case 422:
            return .unprocessable(GitAPIClient.detail(from: response.body, token: token))
        default:
            return .server(response.status, GitAPIClient.detail(from: response.body, token: token))
        }
    }

    private static func rateLimitReset(_ response: GitHTTPResponse) -> Date? {
        let raw = response.header("X-RateLimit-Reset") ?? response.header("RateLimit-Reset")
        guard let raw,
              let seconds = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            return nil
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    private static func pageNumber(in url: URL) -> Int? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems,
              let value = items.first(where: { $0.name == "page" })?.value,
              let page = Int(value),
              page >= 1
        else {
            return nil
        }
        return page
    }

    private static func replacingPage(on url: URL, page: Int) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        var items = components.queryItems ?? []
        if let index = items.firstIndex(where: { $0.name == "page" }) {
            items[index].value = String(page)
        } else {
            items.append(URLQueryItem(name: "page", value: String(page)))
        }
        components.queryItems = items
        return components.url
    }

    private static func nextLink(from header: String?, relativeTo base: URL) -> URL? {
        guard let header, !header.isEmpty else { return nil }
        for part in header.split(separator: ",", omittingEmptySubsequences: true) {
            let entry = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let open = entry.firstIndex(of: "<"),
                  let close = entry.firstIndex(of: ">"),
                  open < close
            else {
                continue
            }
            let urlText = String(entry[entry.index(after: open)..<close])
                .trimmingCharacters(in: .whitespaces)
            guard !urlText.isEmpty else { continue }
            let params = entry[entry.index(after: close)...]
            guard hasRelNext(params) else { continue }
            if let resolved = URL(string: urlText, relativeTo: base)?.absoluteURL {
                return resolved
            }
        }
        return nil
    }

    private static func hasRelNext(_ params: Substring) -> Bool {
        let text = String(params)
        var searchStart = text.startIndex
        while let range = text.range(
            of: "rel=",
            options: [.caseInsensitive],
            range: searchStart..<text.endIndex
        ) {
            var rest = text[range.upperBound...]
            if rest.hasPrefix("\"") {
                rest = rest.dropFirst()
                let value = rest.prefix(while: { $0 != "\"" }).lowercased()
                if value.split(separator: " ").contains("next") { return true }
            } else {
                let value = rest.prefix(while: { $0 != ";" && $0 != "," && !$0.isWhitespace }).lowercased()
                if value == "next" { return true }
            }
            searchStart = range.upperBound
        }
        return false
    }

    private static func isSameOrigin(_ url: URL, as base: URL) -> Bool {
        guard let first = origin(of: url), let second = origin(of: base) else {
            return false
        }
        return first.scheme == second.scheme
            && first.host == second.host
            && first.port == second.port
    }

    private static func origin(of url: URL) -> (scheme: String, host: String, port: Int)? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              var host = components.host?.lowercased(),
              !host.isEmpty
        else {
            return nil
        }
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        let port: Int
        if let explicit = components.port {
            port = explicit
        } else if scheme == "http" {
            port = 80
        } else if scheme == "https" {
            port = 443
        } else {
            port = -1
        }
        return (scheme, host, port)
    }

    private static func isPositiveIntegerString(_ raw: String) -> Bool {
        guard !raw.isEmpty,
              raw.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(raw),
              value >= 1
        else {
            return false
        }
        return true
    }
}
