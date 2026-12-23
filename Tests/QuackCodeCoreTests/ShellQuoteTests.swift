import Foundation
import XCTest
@testable import QuackCodeCore

final class ShellQuoteTests: XCTestCase {
    private func shellPrint(_ value: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "printf %s " + ShellQuote.single(value)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "sh failed for \(value)")
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - 1. Wrap and escape

    func testSingleQuoteWrapsAndEscapes() {
        XCTAssertEqual(ShellQuote.single(""), "''")
        XCTAssertEqual(ShellQuote.single("abc"), "'abc'")
        XCTAssertEqual(ShellQuote.single("a b"), "'a b'")
        XCTAssertEqual(ShellQuote.single("a\"b"), "'a\"b'")
        XCTAssertEqual(ShellQuote.single("it's"), "'it'\\''s'")
        XCTAssertEqual(ShellQuote.single("'"), "''\\'''")
        XCTAssertEqual(ShellQuote.single("line1\nline2"), "'line1\nline2'")
        XCTAssertEqual(ShellQuote.single("a\tb"), "'a\tb'")
        XCTAssertEqual(ShellQuote.single("$HOME"), "'$HOME'")
        XCTAssertEqual(ShellQuote.single("`id`"), "'`id`'")
        XCTAssertEqual(ShellQuote.single(";"), "';'")
        XCTAssertEqual(ShellQuote.single("a\\b"), "'a\\b'")
        XCTAssertEqual(ShellQuote.single("ñandú 🦆"), "'ñandú 🦆'")
        XCTAssertEqual(ShellQuote.single("a'b'c"), "'a'\\''b'\\''c'")

        for value in ["", " simple ", "a'b", "$HOME", "`id`", "a\nb", "a;b", "a\"b", "a\\b"] {
            let quoted = ShellQuote.single(value)
            XCTAssertTrue(quoted.hasPrefix("'"), "Missing opening quote for \(value)")
            XCTAssertTrue(quoted.hasSuffix("'"), "Missing closing quote for \(value)")
        }
    }

    // MARK: - 2. Injection text

    func testSingleQuoteNeutralizesInjectionText() {
        let cases: [(String, String)] = [
            ("; rm -rf /", "'; rm -rf /'"),
            ("$(id)", "'$(id)'"),
            ("`whoami`", "'`whoami`'"),
            ("a && b", "'a && b'"),
            ("$(touch /tmp/qc_pwned)", "'$(touch /tmp/qc_pwned)'"),
            ("' ; echo bad", "''\\'' ; echo bad'"),
            ("line1\nrm -rf /", "'line1\nrm -rf /'"),
            ("$HOME `id` ; echo", "'$HOME `id` ; echo'")
        ]
        for (input, expected) in cases {
            let quoted = ShellQuote.single(input)
            XCTAssertEqual(quoted, expected, "Unexpected quoting for \(input)")
            if !input.contains("'") {
                XCTAssertFalse(
                    quoted.dropFirst().dropLast().contains("'"),
                    "Single quote left unescaped in \(quoted)"
                )
            }
        }
    }

    // MARK: - 3. POSIX shell round-trip

    func testSingleQuoteRoundTripThroughPOSIXShell() throws {
        let values = [
            "",
            "hello world",
            "it's",
            "a\"b",
            "$HOME",
            "$(id)",
            "`id`",
            "a; touch /tmp/qc_nope",
            "line1\nline2",
            "ñandú 🦆",
            "a\\b",
            "  spaces  ",
            "a'b\"c`d`e$f;g"
        ]
        for value in values {
            XCTAssertEqual(try shellPrint(value), value, "Round-trip failed for \(value)")
        }
    }
}
