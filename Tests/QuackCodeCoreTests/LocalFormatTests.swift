import XCTest
@testable import QuackCodeCore

final class LocalFormatTests: XCTestCase {
    func testBytesFormattingWithLanguageDecimalSeparator() {
        withLanguage(.english) {
            XCTAssertEqual(LocalFormat.bytes(4_683_075_271), "4.7 GB")
            XCTAssertEqual(LocalFormat.bytes(512_000_000), "512 MB")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(LocalFormat.bytes(4_683_075_271), "4,7 GB")
            XCTAssertEqual(LocalFormat.bytes(512_000_000), "512 MB")
        }
    }

    func testTokensUsePlainDigits() {
        XCTAssertEqual(LocalFormat.tokens(1204), "1204")
        XCTAssertEqual(LocalFormat.tokens(0), "0")
    }

    func testRateUsesLanguageDecimalSeparator() {
        withLanguage(.english) {
            XCTAssertEqual(LocalFormat.rate(32.64), "32.6 tok/s")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(LocalFormat.rate(32.64), "32,6 tok/s")
        }
    }

    func testSecondsUsesDecimalsAndLanguageSeparator() {
        withLanguage(.english) {
            XCTAssertEqual(LocalFormat.seconds(0.41, decimals: 2), "0.41 s")
            XCTAssertEqual(LocalFormat.seconds(3.4), "3.4 s")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(LocalFormat.seconds(0.41, decimals: 2), "0,41 s")
            XCTAssertEqual(LocalFormat.seconds(3.4), "3,4 s")
        }
    }

    func testParameterCountAlwaysUsesDot() {
        withLanguage(.english) {
            XCTAssertEqual(LocalFormat.parameterCount(8_030_261_248), "8.0B")
            XCTAssertEqual(LocalFormat.parameterCount(500_000_000), "500M")
        }
        withLanguage(.spanish) {
            XCTAssertEqual(LocalFormat.parameterCount(8_030_261_248), "8.0B")
            XCTAssertEqual(LocalFormat.parameterCount(500_000_000), "500M")
        }
    }

    func testModelSummaryAndPartialCases() {
        let full = LocalModel(
            id: "qwen2.5:7b",
            displayName: "qwen2.5:7b",
            contextLength: 32768,
            parameterSize: "7.6B",
            quantization: "Q4_K_M"
        )
        XCTAssertEqual(LocalFormat.modelSummary(full), "Q4_K_M · 7.6B · 32k")

        let partial = LocalModel(
            id: "m",
            displayName: "m",
            contextLength: 32768,
            quantization: "Q4_K_M"
        )
        XCTAssertEqual(LocalFormat.modelSummary(partial), "Q4_K_M · 32k")

        let empty = LocalModel(id: "m", displayName: "m")
        XCTAssertNil(LocalFormat.modelSummary(empty))
    }
}
