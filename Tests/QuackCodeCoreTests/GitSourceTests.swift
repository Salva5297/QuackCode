import Foundation
import XCTest

/// Source-level checks for Sprint 1: Settings/AppModel, GitHostSheet,
/// SelfCheck, Package.swift and the evaluation document.
final class GitSourceTests: XCTestCase {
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

    private func containsMatch(_ pattern: String, in text: String) -> Bool {
        matchCount(pattern, in: text) > 0
    }

    // MARK: - Settings

    func testSettingsHasGitServersSectionAndRow() throws {
        let settings = source("QuackCode/Views/SettingsView.swift")

        let required = [
            "OCFormSection(title: model.t(\"Servidores Git\", \"Git servers\"))",
            ".accessibilityIdentifier(\"git.servers\")",
            "@State private var showGitHosts = false",
            "@State private var refreshingGitHosts: Set<UUID> = []",
            ".sheet(isPresented: $showGitHosts)",
            "GitHostSheet()",
            "gitServerRow(host)",
            "GitHostURL.displayHost(host.baseURL)",
            "host.provider.displayName",
            "gitHostStatusText(host)",
            "gitHostAccessibilityLabel(host)",
            "model.gitHosts",
            "refreshGitHost(host.id)",
            "model.refreshGitHost(id: id)",
            "model.removeGitHost(id: host.id)",
            "git.servers.add",
            "refreshingGitHosts",
            "OCSecondaryButtonStyle()",
            "OCGhostButtonStyle()",
            "ProgressView()",
            "\"Añadir servidor Git\"",
            "\"Add Git server\"",
            "\"Guarda un servidor de GitHub o GitLab con su token para consultar incidencias y MR/PR desde la app.\"",
            "\"Save a GitHub or GitLab server with its token to review issues and PRs/MRs from the app.\"",
            "\"El token se guarda en el Llavero. Mantén pulsado un servidor para olvidarlo.\"",
            "\"The token is kept in the Keychain. Long-press a server to forget it.\"",
            "\"Comprobar\"",
            "\"Check\"",
            "\"Olvidar servidor Git\"",
            "\"Forget Git server\"",
            "\"sin comprobar\"",
            "\"not checked\"",
            "\"error: \\(error.errorDescription ?? \"\")\""
        ]
        for text in required {
            XCTAssertTrue(settings.contains(text), "Falta en SettingsView: \(text)")
        }

        let local = try XCTUnwrap(settings.range(of: "OCFormSection(title: model.t(\"Modelos locales\", \"Local models\"))"))
        let git = try XCTUnwrap(settings.range(of: "OCFormSection(title: model.t(\"Servidores Git\", \"Git servers\"))"))
        let ssh = try XCTUnwrap(settings.range(of: "OCFormSection(title: model.t(\"Servidores SSH\", \"SSH servers\"))"))
        XCTAssertLessThan(local.lowerBound, git.lowerBound, "Servidores Git debe ir después de Modelos locales")
        XCTAssertLessThan(git.lowerBound, ssh.lowerBound, "Servidores Git debe ir antes de Servidores SSH")

        let row = block(startingAt: "private func gitServerRow(_ host: GitHost) -> some View {", in: settings)
        for token in [
            ".accessibilityElement(children: .ignore)",
            ".accessibilityLabel(gitHostAccessibilityLabel(host))",
            ".accessibilityHidden(true)",
            "OCTheme.tapTarget",
            ".contextMenu",
            "refreshGitHost(host.id)",
            "OCTheme.mono(12",
            "OCTheme.mono(10)"
        ] {
            XCTAssertTrue(row.contains(token), "Falta en gitServerRow: \(token)")
        }
        XCTAssertFalse(row.contains("OCTheme.mono(9"), "Sin etiquetas nuevas de 9 pt")
        XCTAssertFalse(row.contains("model.refreshGitHost"), "La fila llama al helper refreshGitHost")

        let checkSlice = slice(from: "refreshGitHost(host.id)", to: ".buttonStyle(OCGhostButtonStyle())", in: settings)
        XCTAssertTrue(checkSlice.contains("contentShape(Rectangle())"))
        XCTAssertFalse(checkSlice.contains("OCTheme.tapTarget"), "Comprobar sigue el formato común de los botones")

        let tint = block(startingAt: "private func gitHostTint(_ host: GitHost) -> Color {", in: settings)
        for token in ["model.gitHostErrors[host.id]", "OCTheme.red", "OCTheme.green", "OCTheme.textFaint"] {
            XCTAssertTrue(tint.contains(token), "Falta en gitHostTint: \(token)")
        }

        let status = block(startingAt: "private func gitHostStatusText(_ host: GitHost) -> String {", in: settings)
        for token in [
            "model.gitHostErrors[host.id]",
            "errorDescription",
            "\"@\\(account)\"",
            "\"sin comprobar\"",
            "\"not checked\""
        ] {
            XCTAssertTrue(status.contains(token), "Falta en gitHostStatusText: \(token)")
        }

        let label = block(startingAt: "private func gitHostAccessibilityLabel(_ host: GitHost) -> String {", in: settings)
        XCTAssertTrue(label.contains("GitHostURL.displayHost"))
        XCTAssertTrue(label.contains("provider.displayName"))

        let refresh = block(startingAt: "private func refreshGitHost(_ id: UUID) {", in: settings)
        for token in ["refreshingGitHosts.insert(id)", "model.refreshGitHost(id: id)", "refreshingGitHosts.remove(id)"] {
            XCTAssertTrue(refresh.contains(token), "Falta en refreshGitHost: \(token)")
        }

        let section = slice(
            from: "OCFormSection(title: model.t(\"Servidores Git\", \"Git servers\"))",
            to: "OCFormSection(title: model.t(\"Servidores SSH\", \"SSH servers\"))",
            in: settings
        )
        let newCode = [section, row, tint, status, label, refresh].joined(separator: "\n")
        XCTAssertTrue(newCode.contains("OCTheme.mono(10)"))
        XCTAssertTrue(newCode.contains("OCTheme.mono(12"))
        for token in [
            "Color(",
            "Color(hex:",
            ".shadow(",
            "OCTheme.mono(9",
            "OCTheme.mono(8)",
            "OCTheme.mono(7)",
            "OCTheme.mono(13"
        ] {
            XCTAssertFalse(newCode.contains(token), "Código nuevo de SettingsView contiene \(token)")
        }
    }

