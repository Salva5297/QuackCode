import Foundation

/// Splits a command line into tokens with POSIX-like single/double quotes and
/// backslash escapes. Quoted empty tokens are kept.
enum GitCLITokenizer {
    static func tokenize(_ line: String) -> Result<[String], GitError> {
        var tokens: [String] = []
        var current = ""
        var hasToken = false
        var quote: Character?
        var escaping = false

        for character in line {
            if escaping {
                current.append(unescaped(character))
                escaping = false
                continue
            }
            if let activeQuote = quote {
                if activeQuote == "'" {
                    if character == "'" {
                        quote = nil
                    } else {
                        current.append(character)
                    }
                } else if character == "\"" {
                    quote = nil
                } else if character == "\\" {
                    escaping = true
                } else {
                    current.append(character)
                }
                continue
            }
            if character == "'" || character == "\"" {
                quote = character
                hasToken = true
                continue
            }
            if character == "\\" {
                hasToken = true
                escaping = true
                continue
            }
            if character.isWhitespace {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
                continue
            }
            hasToken = true
            current.append(character)
        }

        if quote != nil {
            return .failure(.usage(.unterminatedQuote))
        }
        if escaping {
            current.append("\\")
        }
        if hasToken {
            tokens.append(current)
        }
        return .success(tokens)
    }

    private static func unescaped(_ character: Character) -> Character {
        switch character {
        case "n":
            return "\n"
        case "t":
            return "\t"
        default:
            return character
        }
    }
}

enum GitCLIProgram: String, CaseIterable, Equatable, Sendable {
    case gh
    case glab

    var provider: GitProvider {
        switch self {
        case .gh:
            return .github
        case .glab:
            return .gitlab
        }
    }
}

enum GitCLIState: String, CaseIterable, Equatable, Sendable {
    case open
    case closed
    case all
}

enum GitCLIStateChange: String, Equatable, Sendable {
    case close
    case reopen
}

enum GitIssueListScope: Equatable, Sendable {
    case assigned
    case all
}

struct GitIssueListOptions: Equatable, Sendable {
    let scope: GitIssueListScope
    let state: GitCLIState
    let repo: GitRepo?
    let limit: Int
}

enum GitCLIReviewEvent: String, Equatable, Sendable {
    case approve
    case requestChanges = "request-changes"
    case comment

    var rawFlag: String {
        "--\(rawValue)"
    }
}

enum GitCLIMergeMethod: String, CaseIterable, Equatable, Sendable {
    case merge
    case squash
    case rebase
}

enum GitCLIHelpTopic: String, CaseIterable, Equatable, Sendable {
    case issues
    case pr
    case mr
    case hosts
}

enum GitCommand: Equatable, Sendable {
    case authStatus
    case issueList(GitIssueListOptions)
    case issueView(repo: GitRepo, number: Int)
    case issueCreate(repo: GitRepo, title: String, body: String?, labels: [String], assignMe: Bool)
    case issueComment(repo: GitRepo, number: Int, body: String)
    case issueState(repo: GitRepo, number: Int, change: GitCLIStateChange)
    case changeRequestList(repo: GitRepo, state: GitCLIState, limit: Int)
    case changeRequestView(repo: GitRepo, number: Int)
    case changeRequestCreate(repo: GitRepo, title: String, body: String?, head: String, base: String, draft: Bool)
    case changeRequestComment(repo: GitRepo, number: Int, body: String)
    case changeRequestReview(repo: GitRepo, number: Int, event: GitCLIReviewEvent, body: String?)
    case changeRequestMerge(repo: GitRepo, number: Int, method: GitCLIMergeMethod)
    case changeRequestState(repo: GitRepo, number: Int, change: GitCLIStateChange)
    case help(GitCLIHelpTopic?)
}

struct GitInvocation: Equatable, Sendable {
    let program: GitCLIProgram?
    let host: GitHost?
    let command: GitCommand
}

