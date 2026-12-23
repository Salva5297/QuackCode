import XCTest
@testable import QuackCodeCore

final class GitHostURLTests: XCTestCase {
    func testNormalizeAddsSchemeLowercasesHostAndKeepsPath() {
        XCTAssertEqual(GitHostURL.normalize("github.com"), "https://github.com")
        XCTAssertEqual(GitHostURL.normalize("github.com/"), "https://github.com")
        XCTAssertEqual(GitHostURL.normalize("gitlab.com"), "https://gitlab.com")
        XCTAssertEqual(GitHostURL.normalize("GitHub.com"), "https://github.com")
        XCTAssertEqual(GitHostURL.normalize("https://github.example.com/"), "https://github.example.com")
        XCTAssertEqual(GitHostURL.normalize("https://gitlab.example.com/gitlab/"), "https://gitlab.example.com/gitlab")
        XCTAssertEqual(GitHostURL.normalize("http://ghe.local:8080"), "http://ghe.local:8080")
        XCTAssertEqual(GitHostURL.normalize("https://example.com/gitlab?x=1#f"), "https://example.com/gitlab")
        XCTAssertEqual(GitHostURL.normalize("github.com:443"), "https://github.com:443")
        XCTAssertEqual(GitHostURL.normalize("https://github.com:443"), "https://github.com:443")
        XCTAssertEqual(GitHostURL.normalize("http://[::1]:8080"), "http://[::1]:8080")
        XCTAssertEqual(GitHostURL.normalize("https://[2001:db8::1]/gitlab/"), "https://[2001:db8::1]/gitlab")
    }

    func testNormalizeRejectsInvalidInput() {
        let invalidInputs = [
            "",
            "   ",
            "github .com",
            "ftp://github.com",
            "file:///etc/passwd",
            "ssh://github.com",
            "https://",
            "https://github.com/a b",
            "http://[::1",
            "https://github.com:70000",
            "https://github.com:0",
            "https://github.com:notaport",
            "user:pass@host",
            "user@host"
        ]
        for invalid in invalidInputs {
            XCTAssertNil(GitHostURL.normalize(invalid), "\(invalid) no debería ser válida")
        }
    }

    func testValidateDistinguishesUserInfoAndInvalid() {
        for userinfo in ["user:pass@host", "user@host", "http://user:pass@host:1234"] {
            switch GitHostURL.validate(userinfo) {
            case .success:
                XCTFail("\(userinfo) no debería ser válida")
            case .failure(let error):
                XCTAssertEqual(error, .userInfoInURL, "Para \(userinfo)")
            }
        }

        let invalidInputs = [
            "ftp://github.com",
            "file:///etc/passwd",
            "ssh://github.com",
            "",
            "   ",
            "https://",
            "http://[::1",
            "https://github.com:70000"
        ]
        for invalid in invalidInputs {
            switch GitHostURL.validate(invalid) {
            case .success:
                XCTFail("\(invalid) no debería ser válida")
            case .failure(let error):
                XCTAssertEqual(error, .invalidURL, "Para \(invalid)")
            }
        }

        switch GitHostURL.validate("github.com/") {
        case .success(let value):
            XCTAssertEqual(value, "https://github.com")
        case .failure(let error):
            XCTFail("No debería fallar: \(error)")
        }
    }

    func testDisplayHost() {
        XCTAssertEqual(GitHostURL.displayHost("https://github.com"), "github.com")
        XCTAssertEqual(GitHostURL.displayHost("http://ghe.local:8080"), "ghe.local:8080")
        XCTAssertEqual(GitHostURL.displayHost("https://gitlab.example.com/gitlab"), "gitlab.example.com")
        XCTAssertEqual(GitHostURL.displayHost("http://[::1]:8080"), "[::1]:8080")
        XCTAssertEqual(GitHostURL.displayHost("https://[2001:db8::1]/gitlab"), "[2001:db8::1]")
        XCTAssertEqual(GitHostURL.displayHost("not a url"), "not a url")
    }

