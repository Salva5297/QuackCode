import Foundation
import XCTest
@testable import QuackCodeCore

final class GitCLIParserTests: XCTestCase {
    private let ghID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    private let glID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!

    private func ghHost() -> GitHost {
        GitHost(
            id: ghID,
            name: "Work",
            provider: .github,
            baseURL: "https://github.com",
            account: "ana"
        )
    }

    private func glHost() -> GitHost {
        GitHost(
            id: glID,
            name: "GitLab",
            provider: .gitlab,
            baseURL: "https://gitlab.example.com/gitlab",
            account: "bea"
        )
    }

    private func parserHosts() -> [GitHost] { [ghHost(), glHost()] }

    private func inferredActive(for line: String, hosts: [GitHost]) -> UUID? {
        if line.hasPrefix("glab ") {
            return hosts.first(where: { $0.provider == .gitlab })?.id ?? hosts.first?.id
        }
        if line.hasPrefix("gh ") {
            return hosts.first(where: { $0.provider == .github })?.id ?? hosts.first?.id
        }
        return hosts.first?.id
    }

    private func usageError(
        _ line: String,
        hosts: [GitHost]? = nil,
        activeHostID: UUID? = nil,
        file: StaticString = #filePath,
        line sourceLine: UInt = #line
    ) -> GitUsageError? {
        let hostList = hosts ?? parserHosts()
        let result = GitCLIParser.parse(
            line: line,
            hosts: hostList,
            activeHostID: activeHostID ?? inferredActive(for: line, hosts: hostList)
        )
        switch result {
        case .success:
            XCTFail("Expected usage error for: \(line)", file: file, line: sourceLine)
            return nil
        case .failure(let error):
            guard case .usage(let usage) = error else {
                XCTFail("Expected usage error for: \(line), got \(error)", file: file, line: sourceLine)
                return nil
            }
            return usage
        }
    }

    private func assertUsage(
        _ line: String,
        _ expected: GitUsageError,
        hosts: [GitHost]? = nil,
        activeHostID: UUID? = nil,
        file: StaticString = #filePath,
        line sourceLine: UInt = #line
    ) {
        XCTAssertEqual(
            usageError(line, hosts: hosts, activeHostID: activeHostID, file: file, line: sourceLine),
            expected,
            "Line: \(line)",
            file: file,
            line: sourceLine
        )
    }

    private func parsed(
        _ line: String,
        hosts: [GitHost]? = nil,
        activeHostID: UUID? = nil,
        file: StaticString = #filePath,
        line sourceLine: UInt = #line
    ) -> GitInvocation? {
        let hostList = hosts ?? parserHosts()
        let result = GitCLIParser.parse(
            line: line,
            hosts: hostList,
            activeHostID: activeHostID ?? inferredActive(for: line, hosts: hostList)
        )
        switch result {
        case .success(let value):
            return value
        case .failure(let error):
            XCTFail("Unexpected failure for \(line): \(error)", file: file, line: sourceLine)
            return nil
        }
    }

    private func repo(_ path: String) -> GitRepo {
        GitRepo(path: path, host: nil)
    }

    // MARK: - 1. Tokenizer

