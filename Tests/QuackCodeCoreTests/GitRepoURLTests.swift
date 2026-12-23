import XCTest
@testable import QuackCodeCore

final class GitRepoURLTests: XCTestCase {
    private let githubBase = "https://github.com"
    private let gitlabBase = "https://gitlab.example.com/gitlab"

    private func assertInvalid(
        _ raw: String,
        _ sanitized: String,
        provider: GitProvider = .github,
        hostBase: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let base = hostBase ?? (provider == .github ? githubBase : gitlabBase)
        switch GitHostURL.parseRepoURL(raw, provider: provider, hostBaseURL: base) {
        case .success(let repo):
            XCTFail("Expected failure for \(raw), got \(repo)", file: file, line: line)
        case .failure(let error):
            XCTAssertEqual(
                error,
                .usage(.invalidRepo(sanitized)),
                "For \(raw)",
                file: file,
                line: line
            )
        }
    }

    private func assertSuccess(
        _ raw: String,
        path: String,
        host: String?,
        provider: GitProvider = .github,
        hostBase: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let base = hostBase ?? (provider == .github ? githubBase : gitlabBase)
        switch GitHostURL.parseRepoURL(raw, provider: provider, hostBaseURL: base) {
        case .success(let repo):
            XCTAssertEqual(repo.path, path, "For \(raw)", file: file, line: line)
            XCTAssertEqual(repo.host, host, "For \(raw)", file: file, line: line)
        case .failure(let error):
            XCTFail("Expected success for \(raw), got \(error)", file: file, line: line)
        }
    }

    private func errorDescription(_ error: GitError) -> String {
        error.errorDescription ?? ""
    }

    // MARK: - 1. Bare paths

    func testParseRepoBarePathsPerProvider() {
        assertSuccess("owner/repo", path: "owner/repo", host: nil)
        assertSuccess("owner/repo.git", path: "owner/repo", host: nil)
        assertInvalid("a/b/c", "a/b/c")
        assertInvalid("owner", "owner")
        assertInvalid("owner//repo", "owner//repo")
        assertInvalid("/owner/repo", "/owner/repo")
        assertInvalid("owner/repo/", "owner/repo/")
        assertInvalid("owner/..", "owner/..")
        assertInvalid("../repo", "../repo")
        assertInvalid("owner /repo", "owner /repo")
        assertInvalid("owner/repo?x=1", "owner/repo")
        assertInvalid("owner/repo#f", "owner/repo")
        assertInvalid("owner/repo%20", "owner/repo%20")

        assertSuccess("group/app", path: "group/app", host: nil, provider: .gitlab)
        assertSuccess("group/sub/project", path: "group/sub/project", host: nil, provider: .gitlab)
        assertInvalid("single", "single", provider: .gitlab)

        if case .success(let repo) = GitHostURL.parseRepoURL(
            "group/sub/project",
            provider: .gitlab,
            hostBaseURL: gitlabBase
        ) {
            XCTAssertEqual(repo.segments, ["group", "sub", "project"])
        } else {
            XCTFail("Expected success")
        }
    }

    // MARK: - 2. URLs, git@ forms, encoding, hygiene