    func testAPIBaseURLPerProvider() {
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "github.com", provider: .github)?.absoluteString,
            "https://api.github.com"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://www.github.com", provider: .github)?.absoluteString,
            "https://api.github.com"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "github.com:443", provider: .github)?.absoluteString,
            "https://github.com:443/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://github.com/path", provider: .github)?.absoluteString,
            "https://github.com/path/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "www.github.com:443", provider: .github)?.absoluteString,
            "https://www.github.com:443/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "www.github.com/x", provider: .github)?.absoluteString,
            "https://www.github.com/x/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://github.example.com/", provider: .github)?.absoluteString,
            "https://github.example.com/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "http://ghe.local:8080", provider: .github)?.absoluteString,
            "http://ghe.local:8080/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "http://[::1]:8080", provider: .github)?.absoluteString,
            "http://[::1]:8080/api/v3"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://gitlab.com", provider: .gitlab)?.absoluteString,
            "https://gitlab.com/api/v4"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "https://gitlab.example.com/gitlab/", provider: .gitlab)?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "http://gitlab.local:8081/sub", provider: .gitlab)?.absoluteString,
            "http://gitlab.local:8081/sub/api/v4"
        )
        XCTAssertEqual(
            GitHostURL.apiBaseURL(baseURL: "http://[::1]:8080", provider: .gitlab)?.absoluteString,
            "http://[::1]:8080/api/v4"
        )
        XCTAssertEqual(
            GitHost(provider: .github, baseURL: "github.com").apiBaseURL()?.absoluteString,
            "https://api.github.com"
        )
        XCTAssertNil(GitHostURL.apiBaseURL(baseURL: "ftp://x", provider: .github))
    }

    func testHostKey() {
        XCTAssertEqual(
            GitHostURL.hostKey(baseURL: "GitHub.com/", provider: .github),
            GitHostURL.hostKey(baseURL: "https://github.com", provider: .github)
        )
        XCTAssertNotEqual(
            GitHostURL.hostKey(baseURL: "https://github.com", provider: .github),
            GitHostURL.hostKey(baseURL: "https://github.com", provider: .gitlab)
        )
        XCTAssertNotEqual(
            GitHostURL.hostKey(baseURL: "http://h", provider: .github),
            GitHostURL.hostKey(baseURL: "https://h", provider: .github)
        )
        XCTAssertNotEqual(
            GitHostURL.hostKey(baseURL: "https://h:443", provider: .github),
            GitHostURL.hostKey(baseURL: "https://h", provider: .github)
        )
        XCTAssertNotEqual(
            GitHostURL.hostKey(baseURL: "https://h/a", provider: .github),
            GitHostURL.hostKey(baseURL: "https://h/b", provider: .github)
        )
        XCTAssertNil(GitHostURL.hostKey(baseURL: "ftp://h", provider: .github))
    }

    func testTokenSecurity() {
        XCTAssertTrue(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "http://ghe.local", hasToken: true))
        XCTAssertFalse(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "https://ghe.local", hasToken: true))
        XCTAssertFalse(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "http://ghe.local", hasToken: false))
        XCTAssertFalse(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "ftp://x", hasToken: true))
        XCTAssertFalse(GitTokenSecurity.sendsTokenUnencrypted(baseURL: "http://100.117.3.125:3000", hasToken: true))
        XCTAssertFalse(
            GitTokenSecurity.sendsTokenUnencrypted(
                baseURL: "http://spark-d645.tail1c8043.ts.net",
                hasToken: true
            )
        )
    }

    func testErrorDescriptionsAreBilingual() {
        let cases: [(GitError, String, String)] = [
            (
                .invalidURL,
                "La dirección no es válida. Usa http:// o https://.",
                "The address is not valid. Use http:// or https://."
            ),
            (
                .userInfoInURL,
                "No escribas usuario ni contraseña en la dirección; usa el campo de token.",
                "Do not put a user or password in the address; use the token field."
            ),
            (
                .unauthorized,
                "El servidor rechazó el token.",
                "The server rejected the token."
            ),
            (
                .rateLimited(reset: Date(timeIntervalSince1970: 0)),
                "Se alcanzó el límite de peticiones del servidor. Inténtalo más tarde.",
                "The server's request limit was reached. Try again later."
            ),
            (
                .rateLimited(reset: nil),
                "Se alcanzó el límite de peticiones del servidor. Inténtalo más tarde.",
                "The server's request limit was reached. Try again later."
            ),
            (
                .notFound,
                "El servidor no reconoce esa dirección (404).",
                "The server does not recognise that address (404)."
            ),
            (
                .server(500, ""),
                "El servidor respondió 500.",
                "The server answered 500."
            ),
            (
                .server(500, "boom"),
                "El servidor respondió 500. boom",
                "The server answered 500. boom"
            ),
            (
                .unreachable,
                "No se pudo conectar con el servidor Git.",
                "Could not connect to the Git server."
            ),
            (
                .malformed,
                "El servidor devolvió una respuesta inesperada.",
                "The server returned an unexpected response."
            ),
            (
                .cancelled,
                "Se canceló la comprobación.",
                "The check was cancelled."
            )
        ]

        for (error, spanish, english) in cases {
            withLanguage(.spanish) {
                XCTAssertEqual(error.errorDescription, spanish)
            }
            withLanguage(.english) {
                XCTAssertEqual(error.errorDescription, english)
            }
        }
    }
}
