import Foundation

struct GitIssue: Identifiable, Equatable, Sendable {
    var id: Int { number }
    let number: Int
    let title: String
    let state: String          // normalized: "open" | "closed" (others raw)
    let body: String           // "" when absent/null
    let author: String         // "" when absent
    let assignees: [String]    // [] when absent
    let labels: [String]       // [] when absent
    let repo: String           // "" when unknown
    let url: String            // "" when absent
    let isPullRequest: Bool
    let updatedAt: String?
}

struct GitChangeRequest: Identifiable, Equatable, Sendable {
    var id: Int { number }
    let number: Int
    let title: String
    let state: String          // normalized: "open" | "closed" | "merged"
    let body: String
    let author: String
    let assignees: [String]
    let sourceBranch: String   // "" when absent
    let targetBranch: String   // "" when absent
    let repo: String
    let url: String
    let draft: Bool
    let merged: Bool
    let updatedAt: String?
}

struct GitComment: Identifiable, Equatable, Sendable {
    let id: String
    let author: String         // "" when absent
    let body: String
    let createdAt: String?
    let url: String?           // nil when absent
}

enum GitResponseParser {
    static func issues(
        _ data: Data,
        provider: GitProvider,
        includePullRequests: Bool = false
    ) -> [GitIssue]? {
        guard let value = JSONValue.parse(data),
              let array = value.arrayValue
        else {
            return nil
        }
        let parsed = array.compactMap { parseIssueObject($0, provider: provider) }
        if provider == .github && !includePullRequests {
            return parsed.filter { !$0.isPullRequest }
        }
        return parsed
    }

    static func issue(_ data: Data, provider: GitProvider) -> GitIssue? {
        guard let value = JSONValue.parse(data) else { return nil }
        return parseIssueObject(value, provider: provider)
    }

    static func changeRequests(_ data: Data, provider: GitProvider) -> [GitChangeRequest]? {
        guard let value = JSONValue.parse(data),
              let array = value.arrayValue
        else {
            return nil
        }
        return array.compactMap { parseChangeRequestObject($0, provider: provider) }
    }

    static func changeRequest(_ data: Data, provider: GitProvider) -> GitChangeRequest? {
        guard let value = JSONValue.parse(data) else { return nil }
        return parseChangeRequestObject(value, provider: provider)
    }

    static func comments(_ data: Data, provider: GitProvider) -> [GitComment]? {
        guard let value = JSONValue.parse(data),
              let array = value.arrayValue
        else {
            return nil
        }
        return array.compactMap { parseCommentObject($0, provider: provider) }
    }

    // MARK: - Strict numbers

    static func strictInt(_ value: JSONValue?) -> Int? {
        guard let value,
              case .number(let double) = value,
              double.isFinite,
              double == double.rounded(),
              abs(double) <= 9_007_199_254_740_992
        else {
            return nil
        }
        return Int(double)
    }

    private static func gitlabNumber(_ object: [String: JSONValue]) -> Int? {
        if let iidValue = object["iid"] {
            if case .null = iidValue {
                // Fall through to id when iid is null.
            } else {
                return strictInt(iidValue)
            }
        }
        return strictInt(object["id"])
    }

    private static func isNonNull(_ value: JSONValue?) -> Bool {
        guard let value else { return false }
        if case .null = value { return false }
        return true
    }

    // MARK: - Objects