    func testParseRepoURLsAndGitAtForms() {
        // Valid URL and git@ forms
        assertSuccess("https://github.com/owner/repo", path: "owner/repo", host: "github.com")
        assertSuccess("https://github.com/owner/repo.git", path: "owner/repo", host: "github.com")
        assertSuccess(
            "http://ghe.local:8080/owner/repo.git",
            path: "owner/repo",
            host: "ghe.local",
            hostBase: "http://ghe.local:8080"
        )
        assertSuccess("git@github.com:owner/repo.git", path: "owner/repo", host: "github.com")
        assertSuccess(
            "https://gitlab.example.com/gitlab/group/app.git",
            path: "group/app",
            host: "gitlab.example.com",
            provider: .gitlab
        )
        assertSuccess(
            "git@gitlab.example.com:group/sub/app.git",
            path: "group/sub/app",
            host: "gitlab.example.com",
            provider: .gitlab
        )

        // Invalid forms with exact sanitized values
        assertInvalid("user@host:owner/repo.git", "***@host:owner/repo.git")
        assertInvalid("user@host", "***@host")
        assertInvalid("user:pass@host", "***@host")
        assertInvalid("user@host?token=secret", "***@host")
        assertInvalid("user@host:owner/repo.git?x=1", "***@host:owner/repo.git")
        assertInvalid("git@github.com:owner/repo?x=1", "git@github.com:owner/repo")
        assertInvalid("https://user:pass@github.com/owner/repo", "https://github.com/owner/repo")
        assertInvalid("https://github.com/owner/repo?x=1", "https://github.com/owner/repo")
        assertInvalid("https://github.com/owner/repo#f", "https://github.com/owner/repo")
        assertInvalid("ssh://git@github.com/owner/repo.git", "ssh://github.com/owner/repo.git")
        assertInvalid("git@github.com", "git@github.com")
        assertInvalid("git@github.com:", "git@github.com:")
        assertInvalid("https://github.com/a/b/c", "https://github.com/a/b/c")
        assertInvalid("https://github.com/owner", "https://github.com/owner")
        assertInvalid("https://github.com/.git", "https://github.com/.git")
        assertInvalid("host:owner/repo", "host:owner/repo")
        assertInvalid("http://[::1", "http://[::1")
        assertInvalid("https:///path", "https:///path")
        assertInvalid("https://user:pass@/path", "***@/path")

        // Encoded path rejection
        assertInvalid("https://github.com/owner%2Frepo", "https://github.com/owner%2Frepo")
        assertInvalid("https://github.com/owner/repo%2Fextra", "https://github.com/owner/repo%2Fextra")
        assertInvalid("https://github.com/owner/a%20b", "https://github.com/owner/a%20b")
        assertInvalid("https://github.com/owner/%2E%2E", "https://github.com/owner/%2E%2E")

        // Long input truncation: first 119 + ellipsis = 120 Characters
        let long = "https://github.com/" + String(repeating: "a", count: 130)
        switch GitHostURL.parseRepoURL(long, provider: .github, hostBaseURL: githubBase) {
        case .success:
            XCTFail("Expected rejection")
        case .failure(let error):
            guard case .usage(.invalidRepo(let value)) = error else {
                return XCTFail("Expected invalidRepo, got \(error)")
            }
            XCTAssertEqual(value.count, 120)
            XCTAssertTrue(value.hasSuffix("…"))
        }

        // Host mismatch
        switch GitHostURL.parseRepoURL(
            "https://other.com/owner/repo",
            provider: .github,
            hostBaseURL: githubBase
        ) {
        case .success:
            XCTFail("Expected mismatch")
        case .failure(let error):
            XCTAssertEqual(error, .usage(.repoHostMismatch(repoHost: "other.com", host: "github.com")))
        }
        switch GitHostURL.parseRepoURL(
            "git@other.com:owner/repo.git",
            provider: .github,
            hostBaseURL: githubBase
        ) {
        case .success:
            XCTFail("Expected mismatch")
        case .failure(let error):
            XCTAssertEqual(error, .usage(.repoHostMismatch(repoHost: "other.com", host: "github.com")))
        }

        // Host base normalization: bare "github.com"
        assertSuccess(
            "https://github.com/owner/repo",
            path: "owner/repo",
            host: "github.com",
            hostBase: "github.com"
        )
        switch GitHostURL.parseRepoURL(
            "https://other.com/owner/repo",
            provider: .github,
            hostBaseURL: "github.com"
        ) {
        case .success:
            XCTFail("Expected mismatch")
        case .failure(let error):
            XCTAssertEqual(error, .usage(.repoHostMismatch(repoHost: "other.com", host: "github.com")))
        }
        // Host base normalization: relative path without scheme
        assertSuccess(
            "https://gitlab.example.com/gitlab/group/app.git",
            path: "group/app",
            host: "gitlab.example.com",
            provider: .gitlab,
            hostBase: "gitlab.example.com/gitlab"
        )
        // Port ignored in hostname comparison
        assertSuccess(
            "https://gitlab.example.com:8443/group/app",
            path: "group/app",
            host: "gitlab.example.com",
            provider: .gitlab,
            hostBase: "https://gitlab.example.com"
        )

        // Credentials never appear in errorDescription
        let credentialInputs = [
            "user:pass@host",
            "user@host?token=secret",
            "https://user:pass@github.com/owner/repo",
            "user@host:owner/repo.git?x=1",
            "https://github.com/owner/repo?token=secret#frag"
        ]
        for raw in credentialInputs {
            switch GitHostURL.parseRepoURL(raw, provider: .github, hostBaseURL: githubBase) {
            case .success:
                XCTFail("Expected rejection for \(raw)")
            case .failure(let error):
                let description = errorDescription(error)
                XCTAssertFalse(description.contains("pass"), "pass leaked for \(raw): \(description)")
                XCTAssertFalse(description.contains("user"), "user leaked for \(raw): \(description)")
                XCTAssertFalse(description.contains("secret"), "secret leaked for \(raw): \(description)")
                XCTAssertFalse(description.contains("user:pass@"), "userinfo leaked for \(raw)")
                XCTAssertFalse(description.contains("token="), "query leaked for \(raw)")
                XCTAssertFalse(description.contains("?"), "query leaked for \(raw)")
            }
        }
    }

