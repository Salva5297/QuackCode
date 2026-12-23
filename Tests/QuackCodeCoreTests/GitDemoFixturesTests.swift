import Foundation
import XCTest
@testable import QuackCodeCore

final class GitDemoFixturesTests: XCTestCase {
    private func lines(_ result: GitCLIResult) -> [String] {
        result.lines.map(\.text)
    }

    private func text(_ result: GitCLIResult) -> String {
        lines(result).joined(separator: "\n")
    }

    private func runFlow(_ commands: [String], provider: GitProvider) async -> [GitCLIResult] {
        let host = GitDemoFixtures.host(provider: provider)
        let executor = GitCLIExecutor(transport: GitDemoFixtures.transport(provider: provider))
        var results: [GitCLIResult] = []
        for line in commands {
            let result = await executor.execute(
                line: line,
                hosts: [host],
                activeHostID: host.id,
                tokenProvider: { _ in "" }
            )
            results.append(result)
        }
        return results
    }

    private func assertNoDemoRedactionMarks(_ results: [GitCLIResult], file: StaticString = #filePath, line: UInt = #line) {
        for result in results {
            let joined = text(result)
            XCTAssertFalse(joined.contains("@***"), "Demo output should keep @demo: \(joined)", file: file, line: line)
            XCTAssertFalse(joined.contains("octo/***"), "Demo output should keep octo/demo", file: file, line: line)
            XCTAssertFalse(joined.contains("demo/***"), "Demo output should keep demo/app", file: file, line: line)
        }
    }

    // MARK: - 1. Demo hosts

    func testDemoHosts() {
        let github = GitDemoFixtures.host(provider: .github)
        XCTAssertEqual(github.name, "Demo GitHub")
        XCTAssertEqual(github.baseURL, "https://github.com")
        XCTAssertEqual(github.provider, .github)
        XCTAssertTrue(github.isDemo)
        XCTAssertEqual(github.account, "demo")
        XCTAssertEqual(github.accountName, "Demo")

        let gitlab = GitDemoFixtures.host(provider: .gitlab)
        XCTAssertEqual(gitlab.name, "Demo GitLab")
        XCTAssertEqual(gitlab.baseURL, "https://gitlab.com")
        XCTAssertEqual(gitlab.provider, .gitlab)
        XCTAssertTrue(gitlab.isDemo)
        XCTAssertEqual(gitlab.account, "demo")
        XCTAssertEqual(gitlab.accountName, "Demo")

        let first: any GitHTTPTransport = GitDemoFixtures.transport(provider: .github)
        let second: any GitHTTPTransport = GitDemoFixtures.transport(provider: .github)
        XCTAssertTrue(first is GitDemoTransport)
        XCTAssertTrue(second is GitDemoTransport)
        XCTAssertFalse((first as AnyObject) === (second as AnyObject), "Each transport must be a fresh instance")
    }

    // MARK: - 2. GitHub demo flow

    private func githubCommands() -> [String] {
        [
            "gh auth status",
            "gh issue list",
            "gh issue list --all",
            "gh issue list --all --state all",
            "gh issue list --repo octo/demo",
            "gh issue list --repo octo/demo --state all",
            "gh issue list --repo octo/demo --all --state closed",
            "gh issue list --repo octo/demo --all --state all",
            "gh issue view 1 --repo octo/demo",
            "gh issue create --repo octo/demo --title \"Nueva\" --body \"Texto\" --label bug --assignee @me",
            "gh issue list --repo octo/demo --state all",
            "gh issue list --repo octo/demo --all --state all",
            "gh issue comment 1 --repo octo/demo --body \"Hola\"",
            "gh issue view 1 --repo octo/demo",
            "gh issue close 1 --repo octo/demo",
            "gh issue view 1 --repo octo/demo",
            "gh issue reopen 1 --repo octo/demo",
            "gh issue view 1 --repo octo/demo",
            "gh pr list --repo octo/demo",
            "gh pr list --repo octo/demo --state all",
            "gh pr view 3 --repo octo/demo",
            "gh pr create --repo octo/demo --title \"Otra\" --head feat/x --base main --draft",
            "gh pr list --repo octo/demo --state all",
            "gh pr comment 3 --repo octo/demo --body \"Bien\"",
            "gh pr review 3 --repo octo/demo --approve --body \"LGTM\"",
            "gh pr review 3 --repo octo/demo --request-changes --body \"Fix\"",
            "gh pr review 3 --repo octo/demo --comment --body \"Nota\"",
            "gh pr merge 3 --repo octo/demo --method squash",
            "gh pr list --repo octo/demo --state all",
            "gh pr list --repo octo/demo",
            "gh pr close 6 --repo octo/demo",
            "gh pr reopen 6 --repo octo/demo"
        ]
    }

