import Foundation
import XCTest
@testable import QuackCodeCore

final class GitOutputFormatterTests: XCTestCase {
    private func issue(
        number: Int = 12,
        title: String = "Fix login",
        state: String = "open",
        body: String = "",
        author: String = "ana",
        assignees: [String] = ["ana", "bea"],
        labels: [String] = [],
        repo: String = "owner/repo",
        url: String = "",
        isPullRequest: Bool = false,
        updatedAt: String? = nil
    ) -> GitIssue {
        GitIssue(
            number: number,
            title: title,
            state: state,
            body: body,
            author: author,
            assignees: assignees,
            labels: labels,
            repo: repo,
            url: url,
            isPullRequest: isPullRequest,
            updatedAt: updatedAt
        )
    }

    private func changeRequest(
        number: Int = 4,
        title: String = "Arreglo antiguo",
        state: String = "merged",
        body: String = "",
        author: String = "ana",
        assignees: [String] = [],
        sourceBranch: String = "feat",
        targetBranch: String = "main",
        repo: String = "owner/repo",
        url: String = "",
        draft: Bool = false,
        merged: Bool = false,
        updatedAt: String? = nil
    ) -> GitChangeRequest {
        GitChangeRequest(
            number: number,
            title: title,
            state: state,
            body: body,
            author: author,
            assignees: assignees,
            sourceBranch: sourceBranch,
            targetBranch: targetBranch,
            repo: repo,
            url: url,
            draft: draft,
            merged: merged,
            updatedAt: updatedAt
        )
    }

    private func comment(
        id: String = "1",
        author: String = "bea",
        body: String = "Hola",
        createdAt: String? = "2026-12-20T12:00:00Z",
        url: String? = nil
    ) -> GitComment {
        GitComment(id: id, author: author, body: body, createdAt: createdAt, url: url)
    }

    // MARK: - 1. Issue list rows

    func testIssueListRows() {
        XCTAssertEqual(
            GitOutputFormatter.issueList([issue()]),
            [GitOutputLine(style: .plain, text: "#12  open  Fix login  owner/repo  @ana, @bea")]
        )

        let collapsed = issue(title: "  Fix \n  login\tnow  ", state: "CLOSED", repo: "group/app")
        XCTAssertEqual(
            GitOutputFormatter.issueList([collapsed]).first?.text,
            "#12  closed  Fix login now  group/app  @ana, @bea"
        )

        // Title cap: 73 chars -> first 71 + ellipsis = 72 characters
        let longTitle = String(repeating: "a", count: 73)
        let capped = GitOutputFormatter.issueList([issue(title: longTitle)]).first?.text ?? ""
        let expectedTitle = String(repeating: "a", count: 71) + "…"
        XCTAssertEqual(capped, "#12  open  \(expectedTitle)  owner/repo  @ana, @bea")

        // Exactly 72 characters is not truncated
        let exactTitle = String(repeating: "b", count: 72)
        XCTAssertTrue(
            GitOutputFormatter.issueList([issue(title: exactTitle)]).first?.text
                .contains(exactTitle) == true
        )

        withLanguage(.spanish) {
            XCTAssertEqual(
                GitOutputFormatter.issueList([issue(title: "  ", assignees: [], repo: "")]),
                [GitOutputLine(style: .plain, text: "#12  open  (sin título)  —  —")]
            )
            XCTAssertEqual(
                GitOutputFormatter.issueList([]),
                [GitOutputLine(style: .muted, text: "No hay incidencias.")]
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                GitOutputFormatter.issueList([issue(title: "\n", assignees: [], repo: "")]),
                [GitOutputLine(style: .plain, text: "#12  open  (untitled)  —  —")]
            )
            XCTAssertEqual(
                GitOutputFormatter.issueList([]),
                [GitOutputLine(style: .muted, text: "No issues.")]
            )
        }
    }

    // MARK: - 2. Change request rows