enum GitHostSelection {
    static func resolve(
        selector: String?,
        hosts: [GitHost],
        activeHostID: UUID? = nil
    ) -> Result<GitHost, GitError> {
        guard !hosts.isEmpty else { return .failure(.hostMissing) }
        guard let selector else {
            if let activeHostID,
               let active = hosts.first(where: { $0.id == activeHostID }) {
                return .success(active)
            }
            return .success(hosts[0])
        }
        let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.hostMissing) }
        let lower = trimmed.lowercased()
        if let byName = hosts.first(where: {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lower
        }) {
            return .success(byName)
        }
        if let normalized = GitHostURL.normalize(trimmed),
           let byURL = hosts.first(where: { $0.baseURL == normalized }) {
            return .success(byURL)
        }
        let selectorHost = GitHostURL.displayHost(trimmed).lowercased()
        if let byHost = hosts.first(where: {
            GitHostURL.displayHost($0.baseURL).lowercased() == selectorHost
        }) {
            return .success(byHost)
        }
        return .failure(.hostMissing)
    }
}

enum GitCLIParser {
    private struct Scanned {
        var positionals: [String] = []
        var booleans: Set<String> = []
        var strings: [String: String] = [:]
        var labels: [String] = []
        var flagOrder: [String] = []
    }

    private static let booleanFlags: Set<String> = [
        "--assigned", "--all", "--draft", "--approve", "--request-changes", "--comment"
    ]
    private static let valueFlags: Set<String> = [
        "--host", "--repo", "--limit", "--state", "--title", "--body", "--label",
        "--assignee", "--head", "--source", "--base", "--target", "--description", "--method"
    ]