    // MARK: - GitHostSheet

    func testGitHostSheetSourceVisualAndCopyRules() {
        let sheet = source("QuackCode/Views/GitHostSheet.swift")

        for identifier in [
            "git.host.sheet",
            "git.host.provider",
            "git.host.name",
            "git.host.baseURL",
            "git.host.token",
            "git.host.check",
            "git.host.add"
        ] {
            XCTAssertTrue(sheet.contains("\"\(identifier)\""), "Falta el identificador \(identifier)")
        }

        for token in [
            "NavigationStack",
            ".presentationBackground(OCTheme.canvas)",
            "OCTheme.canvas",
            "SecureField(",
            "Picker(",
            ".pickerStyle(.segmented)",
            "provider.displayName",
            "ProgressView()",
            "OCPrimaryButtonStyle()",
            "OCSecondaryButtonStyle()",
            "OCTheme.mono(10)",
            "OCTheme.mono(11)",
            "OCTheme.mono(12)",
            ".font(OCTheme.mono(12))",
            ".disabled(checking)",
            ".disabled(!canAdd)",
            "GitTokenSecurity.sendsTokenUnencrypted(baseURL: baseURL, hasToken: !token.isEmpty)",
            ".onChange(of: provider)",
            ".onChange(of: baseURL)",
            ".onChange(of: token)",
            "signedInText",
            "errorDescription"
        ] {
            XCTAssertTrue(sheet.contains(token), "Falta en GitHostSheet: \(token)")
        }

        let sheetCopy = [
            "\"Servidor Git\"",
            "\"Git server\"",
            "\"Añadir servidor Git\"",
            "\"Add Git server\"",
            "\"Proveedor\"",
            "\"Provider\"",
            "\"Nombre (opcional)\"",
            "\"Name (optional)\"",
            "\"Dirección base\"",
            "\"Base URL\"",
            "\"github.com\"",
            "\"gitlab.com\"",
            "\"Token de acceso personal\"",
            "\"Personal access token\"",
            "\"El token viajará sin cifrar por http://. Usa https:// o una red privada.\"",
            "\"The token will travel unencrypted over http://. Use https:// or a private network.\"",
            "\"El token se guarda en el Llavero, nunca en claro.\"",
            "\"The token is kept in the Keychain, never in clear text.\"",
            "\"Conectado como @\\(account.login)\"",
            "\"Signed in as @\\(account.login)\"",
            "\"Comprobar\"",
            "\"Check\"",
            "\"Añadir\"",
            "\"Add\"",
            "\"Cerrar\"",
            "\"Close\""
        ]
        for text in sheetCopy {
            XCTAssertTrue(sheet.contains(text), "Falta en GitHostSheet: \(text)")
        }

        let close = slice(from: "Image(systemName: \"xmark\")", to: ".accessibilityLabel(", in: sheet)
        XCTAssertTrue(close.contains("OCTheme.tapTarget"), "El cierre debe alcanzar 44 pt")
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))

        let checkButton = slice(
            from: "checkHost()",
            to: ".accessibilityIdentifier(\"git.host.check\")",
            in: sheet
        )
        XCTAssertTrue(checkButton.contains("contentShape(Rectangle())"))
        XCTAssertFalse(checkButton.contains("OCTheme.tapTarget"), "Comprobar sigue el formato común de los botones")

        let addButton = slice(
            from: "addHost()",
            to: ".accessibilityIdentifier(\"git.host.add\")",
            in: sheet
        )
        XCTAssertTrue(addButton.contains("contentShape(Rectangle())"))
        XCTAssertFalse(addButton.contains("OCTheme.tapTarget"), "Añadir sigue el formato común de los botones")

        for token in [
            "Color(",
            "Color(hex:",
            ".shadow(",
            ".alert(",
            "OCTheme.mono(13",
            "OCTheme.mono(9",
            "OCTheme.mono(8)",
            "OCTheme.mono(7)"
        ] {
            XCTAssertFalse(sheet.contains(token), "GitHostSheet contiene \(token)")
        }
    }

    func testGitHostSheetCheckBeforeAddLogic() {
        let sheet = source("QuackCode/Views/GitHostSheet.swift")

        let canAdd = block(startingAt: "private var canAdd: Bool {", in: sheet)
        for token in [
            "lastAccount != nil",
            "checkedProvider == provider",
            "checkedBaseURL == normalizedBaseURL",
            "checkedToken == token"
        ] {
            XCTAssertTrue(canAdd.contains(token), "Falta en canAdd: \(token)")
        }

        let invalidate = block(startingAt: "private func invalidateCheck() {", in: sheet)
        for token in [
            "lastAccount = nil",
            "lastError = nil",
            "checkedProvider = nil",
            "checkedBaseURL = nil",
            "checkedToken = nil"
        ] {
            XCTAssertTrue(invalidate.contains(token), "Falta en invalidateCheck: \(token)")
        }

        let checkHost = block(startingAt: "private func checkHost() {", in: sheet)
        for token in [
            "model.checkGitHost(provider: selectedProvider, baseURL: rawBaseURL, token: tokenValue)",
            "checking = true",
            "invalidateCheck()",
            "checkedProvider = selectedProvider",
            "checkedBaseURL = normalized",
            "checkedToken = tokenValue",
            "lastAccount = account",
            "lastError = error"
        ] {
            XCTAssertTrue(checkHost.contains(token), "Falta en checkHost: \(token)")
        }

        let addHost = block(startingAt: "private func addHost() {", in: sheet)
        for token in [
            "guard let account = lastAccount, canAdd else { return }",
            "model.addGitHost(",
            "account: account",
            "invalidateCheck()",
            "dismiss()"
        ] {
            XCTAssertTrue(addHost.contains(token), "Falta en addHost: \(token)")
        }

        let signedIn = block(startingAt: "private func signedInText(_ account: GitAccount) -> String {", in: sheet)
        for token in [
            "\"Conectado como @\\(account.login)\"",
            "\"Signed in as @\\(account.login)\"",
            "account.name"
        ] {
            XCTAssertTrue(signedIn.contains(token), "Falta en signedInText: \(token)")
        }
    }

    // MARK: - AppModel, Keychain and core guards

    func testAppModelGitSourceAndKeychainRules() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        for token in [
            "@Published var gitHosts: [GitHost] = []",
            "@Published var activeGitHostID: UUID?",
            "@Published var gitHostErrors: [UUID: GitError] = [:]",
            "GitHostStore.load()",
            "GitHostStore.loadActiveID()"
        ] {
            XCTAssertTrue(appModel.contains(token), "Falta en AppModel: \(token)")
        }
        XCTAssertFalse(
            containsMatch("@Published\\s+var\\s+\\w*[Tt]oken", in: appModel),
            "El token no puede ser una propiedad @Published"
        )

        let git = source("QuackCode/Store/AppModel+Git.swift")

        let token = block(startingAt: "func gitToken(for host: GitHost) -> String {", in: git)
        XCTAssertTrue(token.contains("Keychain.load(account: host.keychainAccount)"))

        let check = block(startingAt: "func checkGitHost(", in: git)
        for marker in [
            "GitHostURL.validate(baseURL)",
            "let candidate = GitHost(name: \"\", provider: provider, baseURL: normalized)",
            "GitAPIClient(host: candidate, token: token).check()"
        ] {
            XCTAssertTrue(check.contains(marker), "Falta en checkGitHost: \(marker)")
        }

        let add = block(startingAt: "func addGitHost(", in: git)
        for marker in [
            "GitHostStore.upsert(candidate, in: gitHosts)",
            "guard let saved = updated.first(where: { $0.id == id })",
            "Keychain.save(token, account: saved.keychainAccount)",
            "Keychain.delete(account: saved.keychainAccount)",
            "GitHostStore.save(updated)",
            "GitHostStore.saveActiveID",
            "gitHostErrors.removeValue(forKey: saved.id)",
            "return saved"
        ] {
            XCTAssertTrue(add.contains(marker), "Falta en addGitHost: \(marker)")
        }
        XCTAssertFalse(add.contains("candidate.keychainAccount"))

        let remove = block(startingAt: "func removeGitHost(id: UUID) {", in: git)
        for marker in [
            "Keychain.delete(account: host.keychainAccount)",
            "GitHostStore.remove(id: id, from: previous)",
            "GitHostStore.activeID(afterRemoving: id, from: previous, current: activeGitHostID)",
            "GitHostStore.save(updated)",
            "GitHostStore.saveActiveID(nextActive)",
            "gitHostErrors.removeValue(forKey: id)"
        ] {
            XCTAssertTrue(remove.contains(marker), "Falta en removeGitHost: \(marker)")
        }

        let refresh = block(startingAt: "func refreshGitHost(id: UUID) async {", in: git)
        for marker in [
            "gitToken(for: host)",
            "GitAPIClient(host: host, token: token).check()",
            "gitHostErrors[id] = error"
        ] {
            XCTAssertTrue(refresh.contains(marker), "Falta en refreshGitHost: \(marker)")
        }

        let models = source("QuackCode/Models/GitModels.swift")
        let gitHostStruct = block(
            startingAt: "struct GitHost: Identifiable, Codable, Equatable, Sendable {",
            in: models
        )
        for declaration in ["var token", "let token", "var apiKey", "let apiKey"] {
            XCTAssertFalse(gitHostStruct.contains(declaration), "GitHost no debe declarar \(declaration)")
        }
        XCTAssertTrue(gitHostStruct.contains("git-\\(id.uuidString)"))

        let pureFiles = [
            "QuackCode/Models/GitModels.swift",
            "QuackCode/Models/GitHostStore.swift",
            "QuackCode/Networking/GitAPIClient.swift"
        ]
        for file in pureFiles {
            let text = source(file)
            for token in ["import SwiftUI", "import UIKit", "import Security"] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }
        let apiClient = source("QuackCode/Networking/GitAPIClient.swift")
        XCTAssertTrue(apiClient.contains("#if canImport(FoundationNetworking)"))
        XCTAssertTrue(apiClient.contains("import FoundationNetworking"))

        let productionFiles = [
            "QuackCode/Models/GitModels.swift",
            "QuackCode/Models/GitHostStore.swift",
            "QuackCode/Networking/GitAPIClient.swift",
            "QuackCode/Store/AppModel+Git.swift",
            "QuackCode/Store/AppModel.swift",
            "QuackCode/Views/GitHostSheet.swift",
            "QuackCode/Views/SettingsView.swift",
            "QuackCode/Support/SelfCheck.swift"
        ]
        for file in productionFiles {
            let text = source(file)
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }

        let package = source("Package.swift")
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)
    }

    // MARK: - SelfCheck

    func testGitSelfCheckAndSelfCheckTestsMirror() throws {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let gitCheck = block(
            startingAt: "check(L(\"Git: direcciones y /user por proveedor\", \"Git: addresses and /user per provider\"))",
            in: selfCheck
        )
        for marker in [
            "GitHostURL",
            "GitAccount.parse(Data(",
            ".utf8)",
            "provider: .github",
            "provider: .gitlab",
            "apiBaseURL"
        ] {
            XCTAssertTrue(gitCheck.contains(marker), "Falta en la comprobación Git: \(marker)")
        }
        XCTAssertFalse(gitCheck.contains("GitAccount.parse(#\""), "GitAccount.parse recibe Data, no un String")

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let classBlock = block(startingAt: "final class SelfCheckTests: XCTestCase {", in: selfCheckTests)
        XCTAssertTrue(classBlock.contains("func testGitCheckIsPresentAndPasses() {"))

        let method = block(startingAt: "func testGitCheckIsPresentAndPasses() {", in: selfCheckTests)
        for marker in [
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Git: direcciones y /user por proveedor",
            "Git: addresses and /user per provider"
        ] {
            XCTAssertTrue(method.contains(marker), "Falta en testGitCheckIsPresentAndPasses: \(marker)")
        }
        XCTAssertEqual(
            matchCount("\\?\\.passed\\s*,\\s*true", in: method),
            2,
            "Deben afirmarse las dos comprobaciones (ES y EN)"
        )

        let classRange = try XCTUnwrap(selfCheckTests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(selfCheckTests.range(of: "func testGitCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(selfCheckTests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
    }

    // MARK: - Package.swift

    func testGitPackageSwiftRegistersSprint1Files() {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        for file in [
            "Models/GitModels.swift",
            "Models/GitHostStore.swift",
            "Networking/GitAPIClient.swift"
        ] {
            XCTAssertTrue(core.contains("\"\(file)\""), "Falta \(file) en coreSources")
        }

        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in [
            "Store/AppModel+Git.swift",
            "Views/GitHostSheet.swift",
            "Store/AppModel.swift",
            "Views/SettingsView.swift"
        ] {
            XCTAssertTrue(sharedExclude.contains("\"\(file)\""), "Falta \(file) en la lista compartida de exclude")
        }

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for file in [
            "Models/GitModels.swift",
            "Models/GitHostStore.swift",
            "Networking/GitAPIClient.swift",
            "Store/AppModel+Git.swift",
            "Views/GitHostSheet.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(file), "La lista Linux no debe excluir \(file)")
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
    }

    // MARK: - Evaluation document

    func testGitEvaluationDocSprint1() {
        let doc = source("Docs/harness-and-git-cli.md")
        for term in [
            "## Research matrix",
            "## Verification",
            "### Sprint 1",
            "F1",
            "GitHostURLTests",
            "GitHostStoreTests",
            "GitAPIClientTests",
            "GitSourceTests",
            "SelfCheckTests",
            "swift test",
            "swiftc -frontend -parse",
            "Parsed",
            "/user",
            "Keychain",
            "GitHub",
            "GitLab",
            "Unverified",
            "567",
            "git var GIT_AUTHOR_IDENT",
            "git status --porcelain",
            "### Sprint history"
        ] {
            XCTAssertTrue(doc.contains(term), "Falta \(term) en la evaluación")
        }
        XCTAssertTrue(
            doc.contains("committed") || doc.contains("commit blocked: identity missing"),
            "La evaluación debe registrar el resultado del commit"
        )
    }
}