    private static func parseIssueObject(_ value: JSONValue, provider: GitProvider) -> GitIssue? {
        guard let object = value.objectValue else { return nil }
        switch provider {
        case .github:
            guard let number = strictInt(object["number"]) else { return nil }
            let state = (object["state"]?.stringValue ?? "").lowercased()
            let author = object["user"]?["login"]?.stringValue ?? ""
            let assignees = stringList(object["assignees"], key: "login")
            let labels = stringList(object["labels"], key: "name")
            let url = object["html_url"]?.stringValue ?? ""
            return GitIssue(
                number: number,
                title: object["title"]?.stringValue ?? "",
                state: state,
                body: object["body"]?.stringValue ?? "",
                author: author,
                assignees: assignees,
                labels: labels,
                repo: githubRepo(object: object, url: url),
                url: url,
                isPullRequest: object["pull_request"] != nil,
                updatedAt: object["updated_at"]?.stringValue
            )
        case .gitlab:
            guard let number = gitlabNumber(object) else { return nil }
            let rawState = object["state"]?.stringValue ?? ""
            let state = rawState == "opened" ? "open" : rawState
            let author = object["author"]?["username"]?.stringValue ?? ""
            let assignees = stringList(object["assignees"], key: "username")
            let labels = stringList(object["labels"], key: "name")
            let repo = gitlabRepo(object["references"]?["full"]?.stringValue, separator: "#")
            return GitIssue(
                number: number,
                title: object["title"]?.stringValue ?? "",
                state: state,
                body: object["description"]?.stringValue ?? "",
                author: author,
                assignees: assignees,
                labels: labels,
                repo: repo,
                url: object["web_url"]?.stringValue ?? "",
                isPullRequest: false,
                updatedAt: object["updated_at"]?.stringValue
            )
        }
    }

    private static func parseChangeRequestObject(
        _ value: JSONValue,
        provider: GitProvider
    ) -> GitChangeRequest? {
        guard let object = value.objectValue else { return nil }
        switch provider {
        case .github:
            guard let number = strictInt(object["number"]) else { return nil }
            let mergedFlag = object["merged"]?.boolValue ?? false
            let merged = mergedFlag || isNonNull(object["merged_at"])
            let rawState = (object["state"]?.stringValue ?? "").lowercased()
            let state = merged ? "merged" : rawState
            let url = object["html_url"]?.stringValue ?? ""
            let fullName = object["base"]?["repo"]?["full_name"]?.stringValue ?? ""
            let repo = fullName.isEmpty ? githubRepo(object: object, url: url) : fullName
            return GitChangeRequest(
                number: number,
                title: object["title"]?.stringValue ?? "",
                state: state,
                body: object["body"]?.stringValue ?? "",
                author: object["user"]?["login"]?.stringValue ?? "",
                assignees: stringList(object["assignees"], key: "login"),
                sourceBranch: object["head"]?["ref"]?.stringValue ?? "",
                targetBranch: object["base"]?["ref"]?.stringValue ?? "",
                repo: repo,
                url: url,
                draft: object["draft"]?.boolValue ?? false,
                merged: merged,
                updatedAt: object["updated_at"]?.stringValue
            )
        case .gitlab:
            guard let number = gitlabNumber(object) else { return nil }
            let rawState = object["state"]?.stringValue ?? ""
            let state = rawState == "opened" ? "open" : rawState
            let title = object["title"]?.stringValue ?? ""
            let titleLower = title.lowercased()
            let draftBool = object["draft"]?.boolValue ?? object["work_in_progress"]?.boolValue
            let draft = draftBool ?? (titleLower.hasPrefix("draft:") || titleLower.hasPrefix("wip:"))
            let merged = state == "merged" || isNonNull(object["merged_at"])
            return GitChangeRequest(
                number: number,
                title: title,
                state: state,
                body: object["description"]?.stringValue ?? "",
                author: object["author"]?["username"]?.stringValue ?? "",
                assignees: stringList(object["assignees"], key: "username"),
                sourceBranch: object["source_branch"]?.stringValue ?? "",
                targetBranch: object["target_branch"]?.stringValue ?? "",
                repo: gitlabRepo(object["references"]?["full"]?.stringValue, separator: "!"),
                url: object["web_url"]?.stringValue ?? "",
                draft: draft,
                merged: merged,
                updatedAt: object["updated_at"]?.stringValue
            )
        }
    }