    static func parse(
        line: String,
        hosts: [GitHost],
        activeHostID: UUID? = nil
    ) -> Result<GitInvocation, GitError> {
        let tokens: [String]
        switch GitCLITokenizer.tokenize(line) {
        case .success(let value):
            tokens = value
        case .failure(let error):
            return .failure(error)
        }
        guard let first = tokens.first else { return .failure(.usage(.empty)) }

        let program: GitCLIProgram?
        let rest: [String]
        if first == "help" {
            program = nil
            rest = Array(tokens.dropFirst())
        } else if let parsedProgram = GitCLIProgram(rawValue: first) {
            program = parsedProgram
            rest = Array(tokens.dropFirst())
            if rest.isEmpty { return .failure(.usage(.empty)) }
        } else {
            return .failure(.usage(.unknownProgram(first)))
        }

        let scanResult = scan(rest)
        guard let scanned = try? scanResult.get() else {
            if case .failure(let error) = scanResult { return .failure(error) }
            return .failure(.usage(.empty))
        }

        if program == nil || scanned.positionals.first == "help" {
            return parseHelp(program: program, scanned: scanned)
        }

        guard let resolvedProgram = program else {
            return .failure(.usage(.unknownProgram(first)))
        }
        guard let verb = scanned.positionals.first else {
            if let rawHost = scanned.strings["--host"], trim(rawHost).isEmpty {
                return .failure(.usage(.missingRequired("--host")))
            }
            return .failure(.usage(.empty))
        }

        let issueActions: Set<String> = ["list", "view", "create", "comment", "close", "reopen"]
        let changeActions: Set<String> = [
            "list", "view", "create", "comment", "review", "merge", "close", "reopen"
        ]
        let action: String
        switch verb {
        case "auth":
            guard let second = scanned.positionals.dropFirst().first else {
                return .failure(.usage(.unknownCommand("auth")))
            }
            guard second == "status" else {
                return .failure(.usage(.unknownCommand("auth \(second)")))
            }
            action = "auth.status"
        case "issue":
            guard let second = scanned.positionals.dropFirst().first else {
                return .failure(.usage(.unknownCommand("issue")))
            }
            guard issueActions.contains(second) else {
                return .failure(.usage(.unknownCommand("issue \(second)")))
            }
            action = "issue.\(second)"
        case "pr", "mr":
            guard let second = scanned.positionals.dropFirst().first else {
                return .failure(.usage(.unknownCommand(verb)))
            }
            guard changeActions.contains(second) else {
                return .failure(.usage(.unknownCommand("\(verb) \(second)")))
            }
            action = "change.\(second)"
        default:
            return .failure(.usage(.unknownCommand(verb)))
        }

        let allowed: Set<String>
        switch action {
        case "auth.status":
            allowed = ["--host"]
        case "issue.list":
            allowed = ["--host", "--repo", "--limit", "--assigned", "--all", "--state"]
        case "issue.view", "issue.close", "issue.reopen",
             "change.view", "change.close", "change.reopen":
            allowed = ["--host", "--repo"]
        case "issue.create":
            allowed = ["--host", "--repo", "--title", "--body", "--label", "--assignee"]
        case "issue.comment":
            allowed = ["--host", "--repo", "--body"]
        case "change.list":
            allowed = ["--host", "--repo", "--state", "--limit"]
        case "change.create":
            allowed = [
                "--host", "--repo", "--title", "--head", "--source", "--base",
                "--target", "--body", "--description", "--draft"
            ]
        case "change.comment":
            allowed = ["--host", "--repo", "--body"]
        case "change.review":
            allowed = ["--host", "--repo", "--approve", "--request-changes", "--comment", "--body"]
        case "change.merge":
            allowed = ["--host", "--repo", "--method"]
        default:
            allowed = ["--host"]
        }
        for flag in scanned.flagOrder where !allowed.contains(flag) {
            return .failure(.usage(.unknownFlag(flag)))
        }

        let numberActions: Set<String> = [
            "issue.view", "issue.comment", "issue.close", "issue.reopen",
            "change.view", "change.comment", "change.review", "change.merge",
            "change.close", "change.reopen"
        ]
        let otherActions: Set<String> = [
            "auth.status", "issue.list", "issue.create", "change.list", "change.create"
        ]
        var number: Int?
        if numberActions.contains(action) {
            guard scanned.positionals.count >= 3 else {
                return .failure(.usage(.missingNumber))
            }
            let rawNumber = scanned.positionals[2]
            guard let parsed = parsePositiveInt(rawNumber) else {
                return .failure(.usage(.invalidNumber(rawNumber)))
            }
            number = parsed
            if scanned.positionals.count > 3 {
                return .failure(.usage(.unexpectedArgument(scanned.positionals[3])))
            }
        } else if otherActions.contains(action) {
            if scanned.positionals.count > 2 {
                return .failure(.usage(.unexpectedArgument(scanned.positionals[2])))
            }
        }

        var selector: String?
        if let rawHost = scanned.strings["--host"] {
            let trimmed = trim(rawHost)
            guard !trimmed.isEmpty else {
                return .failure(.usage(.missingRequired("--host")))
            }
            selector = trimmed
        }
        let host: GitHost
        switch GitHostSelection.resolve(selector: selector, hosts: hosts, activeHostID: activeHostID) {
        case .success(let value):
            host = value
        case .failure(let error):
            return .failure(error)
        }
        guard resolvedProgram.provider == host.provider else {
            return .failure(.providerMismatch(
                program: resolvedProgram.rawValue,
                provider: host.provider
            ))
        }

        let command: GitCommand
        switch action {
        case "auth.status":
            command = .authStatus

        case "issue.list":
            switch buildIssueList(scanned: scanned, host: host) {
            case .success(let value):
                command = value
            case .failure(let error):
                return .failure(error)
            }

        case "issue.view":
            guard let repo = repoOrError(scanned: scanned, host: host, required: true).0 else {
                return .failure(repoOrError(scanned: scanned, host: host, required: true).1 ?? .usage(.missingRequired("--repo")))
            }
            guard let number else { return .failure(.usage(.missingNumber)) }
            command = .issueView(repo: repo, number: number)

        case "issue.create":
            guard let title = optionalTrimmed(scanned, "--title"), !title.isEmpty else {
                return .failure(.usage(.missingRequired("--title")))
            }
            var labels: [String] = []
            for rawLabel in scanned.labels {
                let trimmed = trim(rawLabel)
                guard !trimmed.isEmpty else {
                    return .failure(.usage(.invalidValue(flag: "--label", value: rawLabel)))
                }
                labels.append(trimmed)
            }
            var assignMe = false
            if let rawAssignee = scanned.strings["--assignee"] {
                guard trim(rawAssignee) == "@me" else {
                    return .failure(.usage(.assigneeNotMe(rawAssignee)))
                }
                assignMe = true
            }
            let body = optionalBody(scanned, flag: "--body")
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            command = .issueCreate(
                repo: repo,
                title: title,
                body: body,
                labels: labels,
                assignMe: assignMe
            )

        case "issue.comment":
            guard let number else { return .failure(.usage(.missingNumber)) }
            guard let rawBody = scanned.strings["--body"], !trim(rawBody).isEmpty else {
                return .failure(.usage(.missingRequired("--body")))
            }
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            command = .issueComment(repo: repo, number: number, body: rawBody)

        case "issue.close", "issue.reopen":
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            guard let number else { return .failure(.usage(.missingNumber)) }
            command = .issueState(
                repo: repo,
                number: number,
                change: action == "issue.close" ? .close : .reopen
            )

        case "change.list":
            switch parseState(scanned) {
            case .failure(let error):
                return .failure(error)
            case .success(let state):
                switch parseLimit(scanned) {
                case .failure(let error):
                    return .failure(error)
                case .success(let limit):
                    let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
                    guard let repo = repoOutcome.0 else {
                        return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo")))
                    }
                    command = .changeRequestList(repo: repo, state: state, limit: limit)
                }
            }

        case "change.view":
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            guard let number else { return .failure(.usage(.missingNumber)) }
            command = .changeRequestView(repo: repo, number: number)

        case "change.create":
            switch buildChangeCreate(scanned: scanned, host: host) {
            case .success(let value):
                command = value
            case .failure(let error):
                return .failure(error)
            }

        case "change.comment":
            guard let number else { return .failure(.usage(.missingNumber)) }
            guard let rawBody = scanned.strings["--body"], !trim(rawBody).isEmpty else {
                return .failure(.usage(.missingRequired("--body")))
            }
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            command = .changeRequestComment(repo: repo, number: number, body: rawBody)

        case "change.review":
            guard let number else { return .failure(.usage(.missingNumber)) }
            let canonical = ["--approve", "--request-changes", "--comment"]
            let present = canonical.filter { scanned.booleans.contains($0) }
            if present.isEmpty { return .failure(.usage(.reviewEventRequired)) }
            if present.count > 1 {
                return .failure(.usage(.conflictingFlags(present[0], present[1])))
            }
            let event: GitCLIReviewEvent
            switch present[0] {
            case "--approve": event = .approve
            case "--request-changes": event = .requestChanges
            default: event = .comment
            }
            let body: String?
            if event == .requestChanges || event == .comment {
                guard let rawBody = scanned.strings["--body"], !trim(rawBody).isEmpty else {
                    return .failure(.usage(.reviewBodyRequired(event.rawFlag)))
                }
                body = rawBody
            } else {
                body = optionalBody(scanned, flag: "--body")
            }
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            command = .changeRequestReview(repo: repo, number: number, event: event, body: body)

        case "change.merge":
            guard let number else { return .failure(.usage(.missingNumber)) }
            switch parseMethod(scanned) {
            case .failure(let error):
                return .failure(error)
            case .success(let method):
                let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
                guard let repo = repoOutcome.0 else {
                    return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo")))
                }
                command = .changeRequestMerge(repo: repo, number: number, method: method)
            }

        case "change.close", "change.reopen":
            let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
            guard let repo = repoOutcome.0 else { return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo"))) }
            guard let number else { return .failure(.usage(.missingNumber)) }
            command = .changeRequestState(
                repo: repo,
                number: number,
                change: action == "change.close" ? .close : .reopen
            )

        default:
            return .failure(.usage(.unknownCommand(verb)))
        }

        return .success(GitInvocation(program: resolvedProgram, host: host, command: command))
    }

    // MARK: - Helpers

    private static func scan(_ tokens: [String]) -> Result<Scanned, GitError> {
        var scanned = Scanned()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if token.hasPrefix("-") {
                let name: String
                let inlineValue: String?
                if token.hasPrefix("--"), let equals = token.firstIndex(of: "="), equals > token.startIndex {
                    name = String(token[..<equals])
                    inlineValue = String(token[token.index(after: equals)...])
                } else {
                    name = token
                    inlineValue = nil
                }
                if booleanFlags.contains(name) {
                    if let inlineValue {
                        return .failure(.usage(.invalidValue(flag: name, value: inlineValue)))
                    }
                    scanned.booleans.insert(name)
                    scanned.flagOrder.append(name)
                    index += 1
                    continue
                }
                if valueFlags.contains(name) {
                    let value: String
                    if let inlineValue {
                        value = inlineValue
                        index += 1
                    } else {
                        guard index + 1 < tokens.count else {
                            return .failure(.usage(.missingValue(name)))
                        }
                        value = tokens[index + 1]
                        index += 2
                    }
                    if name == "--label" {
                        scanned.labels.append(value)
                    } else {
                        scanned.strings[name] = value
                    }
                    scanned.flagOrder.append(name)
                    continue
                }
                return .failure(.usage(.unknownFlag(name)))
            }
            scanned.positionals.append(token)
            index += 1
        }
        return .success(scanned)
    }

