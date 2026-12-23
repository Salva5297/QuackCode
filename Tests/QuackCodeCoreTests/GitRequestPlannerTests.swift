import Foundation
import XCTest
@testable import QuackCodeCore

final class GitRequestPlannerTests: XCTestCase {
    private let token = "tok"

    private func ghHost(account: String? = "ana") -> GitHost {
        GitHost(name: "Work", provider: .github, baseURL: "https://github.com", account: account)
    }

    private func glHost(account: String? = "bea", baseURL: String = "https://gitlab.example.com/gitlab") -> GitHost {
        GitHost(name: "GitLab", provider: .gitlab, baseURL: baseURL, account: account)
    }

    private func repo(_ path: String) -> GitRepo {
        GitRepo(path: path, host: nil)
    }

    private func planned(
        _ line: String,
        hosts: [GitHost],
        activeHostID: UUID? = nil,
        token: String? = nil,
        resolvedAccountID: String? = nil,
        file: StaticString = #filePath,
        line sourceLine: UInt = #line
    ) -> GitRequestPlan? {
        let invocation: GitInvocation
        switch GitCLIParser.parse(line: line, hosts: hosts, activeHostID: activeHostID) {
        case .success(let value):
            invocation = value
        case .failure(let error):
            XCTFail("Parse failed for \(line): \(error)", file: file, line: sourceLine)
            return nil
        }
        guard let host = invocation.host, let program = invocation.program else {
            XCTFail("Missing host/program for \(line)", file: file, line: sourceLine)
            return nil
        }
        switch GitRequestPlanner.plan(
            command: invocation.command,
            host: host,
            program: program,
            token: token ?? self.token,
            resolvedAccountID: resolvedAccountID
        ) {
        case .success(let plan):
            return plan
        case .failure(let error):
            XCTFail("Plan failed for \(line): \(error)", file: file, line: sourceLine)
            return nil
        }
    }

    private func planError(
        _ line: String,
        hosts: [GitHost],
        activeHostID: UUID? = nil,
        token: String? = nil,
        resolvedAccountID: String? = nil,
        file: StaticString = #filePath,
        line sourceLine: UInt = #line
    ) -> GitError? {
        let invocation: GitInvocation
        switch GitCLIParser.parse(line: line, hosts: hosts, activeHostID: activeHostID) {
        case .success(let value):
            invocation = value
        case .failure(let error):
            XCTFail("Parse failed for \(line): \(error)", file: file, line: sourceLine)
            return nil
        }
        guard let host = invocation.host, let program = invocation.program else {
            XCTFail("Missing host/program for \(line)", file: file, line: sourceLine)
            return nil
        }
        switch GitRequestPlanner.plan(
            command: invocation.command,
            host: host,
            program: program,
            token: token ?? self.token,
            resolvedAccountID: resolvedAccountID
        ) {
        case .success:
            XCTFail("Expected plan failure for \(line)", file: file, line: sourceLine)
            return nil
        case .failure(let error):
            return error
        }
    }

    private func bodyJSON(_ step: GitRequestStep) -> JSONValue? {
        guard let body = step.body else { return nil }
        return JSONValue.parse(body)
    }

    private func assertNoToken(
        _ plan: GitRequestPlan,
        token: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for step in plan.steps {
            XCTAssertFalse(
                step.url.absoluteString.contains(token),
                "Token in URL: \(step.url)",
                file: file,
                line: line
            )
            if let body = step.body {
                let text = String(decoding: body, as: UTF8.self)
                XCTAssertFalse(text.contains(token), "Token in body", file: file, line: line)
            }
        }
    }