    func testDemoGitHubFlows() async {
        let results = await runFlow(githubCommands(), provider: .github)
        XCTAssertEqual(results.count, 32)
        for (index, result) in results.enumerated() {
            XCTAssertFalse(result.isError, "Unexpected error at step \(index): \(text(result))")
        }
        assertNoDemoRedactionMarks(results)

        // 0 auth status
        XCTAssertTrue(text(results[0]).contains("@demo"))

        let row1 = "#1  open  Bug de ejemplo  octo/demo  @demo"
        let row2 = "#2  closed  Mejora de ejemplo  octo/demo  —"

        // 1-3 host-wide lists
        XCTAssertEqual(lines(results[1]), [row1])
        XCTAssertEqual(lines(results[2]), [row1])
        XCTAssertEqual(lines(results[3]), [row1, row2])

        // 4-7 repo-scoped lists
        XCTAssertEqual(lines(results[4]), [row1])
        XCTAssertEqual(lines(results[5]), [row1])
        XCTAssertEqual(lines(results[6]), [row2])
        XCTAssertEqual(lines(results[7]), [row1, row2])

        // 8 view 1
        let view1 = text(results[8])
        XCTAssertTrue(view1.contains("#1 Bug de ejemplo"))
        XCTAssertTrue(view1.contains("Los pasos para reproducirlo."))
        XCTAssertTrue(view1.contains("Gracias, lo reviso."))
        XCTAssertTrue(view1.contains("https://github.com/octo/demo/issues/1"))

        // 9 create -> #5
        XCTAssertTrue(text(results[9]).contains("#5"))
        XCTAssertTrue(text(results[9]).contains("https://github.com/octo/demo/issues/5"))

        // 10-11 lists after create
        let row5 = "#5  open  Nueva  octo/demo  @demo"
        XCTAssertEqual(lines(results[10]), [row1, row5])
        XCTAssertEqual(lines(results[11]), [row1, row2, row5])

        // 12-13 comment and view includes it
        XCTAssertTrue(text(results[13]).contains("Hola"))

        // 14-17 close/reopen state in view
        XCTAssertTrue(results[15].lines[1].text.contains("closed"))
        XCTAssertTrue(results[17].lines[1].text.contains("open"))

        // 18-19 PR lists
        let pr3 = "#3  open  Añadir función  octo/demo  @demo"
        let pr4 = "#4  merged  Arreglo antiguo  octo/demo  —"
        XCTAssertEqual(lines(results[18]), [pr3])
        XCTAssertEqual(lines(results[19]), [pr3, pr4])

        // 20 PR view
        let prView = text(results[20])
        XCTAssertTrue(prView.contains("#3 Añadir función"))
        XCTAssertTrue(prView.contains("feat/demo"))
        XCTAssertTrue(prView.contains("main"))
        XCTAssertTrue(prView.contains("Cambios propuestos."))
        XCTAssertTrue(prView.contains("https://github.com/octo/demo/pull/3"))

        // 21 create PR -> #6
        XCTAssertTrue(text(results[21]).contains("#6"))
        XCTAssertTrue(text(results[21]).contains("https://github.com/octo/demo/pull/6"))

        // 22 PR list all includes new PR
        let pr6 = "#6  open  Otra  octo/demo  —"
        XCTAssertEqual(lines(results[22]), [pr3, pr4, pr6])

        // 23-26 comment and reviews
        XCTAssertTrue(text(results[23]).contains("https://github.com/octo/demo/pull/3"))
        XCTAssertTrue(text(results[24]).contains("https://github.com/octo/demo/pull/3"))
        XCTAssertTrue(text(results[25]).contains("https://github.com/octo/demo/pull/3"))
        XCTAssertTrue(text(results[26]).contains("https://github.com/octo/demo/pull/3"))

        // 27-29 merge #3
        XCTAssertTrue(text(results[27]).contains("https://github.com/octo/demo/pull/3"))
        let merged3 = "#3  merged  Añadir función  octo/demo  @demo"
        XCTAssertEqual(lines(results[28]), [merged3, pr4, pr6])
        XCTAssertEqual(lines(results[29]), [pr6])

        // 30-31 close/reopen #6
        XCTAssertTrue(text(results[30]).contains("https://github.com/octo/demo/pull/6"))
        XCTAssertTrue(text(results[31]).contains("https://github.com/octo/demo/pull/6"))

        // Deterministic: same sequence on a fresh transport gives identical lines
        let repeated = await runFlow(githubCommands(), provider: .github)
        XCTAssertEqual(repeated.map { lines($0) }, results.map { lines($0) })
    }