    private static func parseHelp(program: GitCLIProgram?, scanned: Scanned) -> Result<GitInvocation, GitError> {
        if let flag = scanned.flagOrder.first {
            return .failure(.usage(.unknownFlag(flag)))
        }
        let args = program == nil ? scanned.positionals : Array(scanned.positionals.dropFirst())
        guard args.count <= 1 else {
            return .failure(.usage(.unexpectedArgument(args[1])))
        }
        var topic: GitCLIHelpTopic?
        if let firstArg = args.first {
            guard let parsed = GitCLIHelpTopic(rawValue: firstArg) else {
                return .failure(.usage(.invalidValue(flag: "help", value: firstArg)))
            }
            topic = parsed
        }
        return .success(GitInvocation(program: program, host: nil, command: .help(topic)))
    }

    private static func buildIssueList(scanned: Scanned, host: GitHost) -> Result<GitCommand, GitError> {
        if scanned.booleans.contains("--assigned") && scanned.booleans.contains("--all") {
            return .failure(.usage(.conflictingFlags("--assigned", "--all")))
        }
        let scope: GitIssueListScope = scanned.booleans.contains("--all") ? .all : .assigned
        switch parseState(scanned) {
        case .failure(let error):
            return .failure(error)
        case .success(let state):
            switch parseLimit(scanned) {
            case .failure(let error):
                return .failure(error)
            case .success(let limit):
                let repoOutcome = repoOrError(scanned: scanned, host: host, required: false)
                if let error = repoOutcome.1 { return .failure(error) }
                return .success(.issueList(GitIssueListOptions(
                    scope: scope,
                    state: state,
                    repo: repoOutcome.0,
                    limit: limit
                )))
            }
        }
    }