    func testChangeRequestListRowsAndMergedState() {
        XCTAssertEqual(
            GitOutputFormatter.changeRequestList([changeRequest()]),
            [GitOutputLine(style: .plain, text: "#4  merged  Arreglo antiguo  owner/repo  —")]
        )
        let openMR = changeRequest(
            number: 3,
            title: "Añadir función",
            state: "OPEN",
            assignees: ["demo"],
            repo: "group/app"
        )
        XCTAssertEqual(
            GitOutputFormatter.changeRequestList([openMR]),
            [GitOutputLine(style: .plain, text: "#3  open  Añadir función  group/app  @demo")]
        )
        withLanguage(.spanish) {
            XCTAssertEqual(
                GitOutputFormatter.changeRequestList([]),
                [GitOutputLine(style: .muted, text: "No hay MR/PR.")]
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                GitOutputFormatter.changeRequestList([]),
                [GitOutputLine(style: .muted, text: "No MRs/PRs.")]
            )
        }
    }

    // MARK: - 3. Issue view sections

    func testIssueViewSections() {
        let full = issue(
            number: 12,
            title: "Fix  login",
            state: "Open",
            body: "Cuerpo",
            author: "ana",
            assignees: ["ana", "bea"],
            labels: ["bug", "urgent"],
            repo: "owner/repo",
            url: "https://github.com/owner/repo/issues/12"
        )
        withLanguage(.spanish) {
            let lines = GitOutputFormatter.issueView(full, comments: [])
            XCTAssertEqual(lines, [
                GitOutputLine(style: .heading, text: "#12 Fix login"),
                GitOutputLine(style: .plain, text: "Estado: open · Autor: @ana · Repo: owner/repo"),
                GitOutputLine(style: .plain, text: "Etiquetas: bug, urgent"),
                GitOutputLine(style: .plain, text: "Asignados: @ana, @bea"),
                GitOutputLine(style: .link, text: "https://github.com/owner/repo/issues/12"),
                GitOutputLine(style: .plain, text: ""),
                GitOutputLine(style: .plain, text: "Cuerpo")
            ])
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.issueView(full, comments: [])
            XCTAssertEqual(lines[1], GitOutputLine(style: .plain, text: "State: open · Author: @ana · Repo: owner/repo"))
            XCTAssertEqual(lines[2], GitOutputLine(style: .plain, text: "Labels: bug, urgent"))
            XCTAssertEqual(lines[3], GitOutputLine(style: .plain, text: "Assignees: @ana, @bea"))
        }

        // Fallbacks and optional lines omitted
        let minimal = issue(
            number: 2,
            title: "",
            state: "closed",
            body: "   ",
            author: "",
            assignees: [],
            labels: [],
            repo: "",
            url: ""
        )
        withLanguage(.spanish) {
            let lines = GitOutputFormatter.issueView(minimal, comments: [])
            XCTAssertEqual(lines, [
                GitOutputLine(style: .heading, text: "#2 (sin título)"),
                GitOutputLine(style: .plain, text: "Estado: closed · Autor: — · Repo: —"),
                GitOutputLine(style: .plain, text: ""),
                GitOutputLine(style: .muted, text: "(sin descripción)")
            ])
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.issueView(minimal, comments: [])
            XCTAssertEqual(lines[1], GitOutputLine(style: .plain, text: "State: closed · Author: — · Repo: —"))
            XCTAssertEqual(lines[3], GitOutputLine(style: .muted, text: "(no description)"))
        }

        // Body cap pinned: 4000 exact -> unchanged, no note
        let body4000 = String(repeating: "x", count: 4000)
        let lines4000 = GitOutputFormatter.issueView(issue(body: body4000), comments: [])
        XCTAssertEqual(lines4000.filter { $0.style == .plain && $0.text.contains("x") }.map(\.text), [body4000])
        XCTAssertFalse(lines4000.contains { $0.style == .muted && $0.text.contains("4000") })

        // 4001 -> exactly 4000 chars (no ellipsis) + one muted note
        let body4001 = String(repeating: "y", count: 4001)
        let lines4001 = GitOutputFormatter.issueView(issue(body: body4001), comments: [])
        let bodyLines4001 = lines4001.filter { $0.style == .plain && $0.text.hasPrefix("yyy") }
        XCTAssertEqual(bodyLines4001.count, 1)
        XCTAssertEqual(bodyLines4001.first?.text.count, 4000)
        XCTAssertEqual(bodyLines4001.first?.text, String(body4001.prefix(4000)))
        XCTAssertFalse(bodyLines4001.first?.text.hasSuffix("…") ?? true)
        let notes4001 = lines4001.filter { $0.style == .muted && $0.text.contains("4000") }
        XCTAssertEqual(notes4001.count, 1)
        withLanguage(.spanish) {
            let lines = GitOutputFormatter.issueView(issue(body: body4001), comments: [])
            XCTAssertTrue(lines.contains(GitOutputLine(
                style: .muted,
                text: "… (texto recortado a 4000 caracteres)"
            )))
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.issueView(issue(body: body4001), comments: [])
            XCTAssertTrue(lines.contains(GitOutputLine(
                style: .muted,
                text: "… (text truncated to 4000 characters)"
            )))
        }

        // Comments: meta, body, empty body note, displayed count
        let comments = [
            comment(id: "1", author: "bea", body: "Hola", createdAt: "2026-12-20T12:00:00Z"),
            comment(id: "2", author: "", body: "", createdAt: nil)
        ]
        withLanguage(.spanish) {
            let lines = GitOutputFormatter.issueView(minimal, comments: comments)
            XCTAssertTrue(lines.contains(GitOutputLine(style: .heading, text: "Comentarios (2)")))
            XCTAssertTrue(lines.contains(GitOutputLine(style: .muted, text: "@bea · 2026-12-20T12:00:00Z")))
            XCTAssertTrue(lines.contains(GitOutputLine(style: .plain, text: "Hola")))
            XCTAssertTrue(lines.contains(GitOutputLine(style: .muted, text: "—")))
            XCTAssertTrue(lines.contains(GitOutputLine(style: .plain, text: "(vacío)")))
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.issueView(minimal, comments: comments)
            XCTAssertTrue(lines.contains(GitOutputLine(style: .heading, text: "Comments (2)")))
            XCTAssertTrue(lines.contains(GitOutputLine(style: .plain, text: "(empty)")))
        }

        // Capped at 50 entries
        let many = (1...55).map { comment(id: "\($0)", author: "a", body: "c\($0)", createdAt: nil) }
        withLanguage(.spanish) {
            let lines = GitOutputFormatter.issueView(minimal, comments: many)
            XCTAssertTrue(lines.contains(GitOutputLine(style: .heading, text: "Comentarios (50)")))
            XCTAssertFalse(lines.contains { $0.text == "c51" })
            XCTAssertTrue(lines.contains { $0.text == "c50" })
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.issueView(minimal, comments: many)
            XCTAssertTrue(lines.contains(GitOutputLine(style: .heading, text: "Comments (50)")))
        }
    }

