import Foundation
import XCTest

private enum ParseCheckError: Error, CustomStringConvertible {
    case git(Int32, String)

    var description: String {
        switch self {
        case .git(let status, let output):
            return "git exited \(status): \(output)"
        }
    }
}

/// Keeps the syntax check inside the Linux test lane: every changed or new
/// Swift file is passed to `swiftc -frontend -parse`.
final class ChangedSwiftParseTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func run(
        _ executable: String,
        _ arguments: [String],
        from directory: URL
    ) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private func git(_ arguments: [String]) throws -> [String] {
        let result = try run("/usr/bin/env", ["git"] + arguments, from: repoRoot)
        guard result.status == 0 else {
            XCTFail("git \(arguments.joined(separator: " ")) exited \(result.status): \(result.output)")
            throw ParseCheckError.git(result.status, result.output)
        }
        return result.output
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    func testSwiftcIsAvailable() throws {
        let result = try run("/usr/bin/env", ["swiftc", "--version"], from: repoRoot)
        XCTAssertEqual(result.status, 0, "swiftc --version falló (\(result.status)): \(result.output)")
        XCTAssertTrue(result.output.contains("Swift version"), "Salida inesperada de swiftc: \(result.output)")
    }

    func testChangedAndNewSwiftFilesParse() throws {
        let changed = try git(["diff", "--name-only", "9d6d2f3"])
        let untracked = try git(["ls-files", "--others", "--exclude-standard", "--", "*.swift"])
        let files = Set(changed + untracked)
            .filter { $0.hasSuffix(".swift") }
            .sorted()

        XCTAssertFalse(files.isEmpty, "No se encontraron ficheros Swift cambiados o nuevos")
        XCTAssertTrue(files.contains("QuackCode/Chat/ChatPane.swift"), "Falta ChatPane.swift en el diff")
        XCTAssertTrue(files.contains("QuackCode/Support/ComposerKeyPolicy.swift"), "Falta ComposerKeyPolicy.swift")

        for relative in files {
            let url = repoRoot.appendingPathComponent(relative)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "No existe \(relative)")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }

            let result = try run(
                "/usr/bin/env",
                ["swiftc", "-frontend", "-parse", relative],
                from: repoRoot
            )
            XCTAssertEqual(
                result.status,
                0,
                "swiftc -frontend -parse \(relative) falló (\(result.status)): \(result.output)"
            )
        }
    }
}