    // MARK: - 3. GitLab demo flow

    private func gitlabCommands() -> [String] {
        [
            "glab auth status",
            "glab issue list",
            "glab issue list --all",
            "glab issue list --all --state all",
            "glab issue view 1 --repo demo/app",
            "glab issue list --repo demo/app",
            "glab issue list --repo demo/app --state all",
            "glab issue list --repo demo/app --all --state closed",
            "glab issue list --repo demo/app --all --state all",
            "glab issue create --repo demo/app --title \"Nueva\" --assignee @me",
            "glab issue list --repo demo/app --state all",
            "glab issue list --repo demo/app --all --state all",
            "glab issue comment 1 --repo demo/app --body \"Hola\"",
            "glab issue view 1 --repo demo/app",
            "glab issue close 1 --repo demo/app",
            "glab issue view 1 --repo demo/app",
            "glab issue reopen 1 --repo demo/app",
            "glab issue view 1 --repo demo/app",
            "glab mr list --repo demo/app",
            "glab mr list --repo demo/app --state all",
            "glab mr view 3 --repo demo/app",
            "glab mr create --repo demo/app --title \"Otra\" --source feat/x --target main --draft",
            "glab mr list --repo demo/app --state all",
            "glab mr comment 3 --repo demo/app --body \"Bien\"",
            "glab mr review 3 --repo demo/app --approve --body \"LGTM\"",
            "glab mr review 3 --repo demo/app --comment --body \"Nota\"",
            "glab mr merge 3 --repo demo/app --method squash",
            "glab mr list --repo demo/app --state all",
            "glab mr list --repo demo/app",
            "glab mr close 6 --repo demo/app",
            "glab mr reopen 6 --repo demo/app",
            "glab mr review 3 --repo demo/app --request-changes --body \"Fix\"",
            "glab mr merge 6 --repo demo/app --method rebase",
            "gh issue list"
        ]
    }