    private func assertContentTypeRule(
        _ plan: GitRequestPlan,
        provider: GitProvider,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for step in plan.steps {
            if step.body != nil {
                XCTAssertEqual(
                    step.headers["Content-Type"],
                    "application/json",
                    file: file,
                    line: line
                )
            } else {
                XCTAssertNil(step.headers["Content-Type"], file: file, line: line)
            }
            if step.method == "GET" {
                XCTAssertNil(step.body, "GET body should be nil", file: file, line: line)
            }
            switch provider {
            case .github:
                XCTAssertEqual(
                    step.headers["Accept"],
                    "application/vnd.github+json",
                    file: file,
                    line: line
                )
                XCTAssertEqual(
                    step.headers["Authorization"],
                    "Bearer tok",
                    file: file,
                    line: line
                )
                XCTAssertEqual(
                    step.headers["X-GitHub-Api-Version"],
                    "2022-11-28",
                    file: file,
                    line: line
                )
                XCTAssertEqual(step.headers["User-Agent"], "QuackCode", file: file, line: line)
                XCTAssertNil(step.headers["PRIVATE-TOKEN"], file: file, line: line)
            case .gitlab:
                XCTAssertEqual(step.headers["Accept"], "application/json", file: file, line: line)
                XCTAssertEqual(step.headers["PRIVATE-TOKEN"], "tok", file: file, line: line)
                XCTAssertNil(step.headers["Authorization"], file: file, line: line)
            }
        }
    }

    // MARK: - 1. Auth

