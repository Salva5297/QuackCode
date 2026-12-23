import Foundation
import XCTest

private enum GitCLIScopeError: Error, CustomStringConvertible {
    case git(Int32, String)

    var description: String {
        switch self {
        case .git(let status, let output):
            return "git exited \(status): \(output)"
        }
    }
}

/// Source-level checks for Sprint 2: Git CLI engine, planner, executor,
/// formatter, demo fixtures, Package.swift, SelfCheck, docs and frozen scope.
final class GitCLISourceTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(
        _ relativePath: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            XCTFail("No se pudo leer \(relativePath) en \(url.path)", file: file, line: line)
            return ""
        }
        return text
    }

    private func block(
        startingAt marker: String,
        in source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        guard let markerRange = source.range(of: marker) else {
            XCTFail("No se encontró el bloque \(marker)", file: file, line: line)
            return ""
        }
        guard let open = source[markerRange.lowerBound...].firstIndex(of: "{") else {
            XCTFail("El bloque \(marker) no abre llaves", file: file, line: line)
            return ""
        }
        var depth = 0
        var index = open
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[markerRange.lowerBound...index])
                }
            }
            index = source.index(after: index)
        }
        XCTFail("El bloque \(marker) no cierra llaves", file: file, line: line)
        return ""
    }

    private func slice(
        from start: String,
        to end: String,
        in source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        guard let startRange = source.range(of: start) else {
            XCTFail("No se encontró \(start)", file: file, line: line)
            return ""
        }
        guard let endRange = source.range(of: end, range: startRange.upperBound..<source.endIndex) else {
            XCTFail("No se encontró \(end) después de \(start)", file: file, line: line)
            return ""
        }
        return String(source[startRange.lowerBound..<endRange.lowerBound])
    }

    private func matchCount(_ pattern: String, in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            XCTFail("Expresión regular inválida: \(pattern)")
            return 0
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.numberOfMatches(in: text, options: [], range: range)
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
            throw GitCLIScopeError.git(result.status, result.output)
        }
        return result.output
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    // MARK: - 1. Package.swift

    func testPackageSwiftRegistersSprint2Files() {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        let newFiles = [
            "Models/GitCLIOutput.swift",
            "Models/GitDemoFixtures.swift",
            "Networking/GitCLIExecutor.swift",
            "Support/GitCLI.swift"
        ]
        for file in newFiles {
            XCTAssertTrue(core.contains("\"\(file)\""), "Falta \(file) en coreSources")
        }

        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in newFiles {
            XCTAssertFalse(sharedExclude.contains("\"\(file)\""), "\(file) no debe estar en exclude")
        }

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for file in newFiles {
            XCTAssertFalse(linuxGate.contains(file), "La lista Linux no debe excluir \(file)")
        }
        for testFile in [
            "GitCLIParserTests.swift",
            "GitRepoURLTests.swift",
            "GitRequestPlannerTests.swift",
            "GitCLIExecutorTests.swift",
            "GitOutputFormatterTests.swift",
            "GitDemoFixturesTests.swift",
            "GitCLISourceTests.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(testFile), "La lista Linux no debe excluir \(testFile)")
        }
        for token in [
            "Networking/DemoServer.swift",
            "Support/SelfCheck.swift",
            "Files/TextLayout.swift",
            "DemoServerTests.swift",
            "LayoutModeTests.swift"
        ] {
            XCTAssertTrue(linuxGate.contains(token), "La lista Linux debe conservar \(token)")
        }
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)
    }

    // MARK: - 2. Pure architecture and imports

    func testPureArchitectureAndImports() {
        let pureFiles = [
            "QuackCode/Support/GitCLI.swift",
            "QuackCode/Models/GitCLIHistory.swift",
            "QuackCode/Models/GitCLIOutput.swift",
            "QuackCode/Networking/GitCLIExecutor.swift",
            "QuackCode/Models/GitDemoFixtures.swift",
            "QuackCode/Models/GitModels.swift"
        ]
        for file in pureFiles {
            let text = source(file)
            for token in ["import SwiftUI", "import UIKit", "import Security"] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }

        for file in [
            "QuackCode/Networking/GitCLIExecutor.swift",
            "QuackCode/Models/GitDemoFixtures.swift"
        ] {
            let text = source(file)
            XCTAssertTrue(text.contains("#if canImport(FoundationNetworking)"), "\(file) sin conditional FoundationNetworking")
            XCTAssertTrue(text.contains("import FoundationNetworking"), "\(file) sin FoundationNetworking")
        }

        let markers: [(String, [String])] = [
            ("QuackCode/Support/GitCLI.swift", [
                "enum GitCLITokenizer",
                "static func tokenize",
                "enum GitCLIParser",
                "static func parse("
            ]),
            ("QuackCode/Networking/GitCLIExecutor.swift", [
                "enum GitRequestPlanner",
                "static func plan(",
                "struct GitCLIExecutor",
                "func execute("
            ]),
            ("QuackCode/Models/GitCLIOutput.swift", [
                "enum GitOutputFormatter",
                "enum GitResponseParser"
            ]),
            ("QuackCode/Models/GitDemoFixtures.swift", [
                "enum GitDemoFixtures",
                "final class GitDemoTransport"
            ]),
            ("QuackCode/Models/GitCLIHistory.swift", [
                "enum GitCLIHistory",
                "static func record("
            ])
        ]
        for (file, tokens) in markers {
            let text = source(file)
            for token in tokens {
                XCTAssertTrue(text.contains(token), "Falta \(token) en \(file)")
            }
        }
    }

    // MARK: - 3. Logging and banned tokens

    func testNoLoggingAndBannedTokens() {
        let productionFiles = [
            "QuackCode/Support/GitCLI.swift",
            "QuackCode/Models/GitCLIHistory.swift",
            "QuackCode/Models/GitCLIOutput.swift",
            "QuackCode/Networking/GitCLIExecutor.swift",
            "QuackCode/Models/GitDemoFixtures.swift",
            "QuackCode/Models/GitModels.swift",
            "QuackCode/Support/SelfCheck.swift",
            "QuackCode/Views/GitCLISheet.swift",
            "QuackCode/Store/AppModel+Git.swift",
            "QuackCode/Views/GitHostSheet.swift",
            "QuackCode/Store/AppModel.swift",
            "QuackCode/Views/SettingsView.swift",
            "QuackCode/Views/RootView.swift",
            "QuackCode/Views/TabStripView.swift",
            "QuackCode/Views/HelpSheet.swift"
        ]
        for file in productionFiles {
            let text = source(file)
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }

        for file in [
            "QuackCode/Support/GitCLI.swift",
            "QuackCode/Models/GitCLIHistory.swift",
            "QuackCode/Models/GitCLIOutput.swift",
            "QuackCode/Networking/GitCLIExecutor.swift",
            "QuackCode/Models/GitDemoFixtures.swift"
        ] {
            let text = source(file)
            XCTAssertEqual(
                matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: text),
                0,
                "\(file) contiene un static let ... = false"
            )
        }
    }

    // MARK: - 4. GitError block and untouched S1 hosts

    func testGitErrorBlockAndS1HostsUntouched() {
        let models = source("QuackCode/Models/GitModels.swift")
        let errorBlock = block(
            startingAt: "enum GitError: Error, Equatable, Sendable, LocalizedError {",
            in: models
        )
        XCTAssertFalse(errorBlock.contains("\\(token"), "GitError no debe interpolar token")
        XCTAssertTrue(errorBlock.contains("var errorDescription"))
        for token in [
            ".unprocessable",
            ".usage",
            ".providerMismatch",
            ".hostMissing",
            ".tokenMissing",
            ".accountMissing",
            ".unsupportedForProvider"
        ] {
            XCTAssertTrue(errorBlock.contains(token), "Falta \(token) en GitError")
        }
        XCTAssertTrue(models.contains("redactedRepoInput"))
        XCTAssertTrue(models.contains("parseRepoURL"))

        let normalize = block(
            startingAt: "static func normalize(_ raw: String) -> String? {",
            in: models
        )
        XCTAssertTrue(normalize.contains("guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace })"))
        XCTAssertTrue(normalize.contains("scheme = \"https\""))

        let gitHost = block(
            startingAt: "struct GitHost: Identifiable, Codable, Equatable, Sendable {",
            in: models
        )
        for declaration in ["var token", "let token", "var apiKey", "let apiKey"] {
            XCTAssertFalse(gitHost.contains(declaration), "GitHost no debe declarar \(declaration)")
        }
        XCTAssertTrue(gitHost.contains("git-\\(id.uuidString)"))

        let apiClient = source("QuackCode/Networking/GitAPIClient.swift")
        XCTAssertTrue(apiClient.contains("replacingOccurrences(of: token, with: \"***\")"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        XCTAssertTrue(selfCheck.contains("Git: direcciones y /user por proveedor"))
    }

    // MARK: - 5. SelfCheck and SelfCheckTests mirror

    func testSprint2SelfCheckAndSelfCheckTestsMirror() throws {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let checkBlock = block(
            startingAt: "check(L(\"Git CLI: comandos, plan y salida\", \"Git CLI: commands, plan and output\"))",
            in: selfCheck
        )
        for marker in [
            "GitCLIParser.parse(",
            "GitRequestPlanner.plan(",
            "GitOutputFormatter",
            "https://api.github.com/repos/owner/repo/issues?state=closed&assignee=ana&per_page=3",
            "#1  open  Bug  owner/repo  @ana",
            "redacted("
        ] {
            XCTAssertTrue(checkBlock.contains(marker), "Falta en la comprobación Git CLI: \(marker)")
        }

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testGitCLICheckIsPresentAndPasses() {", in: selfCheckTests)
        for marker in [
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Git CLI: comandos, plan y salida",
            "Git CLI: commands, plan and output"
        ] {
            XCTAssertTrue(method.contains(marker), "Falta en testGitCLICheckIsPresentAndPasses: \(marker)")
        }
        XCTAssertEqual(
            matchCount("\\?\\.passed\\s*,\\s*true", in: method),
            2,
            "Deben afirmarse las dos comprobaciones (ES y EN)"
        )
        XCTAssertTrue(selfCheckTests.contains("func testGitCheckIsPresentAndPasses() {"))

        let classRange = try XCTUnwrap(selfCheckTests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(selfCheckTests.range(of: "func testGitCLICheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(selfCheckTests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
    }

    // MARK: - 6. Evaluation document

    func testSprint2EvaluationDoc() {
        let doc = source("Docs/harness-and-git-cli.md")
        for term in [
            "### Sprint 1",
            "### Sprint 2",
            "F2",
            "GitCLIParserTests",
            "GitRepoURLTests",
            "GitRequestPlannerTests",
            "GitCLIExecutorTests",
            "GitOutputFormatterTests",
            "GitDemoFixturesTests",
            "GitCLISourceTests",
            "599",
            "swift test",
            "swiftc -frontend -parse",
            "Parsed",
            "Unverified",
            "uncommitted",
            "### Sprint history"
        ] {
            XCTAssertTrue(doc.contains(term), "Falta \(term) en la evaluación")
        }
        XCTAssertTrue(
            doc.contains("commit blocked: identity missing") || doc.contains("committed"),
            "La evaluación debe conservar el resultado del commit de S1"
        )
    }

    // MARK: - 7. Frozen scope against base

    func testFrozenScopeAgainstBase() throws {
        let changed = try git(["diff", "--name-only", "--diff-filter=M", "2dbb170", "4b3b383"]).sorted()
        let expectedChanged = [
            "Package.swift",
            "QuackCode/Chat/ChatSessionModel.swift",
            "QuackCode/Models/HarnessBoard.swift",
            "QuackCode/Models/Tab.swift",
            "QuackCode/Store/AppModel+Local.swift",
            "QuackCode/Store/AppModel.swift",
            "QuackCode/Support/PermissionNotifier.swift",
            "QuackCode/Support/RelayEngine.swift",
            "QuackCode/Support/SelfCheck.swift",
            "QuackCode/Support/TurnNotifier.swift",
            "QuackCode/Views/HelpSheet.swift",
            "QuackCode/Views/RootView.swift",
            "QuackCode/Views/SettingsView.swift",
            "QuackCode/Views/TabStripView.swift",
            "README.md",
            "Tests/QuackCodeCoreTests/HarnessBoardBuilderTests.swift",
            "Tests/QuackCodeCoreTests/HarnessBoardSourceTests.swift",
            "Tests/QuackCodeCoreTests/RelaySourceTests.swift",
            "Tests/QuackCodeCoreTests/SelfCheckTests.swift",
            "Tests/QuackCodeCoreTests/SessionChatSourceTests.swift",
            "Tests/QuackCodeCoreTests/SubagentTests.swift",
            "Tests/QuackCodeCoreTests/TabTests.swift"
        ].sorted()
        assertExactPaths(changed, expected: expectedChanged, label: "modified tracked files vs 2dbb170")

        let untracked = try git(["diff", "--name-only", "--diff-filter=A", "2dbb170", "4b3b383"]).sorted()
        let expectedUntracked = [
            "Docs/harness-and-git-cli.md",
            "QuackCode/Models/ACPClient.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessQuestionCard.swift",
            "QuackCode/Models/AntigravityHarness.swift",
            "QuackCode/Models/ClaudeHarness.swift",
            "QuackCode/Models/CodexAppServer.swift",
            "QuackCode/Models/CodexHarness.swift",
            "QuackCode/Models/CompletionNotificationGate.swift",
            "QuackCode/Models/GitCLIHistory.swift",
            "QuackCode/Models/GitCLIOutput.swift",
            "QuackCode/Models/GitDemoFixtures.swift",
            "QuackCode/Models/GitHostStore.swift",
            "QuackCode/Models/GitModels.swift",
            "QuackCode/Models/HarnessChatModels.swift",
            "QuackCode/Models/HarnessConnection.swift",
            "QuackCode/Models/HarnessInteractiveProtocol.swift",
            "QuackCode/Models/HarnessQuestionCodecs.swift",
            "QuackCode/Models/HarnessQuestionModels.swift",
            "QuackCode/Models/HarnessScript.swift",
            "QuackCode/Networking/GitAPIClient.swift",
            "QuackCode/Networking/GitCLIExecutor.swift",
            "QuackCode/Networking/SSHCommandRunner.swift",
            "QuackCode/Store/AppModel+Git.swift",
            "QuackCode/Store/AppModel+Harness.swift",
            "QuackCode/Support/GitCLI.swift",
            "QuackCode/Support/HarnessDemoFixtures.swift",
            "QuackCode/Views/GitCLISheet.swift",
            "QuackCode/Views/GitHostSheet.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift",
            "QuackCode/Views/HarnessConnectionsSheet.swift",
            "Tests/QuackCodeCoreTests/ACPClientTests.swift",
            "Tests/QuackCodeCoreTests/ACPQuestionCodecTests.swift",
            "Tests/QuackCodeCoreTests/AntigravityACPDriverTests.swift",
            "Tests/QuackCodeCoreTests/AntigravityHarnessCommandTests.swift",
            "Tests/QuackCodeCoreTests/AntigravityHarnessConfigTests.swift",
            "Tests/QuackCodeCoreTests/AntigravitySourceTests.swift",
            "Tests/QuackCodeCoreTests/AntigravityStreamDecoderTests.swift",
            "Tests/QuackCodeCoreTests/ClaudeHarnessCommandTests.swift",
            "Tests/QuackCodeCoreTests/ClaudeHarnessConfigTests.swift",
            "Tests/QuackCodeCoreTests/ClaudeQuestionCodecTests.swift",
            "Tests/QuackCodeCoreTests/ClaudeStreamDecoderTests.swift",
            "Tests/QuackCodeCoreTests/ClaudeTranscriptTests.swift",
            "Tests/QuackCodeCoreTests/CodexAppServerDriverTests.swift",
            "Tests/QuackCodeCoreTests/CodexAppServerTests.swift",
            "Tests/QuackCodeCoreTests/CodexHarnessCommandTests.swift",
            "Tests/QuackCodeCoreTests/CodexHarnessConfigTests.swift",
            "Tests/QuackCodeCoreTests/CodexQuestionCodecTests.swift",
            "Tests/QuackCodeCoreTests/CodexQuestionSourceTests.swift",
            "Tests/QuackCodeCoreTests/CodexRolloutTests.swift",
            "Tests/QuackCodeCoreTests/CodexSourceTests.swift",
            "Tests/QuackCodeCoreTests/CodexStreamDecoderTests.swift",
            "Tests/QuackCodeCoreTests/CommandOutputFramerTests.swift",
            "Tests/QuackCodeCoreTests/CompletionNotificationGateTests.swift",
            "Tests/QuackCodeCoreTests/GitAPIClientTests.swift",
            "Tests/QuackCodeCoreTests/GitCLIExecutorTests.swift",
            "Tests/QuackCodeCoreTests/GitCLIHistoryTests.swift",
            "Tests/QuackCodeCoreTests/GitCLIParserTests.swift",
            "Tests/QuackCodeCoreTests/GitCLISourceTests.swift",
            "Tests/QuackCodeCoreTests/GitCLIViewSourceTests.swift",
            "Tests/QuackCodeCoreTests/GitDemoFixturesTests.swift",
            "Tests/QuackCodeCoreTests/GitHostStoreTests.swift",
            "Tests/QuackCodeCoreTests/GitHostURLTests.swift",
            "Tests/QuackCodeCoreTests/GitOutputFormatterTests.swift",
            "Tests/QuackCodeCoreTests/GitRepoURLTests.swift",
            "Tests/QuackCodeCoreTests/GitRequestPlannerTests.swift",
            "Tests/QuackCodeCoreTests/GitSourceTests.swift",
            "Tests/QuackCodeCoreTests/HarnessChatModelTests.swift",
            "Tests/QuackCodeCoreTests/HarnessChatSourceTests.swift",
            "Tests/QuackCodeCoreTests/HarnessCommandBuilderTests.swift",
            "Tests/QuackCodeCoreTests/HarnessConnectionStoreTests.swift",
            "Tests/QuackCodeCoreTests/HarnessConnectionValidationTests.swift",
            "Tests/QuackCodeCoreTests/HarnessDemoTests.swift",
            "Tests/QuackCodeCoreTests/HarnessInteractiveTransportTests.swift",
            "Tests/QuackCodeCoreTests/HarnessQuestionModelsTests.swift",
            "Tests/QuackCodeCoreTests/HarnessQuestionQueueTests.swift",
            "Tests/QuackCodeCoreTests/HarnessQuestionSourceTests.swift",
            "Tests/QuackCodeCoreTests/HarnessSourceTests.swift",
            "Tests/QuackCodeCoreTests/NotificationSourceTests.swift",
            "Tests/QuackCodeCoreTests/ShellQuoteTests.swift"
        ].sorted()
        assertExactPaths(untracked, expected: expectedUntracked, label: "new untracked files")
    }

    private func assertExactPaths(
        _ actual: [String],
        expected: [String],
        label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let missing = expected.filter { !actual.contains($0) }
        let extra = actual.filter { !expected.contains($0) }
        XCTAssertTrue(
            missing.isEmpty && extra.isEmpty,
            "\(label): missing \(missing), extra \(extra)",
            file: file,
            line: line
        )
        XCTAssertEqual(actual, expected, "\(label) order/content", file: file, line: line)
    }
}