    // MARK: - 3. repoPath

    func testRepoPathEncoding() {
        XCTAssertEqual(
            GitHostURL.repoPath(GitRepo(path: "owner/repo", host: nil), provider: .github),
            "owner/repo"
        )
        XCTAssertEqual(
            GitHostURL.repoPath(GitRepo(path: "group/sub/project", host: nil), provider: .gitlab),
            "group%2Fsub%2Fproject"
        )
        XCTAssertEqual(
            GitHostURL.repoPath(GitRepo(path: "group/app", host: nil), provider: .gitlab),
            "group%2Fapp"
        )
        XCTAssertEqual(
            GitHostURL.repoPath(GitRepo(path: "group/name with space", host: nil), provider: .gitlab),
            "group%2Fname%20with%20space"
        )
    }

    // MARK: - 4. S1 behavior unchanged

    func testS1URLBehaviorUnchanged() {
        XCTAssertEqual(GitHostURL.normalize("github.com"), "https://github.com")
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://github.com", provider: .github)?.absoluteString,
            "https://api.github.com"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://github.example.com", provider: .github)?.absoluteString,
            "https://github.example.com/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://gitlab.example.com/gitlab", provider: .gitlab)?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4"
        )
        XCTAssertNotEqual(
            GitHostURL.hostKey(baseURL: "http://h", provider: .github),
            GitHostURL.hostKey(baseURL: "https://h", provider: .github)
        )
        XCTAssertNotEqual(
            GitHostURL.hostKey(baseURL: "https://h:443", provider: .github),
            GitHostURL.hostKey(baseURL: "https://h", provider: .github)
        )
        XCTAssertTrue(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "http://ghe.local", hasToken: true))
        XCTAssertFalse(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "https://ghe.local", hasToken: true))
        XCTAssertFalse(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "http://ghe.local", hasToken: false))
    }

    // MARK: - 5. New error copy

    func testNewErrorCopyIsBilingual() {
        let usageCases: [(GitUsageError, String, String)] = [
            (.empty, "Escribe un comando. Prueba «help».", "Type a command. Try “help”."),
            (.unterminatedQuote, "Hay una comilla sin cerrar.", "There is an unterminated quote."),
            (.unknownProgram("zzz"), "Programa desconocido: zzz. Usa gh o glab.", "Unknown program: zzz. Use gh or glab."),
            (.unknownCommand("nope"), "Comando desconocido: nope. Prueba «help».", "Unknown command: nope. Try “help”."),
            (.unknownFlag("--x"), "Opción desconocida: --x.", "Unknown flag: --x."),
            (.missingValue("--repo"), "Falta el valor de --repo.", "Missing value for --repo."),
            (.unexpectedArgument("extra"), "Argumento inesperado: extra.", "Unexpected argument: extra."),
            (.missingNumber, "Falta el número de incidencia o MR/PR.", "Missing the issue or PR/MR number."),
            (.missingRequired("--title"), "Falta --title.", "Missing --title."),
            (.invalidNumber("0"), "Número no válido: 0. Usa un entero positivo.", "Invalid number: 0. Use a positive integer."),
            (.invalidValue(flag: "--state", value: "x"), "Valor no válido para --state: x.", "Invalid value for --state: x."),
            (.conflictingFlags("--a", "--b"), "No se pueden usar --a y --b a la vez.", "Cannot use --a and --b together."),
            (
                .reviewEventRequired,
                "Indica una acción de revisión: --approve, --request-changes o --comment.",
                "Choose a review action: --approve, --request-changes, or --comment."
            ),
            (.reviewBodyRequired("--comment"), "--comment necesita --body.", "--comment needs --body."),
            (
                .assigneeNotMe("me"),
                "--assignee solo admite @me (recibido: me).",
                "--assignee only accepts @me (got: me)."
            ),
            (
                .invalidRepo("bad"),
                "Repositorio no válido: bad. Usa owner/repo, group/sub/project o una URL del host.",
                "Invalid repository: bad. Use owner/repo, group/sub/project, or a URL of the host."
            ),
            (
                .repoHostMismatch(repoHost: "other.com", host: "github.com"),
                "El repositorio es de other.com, pero el host es github.com.",
                "The repository belongs to other.com, but the host is github.com."
            )
        ]

        let errorCases: [(GitError, String, String)] = [
            (
                .unsupportedForProvider("request-changes"),
                "GitLab no permite «request-changes» en este comando.",
                "GitLab does not support “request-changes” in this command."
            ),
            (
                .unsupportedForProvider("rebase"),
                "GitLab no permite «rebase» en este comando.",
                "GitLab does not support “rebase” in this command."
            ),
            (
                .providerMismatch(program: "gh", provider: .gitlab),
                "«gh» necesita un servidor GitHub; el host elegido es GitLab.",
                "“gh” needs a GitHub host; the selected host is GitLab."
            ),
            (
                .providerMismatch(program: "glab", provider: .github),
                "«glab» necesita un servidor GitLab; el host elegido es GitHub.",
                "“glab” needs a GitLab host; the selected host is GitHub."
            ),
            (
                .hostMissing,
                "No hay ningún servidor Git guardado que coincida. Añádelo en Ajustes.",
                "There is no matching saved Git server. Add one in Settings."
            ),
            (
                .tokenMissing,
                "El servidor Git no tiene token guardado. Comprueba el host en Ajustes.",
                "The Git server has no saved token. Check the host in Settings."
            ),
            (
                .accountMissing,
                "El host no tiene usuario comprobado. Pulsa Comprobar en Ajustes primero.",
                "The host has no checked account. Press Check in Settings first."
            ),
            (
                .unprocessable(""),
                "El servidor rechazó la petición (422).",
                "The server rejected the request (422)."
            ),
            (
                .unprocessable("Validation failed"),
                "El servidor rechazó la petición (422). Validation failed",
                "The server rejected the request (422). Validation failed"
            )
        ]

        for (usage, spanish, english) in usageCases {
            withLanguage(.spanish) {
                XCTAssertEqual(GitError.usage(usage).errorDescription, spanish)
            }
            withLanguage(.english) {
                XCTAssertEqual(GitError.usage(usage).errorDescription, english)
            }
        }
        for (error, spanish, english) in errorCases {
            withLanguage(.spanish) {
                XCTAssertEqual(error.errorDescription, spanish)
            }
            withLanguage(.english) {
                XCTAssertEqual(error.errorDescription, english)
            }
        }
    }
}