    private static func parseCommentObject(_ value: JSONValue, provider: GitProvider) -> GitComment? {
        guard let object = value.objectValue else { return nil }
        let id: String
        if let rawID = object["id"] {
            if case .number = rawID {
                guard let number = strictInt(rawID) else { return nil }
                id = String(number)
            } else if let text = rawID.stringValue, !text.isEmpty {
                id = text
            } else {
                return nil
            }
        } else {
            return nil
        }
        switch provider {
        case .github:
            return GitComment(
                id: id,
                author: object["user"]?["login"]?.stringValue ?? "",
                body: object["body"]?.stringValue ?? "",
                createdAt: object["created_at"]?.stringValue,
                url: object["html_url"]?.stringValue
            )
        case .gitlab:
            return GitComment(
                id: id,
                author: object["author"]?["username"]?.stringValue ?? "",
                body: object["body"]?.stringValue ?? "",
                createdAt: object["created_at"]?.stringValue,
                url: object["web_url"]?.stringValue
            )
        }
    }

    private static func stringList(_ value: JSONValue?, key: String) -> [String] {
        guard let array = value?.arrayValue else { return [] }
        return array.compactMap { item in
            if let nested = item[key]?.stringValue {
                return nested
            }
            return item.stringValue
        }
    }

    private static func githubRepo(object: [String: JSONValue], url: String) -> String {
        if let repoURL = object["repository_url"]?.stringValue,
           let path = URL(string: repoURL)?.path {
            let prefix = "/repos/"
            if path.hasPrefix(prefix) {
                let rest = String(path.dropFirst(prefix.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !rest.isEmpty { return rest }
            }
        }
        if !url.isEmpty, let path = URL(string: url)?.path {
            let segments = path.split(separator: "/").prefix(2).map(String.init)
            if segments.count == 2 {
                return segments.joined(separator: "/")
            }
        }
        return ""
    }

    private static func gitlabRepo(_ reference: String?, separator: Character) -> String {
        guard let reference else { return "" }
        let head = reference.split(separator: separator, maxSplits: 1).first.map(String.init) ?? ""
        var trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix("/") {
            trimmed.removeFirst()
        }
        return trimmed
    }
}

struct GitOutputLine: Equatable, Sendable {
    enum Style: String, Equatable, Sendable {
        case plain
        case heading
        case muted
        case success
        case error
        case link
    }

    let style: Style
    let text: String

    init(style: Style, text: String) {
        self.style = style
        self.text = text
    }
}

enum GitOutputFormatter {
    static func error(_ error: GitError) -> [GitOutputLine] {
        [GitOutputLine(style: .error, text: "error: \(error.errorDescription ?? "")")]
    }

    static func redacted(_ lines: [GitOutputLine], token: String) -> [GitOutputLine] {
        if token.isEmpty || token == "demo" {
            return lines
        }
        return lines.map { line in
            GitOutputLine(
                style: line.style,
                text: line.text.replacingOccurrences(of: token, with: "***")
            )
        }
    }

    static func authStatus(host: GitHost, account: GitAccount) -> [GitOutputLine] {
        var status = "@\(account.login)"
        if let name = account.name, !name.isEmpty {
            status += " · \(name)"
        }
        return [
            GitOutputLine(style: .heading, text: host.displayName),
            GitOutputLine(
                style: .plain,
                text: "\(host.provider.displayName) · \(GitHostURL.displayHost(host.baseURL))"
            ),
            GitOutputLine(style: .success, text: status)
        ]
    }

    static func issueList(_ issues: [GitIssue]) -> [GitOutputLine] {
        if issues.isEmpty {
            return [GitOutputLine(style: .muted, text: L("No hay incidencias.", "No issues."))]
        }
        return issues.map { issue in
            GitOutputLine(
                style: .plain,
                text: "#\(issue.number)  \(issue.state.lowercased())  \(collapsedTitle(issue.title))  \(repoText(issue.repo))  \(assigneesText(issue.assignees))"
            )
        }
    }

    static func changeRequestList(_ items: [GitChangeRequest]) -> [GitOutputLine] {
        if items.isEmpty {
            return [GitOutputLine(style: .muted, text: L("No hay MR/PR.", "No MRs/PRs."))]
        }
        return items.map { item in
            GitOutputLine(
                style: .plain,
                text: "#\(item.number)  \(item.state.lowercased())  \(collapsedTitle(item.title))  \(repoText(item.repo))  \(assigneesText(item.assignees))"
            )
        }
    }

    static func issueView(_ issue: GitIssue, comments: [GitComment]) -> [GitOutputLine] {
        var lines: [GitOutputLine] = []
        lines.append(GitOutputLine(
            style: .heading,
            text: "#\(issue.number) \(collapsedTitle(issue.title))"
        ))
        lines.append(metaLine(
            state: issue.state,
            author: issue.author,
            repo: issue.repo
        ))
        if !issue.labels.isEmpty {
            let joined = issue.labels.joined(separator: ", ")
            lines.append(GitOutputLine(
                style: .plain,
                text: L("Etiquetas: \(joined)", "Labels: \(joined)")
            ))
        }
        if !issue.assignees.isEmpty {
            let text = assigneesText(issue.assignees)
            lines.append(GitOutputLine(
                style: .plain,
                text: L("Asignados: \(text)", "Assignees: \(text)")
            ))
        }
        if !issue.url.isEmpty {
            lines.append(GitOutputLine(style: .link, text: issue.url))
        }
        lines.append(GitOutputLine(style: .plain, text: ""))
        lines.append(contentsOf: bodyLines(issue.body))
        if !comments.isEmpty {
            let displayed = min(comments.count, 50)
            lines.append(GitOutputLine(
                style: .heading,
                text: L("Comentarios (\(displayed))", "Comments (\(displayed))")
            ))
            for comment in comments.prefix(50) {
                var meta = authorText(comment.author)
                if let createdAt = comment.createdAt, !createdAt.isEmpty {
                    meta += " · \(createdAt)"
                }
                lines.append(GitOutputLine(style: .muted, text: meta))
                let body = comment.body.isEmpty ? L("(vacío)", "(empty)") : comment.body
                lines.append(GitOutputLine(style: .plain, text: body))
            }
        }
        return lines
    }

    static func changeRequestView(_ item: GitChangeRequest) -> [GitOutputLine] {
        var lines: [GitOutputLine] = []
        lines.append(GitOutputLine(
            style: .heading,
            text: "#\(item.number) \(collapsedTitle(item.title))"
        ))
        lines.append(metaLine(state: item.state, author: item.author, repo: item.repo))
        let source = branchText(item.sourceBranch)
        let target = branchText(item.targetBranch)
        lines.append(GitOutputLine(
            style: .plain,
            text: L("Ramas: \(source) → \(target)", "Branches: \(source) → \(target)")
        ))
        if !item.assignees.isEmpty {
            let text = assigneesText(item.assignees)
            lines.append(GitOutputLine(
                style: .plain,
                text: L("Asignados: \(text)", "Assignees: \(text)")
            ))
        }
        if !item.url.isEmpty {
            lines.append(GitOutputLine(style: .link, text: item.url))
        }
        lines.append(GitOutputLine(style: .plain, text: ""))
        lines.append(contentsOf: bodyLines(item.body))
        return lines
    }

    static func issueCreated(_ issue: GitIssue, url: String) -> [GitOutputLine] {
        [GitOutputLine(
            style: .success,
            text: L(
                "Incidencia #\(issue.number) creada. \(url)",
                "Issue #\(issue.number) created. \(url)"
            )
        )]
    }

    static func changeRequestCreated(_ item: GitChangeRequest, url: String) -> [GitOutputLine] {
        [GitOutputLine(
            style: .success,
            text: L(
                "MR/PR #\(item.number) creado. \(url)",
                "MR/PR #\(item.number) created. \(url)"
            )
        )]
    }

    static func commented(number: Int, url: String) -> [GitOutputLine] {
        [GitOutputLine(
            style: .success,
            text: L(
                "Comentario añadido a #\(number). \(url)",
                "Comment added to #\(number). \(url)"
            )
        )]
    }

    static func stateChanged(number: Int, url: String, change: GitCLIStateChange) -> [GitOutputLine] {
        let text: String
        switch change {
        case .close:
            text = L(
                "Estado de #\(number): cerrado. \(url)",
                "State of #\(number): closed. \(url)"
            )
        case .reopen:
            text = L(
                "Estado de #\(number): abierto. \(url)",
                "State of #\(number): open. \(url)"
            )
        }
        return [GitOutputLine(style: .success, text: text)]
    }

    static func reviewed(number: Int, url: String, event: GitCLIReviewEvent) -> [GitOutputLine] {
        let text: String
        switch event {
        case .approve:
            text = L(
                "Revisión de #\(number): aprobada. \(url)",
                "Review of #\(number): approved. \(url)"
            )
        case .requestChanges:
            text = L(
                "Revisión de #\(number): cambios solicitados. \(url)",
                "Review of #\(number): changes requested. \(url)"
            )
        case .comment:
            text = L(
                "Revisión de #\(number): comentario. \(url)",
                "Review of #\(number): comment. \(url)"
            )
        }
        return [GitOutputLine(style: .success, text: text)]
    }

    static func merged(number: Int, url: String, method: GitCLIMergeMethod) -> [GitOutputLine] {
        [GitOutputLine(
            style: .success,
            text: L(
                "#\(number) fusionado (\(method.rawValue)). \(url)",
                "#\(number) merged (\(method.rawValue)). \(url)"
            )
        )]
    }

    static func webURL(host: GitHost, repo: GitRepo, number: Int, isChangeRequest: Bool) -> String {
        switch host.provider {
        case .github:
            let kind = isChangeRequest ? "pull" : "issues"
            return "\(host.baseURL)/\(repo.path)/\(kind)/\(number)"
        case .gitlab:
            let kind = isChangeRequest ? "merge_requests" : "issues"
            return "\(host.baseURL)/\(repo.path)/-/\(kind)/\(number)"
        }
    }

    static func help(_ topic: GitCLIHelpTopic?) -> [GitOutputLine] {
        var lines: [GitOutputLine] = []
        switch topic {
        case .none:
            lines.append(GitOutputLine(
                style: .heading,
                text: L("Ayuda de Git CLI", "Git CLI help")
            ))
            lines.append(GitOutputLine(
                style: .plain,
                text: L(
                    "Comandos: gh (GitHub) o glab (GitLab). Usa help <tema>: issues, pr, mr, hosts.",
                    "Commands: gh (GitHub) or glab (GitLab). Use help <topic>: issues, pr, mr, hosts."
                )
            ))
            lines.append(contentsOf: exampleLines([
                "gh issue list",
                "glab issue list --state all",
                "gh help issues",
                "gh help pr",
                "gh help hosts"
            ]))
        case .issues:
            lines.append(GitOutputLine(
                style: .heading,
                text: L("Incidencia: comandos", "Issues: commands")
            ))
            lines.append(GitOutputLine(
                style: .plain,
                text: L(
                    "Sin --repo lista incidencias asignadas a ti en todo el host; con --repo usa el proyecto.",
                    "Without --repo it lists issues assigned to you across the host; with --repo it uses the project."
                )
            ))
            lines.append(contentsOf: exampleLines([
                "gh issue list",
                "gh issue list --all --state closed --limit 5",
                "glab issue list --repo group/sub/project",
                "gh issue view 12 --repo owner/repo",
                "gh issue create --repo owner/repo --title \"Bug\" --body \"Detalles\" --label bug --assignee @me",
                "gh issue comment 12 --repo owner/repo --body \"Hola\"",
                "gh issue close 12 --repo owner/repo",
                "gh issue reopen 12 --repo owner/repo"
            ]))
        case .pr, .mr:
            lines.append(GitOutputLine(
                style: .heading,
                text: L(
                    "Merge requests / pull requests: comandos",
                    "Merge requests / pull requests: commands"
                )
            ))
            lines.append(GitOutputLine(
                style: .plain,
                text: L(
                    "GitLab no permite solicitar cambios ni rebase por API; --request-changes y --method rebase solo funcionan en GitHub.",
                    "GitLab does not support requesting changes or rebase through its API; --request-changes and --method rebase only work on GitHub."
                )
            ))
            lines.append(contentsOf: exampleLines([
                "gh pr list --repo owner/repo",
                "glab mr list --repo group/sub/project --state all",
                "gh pr view 12 --repo owner/repo",
                "gh pr create --repo owner/repo --title \"Título\" --head feat --base main",
                "gh pr comment 12 --repo owner/repo --body \"Hola\"",
                "gh pr review 12 --repo owner/repo --approve --body \"LGTM\"",
                "gh pr merge 12 --repo owner/repo --method squash",
                "gh pr close 12 --repo owner/repo"
            ]))
        case .hosts:
            lines.append(GitOutputLine(
                style: .heading,
                text: L("Hosts guardados", "Saved hosts")
            ))
            lines.append(GitOutputLine(
                style: .plain,
                text: L(
                    "--host elige un host guardado por nombre o dirección. Sin --host se usa el host activo. El token se guarda en el Llavero.",
                    "--host picks a saved host by name or address. Without --host the active host is used. The token is kept in the Keychain."
                )
            ))
            lines.append(contentsOf: exampleLines([
                "gh auth status --host Work",
                "gh issue list --host github.com"
            ]))
        }
        return lines
    }

    // MARK: - Helpers

    private static func exampleLines(_ examples: [String]) -> [GitOutputLine] {
        examples.map { GitOutputLine(style: .muted, text: $0) }
    }

    private static func metaLine(state: String, author: String, repo: String) -> GitOutputLine {
        let stateText = state.lowercased()
        let authorValue = authorText(author)
        let repoValue = repoText(repo)
        return GitOutputLine(
            style: .plain,
            text: L(
                "Estado: \(stateText) · Autor: \(authorValue) · Repo: \(repoValue)",
                "State: \(stateText) · Author: \(authorValue) · Repo: \(repoValue)"
            )
        )
    }

    private static func collapsedTitle(_ raw: String) -> String {
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.isEmpty {
            return L("(sin título)", "(untitled)")
        }
        if collapsed.count > 72 {
            return String(collapsed.prefix(71)) + "…"
        }
        return collapsed
    }

    private static func authorText(_ author: String) -> String {
        author.isEmpty ? "—" : "@\(author)"
    }

    private static func repoText(_ repo: String) -> String {
        repo.isEmpty ? "—" : repo
    }

    private static func assigneesText(_ assignees: [String]) -> String {
        assignees.isEmpty ? "—" : assignees.map { "@\($0)" }.joined(separator: ", ")
    }

    private static func branchText(_ branch: String) -> String {
        branch.isEmpty ? "—" : branch
    }

    private static func bodyLines(_ body: String) -> [GitOutputLine] {
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [GitOutputLine(
                style: .muted,
                text: L("(sin descripción)", "(no description)")
            )]
        }
        if body.count > 4000 {
            return [
                GitOutputLine(style: .plain, text: String(body.prefix(4000))),
                GitOutputLine(
                    style: .muted,
                    text: L(
                        "… (texto recortado a 4000 caracteres)",
                        "… (text truncated to 4000 characters)"
                    )
                )
            ]
        }
        return [GitOutputLine(style: .plain, text: body)]
    }
}