    private static func buildChangeCreate(scanned: Scanned, host: GitHost) -> Result<GitCommand, GitError> {
        guard let title = optionalTrimmed(scanned, "--title"), !title.isEmpty else {
            return .failure(.usage(.missingRequired("--title")))
        }
        if scanned.strings["--head"] != nil && scanned.strings["--source"] != nil {
            return .failure(.usage(.conflictingFlags("--head", "--source")))
        }
        guard let head = optionalTrimmed(scanned, "--head") ?? optionalTrimmed(scanned, "--source"),
              !head.isEmpty
        else {
            return .failure(.usage(.missingRequired("--head/--source")))
        }
        if scanned.strings["--base"] != nil && scanned.strings["--target"] != nil {
            return .failure(.usage(.conflictingFlags("--base", "--target")))
        }
        guard let base = optionalTrimmed(scanned, "--base") ?? optionalTrimmed(scanned, "--target"),
              !base.isEmpty
        else {
            return .failure(.usage(.missingRequired("--base/--target")))
        }
        if scanned.strings["--body"] != nil && scanned.strings["--description"] != nil {
            return .failure(.usage(.conflictingFlags("--body", "--description")))
        }
        let body = optionalBody(scanned, flag: "--body") ?? optionalBody(scanned, flag: "--description")
        let draft = scanned.booleans.contains("--draft")
        let repoOutcome = repoOrError(scanned: scanned, host: host, required: true)
        guard let repo = repoOutcome.0 else {
            return .failure(repoOutcome.1 ?? .usage(.missingRequired("--repo")))
        }
        return .success(.changeRequestCreate(
            repo: repo,
            title: title,
            body: body,
            head: head,
            base: base,
            draft: draft
        ))
    }

