import Foundation
import XCTest

/// Source-level checks for Sprint 3: Git CLI console, demo host, entry points,
/// Help topic 14, README/docs and Package.swift.
final class GitCLIViewSourceTests: XCTestCase {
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

    private func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return haystack.components(separatedBy: needle).count - 1
    }

    private func codeOnly(_ source: String) -> String {
        var result = ""
        let characters = Array(source)
        var index = 0
        var inString = false
        var inLineComment = false
        var inBlockComment = false
        var escaped = false
        while index < characters.count {
            let character = characters[index]
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            if inLineComment {
                if character == "\n" {
                    inLineComment = false
                    result.append(character)
                }
                index += 1
                continue
            }
            if inBlockComment {
                if character == "*", next == "/" {
                    inBlockComment = false
                    index += 2
                    continue
                }
                index += 1
                continue
            }
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                index += 1
                continue
            }
            if character == "\"" {
                inString = true
                index += 1
                continue
            }
            if character == "/", next == "/" {
                inLineComment = true
                index += 2
                continue
            }
            if character == "/", next == "*" {
                inBlockComment = true
                index += 2
                continue
            }
            result.append(character)
            index += 1
        }
        return result
    }

    // MARK: - 1. Console sheet

    func testGitCLISheetSourceStructureAndTheme() {
        let sheet = source("QuackCode/Views/GitCLISheet.swift")
        XCTAssertFalse(sheet.isEmpty)

        for marker in [
            "struct GitCLISheet: View",
            "@EnvironmentObject private var model: AppModel",
            "NavigationStack",
            ".presentationBackground(OCTheme.canvas)",
            "OCEyebrow",
            "Menu",
            "TextField(",
            ".submitLabel(.run)",
            ".onSubmit",
            "ProgressView()",
            "ScrollViewReader",
            "scrollTo(",
            "UIPasteboard.general.string",
            ".textSelection(.enabled)"
        ] {
            XCTAssertTrue(sheet.contains(marker), "Falta \(marker) en GitCLISheet")
        }

        let close = slice(from: "Image(systemName: \"xmark\")", to: ".accessibilityLabel(", in: sheet)
        XCTAssertTrue(close.contains("OCTheme.tapTarget"))
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))

        for identifier in [
            "git.cli.sheet",
            "git.cli.input",
            "git.cli.run",
            "git.cli.host",
            "git.cli.transcript",
            "git.cli.copy",
            "git.cli.empty",
            "git.cli.addHost",
            "git.cli.quick.assigned",
            "git.cli.quick.help",
            "git.cli.recent",
            "git.cli.recent.",
            "git.cli.progress"
        ] {
            XCTAssertTrue(sheet.contains(identifier), "Falta el identificador \(identifier)")
        }

        for marker in [
            "GitCLIExecutor(",
            "model.gitTransport(for:",
            "model.gitTokens(for:",
            "GitCLIParser.parse(",
            "GitOutputFormatter.help(nil)",
            "GitCLIHistory.load()",
            "GitCLIHistory.record(",
            "GitCLIHistory.recent(",
            "GitCLIHistory.save(",
            "command == \"clear\"",
            "command == \"help\"",
            "› ",
            "selectedHostID = host.id",
            "syncSelectedHost",
            "model.gitConsoleHostID",
            "model.activeGitHostID",
            "model.gitHosts.first?.id",
            ".sheet(isPresented: $showGitHostSheet",
            "onDismiss",
            "GitHostSheet()",
            ".disabled(lines.isEmpty || isRunning)"
        ] {
            XCTAssertTrue(sheet.contains(marker), "Falta \(marker) en GitCLISheet")
        }

        for marker in [
            "OCTheme.textPrimary",
            "OCTheme.textBright",
            "OCTheme.textMuted",
            "OCTheme.green",
            "OCTheme.red",
            "OCTheme.accent",
            "OCTheme.mono(11",
            "OCTheme.mono(12",
            "GitLab / GitHub CLI",
            "Asignados",
            "Assigned",
            "Ayuda",
            "Help",
            "Ejecutar",
            "Run",
            "Copiar transcripción",
            "Copy transcript",
            "Añadir servidor Git",
            "Add Git server",
            "sin comprobar",
            "not checked",
            "Demo",
            "Sin servidor",
            "No server",
            "Añade un servidor Git",
            "Add a Git server",
            ".accessibilityElement(children: .combine)",
            ".accessibilityValue",
            ".accessibilityLabel",
            "Spacer()",
            ".id(\"bottom\")"
        ] {
            XCTAssertTrue(sheet.contains(marker), "Falta \(marker) en GitCLISheet")
        }

        // No-host selector is static text with no Menu.
        let noHost = block(startingAt: "private var noHostSelector: some View {", in: sheet)
        for marker in [
            "Sin servidor",
            "No server",
            "Añade un servidor Git",
            "Add a Git server",
            "git.cli.host",
            "accessibilityLabel"
        ] {
            XCTAssertTrue(noHost.contains(marker), "Falta \(marker) en el selector sin host")
        }
        XCTAssertFalse(noHost.contains("Menu"), "El selector sin host no puede ser un Menu")

        // Run button follows the shared format.
        let runButton = slice(
            from: "Text(model.t(\"Ejecutar\", \"Run\"))",
            to: ".accessibilityIdentifier(\"git.cli.run\")",
            in: sheet
        )
        XCTAssertFalse(runButton.contains("OCTheme.tapTarget"), "Ejecutar sigue el formato común de los botones")
        XCTAssertTrue(runButton.contains("contentShape(Rectangle())"))
        XCTAssertTrue(runButton.contains("OCPrimaryButtonStyle()"))
        XCTAssertTrue(sheet.contains("git.cli.progress"))

        for token in [
            "print(",
            "NSLog(",
            "os_log(",
            "debugPrint(",
            "Color(",
            "Color(hex:",
            ".shadow(",
            ".alert(",
            "OCTheme.mono(7",
            "OCTheme.mono(8)",
            "OCTheme.mono(9",
            "OCTheme.mono(13",
            "@State private var token",
            ".disabled(!canAdd)"
        ] {
            XCTAssertFalse(sheet.contains(token), "GitCLISheet contiene \(token)")
        }
        XCTAssertFalse(sheet.contains("Color.clear"), "Sin Color.clear en GitCLISheet")
        XCTAssertTrue(sheet.contains("Keychain"), "La copia vacía menciona Keychain (permitido en texto)")

        let code = codeOnly(sheet)
        for token in [
            "Keychain.load",
            "Keychain.save",
            "Keychain.delete",
            "Keychain.",
            "model.gitToken(for:",
            "gitToken(for:"
        ] {
            XCTAssertFalse(code.contains(token), "Acceso directo prohibido en GitCLISheet: \(token)")
        }
    }

    // MARK: - 2. Entry points and demo host source

    func testRootTabSettingsAndHelpEntryPoints() throws {
        let root = source("QuackCode/Views/RootView.swift")
        for marker in [
            "@State private var showGitCLI = false",
            "GitCLISheet()",
            "openGitCLI(hostID:",
            "model.gitConsoleHostID = hostID",
            "showGitCLI = true",
            ".sheet(isPresented: $showGitCLI)",
            "SettingsView(embedded: true, onOpenGitCLI:"
        ] {
            XCTAssertTrue(root.contains(marker), "Falta \(marker) en RootView")
        }
        XCTAssertEqual(occurrences(of: "onGitCLI:", in: root), 2)
        XCTAssertEqual(
            matchCount(
                "(?s)onHarnessBoard:\\s*\\{[^}]*\\}\\s*,\\s*onGitCLI:",
                in: root
            ),
            2,
            "onGitCLI debe ir después de onHarnessBoard en los dos TabStripView"
        )

        let tab = source("QuackCode/Views/TabStripView.swift")
        for marker in [
            "var onGitCLI: (() -> Void)?",
            "onGitCLI: onGitCLI",
            "onGitCLI?()",
            ".disabled(onGitCLI == nil)",
            "GitLab / GitHub CLI",
            "chevron.left.forwardslash.chevron.right"
        ] {
            XCTAssertTrue(tab.contains(marker), "Falta \(marker) en TabStripView")
        }
        XCTAssertEqual(occurrences(of: "var onGitCLI: (() -> Void)?", in: tab), 2)
        let strip = block(startingAt: "struct TabStripView: View {", in: tab)
        let stripBoard = try XCTUnwrap(strip.range(of: "var onHarnessBoard: (() -> Void)?"))
        let stripCLI = try XCTUnwrap(strip.range(of: "var onGitCLI: (() -> Void)?"))
        XCTAssertLessThan(stripBoard.lowerBound, stripCLI.lowerBound)
        let menu = block(startingAt: "struct NewTabMenu: View {", in: tab)
        let menuBoard = try XCTUnwrap(menu.range(of: "var onHarnessBoard: (() -> Void)?"))
        let menuCLI = try XCTUnwrap(menu.range(of: "var onGitCLI: (() -> Void)?"))
        XCTAssertLessThan(menuBoard.lowerBound, menuCLI.lowerBound)
        XCTAssertEqual(
            matchCount(
                "onHarnessBoard:\\s*onHarnessBoard\\s*,\\s*onGitCLI:\\s*onGitCLI",
                in: tab
            ),
            1
        )

        let settings = source("QuackCode/Views/SettingsView.swift")
        let embeddedRange = try XCTUnwrap(settings.range(of: "var embedded = false"))
        let openRange = try XCTUnwrap(
            settings.range(of: "var onOpenGitCLI: ((UUID) -> Void)? = nil")
        )
        XCTAssertLessThan(embeddedRange.lowerBound, openRange.lowerBound)
        for marker in [
            "onOpenGitCLI?(host.id)",
            "git.server.open",
            "git.server.demoBadge",
            "if !host.isDemo",
            "\"Demo\", \"Demo\"",
            "servidor de ejemplo · sin token",
            "sample server · no token",
            "if host.isDemo { return OCTheme.accent }"
        ] {
            XCTAssertTrue(settings.contains(marker), "Falta \(marker) en SettingsView")
        }
        let row = block(startingAt: "private func gitServerRow(_ host: GitHost) -> some View {", in: settings)
        for marker in [
            "onOpenGitCLI?(host.id)",
            "git.server.open",
            ".frame(maxWidth: .infinity, alignment: .leading)",
            ".frame(minHeight: OCTheme.tapTarget)",
            ".contentShape(Rectangle())",
            ".accessibilityElement(children: .ignore)",
            ".accessibilityLabel(gitHostAccessibilityLabel(host))",
            ".accessibilityHidden(true)",
            "if !host.isDemo",
            "refreshGitHost(host.id)",
            "ProgressView()",
            ".contextMenu"
        ] {
            XCTAssertTrue(row.contains(marker), "Falta \(marker) en gitServerRow")
        }

        let hostSheet = source("QuackCode/Views/GitHostSheet.swift")
        for marker in [
            "git.host.demo",
            "Probar con servidor de ejemplo",
            "Try the demo server",
            "addDemoHost()",
            "model.addDemoGitHost(provider: provider)",
            ".disabled(!canAdd)"
        ] {
            XCTAssertTrue(hostSheet.contains(marker), "Falta \(marker) en GitHostSheet")
        }
        let addRange = try XCTUnwrap(hostSheet.range(of: "private func addHost() {"))
        let demoRange = try XCTUnwrap(hostSheet.range(of: "private func addDemoHost() {"))
        let invalidateRange = try XCTUnwrap(hostSheet.range(of: "private func invalidateCheck() {"))
        XCTAssertLessThan(addRange.lowerBound, demoRange.lowerBound)
        XCTAssertLessThan(demoRange.lowerBound, invalidateRange.lowerBound)

        let demoHelper = block(startingAt: "private func addDemoHost() {", in: hostSheet)
        for marker in [
            "model.addDemoGitHost(provider: provider)",
            "token = \"\"",
            "invalidateCheck()",
            "dismiss()"
        ] {
            XCTAssertTrue(demoHelper.contains(marker), "Falta \(marker) en addDemoHost")
        }
        for token in [
            "lastAccount",
            "checkHost",
            "Keychain",
            "tokenProvider",
            "token:",
            "gitToken("
        ] {
            XCTAssertFalse(demoHelper.contains(token), "addDemoHost contiene \(token)")
        }

        let demoButton = slice(
            from: "addDemoHost()",
            to: ".accessibilityIdentifier(\"git.host.demo\")",
            in: hostSheet
        )
        for marker in [
            "Probar con servidor de ejemplo",
            "Try the demo server",
            ".contentShape(Rectangle())",
            "OCSecondaryButtonStyle()"
        ] {
            XCTAssertTrue(demoButton.contains(marker), "Falta \(marker) en el botón demo")
        }
        XCTAssertFalse(demoButton.contains("OCTheme.tapTarget"), "El botón demo sigue el formato común de los botones")
        XCTAssertFalse(demoButton.contains(".disabled("), "El botón demo no depende de canAdd")
    }

    // MARK: - 3. Demo host AppModel and transport cache

    func testDemoHostAppModelAndTransportCache() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        for marker in [
            "@Published var gitConsoleHostID: UUID?",
            "var gitDemoTransports: [UUID: GitDemoTransport] = [:]",
            "@Published var gitHosts: [GitHost] = []",
            "@Published var activeGitHostID: UUID?",
            "@Published var gitHostErrors: [UUID: GitError] = [:]"
        ] {
            XCTAssertTrue(appModel.contains(marker), "Falta \(marker) en AppModel")
        }
        XCTAssertEqual(
            matchCount("@Published\\s+var\\s+\\w*[Tt]oken", in: appModel),
            0,
            "El token no puede ser @Published"
        )

        let git = source("QuackCode/Store/AppModel+Git.swift")
        let tokens = block(
            startingAt: "func gitTokens(for hosts: [GitHost]) -> [UUID: String] {",
            in: git
        )
        for marker in ["for host in hosts where !host.isDemo", "tokens[host.id] = gitToken(for: host)"] {
            XCTAssertTrue(tokens.contains(marker), "Falta \(marker) en gitTokens")
        }
        XCTAssertFalse(tokens.contains("Keychain"), "gitTokens no lee Keychain directamente")

        let demoTransport = block(
            startingAt: "func gitDemoTransport(for host: GitHost) -> GitDemoTransport {",
            in: git
        )
        for marker in [
            "gitDemoTransports[host.id]",
            "GitDemoFixtures.transport(provider: host.provider)",
            "gitDemoTransports[host.id] = created"
        ] {
            XCTAssertTrue(demoTransport.contains(marker), "Falta \(marker) en gitDemoTransport")
        }

        let transport = block(
            startingAt: "func gitTransport(for host: GitHost) -> any GitHTTPTransport {",
            in: git
        )
        for marker in [
            "if host.isDemo",
            "gitDemoTransport(for: host)",
            "URLSessionGitHTTPTransport()"
        ] {
            XCTAssertTrue(transport.contains(marker), "Falta \(marker) en gitTransport")
        }

        let addDemo = block(
            startingAt: "func addDemoGitHost(provider: GitProvider) -> GitHost {",
            in: git
        )
        for marker in [
            "$0.isDemo && $0.provider == provider",
            "GitDemoFixtures.host(provider: provider)",
            "Keychain.delete(account:",
            "activeGitHostID = demo.id",
            "GitHostStore.saveActiveID(demo.id)",
            "GitHostStore.save(",
            "gitHostErrors.removeValue"
        ] {
            XCTAssertTrue(addDemo.contains(marker), "Falta \(marker) en addDemoGitHost")
        }
        XCTAssertFalse(addDemo.contains("GitHostStore.upsert"), "addDemoGitHost no usa upsert")
        XCTAssertFalse(addDemo.contains("Keychain.save"), "addDemoGitHost no guarda token")

        let add = block(startingAt: "func addGitHost(", in: git)
        XCTAssertTrue(add.contains("if !saved.isDemo"))
        XCTAssertTrue(add.contains("gitDemoTransports.removeValue(forKey: saved.id)"))

        let remove = block(startingAt: "func removeGitHost(id: UUID) {", in: git)
        XCTAssertTrue(remove.contains("gitDemoTransports.removeValue(forKey: id)"))
        XCTAssertTrue(remove.contains("gitConsoleHostID = nil"))

        let refresh = block(startingAt: "func refreshGitHost(id: UUID) async {", in: git)
        XCTAssertTrue(refresh.contains("if host.isDemo"))
        XCTAssertTrue(refresh.contains("gitHostErrors.removeValue(forKey: id)"))

        let hostSheet = source("QuackCode/Views/GitHostSheet.swift")
        XCTAssertFalse(hostSheet.contains("Keychain.save"))
    }

    // MARK: - 4. Help topic 14, README and docs

    func testHelpTopic14ReadmeAndEvaluationDoc() {
        let help = source("QuackCode/Views/HelpSheet.swift")
        for marker in [
            "id: 14,",
            "chevron.left.forwardslash.chevron.right",
            "titleES: \"GitLab y GitHub desde la app\"",
            "titleEN: \"GitLab and GitHub from the app\"",
            "id: 13,",
            "id: 0,"
        ] {
            XCTAssertTrue(help.contains(marker), "Falta \(marker) en HelpSheet")
        }
        let topic = slice(from: "id: 14,", to: "\n        )", in: help)
        for marker in [
            "textES:",
            "textEN:",
            "Servidores Git",
            "Llavero",
            "/user",
            "Probar con servidor de ejemplo",
            "Demo GitHub",
            "Demo GitLab",
            "GitLab / GitHub CLI",
            "gh",
            "glab",
            "issue list",
            "help",
            "clear",
            "--request-changes",
            "rebase",
            "OAuth",
            "Git servers",
            "Keychain",
            "Try the demo server",
            "There is no OAuth"
        ] {
            XCTAssertTrue(topic.contains(marker), "Falta \(marker) en HelpSheet 14")
        }

        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### GitLab and GitHub CLI"))
        let section = slice(from: "### GitLab and GitHub CLI", to: "## Architecture", in: readme)
        for token in [
            "Servidores Git",
            "Keychain",
            "github.com",
            "gitlab.com",
            "GET /user",
            "opencode.git.hosts.v1",
            "opencode.git.history.v1",
            "Demo GitHub",
            "Demo GitLab",
            "Probar con servidor de ejemplo",
            "Try the demo server",
            "GitLab / GitHub CLI",
            "gh auth status",
            "gh issue list",
            "glab issue list --repo",
            "gh issue view",
            "gh issue create",
            "gh pr list",
            "gh pr create",
            "gh pr review",
            "gh pr merge",
            "glab mr list",
            "help",
            "clear",
            "GitDemoTransport",
            "--request-changes",
            "--method rebase",
            "no OAuth",
            "API assumptions and known limitations",
            "push"
        ] {
            XCTAssertTrue(section.contains(token), "Falta \(token) en README Git CLI")
        }
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        XCTAssertTrue(tabs.contains("GitLab / GitHub CLI"))
        let settings = slice(from: "### Settings", to: "### Modelos locales / Local models", in: readme)
        XCTAssertTrue(settings.contains("Servidores Git"))
        XCTAssertTrue(settings.contains("Git servers"))
        if let knownStart = readme.range(of: "## Known limitations") {
            let known = String(readme[knownStart.lowerBound...])
            for token in ["no clone", "request-changes", "opencode.git.history.v1"] {
                XCTAssertTrue(known.contains(token), "Falta \(token) en Known limitations")
            }
        } else {
            XCTFail("Falta ## Known limitations en README.md")
        }

        let doc = source("Docs/harness-and-git-cli.md")
        for term in [
            "### Sprint 1",
            "### Sprint 2",
            "### Sprint 3",
            "F3",
            "GitCLIHistoryTests",
            "GitCLIViewSourceTests",
            "GitDemoFixturesTests",
            "SelfCheckTests",
            "648",
            "swift test",
            "swiftc -frontend -parse",
            "Parsed",
            "Unverified",
            "uncommitted",
            "### Sprint history",
            "S11 (F11)",
            "S12 (F12)",
            "S13 (F13)",
            "opencode.git.history.v1",
            "push notifications (APNs)",
            "599",
            "commit blocked: identity missing"
        ] {
            XCTAssertTrue(doc.contains(term), "Falta \(term) en la evaluación")
        }
    }

    // MARK: - 5. Package.swift and superseded tests

    func testPackageSwiftAndSupersededTests() {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        let historyRange = core.range(of: "\"Models/GitCLIHistory.swift\"")
        let fileRange = core.range(of: "\"Models/FileModels.swift\"")
        let outputRange = core.range(of: "\"Models/GitCLIOutput.swift\"")
        XCTAssertNotNil(historyRange)
        XCTAssertNotNil(fileRange)
        XCTAssertNotNil(outputRange)
        if let historyRange, let fileRange, let outputRange {
            XCTAssertLessThan(fileRange.lowerBound, historyRange.lowerBound)
            XCTAssertLessThan(historyRange.lowerBound, outputRange.lowerBound)
        }
        XCTAssertFalse(core.contains("Views/GitCLISheet.swift"))

        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        let sheetRange = sharedExclude.range(of: "\"Views/GitCLISheet.swift\"")
        let hostSheetRange = sharedExclude.range(of: "\"Views/GitHostSheet.swift\"")
        XCTAssertNotNil(sheetRange)
        XCTAssertNotNil(hostSheetRange)
        if let sheetRange, let hostSheetRange {
            XCTAssertLessThan(sheetRange.lowerBound, hostSheetRange.lowerBound)
        }
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for token in [
            "Models/GitCLIHistory.swift",
            "Views/GitCLISheet.swift",
            "GitCLIHistoryTests.swift",
            "GitCLIViewSourceTests.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(token), "La lista Linux no debe mencionar \(token)")
        }

        let sourceTests = source("Tests/QuackCodeCoreTests/GitCLISourceTests.swift")
        for marker in [
            "testNoLoggingAndBannedTokens",
            "enum GitCLIHistory",
            "static func record(",
            "Models/GitCLIHistory.swift",
            "QuackCode/Views/GitCLISheet.swift",
            "QuackCode/Views/HelpSheet.swift",
            "QuackCode/Views/RootView.swift",
            "QuackCode/Views/TabStripView.swift",
            "README.md",
            "Tests/QuackCodeCoreTests/SessionChatSourceTests.swift",
            "Tests/QuackCodeCoreTests/GitCLIHistoryTests.swift",
            "Tests/QuackCodeCoreTests/GitCLIViewSourceTests.swift",
            "testSprint2EvaluationDoc"
        ] {
            XCTAssertTrue(sourceTests.contains(marker), "Falta \(marker) en GitCLISourceTests")
        }
        XCTAssertFalse(sourceTests.contains("testNoLoggingBannedTokensOrS2AppWiring"))
        XCTAssertFalse(sourceTests.contains("GitCLISheet.swift no debe existir"))

        let session = source("Tests/QuackCodeCoreTests/SessionChatSourceTests.swift")
        XCTAssertTrue(session.contains("help.contains(\"id: 14,\")"))
        XCTAssertFalse(session.contains("XCTAssertFalse(help.contains(\"id: 14,\"))"))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        XCTAssertTrue(selfCheckTests.contains("func testGitCLICheckIsPresentAndPasses() {"))
        XCTAssertTrue(selfCheckTests.contains("func testGitCLIConsoleCheckIsPresentAndPasses() {"))
        let method = block(
            startingAt: "func testGitCLIConsoleCheckIsPresentAndPasses() {",
            in: selfCheckTests
        )
        for name in [
            "Git CLI: historial y host de ejemplo",
            "Git CLI: history and sample host",
            "withLanguage(.spanish)",
            "withLanguage(.english)"
        ] {
            XCTAssertTrue(method.contains(name), "Falta \(name) en SelfCheckTests")
        }
        XCTAssertEqual(
            matchCount("\\?\\.passed\\s*,\\s*true", in: method),
            2,
            "Deben afirmarse las dos comprobaciones (ES y EN)"
        )
    }
}