    func testDemoGitLabFlows() async {
        let results = await runFlow(gitlabCommands(), provider: .gitlab)
        XCTAssertEqual(results.count, 34)
        for (index, result) in results.enumerated() where index < 31 {
            XCTAssertFalse(result.isError, "Unexpected error at step \(index): \(text(result))")
        }
        assertNoDemoRedactionMarks(results)

        // 0 auth status
        XCTAssertTrue(text(results[0]).contains("@demo"))

        let row1 = "#1  open  Bug de ejemplo  demo/app  @demo"
        let row2 = "#2  closed  Mejora de ejemplo  demo/app  —"

        // 1-3 host-wide lists
        XCTAssertEqual(lines(results[1]), [row1])
        XCTAssertEqual(lines(results[2]), [row1])
        XCTAssertEqual(lines(results[3]), [row1, row2])

        // 4 view 1
        let view1 = text(results[4])
        XCTAssertTrue(view1.contains("#1 Bug de ejemplo"))
        XCTAssertTrue(view1.contains("Los pasos para reproducirlo."))
        XCTAssertTrue(view1.contains("Gracias, lo reviso."))
        XCTAssertTrue(view1.contains("https://gitlab.com/demo/app/-/issues/1"))

        // 5-8 repo-scoped lists
        XCTAssertEqual(lines(results[5]), [row1])
        XCTAssertEqual(lines(results[6]), [row1])
        XCTAssertEqual(lines(results[7]), [row2])
        XCTAssertEqual(lines(results[8]), [row1, row2])

        // 9 create with @me -> /user id 1 -> #5 assigned demo
        XCTAssertTrue(text(results[9]).contains("#5"))
        XCTAssertTrue(text(results[9]).contains("https://gitlab.com/demo/app/-/issues/5"))

        // 10-11 lists after create
        let row5 = "#5  open  Nueva  demo/app  @demo"
        XCTAssertEqual(lines(results[10]), [row1, row5])
        XCTAssertEqual(lines(results[11]), [row1, row2, row5])

        // 12-13 comment and view includes it
        XCTAssertTrue(text(results[13]).contains("Hola"))

        // 14-17 close/reopen state in view: GitLab opened normalizes to open
        XCTAssertTrue(results[15].lines[1].text.contains("closed"))
        XCTAssertTrue(results[17].lines[1].text.contains("open"))
        XCTAssertFalse(results[17].lines[1].text.contains("opened"))

        // 18-19 MR lists
        let mr3 = "#3  open  Añadir función  demo/app  @demo"
        let mr4 = "#4  merged  Arreglo antiguo  demo/app  —"
        XCTAssertEqual(lines(results[18]), [mr3])
        XCTAssertEqual(lines(results[19]), [mr3, mr4])

        // 20 MR view
        let mrView = text(results[20])
        XCTAssertTrue(mrView.contains("#3 Añadir función"))
        XCTAssertTrue(mrView.contains("feat/demo"))
        XCTAssertTrue(mrView.contains("main"))
        XCTAssertTrue(mrView.contains("Cambios propuestos."))
        XCTAssertTrue(mrView.contains("https://gitlab.com/demo/app/-/merge_requests/3"))

        // 21 create MR -> #6 with Draft: prefix
        XCTAssertTrue(text(results[21]).contains("#6"))
        XCTAssertTrue(text(results[21]).contains("https://gitlab.com/demo/app/-/merge_requests/6"))

        // 22 MR list all includes new MR
        let mr6 = "#6  open  Draft: Otra  demo/app  —"
        XCTAssertEqual(lines(results[22]), [mr3, mr4, mr6])

        // 23-25 comment, approve + note, comment review
        XCTAssertTrue(text(results[23]).contains("https://gitlab.com/demo/app/-/merge_requests/3"))
        XCTAssertTrue(text(results[24]).contains("https://gitlab.com/demo/app/-/merge_requests/3"))
        XCTAssertTrue(text(results[25]).contains("https://gitlab.com/demo/app/-/merge_requests/3"))

        // 26-28 merge #3
        XCTAssertTrue(text(results[26]).contains("https://gitlab.com/demo/app/-/merge_requests/3"))
        let merged3 = "#3  merged  Añadir función  demo/app  @demo"
        XCTAssertEqual(lines(results[27]), [merged3, mr4, mr6])
        XCTAssertEqual(lines(results[28]), [mr6])

        // 29-30 close/reopen #6
        XCTAssertTrue(text(results[29]).contains("https://gitlab.com/demo/app/-/merge_requests/6"))
        XCTAssertTrue(text(results[30]).contains("https://gitlab.com/demo/app/-/merge_requests/6"))

        // 31 request-changes unsupported
        XCTAssertTrue(results[31].isError)
        XCTAssertTrue(text(results[31]).contains("request-changes"))

        // 32 rebase unsupported
        XCTAssertTrue(results[32].isError)
        XCTAssertTrue(text(results[32]).contains("rebase"))

        // 33 gh on GitLab demo host -> provider mismatch
        XCTAssertTrue(results[33].isError)
        XCTAssertNil(results[33].host)
        XCTAssertTrue(text(results[33]).contains("gh"))
        XCTAssertTrue(text(results[33]).contains("GitLab"))

        // Deterministic: same sequence on a fresh transport gives identical lines
        let repeated = await runFlow(gitlabCommands(), provider: .gitlab)
        XCTAssertEqual(repeated.map { lines($0) }, results.map { lines($0) })
    }

    // MARK: - 4. Per-transport state