    private static func repoOrError(
        scanned: Scanned,
        host: GitHost,
        required: Bool
    ) -> (GitRepo?, GitError?) {
        guard let raw = scanned.strings["--repo"] else {
            return required ? (nil, .usage(.missingRequired("--repo"))) : (nil, nil)
        }
        let trimmed = trim(raw)
        guard !trimmed.isEmpty else {
            return (nil, .usage(.missingRequired("--repo")))
        }
        switch GitHostURL.parseRepoURL(trimmed, provider: host.provider, hostBaseURL: host.baseURL) {
        case .success(let repo):
            return (repo, nil)
        case .failure(let error):
            return (nil, error)
        }
    }

    private static func parseState(_ scanned: Scanned) -> Result<GitCLIState, GitError> {
        guard let raw = scanned.strings["--state"] else { return .success(.open) }
        let trimmed = trim(raw)
        guard let state = GitCLIState(rawValue: trimmed) else {
            return .failure(.usage(.invalidValue(flag: "--state", value: raw)))
        }
        return .success(state)
    }

    private static func parseLimit(_ scanned: Scanned) -> Result<Int, GitError> {
        guard let raw = scanned.strings["--limit"] else { return .success(20) }
        let trimmed = trim(raw)
        guard let value = parsePositiveInt(trimmed), value <= 100 else {
            return .failure(.usage(.invalidValue(flag: "--limit", value: raw)))
        }
        return .success(value)
    }

    private static func parseMethod(_ scanned: Scanned) -> Result<GitCLIMergeMethod, GitError> {
        guard let raw = scanned.strings["--method"] else { return .success(.merge) }
        let trimmed = trim(raw)
        guard let method = GitCLIMergeMethod(rawValue: trimmed) else {
            return .failure(.usage(.invalidValue(flag: "--method", value: raw)))
        }
        return .success(method)
    }

    private static func optionalTrimmed(_ scanned: Scanned, _ flag: String) -> String? {
        guard let raw = scanned.strings[flag] else { return nil }
        return trim(raw)
    }

    private static func optionalBody(_ scanned: Scanned, flag: String) -> String? {
        guard let raw = scanned.strings[flag] else { return nil }
        return trim(raw).isEmpty ? nil : raw
    }

    private static func trim(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parsePositiveInt(_ raw: String) -> Int? {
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