    func testTokenizerQuotesEscapesAndConcatenation() {
        XCTAssertEqual(try? GitCLITokenizer.tokenize("gh issue list").get(), ["gh", "issue", "list"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("gh   issue\tlist").get(), ["gh", "issue", "list"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("'' \"\"").get(), ["", ""])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("a\"\"b").get(), ["ab"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("'a b' 'c\\nd'").get(), ["a b", "c\\nd"])
        XCTAssertEqual(
            try? GitCLITokenizer.tokenize("\"a b\" \"line\\nnext\\tend\\\\\"").get(),
            ["a b", "line\nnext\tend\\"]
        )
        XCTAssertEqual(try? GitCLITokenizer.tokenize("\"a b\"").get(), ["a b"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("\\q").get(), ["q"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("a\\ b c\\nd").get(), ["a b", "c\nd"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("x\\ty").get(), ["x\ty"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("a\\\\b").get(), ["a\\b"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("\\\\n").get(), ["\\n"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("\"a\"'b'c").get(), ["abc"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("gh issue list --limit=5").get(), ["gh", "issue", "list", "--limit=5"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("").get(), [])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("   \t\n").get(), [])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("abc\\").get(), ["abc\\"])
        XCTAssertEqual(try? GitCLITokenizer.tokenize("\\").get(), ["\\"])

        for invalid in ["'abc", "\"abc", "abc 'def", "abc \"def"] {
            switch GitCLITokenizer.tokenize(invalid) {
            case .success:
                XCTFail("Expected unterminated quote for \(invalid)")
            case .failure(let error):
                XCTAssertEqual(error, .usage(.unterminatedQuote), "For \(invalid)")
            }
        }
    }

    // MARK: - 2. Every command

    func testParsesEveryCommandIntoExpectedTypedCommand() {
        let gh = ghHost()
        let gl = glHost()

        XCTAssertEqual(
            parsed("gh auth status"),
            GitInvocation(program: .gh, host: gh, command: .authStatus)
        )
        XCTAssertEqual(
            parsed("gh issue list"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueList(GitIssueListOptions(
                    scope: .assigned,
                    state: .open,
                    repo: nil,
                    limit: 20
                ))
            )
        )
        XCTAssertEqual(
            parsed("gh issue list --all --state closed --limit 5"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueList(GitIssueListOptions(
                    scope: .all,
                    state: .closed,
                    repo: nil,
                    limit: 5
                ))
            )
        )
        XCTAssertEqual(
            parsed("gh issue list --repo owner/repo"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueList(GitIssueListOptions(
                    scope: .assigned,
                    state: .open,
                    repo: repo("owner/repo"),
                    limit: 20
                ))
            )
        )
        XCTAssertEqual(
            parsed("glab issue list --repo group/sub/project --state all --limit 100"),
            GitInvocation(
                program: .glab,
                host: gl,
                command: .issueList(GitIssueListOptions(
                    scope: .assigned,
                    state: .all,
                    repo: repo("group/sub/project"),
                    limit: 100
                ))
            )
        )
        XCTAssertEqual(
            parsed("gh issue view 12 --repo owner/repo"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueView(repo: repo("owner/repo"), number: 12)
            )
        )
        XCTAssertEqual(
            parsed("gh issue create --repo owner/repo --title \"Bug\" --body \"Line1\\nLine2\" --label bug --label urgent --assignee @me"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueCreate(
                    repo: repo("owner/repo"),
                    title: "Bug",
                    body: "Line1\nLine2",
                    labels: ["bug", "urgent"],
                    assignMe: true
                )
            )
        )
        XCTAssertEqual(
            parsed("gh issue create --repo owner/repo --title T"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueCreate(
                    repo: repo("owner/repo"),
                    title: "T",
                    body: nil,
                    labels: [],
                    assignMe: false
                )
            )
        )
        XCTAssertEqual(
            parsed("gh issue comment 12 --repo owner/repo --body \"Hola\""),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueComment(repo: repo("owner/repo"), number: 12, body: "Hola")
            )
        )
        XCTAssertEqual(
            parsed("gh issue close 12 --repo owner/repo"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueState(repo: repo("owner/repo"), number: 12, change: .close)
            )
        )
        XCTAssertEqual(
            parsed("gh issue reopen 12 --repo owner/repo"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueState(repo: repo("owner/repo"), number: 12, change: .reopen)
            )
        )
        XCTAssertEqual(
            parsed("gh pr list --repo owner/repo"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .changeRequestList(repo: repo("owner/repo"), state: .open, limit: 20)
            )
        )
        XCTAssertEqual(
            parsed("glab mr list --repo group/app"),
            GitInvocation(
                program: .glab,
                host: gl,
                command: .changeRequestList(repo: repo("group/app"), state: .open, limit: 20)
            )
        )
        XCTAssertEqual(
            parsed("gh pr view 7 --repo owner/repo"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestView(repo: repo("owner/repo"), number: 7))
        )
        XCTAssertEqual(
            parsed("glab mr view 7 --repo group/app"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestView(repo: repo("group/app"), number: 7))
        )
        XCTAssertEqual(
            parsed("gh pr create --repo owner/repo --title \"T\" --head feat --base main --body \"B\" --draft"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .changeRequestCreate(
                    repo: repo("owner/repo"),
                    title: "T",
                    body: "B",
                    head: "feat",
                    base: "main",
                    draft: true
                )
            )
        )
        XCTAssertEqual(
            parsed("glab mr create --repo group/app --title \"T\" --source feat --target main --description \"D\" --draft"),
            GitInvocation(
                program: .glab,
                host: gl,
                command: .changeRequestCreate(
                    repo: repo("group/app"),
                    title: "T",
                    body: "D",
                    head: "feat",
                    base: "main",
                    draft: true
                )
            )
        )
        XCTAssertEqual(
            parsed("gh pr comment 7 --repo owner/repo --body B"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestComment(repo: repo("owner/repo"), number: 7, body: "B"))
        )
        XCTAssertEqual(
            parsed("glab mr comment 7 --repo group/app --body B"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestComment(repo: repo("group/app"), number: 7, body: "B"))
        )

        // Review events
        XCTAssertEqual(
            parsed("gh pr review 7 --repo owner/repo --approve"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestReview(repo: repo("owner/repo"), number: 7, event: .approve, body: nil))
        )
        XCTAssertEqual(
            parsed("gh pr review 7 --repo owner/repo --approve --body LGTM"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestReview(repo: repo("owner/repo"), number: 7, event: .approve, body: "LGTM"))
        )
        XCTAssertEqual(
            parsed("gh pr review 7 --repo owner/repo --request-changes --body Fix"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestReview(repo: repo("owner/repo"), number: 7, event: .requestChanges, body: "Fix"))
        )
        XCTAssertEqual(
            parsed("gh pr review 7 --repo owner/repo --comment --body Note"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestReview(repo: repo("owner/repo"), number: 7, event: .comment, body: "Note"))
        )
        XCTAssertEqual(
            parsed("glab mr review 7 --repo group/app --approve"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestReview(repo: repo("group/app"), number: 7, event: .approve, body: nil))
        )
        XCTAssertEqual(
            parsed("glab mr review 7 --repo group/app --comment --body Note"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestReview(repo: repo("group/app"), number: 7, event: .comment, body: "Note"))
        )
        XCTAssertEqual(
            parsed("glab mr review 7 --repo group/app --request-changes --body Fix"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestReview(repo: repo("group/app"), number: 7, event: .requestChanges, body: "Fix"))
        )

        // Merge
        XCTAssertEqual(
            parsed("gh pr merge 7 --repo owner/repo"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestMerge(repo: repo("owner/repo"), number: 7, method: .merge))
        )
        XCTAssertEqual(
            parsed("gh pr merge 7 --repo owner/repo --method squash"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestMerge(repo: repo("owner/repo"), number: 7, method: .squash))
        )
        XCTAssertEqual(
            parsed("gh pr merge 7 --repo owner/repo --method rebase"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestMerge(repo: repo("owner/repo"), number: 7, method: .rebase))
        )
        XCTAssertEqual(
            parsed("glab mr merge 7 --repo group/app --method squash"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestMerge(repo: repo("group/app"), number: 7, method: .squash))
        )
        XCTAssertEqual(
            parsed("glab mr merge 7 --repo group/app --method rebase"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestMerge(repo: repo("group/app"), number: 7, method: .rebase))
        )

        // State
        XCTAssertEqual(
            parsed("gh pr close 7 --repo owner/repo"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestState(repo: repo("owner/repo"), number: 7, change: .close))
        )
        XCTAssertEqual(
            parsed("gh pr reopen 7 --repo owner/repo"),
            GitInvocation(program: .gh, host: gh, command: .changeRequestState(repo: repo("owner/repo"), number: 7, change: .reopen))
        )
        XCTAssertEqual(
            parsed("glab mr close 7 --repo group/app"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestState(repo: repo("group/app"), number: 7, change: .close))
        )
        XCTAssertEqual(
            parsed("glab mr reopen 7 --repo group/app"),
            GitInvocation(program: .glab, host: gl, command: .changeRequestState(repo: repo("group/app"), number: 7, change: .reopen))
        )

        // Help invocations
        XCTAssertEqual(parsed("help", hosts: []), GitInvocation(program: nil, host: nil, command: .help(nil)))
        XCTAssertEqual(parsed("help issues", hosts: []), GitInvocation(program: nil, host: nil, command: .help(.issues)))
        XCTAssertEqual(parsed("help pr", hosts: []), GitInvocation(program: nil, host: nil, command: .help(.pr)))
        XCTAssertEqual(parsed("help mr", hosts: []), GitInvocation(program: nil, host: nil, command: .help(.mr)))
        XCTAssertEqual(parsed("help hosts", hosts: []), GitInvocation(program: nil, host: nil, command: .help(.hosts)))
        XCTAssertEqual(parsed("gh help", hosts: []), GitInvocation(program: .gh, host: nil, command: .help(nil)))
        XCTAssertEqual(parsed("gh help hosts", hosts: []), GitInvocation(program: .gh, host: nil, command: .help(.hosts)))
        XCTAssertEqual(parsed("glab help mr", hosts: []), GitInvocation(program: .glab, host: nil, command: .help(.mr)))

        // --flag=value equals space forms
        XCTAssertEqual(
            parsed("gh issue list --limit=5 --state=closed"),
            parsed("gh issue list --state closed --limit 5")
        )
        XCTAssertEqual(
            parsed("gh issue create --repo=owner/repo --title=Bug --body=Body --assignee=@me"),
            parsed("gh issue create --repo owner/repo --title Bug --body Body --assignee @me")
        )

        // Global flag order independence
        let expectedHost = parsed("gh issue list --host Work")
        XCTAssertEqual(parsed("gh --host Work issue list"), expectedHost)
        XCTAssertEqual(parsed("gh issue --host Work list --all"), parsed("gh issue list --all --host Work"))
        XCTAssertEqual(
            parsed("gh issue view --repo owner/repo 12"),
            parsed("gh issue view 12 --repo owner/repo")
        )
        // Value flag consumes token starting with '-'
        XCTAssertEqual(
            parsed("gh issue comment 12 --repo owner/repo --body -3"),
            GitInvocation(
                program: .gh,
                host: gh,
                command: .issueComment(repo: repo("owner/repo"), number: 12, body: "-3")
            )
        )
        // --limit trimming
        XCTAssertEqual(parsed("gh issue list --limit \" 5 \"")?.command, parsed("gh issue list --limit=5")?.command)
        XCTAssertEqual(parsed("gh issue list --limit=\" 5 \"")?.command, parsed("gh issue list --limit=5")?.command)

        // Zero-padded number
        XCTAssertEqual(
            parsed("gh issue view 007 --repo owner/repo"),
            GitInvocation(program: .gh, host: gh, command: .issueView(repo: repo("owner/repo"), number: 7))
        )
    }

    // MARK: - 3. Host selection

    func testHostSelectionResolve() {
        let gh = ghHost()
        let gl = glHost()
        let hosts = [gh, gl]

        XCTAssertEqual(
            try? GitHostSelection.resolve(selector: "work", hosts: hosts, activeHostID: nil).get(),
            gh
        )
        XCTAssertEqual(
            try? GitHostSelection.resolve(
                selector: "https://gitlab.example.com/gitlab",
                hosts: hosts,
                activeHostID: nil
            ).get(),
            gl
        )
        XCTAssertEqual(
            try? GitHostSelection.resolve(selector: "gitlab.example.com", hosts: hosts, activeHostID: nil).get(),
            gl
        )
        XCTAssertEqual(
            try? GitHostSelection.resolve(selector: "github.com", hosts: hosts, activeHostID: nil).get(),
            gh
        )
        XCTAssertEqual(
            try? GitHostSelection.resolve(selector: nil, hosts: hosts, activeHostID: gl.id).get(),
            gl
        )
        XCTAssertEqual(
            try? GitHostSelection.resolve(selector: nil, hosts: hosts, activeHostID: nil).get(),
            gh
        )

        for selector in ["missing", "  "] {
            if case .failure(let error) = GitHostSelection.resolve(selector: selector, hosts: hosts) {
                XCTAssertEqual(error, .hostMissing)
            } else {
                XCTFail("Expected hostMissing for \(selector)")
            }
        }
        if case .failure(let error) = GitHostSelection.resolve(selector: nil, hosts: []) {
            XCTAssertEqual(error, .hostMissing)
        } else {
            XCTFail("Expected hostMissing for empty hosts")
        }

        // Parse-level host selection
        XCTAssertEqual(
            parsed("glab issue list --host GitLab --repo group/app"),
            GitInvocation(
                program: .glab,
                host: gl,
                command: .issueList(GitIssueListOptions(
                    scope: .assigned,
                    state: .open,
                    repo: repo("group/app"),
                    limit: 20
                ))
            )
        )
        XCTAssertEqual(
            parsed("glab issue list --repo group/app", activeHostID: glID)?.host,
            gl
        )
        if case .failure(let error) = GitCLIParser.parse(line: "gh issue list --host nope", hosts: hosts) {
            XCTAssertEqual(error, .hostMissing)
        } else {
            XCTFail("Expected hostMissing")
        }
        if case .failure(let error) = GitCLIParser.parse(line: "gh issue list", hosts: []) {
            XCTAssertEqual(error, .hostMissing)
        } else {
            XCTFail("Expected hostMissing")
        }
        XCTAssertEqual(parsed("help", hosts: []), GitInvocation(program: nil, host: nil, command: .help(nil)))
        XCTAssertEqual(parsed("gh help", hosts: []), GitInvocation(program: .gh, host: nil, command: .help(nil)))
    }

    // MARK: - 4. Usage errors

    func testParserUsageErrors() {
        assertUsage("", .empty)
        assertUsage("   ", .empty)
        assertUsage("gh", .empty)
        assertUsage("glab", .empty)
        assertUsage("zzz issue list", .unknownProgram("zzz"))
        assertUsage("gh nope", .unknownCommand("nope"))
        assertUsage("gh issue nope", .unknownCommand("issue nope"))
        assertUsage("gh issue", .unknownCommand("issue"))
        assertUsage("gh auth nope", .unknownCommand("auth nope"))

        // Unknown flags
        assertUsage("gh issue list --bogus", .unknownFlag("--bogus"))
        assertUsage("gh issue list -x", .unknownFlag("-x"))
        assertUsage("gh issue list -3", .unknownFlag("-3"))
        assertUsage("gh issue list -", .unknownFlag("-"))
        assertUsage("gh issue list --bogus=1", .unknownFlag("--bogus"))
        assertUsage("gh issue view 12 --repo owner/repo --state open", .unknownFlag("--state"))
        assertUsage("gh issue view 12 --repo owner/repo --limit 5", .unknownFlag("--limit"))
        assertUsage("gh auth status --repo r", .unknownFlag("--repo"))
        assertUsage("gh auth status --state open", .unknownFlag("--state"))
        assertUsage("help --host x", .unknownFlag("--host"))
        assertUsage("gh help --host x", .unknownFlag("--host"))
        assertUsage("help --all", .unknownFlag("--all"))

        // Missing values
        assertUsage("gh issue list --limit", .missingValue("--limit"))
        assertUsage("gh issue list --state", .missingValue("--state"))
        assertUsage("gh issue view 12 --repo", .missingValue("--repo"))
        assertUsage("gh issue comment 12 --repo r --body", .missingValue("--body"))
        assertUsage("gh issue create --repo r --title", .missingValue("--title"))
        assertUsage("gh --host", .missingValue("--host"))
        assertUsage("gh pr create --repo owner/repo --title T --head", .missingValue("--head"))

        // Missing vs empty required
        assertUsage("gh issue view 12", .missingRequired("--repo"))
        assertUsage("gh issue view 12 --repo \"\"", .missingRequired("--repo"))
        assertUsage("gh issue view 12 --repo=\"  \"", .missingRequired("--repo"))
        assertUsage("gh issue create --repo r", .missingRequired("--title"))
        assertUsage("gh issue create --repo r --title \"  \"", .missingRequired("--title"))
        assertUsage("gh issue comment 12 --repo r", .missingRequired("--body"))
        assertUsage("gh issue comment 12 --repo r --body \"   \"", .missingRequired("--body"))
        assertUsage("gh --host \"\"", .missingRequired("--host"))
        assertUsage(
            "gh pr create --repo owner/repo --title T --base main",
            .missingRequired("--head/--source")
        )
        assertUsage(
            "gh pr create --repo owner/repo --title T --head feat",
            .missingRequired("--base/--target")
        )
        assertUsage(
            "gh pr create --repo owner/repo --title T --head \"\" --base main",
            .missingRequired("--head/--source")
        )

        // Positional errors
        assertUsage("gh issue view 12 --repo r extra", .unexpectedArgument("extra"))
        assertUsage("help issues extra", .unexpectedArgument("extra"))
        assertUsage("gh help issues extra", .unexpectedArgument("extra"))
        assertUsage("gh issue view --repo owner/repo", .missingNumber)
        assertUsage("gh pr review --repo owner/repo --approve", .missingNumber)
        assertUsage("gh issue view 0 --repo owner/repo", .invalidNumber("0"))
        assertUsage("gh issue view 00 --repo owner/repo", .invalidNumber("00"))
        assertUsage("gh issue view +4 --repo owner/repo", .invalidNumber("+4"))
        assertUsage("gh issue view 1.5 --repo owner/repo", .invalidNumber("1.5"))
        assertUsage("gh issue view abc --repo owner/repo", .invalidNumber("abc"))
        assertUsage("gh issue view \" 12 \" --repo owner/repo", .invalidNumber(" 12 "))

        // --limit
        assertUsage("gh issue list --limit \" \"", .invalidValue(flag: "--limit", value: " "))
        assertUsage("gh issue list --limit \"\"", .invalidValue(flag: "--limit", value: ""))
        assertUsage("gh issue list --limit +5", .invalidValue(flag: "--limit", value: "+5"))
        assertUsage("gh issue list --limit 5.0", .invalidValue(flag: "--limit", value: "5.0"))
        assertUsage("gh issue list --limit -5", .invalidValue(flag: "--limit", value: "-5"))
        assertUsage("gh issue list --limit 0", .invalidValue(flag: "--limit", value: "0"))
        assertUsage("gh issue list --limit 101", .invalidValue(flag: "--limit", value: "101"))
        assertUsage("gh issue list --limit abc", .invalidValue(flag: "--limit", value: "abc"))
        assertUsage("gh issue list --limit=", .invalidValue(flag: "--limit", value: ""))

        // Conflicts, invalid values, assignee, labels
        assertUsage("gh issue list --assigned --all", .conflictingFlags("--assigned", "--all"))
        assertUsage("gh issue list --state bogus", .invalidValue(flag: "--state", value: "bogus"))
        assertUsage("gh issue list --state \"\"", .invalidValue(flag: "--state", value: ""))
        assertUsage("gh pr merge 7 --repo r --method bogus", .invalidValue(flag: "--method", value: "bogus"))
        assertUsage("gh issue list --all=true", .invalidValue(flag: "--all", value: "true"))
        assertUsage("gh issue create --repo r --title T --assignee me", .assigneeNotMe("me"))
        assertUsage("gh issue create --repo r --title T --assignee \"\"", .assigneeNotMe(""))
        assertUsage("gh issue create --repo r --title T --label \"\"", .invalidValue(flag: "--label", value: ""))
        assertUsage("gh issue create --repo r --title T --label \"  \"", .invalidValue(flag: "--label", value: "  "))

        // Review rules
        assertUsage("gh pr review 7 --repo owner/repo", .reviewEventRequired)
        assertUsage("gh pr review 7 --repo owner/repo --approve --comment", .conflictingFlags("--approve", "--comment"))
        assertUsage("gh pr review 7 --repo owner/repo --comment --approve", .conflictingFlags("--approve", "--comment"))
        assertUsage("gh pr review 7 --repo owner/repo --request-changes", .reviewBodyRequired("--request-changes"))
        assertUsage("gh pr review 7 --repo owner/repo --request-changes --body \"  \"", .reviewBodyRequired("--request-changes"))
        assertUsage("gh pr review 7 --repo owner/repo --comment", .reviewBodyRequired("--comment"))
        assertUsage("glab mr review 7 --repo group/app --comment --body \" \"", .reviewBodyRequired("--comment"))

        // Create alias conflicts
        assertUsage(
            "gh pr create --repo r --title T --head a --source b --base main",
            .conflictingFlags("--head", "--source")
        )
        assertUsage(
            "gh pr create --repo r --title T --head a --base main --target dev",
            .conflictingFlags("--base", "--target")
        )
        assertUsage(
            "gh pr create --repo r --title T --head a --base main --body x --description y",
            .conflictingFlags("--body", "--description")
        )

        // Help topic
        assertUsage("help bogus", .invalidValue(flag: "help", value: "bogus"))
        assertUsage("gh help bogus", .invalidValue(flag: "help", value: "bogus"))

        // Provider mismatch
        if case .failure(let error) = GitCLIParser.parse(
            line: "gh issue list",
            hosts: [glHost()],
            activeHostID: glID
        ) {
            XCTAssertEqual(error, .providerMismatch(program: "gh", provider: .gitlab))
        } else {
            XCTFail("Expected provider mismatch")
        }
        if case .failure(let error) = GitCLIParser.parse(
            line: "glab issue list --repo group/app",
            hosts: [ghHost()],
            activeHostID: ghID
        ) {
            XCTAssertEqual(error, .providerMismatch(program: "glab", provider: .github))
        } else {
            XCTFail("Expected provider mismatch")
        }
        if case .failure(let error) = GitCLIParser.parse(
            line: "gh --host GitLab issue list",
            hosts: parserHosts(),
            activeHostID: ghID
        ) {
            XCTAssertEqual(error, .providerMismatch(program: "gh", provider: .gitlab))
        } else {
            XCTFail("Expected provider mismatch")
        }
    }

    // MARK: - 5. Help output

    func testHelpOutputIsLocalizedRunnableAndNoANSI() {
        let gh = GitHost(
            name: "Work",
            provider: .github,
            baseURL: "https://github.com",
            account: "ana"
        )
        let gl = GitHost(
            name: "WorkLab",
            provider: .gitlab,
            baseURL: "https://gitlab.example.com/gitlab",
            account: "bea"
        )
        let topics: [GitCLIHelpTopic?] = [nil, .issues, .pr, .mr, .hosts]

        for language in [AppLanguage.spanish, AppLanguage.english] {
            withLanguage(language) {
                let headings = Set(topics.compactMap { GitOutputFormatter.help($0).first?.text })
                XCTAssertEqual(headings.count, 4)
                XCTAssertEqual(
                    GitOutputFormatter.help(.pr).first?.text,
                    GitOutputFormatter.help(.mr).first?.text
                )

                for topic in topics {
                    let lines = GitOutputFormatter.help(topic)
                    XCTAssertFalse(lines.isEmpty)
                    XCTAssertEqual(lines.first?.style, .heading)
                    for line in lines {
                        XCTAssertFalse(line.text.contains("\u{001B}"), "ANSI escape in help")
                    }
                    for line in lines where line.style == .muted {
                        XCTAssertTrue(
                            line.text.hasPrefix("gh ") || line.text.hasPrefix("glab "),
                            "Example not prefixed: \(line.text)"
                        )
                        if line.text.hasPrefix("gh ") {
                            let result = GitCLIParser.parse(
                                line: line.text,
                                hosts: [gh],
                                activeHostID: gh.id
                            )
                            if case .failure(let error) = result {
                                XCTFail("Help example failed to parse: \(line.text): \(error)")
                            }
                        } else {
                            let result = GitCLIParser.parse(
                                line: line.text,
                                hosts: [gl],
                                activeHostID: gl.id
                            )
                            if case .failure(let error) = result {
                                XCTFail("Help example failed to parse: \(line.text): \(error)")
                            }
                        }
                    }
                }
            }
        }

        withLanguage(.spanish) {
            XCTAssertEqual(GitOutputFormatter.help(nil).first?.text, "Ayuda de Git CLI")
            XCTAssertEqual(GitOutputFormatter.help(.issues).first?.text, "Incidencia: comandos")
            XCTAssertEqual(
                GitOutputFormatter.help(.pr).first?.text,
                "Merge requests / pull requests: comandos"
            )
            XCTAssertEqual(GitOutputFormatter.help(.mr).first?.text, "Merge requests / pull requests: comandos")
            XCTAssertEqual(GitOutputFormatter.help(.hosts).first?.text, "Hosts guardados")
            let all = topics.flatMap { GitOutputFormatter.help($0) }.map(\.text)
            XCTAssertTrue(all.contains("gh issue list"))
            XCTAssertTrue(all.contains("glab issue list --repo group/sub/project"))
            XCTAssertTrue(all.contains("gh pr list --repo owner/repo"))
            XCTAssertTrue(all.contains("glab mr list --repo group/sub/project --state all"))
            XCTAssertTrue(all.contains("gh help issues"))
            XCTAssertTrue(all.contains("gh auth status --host Work"))
            XCTAssertTrue(all.contains("gh issue list --host github.com"))
            XCTAssertTrue(all.joined(separator: "\n").contains("GitLab no permite solicitar cambios ni rebase"))
        }
        withLanguage(.english) {
            XCTAssertEqual(GitOutputFormatter.help(nil).first?.text, "Git CLI help")
            XCTAssertEqual(GitOutputFormatter.help(.issues).first?.text, "Issues: commands")
            XCTAssertEqual(
                GitOutputFormatter.help(.pr).first?.text,
                "Merge requests / pull requests: commands"
            )
            XCTAssertEqual(GitOutputFormatter.help(.hosts).first?.text, "Saved hosts")
            let all = topics.flatMap { GitOutputFormatter.help($0) }.map(\.text)
            XCTAssertTrue(all.joined(separator: "\n").contains("GitLab does not support requesting changes"))
            XCTAssertTrue(all.contains("gh help pr"))
        }
    }
}
