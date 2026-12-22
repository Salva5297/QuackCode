import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import QuackCodeCore

final class ErrorTextTests: XCTestCase {
    func testNetworkErrorsFollowTheAppLanguage() {
        let cannotConnect = URLError(.cannotConnectToHost)
        let timedOut = URLError(.timedOut)

        withLanguage(.spanish) {
            XCTAssertEqual(
                ErrorText.localized(cannotConnect),
                "No se pudo conectar con el servidor."
            )
            XCTAssertEqual(
                ErrorText.localized(timedOut),
                "El servidor tardó demasiado en responder."
            )
        }

        withLanguage(.english) {
            XCTAssertEqual(
                ErrorText.localized(cannotConnect),
                "Could not connect to the server."
            )
            XCTAssertEqual(
                ErrorText.localized(timedOut),
                "The server took too long to respond."
            )
        }
    }

    func testKeptNetworkFailureFollowsTheLanguage() {
        let failure = OpenCodeClientError.network(URLError(.cannotConnectToHost))

        withLanguage(.spanish) {
            XCTAssertEqual(
                ErrorText.localized(failure),
                "No se pudo conectar con el servidor."
            )
        }

        withLanguage(.english) {
            XCTAssertEqual(
                ErrorText.localized(failure),
                "Could not connect to the server."
            )
        }
    }

    func testKeptMessageFollowsTheLanguage() {
        let failure = MessageError(
            spanish: "No se pudo guardar.",
            english: "Could not save."
        )

        withLanguage(.spanish) {
            XCTAssertEqual(ErrorText.localized(failure), "No se pudo guardar.")
        }

        withLanguage(.english) {
            XCTAssertEqual(ErrorText.localized(failure), "Could not save.")
        }
    }

    func testDecodingErrorsAndUnknownErrorsHaveText() {
        withLanguage(.english) {
            XCTAssertFalse(ErrorText.localized(DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "bad")
            )).isEmpty)
            XCTAssertFalse(ErrorText.localized(CocoaError(.fileNoSuchFile)).isEmpty)
        }
    }
}