    func testAuthStatusPlans() {
        let gh = ghHost()
        guard let ghPlan = planned("gh auth status", hosts: [gh]) else { return }
        XCTAssertEqual(ghPlan.steps.count, 1)
        XCTAssertEqual(ghPlan.steps[0].method, "GET")
        XCTAssertEqual(ghPlan.steps[0].url.absoluteString, "https://api.github.com/user")
        XCTAssertEqual(ghPlan.steps[0].role, .primary)
        XCTAssertNil(ghPlan.steps[0].body)
        XCTAssertNil(ghPlan.limit)
        XCTAssertEqual(ghPlan.host, gh)
        XCTAssertEqual(ghPlan.provider, .github)
        assertContentTypeRule(ghPlan, provider: .github)
        assertNoToken(ghPlan, token: token)

        let gl = glHost()
        guard let glPlan = planned("glab auth status", hosts: [gl]) else { return }
        XCTAssertEqual(glPlan.steps.count, 1)
        XCTAssertEqual(glPlan.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/user")
        XCTAssertEqual(glPlan.provider, .gitlab)
        assertContentTypeRule(glPlan, provider: .gitlab)
        assertNoToken(glPlan, token: token)

        let portHost = glHost(baseURL: "http://gitlab.local:8443/sub")
        guard let portPlan = planned("glab auth status", hosts: [portHost]) else { return }
        XCTAssertEqual(portPlan.steps[0].url.absoluteString, "http://gitlab.local:8443/sub/api/v4/user")

        let ipv6Host = glHost(baseURL: "http://[::1]:8080")
        guard let ipv6Plan = planned("glab auth status", hosts: [ipv6Host]) else { return }
        XCTAssertEqual(ipv6Plan.steps[0].url.absoluteString, "http://[::1]:8080/api/v4/user")
    }

    // MARK: - 2. Issue list

    func testIssueListPlansBothProviders() {
        let gh = ghHost()
        let gl = glHost()

        guard let ghHostWide = planned("gh issue list", hosts: [gh]) else { return }
        XCTAssertEqual(
            ghHostWide.steps[0].url.absoluteString,
            "https://api.github.com/issues?filter=assigned&state=open&per_page=20"
        )
        XCTAssertEqual(ghHostWide.steps[0].role, .paginated)
        XCTAssertEqual(ghHostWide.limit, 20)

        guard let ghAll = planned("gh issue list --all --state closed --limit 5", hosts: [gh]) else { return }
        XCTAssertEqual(
            ghAll.steps[0].url.absoluteString,
            "https://api.github.com/issues?filter=all&state=closed&per_page=5"
        )
        XCTAssertEqual(ghAll.limit, 5)

        guard let ghRepo = planned("gh issue list --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(
            ghRepo.steps[0].url.absoluteString,
            "https://api.github.com/repos/owner/repo/issues?state=open&assignee=ana&per_page=20"
        )

        guard let ghRepoAll = planned("gh issue list --repo owner/repo --all --state all", hosts: [gh]) else { return }
        XCTAssertEqual(
            ghRepoAll.steps[0].url.absoluteString,
            "https://api.github.com/repos/owner/repo/issues?state=all&per_page=20"
        )

        guard let glHostWide = planned("glab issue list", hosts: [gl]) else { return }
        XCTAssertEqual(
            glHostWide.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/issues?scope=assigned_to_me&state=opened&per_page=20"
        )

        guard let glAll = planned("glab issue list --all --state closed --limit 7", hosts: [gl]) else { return }
        XCTAssertEqual(
            glAll.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/issues?scope=all&state=closed&per_page=7"
        )

        guard let glRepo = planned("glab issue list --repo group/sub/project", hosts: [gl]) else { return }
        XCTAssertEqual(
            glRepo.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fsub%2Fproject/issues?state=opened&assignee_username=bea&per_page=20"
        )

        guard let glRepoAll = planned("glab issue list --repo group/sub/project --all", hosts: [gl]) else { return }
        XCTAssertEqual(
            glRepoAll.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fsub%2Fproject/issues?state=opened&per_page=20"
        )

        guard let glLimit = planned(
            "glab issue list --repo group/sub/project --state all --limit 100",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(
            glLimit.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fsub%2Fproject/issues?state=all&assignee_username=bea&per_page=100"
        )
        XCTAssertEqual(glLimit.limit, 100)

        // Port + IPv6 hosts and C23 rule-consistent examples
        let portHost = glHost(baseURL: "http://gitlab.local:8443/sub")
        guard let portRepo = planned("glab issue list --repo group/sub/project", hosts: [portHost]) else { return }
        XCTAssertEqual(
            portRepo.steps[0].url.absoluteString,
            "http://gitlab.local:8443/sub/api/v4/projects/group%2Fsub%2Fproject/issues?state=opened&assignee_username=bea&per_page=20"
        )
        guard let portWide = planned("glab issue list", hosts: [portHost]) else { return }
        XCTAssertEqual(
            portWide.steps[0].url.absoluteString,
            "http://gitlab.local:8443/sub/api/v4/issues?scope=assigned_to_me&state=opened&per_page=20"
        )
        let ipv6Host = glHost(baseURL: "http://[::1]:8080")
        guard let ipv6Repo = planned("glab issue list --repo group/app", hosts: [ipv6Host]) else { return }
        XCTAssertEqual(
            ipv6Repo.steps[0].url.absoluteString,
            "http://[::1]:8080/api/v4/projects/group%2Fapp/issues?state=opened&assignee_username=bea&per_page=20"
        )

        // Account guards
        let ghNoAccount = ghHost(account: nil)
        XCTAssertEqual(
            planError("gh issue list --repo owner/repo", hosts: [ghNoAccount]),
            .accountMissing
        )
        let glNoAccount = glHost(account: nil)
        XCTAssertEqual(
            planError("glab issue list --repo group/app", hosts: [glNoAccount]),
            .accountMissing
        )
        let ghEmptyAccount = ghHost(account: "  ")
        XCTAssertEqual(
            planError("gh issue list --repo owner/repo", hosts: [ghEmptyAccount]),
            .accountMissing
        )
        // Host-wide assigned works without account
        XCTAssertNotNil(planned("gh issue list", hosts: [ghNoAccount]))
        XCTAssertNotNil(planned("glab issue list", hosts: [glNoAccount]))
        XCTAssertNotNil(planned("glab issue list --repo group/app --all", hosts: [glNoAccount]))
        if let plan = planned("gh issue list", hosts: [gh]) {
            assertNoToken(plan, token: token)
            assertContentTypeRule(plan, provider: .github)
        }
    }

    // MARK: - 3. Issue view

    func testIssueViewAndCommentsPlans() {
        let gh = ghHost()
        guard let ghPlan = planned("gh issue view 12 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(ghPlan.steps.count, 2)
        XCTAssertEqual(ghPlan.steps[0].role, .primary)
        XCTAssertEqual(ghPlan.steps[0].method, "GET")
        XCTAssertEqual(ghPlan.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/issues/12")
        XCTAssertEqual(ghPlan.steps[1].role, .comments)
        XCTAssertEqual(ghPlan.steps[1].url.absoluteString, "https://api.github.com/repos/owner/repo/issues/12/comments?per_page=50")
        assertContentTypeRule(ghPlan, provider: .github)

        let gl = glHost()
        guard let glPlan = planned("glab issue view 12 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(glPlan.steps.count, 2)
        XCTAssertEqual(glPlan.steps[0].role, .primary)
        XCTAssertEqual(glPlan.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/12")
        XCTAssertEqual(glPlan.steps[1].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/12/notes?per_page=50")
        assertContentTypeRule(glPlan, provider: .gitlab)

        let portHost = glHost(baseURL: "http://gitlab.local:8443/sub")
        guard let portPlan = planned("glab issue view 12 --repo group/sub/project", hosts: [portHost]) else { return }
        XCTAssertEqual(portPlan.steps[0].url.absoluteString, "http://gitlab.local:8443/sub/api/v4/projects/group%2Fsub%2Fproject/issues/12")
        XCTAssertEqual(portPlan.steps[1].url.absoluteString, "http://gitlab.local:8443/sub/api/v4/projects/group%2Fsub%2Fproject/issues/12/notes?per_page=50")

        let ipv6Host = glHost(baseURL: "http://[::1]:8080")
        guard let ipv6Plan = planned("glab issue view 12 --repo group/app", hosts: [ipv6Host]) else { return }
        XCTAssertEqual(ipv6Plan.steps[0].url.absoluteString, "http://[::1]:8080/api/v4/projects/group%2Fapp/issues/12")
        XCTAssertEqual(ipv6Plan.steps[1].url.absoluteString, "http://[::1]:8080/api/v4/projects/group%2Fapp/issues/12/notes?per_page=50")
    }

    // MARK: - 4. Issue mutations

    func testIssueMutationPlans() {
        let gh = ghHost()
        let gl = glHost()

        // GitHub create full
        guard let ghCreate = planned(
            "gh issue create --repo owner/repo --title \"Bug\" --body \"Hola\\nMundo\" --label bug --label urgent --assignee @me",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(ghCreate.steps.count, 1)
        XCTAssertEqual(ghCreate.steps[0].method, "POST")
        XCTAssertEqual(ghCreate.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/issues")
        XCTAssertEqual(
            bodyJSON(ghCreate.steps[0]),
            .object([
                "title": .string("Bug"),
                "body": .string("Hola\nMundo"),
                "labels": .array([.string("bug"), .string("urgent")]),
                "assignees": .array([.string("ana")])
            ])
        )
        assertContentTypeRule(ghCreate, provider: .github)
        assertNoToken(ghCreate, token: token)

        // GitHub create minimal
        guard let ghMinimal = planned("gh issue create --repo owner/repo --title T", hosts: [gh]) else { return }
        XCTAssertEqual(bodyJSON(ghMinimal.steps[0]), .object(["title": .string("T")]))

        // GitHub @me without account
        XCTAssertEqual(
            planError("gh issue create --repo owner/repo --title T --assignee @me", hosts: [ghHost(account: nil)]),
            .accountMissing
        )

        // GitLab create full with resolved numeric id
        guard let glCreate = planned(
            "glab issue create --repo group/app --title \"Bug\" --body Hola --label bug --label urgent --assignee @me",
            hosts: [gl],
            resolvedAccountID: "7"
        ) else { return }
        XCTAssertEqual(glCreate.steps[0].method, "POST")
        XCTAssertEqual(glCreate.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues")
        XCTAssertEqual(
            bodyJSON(glCreate.steps[0]),
            .object([
                "title": .string("Bug"),
                "description": .string("Hola"),
                "labels": .string("bug,urgent"),
                "assignee_ids": .array([.number(7)])
            ])
        )
        let glBody = glCreate.steps[0].body.map { String(decoding: $0, as: UTF8.self) } ?? ""
        XCTAssertFalse(glBody.contains("assignee_username"))
        assertContentTypeRule(glCreate, provider: .gitlab)
        assertNoToken(glCreate, token: token)

        // GitLab @me errors
        XCTAssertEqual(
            planError(
                "glab issue create --repo group/app --title T --assignee @me",
                hosts: [gl],
                resolvedAccountID: nil
            ),
            .accountMissing
        )
        XCTAssertEqual(
            planError(
                "glab issue create --repo group/app --title T --assignee @me",
                hosts: [gl],
                resolvedAccountID: "abc"
            ),
            .malformed
        )
        XCTAssertEqual(
            planError(
                "glab issue create --repo group/app --title T --assignee @me",
                hosts: [gl],
                resolvedAccountID: "0"
            ),
            .malformed
        )

        // GitLab create without @me needs no resolved id and has no assignee_ids key
        guard let glMinimal = planned("glab issue create --repo group/app --title T", hosts: [gl]) else { return }
        XCTAssertEqual(bodyJSON(glMinimal.steps[0]), .object(["title": .string("T")]))

        // Comments
        guard let ghComment = planned("gh issue comment 12 --repo owner/repo --body Hola", hosts: [gh]) else { return }
        XCTAssertEqual(ghComment.steps[0].method, "POST")
        XCTAssertEqual(ghComment.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/issues/12/comments")
        XCTAssertEqual(bodyJSON(ghComment.steps[0]), .object(["body": .string("Hola")]))

        guard let glComment = planned("glab issue comment 12 --repo group/app --body Hola", hosts: [gl]) else { return }
        XCTAssertEqual(glComment.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/12/notes")
        XCTAssertEqual(bodyJSON(glComment.steps[0]), .object(["body": .string("Hola")]))

        // State
        guard let ghClose = planned("gh issue close 12 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(ghClose.steps[0].method, "PATCH")
        XCTAssertEqual(ghClose.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/issues/12")
        XCTAssertEqual(bodyJSON(ghClose.steps[0]), .object(["state": .string("closed")]))

        guard let ghReopen = planned("gh issue reopen 12 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(bodyJSON(ghReopen.steps[0]), .object(["state": .string("open")]))

        guard let glClose = planned("glab issue close 12 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(glClose.steps[0].method, "PUT")
        XCTAssertEqual(glClose.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/issues/12")
        XCTAssertEqual(bodyJSON(glClose.steps[0]), .object(["state_event": .string("close")]))

        guard let glReopen = planned("glab issue reopen 12 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(bodyJSON(glReopen.steps[0]), .object(["state_event": .string("reopen")]))
    }

    // MARK: - 5. Change request list and view

    func testChangeRequestListAndViewPlans() {
        let gh = ghHost()
        let gl = glHost()

        guard let ghList = planned("gh pr list --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(
            ghList.steps[0].url.absoluteString,
            "https://api.github.com/repos/owner/repo/pulls?state=open&per_page=20"
        )
        XCTAssertEqual(ghList.steps[0].role, .paginated)
        XCTAssertEqual(ghList.limit, 20)

        guard let ghAll = planned("gh pr list --repo owner/repo --state all --limit 3", hosts: [gh]) else { return }
        XCTAssertEqual(
            ghAll.steps[0].url.absoluteString,
            "https://api.github.com/repos/owner/repo/pulls?state=all&per_page=3"
        )
        XCTAssertEqual(ghAll.limit, 3)

        guard let glList = planned("glab mr list --repo group/app --state closed", hosts: [gl]) else { return }
        XCTAssertEqual(
            glList.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests?state=closed&per_page=20"
        )

        guard let glOpen = planned("glab mr list --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(
            glOpen.steps[0].url.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests?state=opened&per_page=20"
        )

        guard let ghView = planned("gh pr view 7 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(ghView.steps[0].method, "GET")
        XCTAssertEqual(ghView.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/pulls/7")

        guard let glView = planned("glab mr view 7 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(glView.steps[0].method, "GET")
        XCTAssertEqual(glView.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7")

        let portHost = glHost(baseURL: "http://gitlab.local:8443/sub")
        guard let portList = planned("glab mr list --repo group/sub/project --state all", hosts: [portHost]) else { return }
        XCTAssertEqual(
            portList.steps[0].url.absoluteString,
            "http://gitlab.local:8443/sub/api/v4/projects/group%2Fsub%2Fproject/merge_requests?state=all&per_page=20"
        )

        let ipv6Host = glHost(baseURL: "http://[::1]:8080")
        guard let ipv6View = planned("glab mr view 7 --repo group/app", hosts: [ipv6Host]) else { return }
        XCTAssertEqual(ipv6View.steps[0].url.absoluteString, "http://[::1]:8080/api/v4/projects/group%2Fapp/merge_requests/7")

        if let plan = planned("gh pr list --repo owner/repo --state all", hosts: [gh]) {
            assertNoToken(plan, token: token)
            assertContentTypeRule(plan, provider: .github)
        }
    }

    // MARK: - 6. Change request create

    func testChangeRequestCreatePlansAliasesAndDraft() {
        let gh = ghHost()
        let gl = glHost()

        guard let ghCanonical = planned(
            "gh pr create --repo owner/repo --title T --head feat --base main --body B --draft",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(ghCanonical.steps[0].method, "POST")
        XCTAssertEqual(ghCanonical.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/pulls")
        XCTAssertEqual(
            bodyJSON(ghCanonical.steps[0]),
            .object([
                "title": .string("T"),
                "head": .string("feat"),
                "base": .string("main"),
                "body": .string("B"),
                "draft": .bool(true)
            ])
        )

        guard let ghAliases = planned(
            "gh pr create --repo owner/repo --title T --source feat --target main --description B --draft",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(bodyJSON(ghAliases.steps[0]), bodyJSON(ghCanonical.steps[0]))
        assertContentTypeRule(ghCanonical, provider: .github)

        guard let ghNoDraft = planned(
            "gh pr create --repo owner/repo --title T --head feat --base main",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(
            bodyJSON(ghNoDraft.steps[0]),
            .object([
                "title": .string("T"),
                "head": .string("feat"),
                "base": .string("main")
            ])
        )

        guard let glCanonical = planned(
            "glab mr create --repo group/app --title T --source feat --target main --description B",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(glCanonical.steps[0].method, "POST")
        XCTAssertEqual(glCanonical.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests")
        XCTAssertEqual(
            bodyJSON(glCanonical.steps[0]),
            .object([
                "title": .string("T"),
                "source_branch": .string("feat"),
                "target_branch": .string("main"),
                "description": .string("B")
            ])
        )
        assertContentTypeRule(glCanonical, provider: .gitlab)

        guard let glAliases = planned(
            "glab mr create --repo group/app --title T --head feat --base main --body B",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(bodyJSON(glAliases.steps[0]), bodyJSON(glCanonical.steps[0]))

        guard let glDraft = planned(
            "glab mr create --repo group/app --title T --source feat --target main --draft",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(
            bodyJSON(glDraft.steps[0]),
            .object([
                "title": .string("Draft: T"),
                "source_branch": .string("feat"),
                "target_branch": .string("main")
            ])
        )

        guard let glAlreadyDraft = planned(
            "glab mr create --repo group/app --title \"Draft: T\" --source feat --target main --draft",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(
            bodyJSON(glAlreadyDraft.steps[0]),
            .object([
                "title": .string("Draft: T"),
                "source_branch": .string("feat"),
                "target_branch": .string("main")
            ])
        )
    }

    // MARK: - 7. Review

    func testChangeRequestReviewPlans() {
        let gh = ghHost()
        let gl = glHost()

        guard let ghApprove = planned("gh pr review 7 --repo owner/repo --approve", hosts: [gh]) else { return }
        XCTAssertEqual(ghApprove.steps[0].method, "POST")
        XCTAssertEqual(ghApprove.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/pulls/7/reviews")
        XCTAssertEqual(bodyJSON(ghApprove.steps[0]), .object(["event": .string("APPROVE")]))

        guard let ghApproveBody = planned(
            "gh pr review 7 --repo owner/repo --approve --body LGTM",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(
            bodyJSON(ghApproveBody.steps[0]),
            .object(["event": .string("APPROVE"), "body": .string("LGTM")])
        )

        guard let ghChanges = planned(
            "gh pr review 7 --repo owner/repo --request-changes --body Fix",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(
            bodyJSON(ghChanges.steps[0]),
            .object(["event": .string("REQUEST_CHANGES"), "body": .string("Fix")])
        )

        guard let ghComment = planned(
            "gh pr review 7 --repo owner/repo --comment --body Note",
            hosts: [gh]
        ) else { return }
        XCTAssertEqual(
            bodyJSON(ghComment.steps[0]),
            .object(["event": .string("COMMENT"), "body": .string("Note")])
        )

        // Direct planner body guards
        let directBase = GitRequestPlanner.plan(
            command: .changeRequestReview(repo: repo("owner/repo"), number: 7, event: .requestChanges, body: nil),
            host: gh,
            program: .gh,
            token: token
        )
        XCTAssertEqual(directBase, .failure(.usage(.reviewBodyRequired("--request-changes"))))
        let directCommentNil = GitRequestPlanner.plan(
            command: .changeRequestReview(repo: repo("owner/repo"), number: 7, event: .comment, body: "   "),
            host: gh,
            program: .gh,
            token: token
        )
        XCTAssertEqual(directCommentNil, .failure(.usage(.reviewBodyRequired("--comment"))))

        // GitLab approve without body: one step without body
        guard let glApprove = planned("glab mr review 7 --repo group/app --approve", hosts: [gl]) else { return }
        XCTAssertEqual(glApprove.steps.count, 1)
        XCTAssertEqual(glApprove.steps[0].method, "POST")
        XCTAssertEqual(glApprove.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/approve")
        XCTAssertNil(glApprove.steps[0].body)
        XCTAssertNil(glApprove.steps[0].headers["Content-Type"])
        XCTAssertEqual(glApprove.steps[0].role, .primary)
        assertContentTypeRule(glApprove, provider: .gitlab)

        // GitLab approve with body: approve then follow-up note
        guard let glApproveNote = planned(
            "glab mr review 7 --repo group/app --approve --body LGTM",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(glApproveNote.steps.count, 2)
        XCTAssertEqual(glApproveNote.steps[0].role, .primary)
        XCTAssertEqual(glApproveNote.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/approve")
        XCTAssertNil(glApproveNote.steps[0].body)
        XCTAssertEqual(glApproveNote.steps[1].role, .followUp)
        XCTAssertEqual(glApproveNote.steps[1].method, "POST")
        XCTAssertEqual(glApproveNote.steps[1].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/notes")
        XCTAssertEqual(bodyJSON(glApproveNote.steps[1]), .object(["body": .string("LGTM")]))
        assertContentTypeRule(glApproveNote, provider: .gitlab)

        // GitLab comment
        guard let glComment = planned(
            "glab mr review 7 --repo group/app --comment --body Note",
            hosts: [gl]
        ) else { return }
        XCTAssertEqual(glComment.steps.count, 1)
        XCTAssertEqual(glComment.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/notes")
        XCTAssertEqual(bodyJSON(glComment.steps[0]), .object(["body": .string("Note")]))

        // GitLab request-changes unsupported
        XCTAssertEqual(
            planError("glab mr review 7 --repo group/app --request-changes --body Fix", hosts: [gl]),
            .unsupportedForProvider("request-changes")
        )
    }

    // MARK: - 8. Merge and state

    func testChangeRequestMergeAndStatePlans() {
        let gh = ghHost()
        let gl = glHost()

        guard let ghMerge = planned("gh pr merge 7 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(ghMerge.steps[0].method, "PUT")
        XCTAssertEqual(ghMerge.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/pulls/7/merge")
        XCTAssertEqual(bodyJSON(ghMerge.steps[0]), .object(["merge_method": .string("merge")]))

        guard let ghSquash = planned("gh pr merge 7 --repo owner/repo --method squash", hosts: [gh]) else { return }
        XCTAssertEqual(bodyJSON(ghSquash.steps[0]), .object(["merge_method": .string("squash")]))

        guard let ghRebase = planned("gh pr merge 7 --repo owner/repo --method rebase", hosts: [gh]) else { return }
        XCTAssertEqual(bodyJSON(ghRebase.steps[0]), .object(["merge_method": .string("rebase")]))

        guard let glMerge = planned("glab mr merge 7 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(glMerge.steps[0].method, "PUT")
        XCTAssertEqual(glMerge.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7/merge")
        XCTAssertEqual(bodyJSON(glMerge.steps[0]), .object(["squash": .bool(false)]))

        guard let glSquash = planned("glab mr merge 7 --repo group/app --method squash", hosts: [gl]) else { return }
        XCTAssertEqual(bodyJSON(glSquash.steps[0]), .object(["squash": .bool(true)]))

        XCTAssertEqual(
            planError("glab mr merge 7 --repo group/app --method rebase", hosts: [gl]),
            .unsupportedForProvider("rebase")
        )

        guard let ghClose = planned("gh pr close 7 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(ghClose.steps[0].method, "PATCH")
        XCTAssertEqual(ghClose.steps[0].url.absoluteString, "https://api.github.com/repos/owner/repo/pulls/7")
        XCTAssertEqual(bodyJSON(ghClose.steps[0]), .object(["state": .string("closed")]))

        guard let ghReopen = planned("gh pr reopen 7 --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(bodyJSON(ghReopen.steps[0]), .object(["state": .string("open")]))

        guard let glClose = planned("glab mr close 7 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(glClose.steps[0].method, "PUT")
        XCTAssertEqual(glClose.steps[0].url.absoluteString, "https://gitlab.example.com/gitlab/api/v4/projects/group%2Fapp/merge_requests/7")
        XCTAssertEqual(bodyJSON(glClose.steps[0]), .object(["state_event": .string("close")]))

        guard let glReopen = planned("glab mr reopen 7 --repo group/app", hosts: [gl]) else { return }
        XCTAssertEqual(bodyJSON(glReopen.steps[0]), .object(["state_event": .string("reopen")]))
    }

    // MARK: - 9. Guards

    func testPlannerGuards() {
        let gh = ghHost()
        let gl = glHost()
        guard let invocation = try? GitCLIParser.parse(line: "gh issue list", hosts: [gh]).get() else {
            return XCTFail("Parse failed")
        }

        XCTAssertEqual(
            GitRequestPlanner.plan(
                command: invocation.command,
                host: gh,
                program: .gh,
                token: ""
            ),
            .failure(.tokenMissing)
        )
        XCTAssertEqual(
            GitRequestPlanner.plan(
                command: .authStatus,
                host: gl,
                program: .gh,
                token: token
            ),
            .failure(.providerMismatch(program: "gh", provider: .gitlab))
        )
        let invalidHost = GitHost(provider: .github, baseURL: "ftp://x")
        XCTAssertEqual(
            GitRequestPlanner.plan(
                command: .authStatus,
                host: invalidHost,
                program: .gh,
                token: token
            ),
            .failure(.invalidURL)
        )
        XCTAssertEqual(
            GitRequestPlanner.plan(
                command: .help(nil),
                host: gh,
                program: .gh,
                token: token
            ),
            .failure(.usage(.unknownCommand("help")))
        )

        guard let plan = planned("gh issue list --repo owner/repo", hosts: [gh]) else { return }
        XCTAssertEqual(plan.host, gh)
        XCTAssertEqual(plan.provider, .github)
        assertNoToken(plan, token: token)
        assertContentTypeRule(plan, provider: .github)

        guard let glPlan = planned("glab issue create --repo group/app --title T", hosts: [gl]) else { return }
        XCTAssertEqual(glPlan.host, gl)
        XCTAssertEqual(glPlan.provider, .gitlab)
        assertNoToken(glPlan, token: token)
        assertContentTypeRule(glPlan, provider: .gitlab)
    }
}