    func testDemoStateIsPerTransport() async {
        let host = GitDemoFixtures.host(provider: .github)
        let transportA = GitDemoFixtures.transport(provider: .github)
        let transportB = GitDemoFixtures.transport(provider: .github)
        XCTAssertFalse(transportA === transportB)

        let executorA = GitCLIExecutor(transport: transportA)
        let created = await executorA.execute(
            line: "gh issue create --repo octo/demo --title \"Solo A\"",
            hosts: [host],
            activeHostID: host.id,
            tokenProvider: { _ in "" }
        )
        XCTAssertFalse(created.isError)
        XCTAssertTrue(text(created).contains("#5"))

        let executorB = GitCLIExecutor(transport: transportB)
        let listAllB = await executorB.execute(
            line: "gh issue list --repo octo/demo --all --state all",
            hosts: [host],
            activeHostID: host.id,
            tokenProvider: { _ in "" }
        )
        XCTAssertFalse(listAllB.isError)
        XCTAssertEqual(lines(listAllB), [
            "#1  open  Bug de ejemplo  octo/demo  @demo",
            "#2  closed  Mejora de ejemplo  octo/demo  —"
        ])

        let listAssignedB = await executorB.execute(
            line: "gh issue list --repo octo/demo --state all",
            hosts: [host],
            activeHostID: host.id,
            tokenProvider: { _ in "" }
        )
        XCTAssertFalse(listAssignedB.isError)
        XCTAssertEqual(lines(listAssignedB), ["#1  open  Bug de ejemplo  octo/demo  @demo"])

        let createdB = await executorB.execute(
            line: "gh issue create --repo octo/demo --title \"Solo B\"",
            hosts: [host],
            activeHostID: host.id,
            tokenProvider: { _ in "" }
        )
        XCTAssertFalse(createdB.isError)
        XCTAssertTrue(text(createdB).contains("#5"))

        let transportC = GitDemoFixtures.transport(provider: .gitlab)
        let transportD = GitDemoFixtures.transport(provider: .gitlab)
        XCTAssertFalse(transportC === transportD)
    }

    // MARK: - 5. S3 demo host identity

    func testDemoHostIDIdentityAndFreshState() async {
        let fixedID = UUID(uuidString: "00000000-0000-4000-8000-0000000000E5")!
        let github = GitDemoFixtures.host(provider: .github, id: fixedID)
        XCTAssertEqual(github.id, fixedID)
        XCTAssertEqual(github.name, "Demo GitHub")
        XCTAssertEqual(github.baseURL, "https://github.com")
        XCTAssertEqual(github.provider, .github)
        XCTAssertTrue(github.isDemo)
        XCTAssertEqual(github.account, "demo")
        XCTAssertEqual(github.accountName, "Demo")

        let gitlab = GitDemoFixtures.host(provider: .gitlab)
        XCTAssertEqual(gitlab.name, "Demo GitLab")
        XCTAssertEqual(gitlab.baseURL, "https://gitlab.com")
        XCTAssertEqual(gitlab.provider, .gitlab)
        XCTAssertTrue(gitlab.isDemo)
        XCTAssertEqual(gitlab.account, "demo")
        XCTAssertEqual(gitlab.accountName, "Demo")

        let first: any GitHTTPTransport = GitDemoFixtures.transport(provider: .github)
        let second: any GitHTTPTransport = GitDemoFixtures.transport(provider: .github)
        XCTAssertTrue(first is GitDemoTransport)
        XCTAssertTrue(second is GitDemoTransport)
        XCTAssertFalse((first as AnyObject) === (second as AnyObject))

        let executor = GitCLIExecutor(transport: first)
        let created = await executor.execute(
            line: "gh issue create --repo octo/demo --title \"Solo E5\"",
            hosts: [github],
            activeHostID: github.id,
            tokenProvider: { _ in "" }
        )
        XCTAssertFalse(created.isError)
        XCTAssertTrue(text(created).contains("#5"))

        let fresh = await GitCLIExecutor(transport: second).execute(
            line: "gh issue list --repo octo/demo --all --state all",
            hosts: [github],
            activeHostID: github.id,
            tokenProvider: { _ in "" }
        )
        XCTAssertFalse(fresh.isError)
        XCTAssertEqual(lines(fresh), [
            "#1  open  Bug de ejemplo  octo/demo  @demo",
            "#2  closed  Mejora de ejemplo  octo/demo  —"
        ])
    }
}
