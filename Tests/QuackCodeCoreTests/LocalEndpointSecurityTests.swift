import XCTest
@testable import QuackCodeCore

final class LocalEndpointSecurityTests: XCTestCase {
    func testSendsKeyUnencrypted() {
        XCTAssertTrue(LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://127.0.0.1:11434", hasKey: true))
        XCTAssertFalse(LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "https://127.0.0.1:11434", hasKey: true))
        XCTAssertFalse(LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://127.0.0.1:11434", hasKey: false))
    }

    func testTailscaleEncryptsPlainHTTPKey() {
        XCTAssertTrue(LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://192.168.1.198:8000", hasKey: true))
        XCTAssertTrue(LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://10.0.0.2:8000", hasKey: true))
        XCTAssertFalse(LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: "http://100.117.3.125:8000", hasKey: true))
        XCTAssertFalse(
            LocalEndpointSecurity.sendsKeyUnencrypted(
                baseURL: "http://spark-d645.tail1c8043.ts.net:8000",
                hasKey: true
            )
        )
        XCTAssertFalse(
            LocalEndpointSecurity.sendsKeyUnencrypted(
                baseURL: "http://spark-d645.tail1c8043.ts.net:8000",
                hasKey: false
            )
        )
    }

    func testErrorDescriptionsAreBilingual() {
        let cases: [(LocalEndpointError, String, String)] = [
            (
                .invalidURL,
                "La dirección no es válida. Usa http:// o https://.",
                "The address is not valid. Use http:// or https://."
            ),
            (
                .userInfoInURL,
                "No escribas usuario ni contraseña en la dirección; usa el campo de clave API.",
                "Do not put a user or password in the address; use the API key field."
            ),
            (
                .unreachable,
                "No se pudo conectar con el servidor local.",
                "Could not connect to the local server."
            ),
            (
                .unauthorized,
                "El servidor local pide una clave API.",
                "The local server asks for an API key."
            ),
            (
                .loading,
                "El servidor está cargando el modelo. Inténtalo en un momento.",
                "The server is loading the model. Try again in a moment."
            ),
            (
                .notLocalModelServer,
                "Esa dirección no parece un servidor de modelos local.",
                "That address does not look like a local model server."
            ),
            (
                .http(500),
                "El servidor local respondió 500.",
                "The local server answered 500."
            ),
            (
                .malformed,
                "El servidor local devolvió una respuesta inesperada.",
                "The local server returned an unexpected response."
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
