import XCTest
@testable import QuackCodeCore

final class LocalEndpointURLTests: XCTestCase {
    func testNormalizeAddsSchemeStripsTrailingSlashQueryFragmentAndKeepsPath() {
        XCTAssertEqual(LocalEndpointURL.normalize("0.0.0.0:11434/"), "http://0.0.0.0:11434")
        XCTAssertEqual(LocalEndpointURL.normalize("http://127.0.0.1:1234/v1/?x=1#frag"), "http://127.0.0.1:1234/v1")
        XCTAssertEqual(LocalEndpointURL.normalize("https://host:1234/base/v1?x=1"), "https://host:1234/base/v1")
        XCTAssertEqual(LocalEndpointURL.normalize("http://host:1234/"), "http://host:1234")
    }

    func testNormalizeRejectsInvalidInput() {
        XCTAssertNil(LocalEndpointURL.normalize("ftp://host"))
        XCTAssertNil(LocalEndpointURL.normalize(""))
        XCTAssertNil(LocalEndpointURL.normalize("   "))
        XCTAssertNil(LocalEndpointURL.normalize("http://host:1/a b"))
        XCTAssertNil(LocalEndpointURL.normalize("http://"))
        XCTAssertNil(LocalEndpointURL.normalize("http://user:pass@host:1234"))
        XCTAssertNil(LocalEndpointURL.normalize("http://user@host:1234"))
    }

    func testValidateDistinguishesUserInfoAndInvalid() {
        let userPass = "http://user:pass@host:1234"
        switch LocalEndpointURL.validate(userPass) {
        case .success:
            XCTFail("La dirección con usuario y contraseña no es válida")
        case .failure(let error):
            XCTAssertEqual(error, .userInfoInURL)
        }

        switch LocalEndpointURL.validate("http://user@host:1234") {
        case .success:
            XCTFail("La dirección con usuario no es válida")
        case .failure(let error):
            XCTAssertEqual(error, .userInfoInURL)
        }

        for invalid in ["ftp://h", "", "   ", "http://host:1/a b"] {
            switch LocalEndpointURL.validate(invalid) {
            case .success:
                XCTFail("\(invalid) no debería ser válida")
            case .failure(let error):
                XCTAssertEqual(error, .invalidURL, "Para \(invalid)")
            }
        }

        switch LocalEndpointURL.validate("0.0.0.0:11434/") {
        case .success(let value):
            XCTAssertEqual(value, "http://0.0.0.0:11434")
        case .failure(let error):
            XCTFail("No debería fallar: \(error)")
        }
    }

    func testDisplayHost() {
        XCTAssertEqual(LocalEndpointURL.displayHost("http://127.0.0.1:11434"), "127.0.0.1:11434")
        XCTAssertEqual(LocalEndpointURL.displayHost("https://mac.local/v1"), "mac.local")
        XCTAssertEqual(LocalEndpointURL.displayHost("http://h:1234/base"), "h:1234")
    }

    func testResolveJoinsAndDeduplicatesPaths() {
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:11434", path: "/v1/chat/completions")?.absoluteString,
            "http://h:11434/v1/chat/completions"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:1234/v1", path: "/v1/chat/completions")?.absoluteString,
            "http://h:1234/v1/chat/completions"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:11434", path: "/api/tags")?.absoluteString,
            "http://h:11434/api/tags"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:11434/api", path: "/api/tags")?.absoluteString,
            "http://h:11434/api/tags"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:11434/proxy", path: "/api/tags")?.absoluteString,
            "http://h:11434/proxy/api/tags"
        )
        XCTAssertNil(LocalEndpointURL.resolve(baseURL: "ftp://h", path: "/api/tags"))
    }

    func testResolveKeepsTheServersOwnRoutesAtTheRootOfAV1Base() {
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/v1", path: "/props")?.absoluteString,
            "http://h:8080/props"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/v1", path: "/api/tags")?.absoluteString,
            "http://h:8080/api/tags"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/v1", path: "/api/v1/models")?.absoluteString,
            "http://h:8080/api/v1/models"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/v1", path: "/api/v0/models")?.absoluteString,
            "http://h:8080/api/v0/models"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/v1", path: "/v1/models")?.absoluteString,
            "http://h:8080/v1/models"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/llama/v1", path: "/props")?.absoluteString,
            "http://h:8080/llama/props"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/llama/v1", path: "/v1/chat/completions")?.absoluteString,
            "http://h:8080/llama/v1/chat/completions"
        )
        XCTAssertEqual(
            LocalEndpointURL.resolve(baseURL: "http://h:8080/proxy", path: "/api/tags")?.absoluteString,
            "http://h:8080/proxy/api/tags"
        )
    }
}