    // MARK: - 4. Change request view sections

    func testChangeRequestViewSections() {
        let item = changeRequest(
            number: 7,
            title: "Añadir  función",
            state: "Open",
            body: "Cambios",
            author: "demo",
            assignees: ["demo"],
            sourceBranch: "feat/x",
            targetBranch: "main",
            repo: "group/app",
            url: "https://gitlab.com/group/app/-/merge_requests/7"
        )
        withLanguage(.spanish) {
            XCTAssertEqual(GitOutputFormatter.changeRequestView(item), [
                GitOutputLine(style: .heading, text: "#7 Añadir función"),
                GitOutputLine(style: .plain, text: "Estado: open · Autor: @demo · Repo: group/app"),
                GitOutputLine(style: .plain, text: "Ramas: feat/x → main"),
                GitOutputLine(style: .plain, text: "Asignados: @demo"),
                GitOutputLine(style: .link, text: "https://gitlab.com/group/app/-/merge_requests/7"),
                GitOutputLine(style: .plain, text: ""),
                GitOutputLine(style: .plain, text: "Cambios")
            ])
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.changeRequestView(item)
            XCTAssertEqual(lines[1], GitOutputLine(style: .plain, text: "State: open · Author: @demo · Repo: group/app"))
            XCTAssertEqual(lines[2], GitOutputLine(style: .plain, text: "Branches: feat/x → main"))
        }

        let empty = changeRequest(
            number: 4,
            title: "Arreglo antiguo",
            state: "merged",
            body: "",
            author: "",
            assignees: [],
            sourceBranch: "",
            targetBranch: "",
            repo: "",
            url: ""
        )
        withLanguage(.spanish) {
            XCTAssertEqual(GitOutputFormatter.changeRequestView(empty), [
                GitOutputLine(style: .heading, text: "#4 Arreglo antiguo"),
                GitOutputLine(style: .plain, text: "Estado: merged · Autor: — · Repo: —"),
                GitOutputLine(style: .plain, text: "Ramas: — → —"),
                GitOutputLine(style: .plain, text: ""),
                GitOutputLine(style: .muted, text: "(sin descripción)")
            ])
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.changeRequestView(empty)
            XCTAssertEqual(lines[2], GitOutputLine(style: .plain, text: "Branches: — → —"))
            XCTAssertEqual(lines[4], GitOutputLine(style: .muted, text: "(no description)"))
        }

        // 4000 exact: unchanged, no note
        let body4000 = String(repeating: "z", count: 4000)
        let lines4000 = GitOutputFormatter.changeRequestView(changeRequest(body: body4000))
        XCTAssertEqual(lines4000.last?.text, body4000)
        XCTAssertEqual(lines4000.last?.style, .plain)
        XCTAssertFalse(lines4000.contains { $0.style == .muted && $0.text.contains("4000") })

        // 4001: 4000-char body line without ellipsis + one muted note
        let body4001 = String(repeating: "w", count: 4001)
        let lines4001 = GitOutputFormatter.changeRequestView(changeRequest(body: body4001))
        let bodyLine = lines4001.first { $0.style == .plain && $0.text.hasPrefix("www") }
        XCTAssertEqual(bodyLine?.text.count, 4000)
        XCTAssertEqual(bodyLine?.text, String(body4001.prefix(4000)))
        XCTAssertFalse(bodyLine?.text.hasSuffix("…") ?? true)
        let notes = lines4001.filter { $0.style == .muted && $0.text.contains("4000") }
        XCTAssertEqual(notes.count, 1)
        withLanguage(.spanish) {
            let lines = GitOutputFormatter.changeRequestView(changeRequest(body: body4001))
            XCTAssertTrue(lines.contains(GitOutputLine(
                style: .muted,
                text: "… (texto recortado a 4000 caracteres)"
            )))
        }
        withLanguage(.english) {
            let lines = GitOutputFormatter.changeRequestView(changeRequest(body: body4001))
            XCTAssertTrue(lines.contains(GitOutputLine(
                style: .muted,
                text: "… (text truncated to 4000 characters)"
            )))
        }
    }

    // MARK: - 5. Confirmations

    func testConfirmationsBilingual() {
        let url = "https://github.com/owner/repo/issues/5"
        withLanguage(.spanish) {
            XCTAssertEqual(
                GitOutputFormatter.issueCreated(issue(number: 5), url: url),
                [GitOutputLine(style: .success, text: "Incidencia #5 creada. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.changeRequestCreated(changeRequest(number: 6), url: "https://x/6"),
                [GitOutputLine(style: .success, text: "MR/PR #6 creado. https://x/6")]
            )
            XCTAssertEqual(
                GitOutputFormatter.commented(number: 5, url: url),
                [GitOutputLine(style: .success, text: "Comentario añadido a #5. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.stateChanged(number: 5, url: url, change: .close),
                [GitOutputLine(style: .success, text: "Estado de #5: cerrado. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.stateChanged(number: 5, url: url, change: .reopen),
                [GitOutputLine(style: .success, text: "Estado de #5: abierto. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.reviewed(number: 5, url: url, event: .approve),
                [GitOutputLine(style: .success, text: "Revisión de #5: aprobada. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.reviewed(number: 5, url: url, event: .requestChanges),
                [GitOutputLine(style: .success, text: "Revisión de #5: cambios solicitados. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.reviewed(number: 5, url: url, event: .comment),
                [GitOutputLine(style: .success, text: "Revisión de #5: comentario. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.merged(number: 5, url: url, method: .squash),
                [GitOutputLine(style: .success, text: "#5 fusionado (squash). \(url)")]
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                GitOutputFormatter.issueCreated(issue(number: 5), url: url),
                [GitOutputLine(style: .success, text: "Issue #5 created. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.changeRequestCreated(changeRequest(number: 6), url: "https://x/6"),
                [GitOutputLine(style: .success, text: "MR/PR #6 created. https://x/6")]
            )
            XCTAssertEqual(
                GitOutputFormatter.commented(number: 5, url: url),
                [GitOutputLine(style: .success, text: "Comment added to #5. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.stateChanged(number: 5, url: url, change: .close),
                [GitOutputLine(style: .success, text: "State of #5: closed. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.stateChanged(number: 5, url: url, change: .reopen),
                [GitOutputLine(style: .success, text: "State of #5: open. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.reviewed(number: 5, url: url, event: .approve),
                [GitOutputLine(style: .success, text: "Review of #5: approved. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.reviewed(number: 5, url: url, event: .requestChanges),
                [GitOutputLine(style: .success, text: "Review of #5: changes requested. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.reviewed(number: 5, url: url, event: .comment),
                [GitOutputLine(style: .success, text: "Review of #5: comment. \(url)")]
            )
            XCTAssertEqual(
                GitOutputFormatter.merged(number: 5, url: url, method: .rebase),
                [GitOutputLine(style: .success, text: "#5 merged (rebase). \(url)")]
            )
        }
    }

    // MARK: - 6. Error line and redaction

    func testErrorLineAndRedaction() {
        withLanguage(.spanish) {
            XCTAssertEqual(
                GitOutputFormatter.error(.unauthorized),
                [GitOutputLine(style: .error, text: "error: El servidor rechazó el token.")]
            )
            XCTAssertEqual(
                GitOutputFormatter.error(.usage(.unknownFlag("--x"))),
                [GitOutputLine(style: .error, text: "error: Opción desconocida: --x.")]
            )
        }
        withLanguage(.english) {
            XCTAssertEqual(
                GitOutputFormatter.error(.unauthorized),
                [GitOutputLine(style: .error, text: "error: The server rejected the token.")]
            )
            XCTAssertEqual(
                GitOutputFormatter.error(.usage(.unknownFlag("--x"))),
                [GitOutputLine(style: .error, text: "error: Unknown flag: --x.")]
            )
        }

        // Replaces all literal occurrences, keeps style
        let lines = [
            GitOutputLine(style: .plain, text: "tok and tok again"),
            GitOutputLine(style: .error, text: "bad tok"),
            GitOutputLine(style: .muted, text: "clean")
        ]
        let redacted = GitOutputFormatter.redacted(lines, token: "tok")
        XCTAssertEqual(redacted, [
            GitOutputLine(style: .plain, text: "*** and *** again"),
            GitOutputLine(style: .error, text: "bad ***"),
            GitOutputLine(style: .muted, text: "clean")
        ])

        // Empty token untouched
        XCTAssertEqual(GitOutputFormatter.redacted(lines, token: ""), lines)

        // "demo" token untouched
        let demoLine = GitOutputLine(style: .plain, text: "@demo octo/demo demo/app")
        XCTAssertEqual(GitOutputFormatter.redacted([demoLine], token: "demo"), [demoLine])

        // No ANSI escape in any formatter output
        let url = "https://github.com/owner/repo/issues/12"
        var all: [GitOutputLine] = []
        all += GitOutputFormatter.error(.malformed)
        all += GitOutputFormatter.help(nil)
        all += GitOutputFormatter.help(.issues)
        all += GitOutputFormatter.help(.pr)
        all += GitOutputFormatter.help(.mr)
        all += GitOutputFormatter.help(.hosts)
        all += GitOutputFormatter.issueList([issue()])
        all += GitOutputFormatter.issueList([])
        all += GitOutputFormatter.issueView(issue(body: "b", labels: ["l"], url: url), comments: [
            comment(author: "bea", body: "c", createdAt: "t")
        ])
        all += GitOutputFormatter.changeRequestList([changeRequest()])
        all += GitOutputFormatter.changeRequestView(changeRequest(body: "b", url: url))
        all += GitOutputFormatter.issueCreated(issue(), url: url)
        all += GitOutputFormatter.changeRequestCreated(changeRequest(), url: url)
        all += GitOutputFormatter.commented(number: 12, url: url)
        all += GitOutputFormatter.stateChanged(number: 12, url: url, change: .close)
        all += GitOutputFormatter.stateChanged(number: 12, url: url, change: .reopen)
        all += GitOutputFormatter.reviewed(number: 12, url: url, event: .approve)
        all += GitOutputFormatter.reviewed(number: 12, url: url, event: .requestChanges)
        all += GitOutputFormatter.reviewed(number: 12, url: url, event: .comment)
        all += GitOutputFormatter.merged(number: 12, url: url, method: .merge)
        for line in all {
            XCTAssertFalse(line.text.contains("\u{001B}"), "ANSI escape in: \(line.text)")
        }
    }

    // MARK: - 7. Auth status

    func testAuthStatusOutput() {
        let host = GitHost(
            name: "Work",
            provider: .github,
            baseURL: "https://github.com",
            account: "ana"
        )
        XCTAssertEqual(
            GitOutputFormatter.authStatus(host: host, account: GitAccount(id: "1", login: "ana", name: "Ana")),
            [
                GitOutputLine(style: .heading, text: "Work"),
                GitOutputLine(style: .plain, text: "GitHub · github.com"),
                GitOutputLine(style: .success, text: "@ana · Ana")
            ]
        )
        XCTAssertEqual(
            GitOutputFormatter.authStatus(host: host, account: GitAccount(id: "1", login: "ana", name: nil)),
            [
                GitOutputLine(style: .heading, text: "Work"),
                GitOutputLine(style: .plain, text: "GitHub · github.com"),
                GitOutputLine(style: .success, text: "@ana")
            ]
        )
        let unnamed = GitHost(name: "", provider: .gitlab, baseURL: "http://[::1]:8080/gitlab", account: "bea")
        XCTAssertEqual(
            GitOutputFormatter.authStatus(host: unnamed, account: GitAccount(id: "2", login: "bea", name: "")),
            [
                GitOutputLine(style: .heading, text: "[::1]:8080"),
                GitOutputLine(style: .plain, text: "GitLab · [::1]:8080"),
                GitOutputLine(style: .success, text: "@bea")
            ]
        )
    }

    // MARK: - 8. Web URLs

    func testWebURL() {
        let gh = GitHost(provider: .github, baseURL: "https://github.com")
        let gl = GitHost(provider: .gitlab, baseURL: "https://gitlab.example.com/gitlab")
        XCTAssertEqual(
            GitOutputFormatter.webURL(
                host: gh,
                repo: GitRepo(path: "owner/repo", host: nil),
                number: 5,
                isChangeRequest: false
            ),
            "https://github.com/owner/repo/issues/5"
        )
        XCTAssertEqual(
            GitOutputFormatter.webURL(
                host: gh,
                repo: GitRepo(path: "owner/repo", host: nil),
                number: 7,
                isChangeRequest: true
            ),
            "https://github.com/owner/repo/pull/7"
        )
        XCTAssertEqual(
            GitOutputFormatter.webURL(
                host: gl,
                repo: GitRepo(path: "group/sub/project", host: nil),
                number: 5,
                isChangeRequest: false
            ),
            "https://gitlab.example.com/gitlab/group/sub/project/-/issues/5"
        )
        XCTAssertEqual(
            GitOutputFormatter.webURL(
                host: gl,
                repo: GitRepo(path: "group/sub/project", host: nil),
                number: 7,
                isChangeRequest: true
            ),
            "https://gitlab.example.com/gitlab/group/sub/project/-/merge_requests/7"
        )
    }

    // MARK: - 9. Response parser numeric rules

    func testGitResponseParserNumericRules() {
        func data(_ text: String) -> Data { Data(text.utf8) }

        // GitHub list: integral double ok, fractional/string/bool rejected (skipped)
        XCTAssertEqual(
            GitResponseParser.issues(data(#"[{"number":12.0,"title":"A"},{"number":12.5,"title":"B"},{"number":"13","title":"C"},{"number":true,"title":"D"}]"#), provider: .github)?.map(\.number),
            [12]
        )
        XCTAssertNil(GitResponseParser.issue(data(#"{"number":12.5,"title":"A"}"#), provider: .github))
        XCTAssertNil(GitResponseParser.issue(data(#"{"number":"12","title":"A"}"#), provider: .github))
        XCTAssertNil(GitResponseParser.issue(data(#"{"number":true,"title":"A"}"#), provider: .github))
        XCTAssertEqual(GitResponseParser.issue(data(#"{"number":12.0,"title":"A"}"#), provider: .github)?.number, 12)

        // GitLab iid handling
        XCTAssertEqual(
            GitResponseParser.issue(data(#"{"iid":12.0,"title":"A"}"#), provider: .gitlab)?.number,
            12
        )
        XCTAssertNil(GitResponseParser.issue(data(#"{"iid":"12","title":"A"}"#), provider: .gitlab))
        XCTAssertNil(GitResponseParser.issue(data(#"{"iid":12.5,"title":"A"}"#), provider: .gitlab))
        XCTAssertNil(GitResponseParser.issue(data(#"{"id":"12","title":"A"}"#), provider: .gitlab))
        XCTAssertEqual(
            GitResponseParser.issue(data(#"{"iid":12,"id":99,"title":"A"}"#), provider: .gitlab)?.number,
            12
        )
        XCTAssertEqual(
            GitResponseParser.issue(data(#"{"iid":null,"id":12,"title":"A"}"#), provider: .gitlab)?.number,
            12
        )
        XCTAssertEqual(
            GitResponseParser.issue(data(#"{"id":12,"title":"A"}"#), provider: .gitlab)?.number,
            12
        )
        XCTAssertNil(GitResponseParser.issue(data(#"{"iid":12.5,"id":12,"title":"A"}"#), provider: .gitlab))
        XCTAssertNil(GitResponseParser.changeRequest(data(#"{"iid":"7","title":"M"}"#), provider: .gitlab))
        XCTAssertEqual(
            GitResponseParser.changeRequest(data(#"{"iid":7.0,"title":"M"}"#), provider: .gitlab)?.number,
            7
        )

        // List parser nil only for non-array top-level
        XCTAssertNil(GitResponseParser.issues(data(#"{"number":1}"#), provider: .github))
        XCTAssertNil(GitResponseParser.changeRequests(data(#"{"number":1}"#), provider: .github))
        XCTAssertEqual(GitResponseParser.issues(data("[]"), provider: .github), [])
        XCTAssertEqual(GitResponseParser.changeRequests(data("[]"), provider: .gitlab), [])
        XCTAssertNil(GitResponseParser.changeRequest(data("[]"), provider: .github))

        // Non-object array items skipped
        XCTAssertEqual(
            GitResponseParser.issues(data(#"[1,"x",null,{"number":2,"title":"B"}]"#), provider: .github)?.map(\.number),
            [2]
        )

        // Comment ids: strict integral number -> String; non-empty string kept; fractional/bool skipped
        let comments = GitResponseParser.comments(
            data(#"[{"id":5,"body":"a"},{"id":"abc","body":"b"},{"id":5.5,"body":"c"},{"id":true,"body":"d"},{"id":"","body":"e"}]"#),
            provider: .github
        )
        XCTAssertEqual(comments?.map(\.id), ["5", "abc"])
        XCTAssertEqual(comments?.map(\.body), ["a", "b"])

        let notes = GitResponseParser.comments(
            data(#"[{"id":7,"body":"a"},{"id":"xyz","body":"b"},{"id":7.5,"body":"c"}]"#),
            provider: .gitlab
        )
        XCTAssertEqual(notes?.map(\.id), ["7", "xyz"])
    }
}
