import Foundation
import XCTest

/// Source-level checks for Sprint 4: harness models/store, shell script,
/// framer, SSH runner, AppModel, Settings/sheet and docs.
final class HarnessSourceTests: XCTestCase {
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

    // MARK: - 1. Package.swift and registrations

    func testPackageSwiftRegistersSprint4Files() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        for file in [
            "Models/HarnessConnection.swift",
            "Models/HarnessScript.swift",
            "Support/HarnessDemoFixtures.swift"
        ] {
            XCTAssertTrue(core.contains("\"\(file)\""), "Falta \(file) en coreSources")
        }
        let board = try XCTUnwrap(core.range(of: "\"Models/HarnessBoard.swift\""))
        let connection = try XCTUnwrap(core.range(of: "\"Models/HarnessConnection.swift\""))
        let script = try XCTUnwrap(core.range(of: "\"Models/HarnessScript.swift\""))
        let locals = try XCTUnwrap(core.range(of: "\"Models/LocalChatModels.swift\""))
        XCTAssertLessThan(board.lowerBound, connection.lowerBound)
        XCTAssertLessThan(connection.lowerBound, script.lowerBound)
        XCTAssertLessThan(script.lowerBound, locals.lowerBound)
        let handoff = try XCTUnwrap(core.range(of: "\"Support/HandoffEngine.swift\""))
        let demo = try XCTUnwrap(core.range(of: "\"Support/HarnessDemoFixtures.swift\""))
        let json = try XCTUnwrap(core.range(of: "\"Support/JSONValue.swift\""))
        XCTAssertLessThan(handoff.lowerBound, demo.lowerBound)
        XCTAssertLessThan(demo.lowerBound, json.lowerBound)

        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in [
            "Networking/SSHCommandRunner.swift",
            "Store/AppModel+Harness.swift",
            "Views/HarnessConnectionsSheet.swift"
        ] {
            XCTAssertTrue(sharedExclude.contains("\"\(file)\""), "Falta \(file) en exclude")
        }
        let sshRunner = try XCTUnwrap(sharedExclude.range(of: "\"Networking/SSHCommandRunner.swift\""))
        let sshConnection = try XCTUnwrap(sharedExclude.range(of: "\"Networking/SSHConnection.swift\""))
        XCTAssertLessThan(sshRunner.lowerBound, sshConnection.lowerBound)
        let appModelGit = try XCTUnwrap(sharedExclude.range(of: "\"Store/AppModel+Git.swift\""))
        let appModelHarness = try XCTUnwrap(sharedExclude.range(of: "\"Store/AppModel+Harness.swift\""))
        let appModelHarnesses = try XCTUnwrap(sharedExclude.range(of: "\"Store/AppModel+Harnesses.swift\""))
        XCTAssertLessThan(appModelGit.lowerBound, appModelHarness.lowerBound)
        XCTAssertLessThan(appModelHarness.lowerBound, appModelHarnesses.lowerBound)
        let boardSheet = try XCTUnwrap(sharedExclude.range(of: "\"Views/HarnessBoardSheet.swift\""))
        let connectionsSheet = try XCTUnwrap(sharedExclude.range(of: "\"Views/HarnessConnectionsSheet.swift\""))
        let helpSheet = try XCTUnwrap(sharedExclude.range(of: "\"Views/HelpSheet.swift\""))
        XCTAssertLessThan(boardSheet.lowerBound, connectionsSheet.lowerBound)
        XCTAssertLessThan(connectionsSheet.lowerBound, helpSheet.lowerBound)

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for token in [
            "Models/HarnessConnection.swift",
            "Models/HarnessScript.swift",
            "Support/HarnessDemoFixtures.swift",
            "Networking/SSHCommandRunner.swift",
            "Store/AppModel+Harness.swift",
            "Views/HarnessConnectionsSheet.swift",
            "ShellQuoteTests.swift",
            "HarnessCommandBuilderTests.swift",
            "CommandOutputFramerTests.swift",
            "HarnessConnectionStoreTests.swift",
            "HarnessConnectionValidationTests.swift",
            "HarnessSourceTests.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(token), "La lista Linux no debe mencionar \(token)")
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

        let newFiles = [
            "QuackCode/Models/HarnessConnection.swift",
            "QuackCode/Models/HarnessScript.swift",
            "QuackCode/Support/HarnessDemoFixtures.swift",
            "QuackCode/Networking/SSHCommandRunner.swift",
            "QuackCode/Store/AppModel+Harness.swift",
            "QuackCode/Views/HarnessConnectionsSheet.swift"
        ]
        for file in newFiles {
            let text = source(file)
            XCTAssertFalse(text.isEmpty)
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }
        for file in [
            "QuackCode/Models/HarnessConnection.swift",
            "QuackCode/Models/HarnessScript.swift",
            "QuackCode/Support/HarnessDemoFixtures.swift"
        ] {
            XCTAssertEqual(
                matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: source(file)),
                0,
                "\(file) contiene un static let ... = false"
            )
        }

        let relay = source("QuackCode/Support/RelayEngine.swift")
        let matches = block(
            startingAt: "static func matches(_ lhs: HandoffSource, _ rhs: HandoffSource) -> Bool {",
            in: relay
        )
        for marker in [
            "case .openCode:",
            "case .localModel:",
            "case .claudeCode, .codex, .antigravity:",
            "return false"
        ] {
            XCTAssertTrue(matches.contains(marker), "Falta \(marker) en RelayStore.matches")
        }
    }

    // MARK: - 2. SSH command runner

    func testSSHCommandRunnerUsesNIOSSHPatterns() {
        let runner = source("QuackCode/Networking/SSHCommandRunner.swift")
        XCTAssertFalse(runner.isEmpty)

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertFalse(core.contains("Networking/SSHCommandRunner.swift"))
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(sharedExclude.contains("\"Networking/SSHCommandRunner.swift\""))

        for marker in [
            "import NIOCore",
            "import NIOPosix",
            "@preconcurrency import NIOSSH",
            "struct SSHCommandRunner: HarnessCommandTransport",
            "func run(request: HarnessCommandRequest) -> AsyncThrowingStream<HarnessCommandEvent, Error>",
            "NIOSSHHandler(",
            "SSHClientConfiguration(",
            "userAuthDelegate:",
            "serverAuthDelegate:",
            "createChannel(",
            "SSHChannelRequestEvent.ShellRequest(wantReply: true)",
            "triggerUserOutboundEvent(",
            "writeAndFlush(",
            "SSHChannelData(",
            ".close(promise: nil)",
            "CommandOutputFramer(",
            ".output(",
            ".exited(",
            ".missingSentinel",
            "continuation.finish",
            "onTermination",
            "request.timeout",
            "request.password",
            "request.script",
            "request.nonce",
            "request.profile",
            "HarnessRunError",
            ".cancelled"
        ] {
            XCTAssertTrue(runner.contains(marker), "Falta \(marker) en SSHCommandRunner")
        }

        for token in [
            "PseudoTerminalRequest",
            "PseudoTerminal",
            "SFTP",
            "known_hosts",
            "Keychain",
            "print(",
            "NSLog(",
            "os_log(",
            "debugPrint(",
            "Logger(",
            "\"\\(password)\"",
            "\"\\(request.password)\"",
            "\"\\(request.script)\""
        ] {
            XCTAssertFalse(runner.contains(token), "SSHCommandRunner contiene \(token)")
        }
    }

    // MARK: - 3. AppModel harness state and Keychain

    func testAppModelHarnessStateAndKeychain() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        for marker in [
            "@Published var harnessConnections: [HarnessConnection] = []",
            "@Published var harnessCheckResults: [UUID: HarnessCheckResult] = [:]",
            "@Published var harnessErrors: [UUID: HarnessRunError] = [:]",
            "self.harnessConnections = HarnessConnectionStore.load()"
        ] {
            XCTAssertTrue(appModel.contains(marker), "Falta \(marker) en AppModel")
        }
        XCTAssertFalse(appModel.contains("@Published var harnessPassword"))
        XCTAssertFalse(appModel.contains("@Published var harnessToken"))

        let connectionSource = source("QuackCode/Models/HarnessConnection.swift")
        for token in ["let password", "var password", "apiKey"] {
            XCTAssertFalse(connectionSource.contains(token), "HarnessConnection contiene \(token)")
        }
        XCTAssertTrue(connectionSource.contains("\"harness-\\(id.uuidString)\""))
        XCTAssertTrue(connectionSource.contains("opencode.harness.connections.v1"))

        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        let password = block(startingAt: "func harnessPassword(for connection: HarnessConnection) -> String {", in: harness)
        for marker in ["connection.isDemo", "return \"\"", "Keychain.load(account: connection.keychainAccount)"] {
            XCTAssertTrue(password.contains(marker), "Falta \(marker) en harnessPassword")
        }

        let transport = block(
            startingAt: "func harnessTransport(for connection: HarnessConnection) -> any HarnessCommandTransport {",
            in: harness
        )
        for marker in ["connection.isDemo", "DemoHarnessTransport(kind: connection.kind)", "SSHCommandRunner()"] {
            XCTAssertTrue(transport.contains(marker), "Falta \(marker) en harnessTransport")
        }

        let check = block(
            startingAt: "func checkHarnessConnection(",
            in: harness
        )
        for marker in [
            "if !connection.isDemo",
            "password.isEmpty",
            ".missingPassword",
            "let transport = harnessTransport(for: connection)",
            "CommandOutputFramer.makeNonce()",
            "HarnessCommandBuilder.check(",
            "HarnessCommandRequest(",
            "profile: connection.sshProfile",
            "nonce: nonce",
            "password: connection.isDemo ? \"\" : password",
            "timeout: HarnessCommandBuilder.checkTimeout",
            "transport.run(request: request)",
            ".output(",
            ".exited(",
            ".missingSentinel",
            "HarnessCheckParser.parse(",
            "harnessCheckResults[connection.id]",
            "harnessErrors[connection.id]"
        ] {
            XCTAssertTrue(check.contains(marker), "Falta \(marker) en checkHarnessConnection")
        }
        XCTAssertFalse(check.contains("Keychain"), "checkHarnessConnection no debe leer el Llavero")

        let add = block(startingAt: "func addHarnessConnection(", in: harness)
        for marker in [
            "connection.kind.isCLIKind",
            "check.kind == connection.kind",
            "check.failure == nil",
            "check.succeeded",
            "connection.isDemo || !password.isEmpty",
            "saved.lastChecked = Date()",
            "saved.lastVersion = check.version",
            "if saved.isDemo",
            "Keychain.delete(account: saved.keychainAccount)",
            "Keychain.save(password, account: saved.keychainAccount)",
            "HarnessConnectionStore.upsert(saved, in: harnessConnections)",
            "HarnessConnectionStore.save(",
            "harnessCheckResults[saved.id] = check",
            "harnessErrors.removeValue(forKey: saved.id)"
        ] {
            XCTAssertTrue(add.contains(marker), "Falta \(marker) en addHarnessConnection")
        }
        XCTAssertFalse(add.contains("saved.password"))
        XCTAssertFalse(add.contains("connection.password"))

        let remove = block(startingAt: "func removeHarnessConnection(id: UUID) {", in: harness)
        for marker in [
            "Keychain.delete(account: connection.keychainAccount)",
            "HarnessConnectionStore.remove(id: id, from: harnessConnections)",
            "HarnessConnectionStore.save(",
            "harnessCheckResults.removeValue(forKey: id)",
            "harnessErrors.removeValue(forKey: id)"
        ] {
            XCTAssertTrue(remove.contains(marker), "Falta \(marker) en removeHarnessConnection")
        }
    }

    // MARK: - 4. Sheet and Settings UI

    func testHarnessConnectionsSheetAndSettingsUI() throws {
        let settings = source("QuackCode/Views/SettingsView.swift")
        for marker in [
            "@State private var showHarnessConnections = false",
            "OCFormSection(title: model.t(\"Arneses CLI\", \"CLI harnesses\"))",
            "\"harness.connections\"",
            "\"harness.connections.add\"",
            "\"Añadir conexión\"",
            "\"Add connection\"",
            "\"Sin conexiones CLI. Añade Claude Code, Codex, Antigravity u OpenCode por SSH.\"",
            "\"No CLI connections. Add Claude Code, Codex, Antigravity or OpenCode over SSH.\"",
            "HarnessConnectionRow(",
            "model.harnessConnections",
            "model.harnessCheckResults[",
            "model.harnessErrors[",
            ".sheet(isPresented: $showHarnessConnections)",
            "HarnessConnectionsSheet()",
            "\"La contraseña se guarda en el Llavero; la clave del servidor SSH se acepta automáticamente.\"",
            "\"The password is kept in the Keychain; the SSH server's key is accepted automatically.\""
        ] {
            XCTAssertTrue(settings.contains(marker), "Falta \(marker) en SettingsView")
        }
        let sshRange = try XCTUnwrap(
            settings.range(of: "OCFormSection(title: model.t(\"Servidores SSH\", \"SSH servers\"))")
        )
        let harnessRange = try XCTUnwrap(
            settings.range(of: "OCFormSection(title: model.t(\"Arneses CLI\", \"CLI harnesses\"))")
        )
        let activeRange = try XCTUnwrap(
            settings.range(of: "OCFormSection(title: model.activeServerID == nil")
        )
        XCTAssertLessThan(sshRange.lowerBound, harnessRange.lowerBound)
        XCTAssertLessThan(harnessRange.lowerBound, activeRange.lowerBound)

        let harnessSection = slice(
            from: "OCFormSection(title: model.t(\"Arneses CLI\", \"CLI harnesses\"))",
            to: "OCFormSection(title: model.activeServerID == nil",
            in: settings
        )
        for token in ["Color(", "Color(hex:", ".shadow(", "OCTheme.mono(7", "OCTheme.mono(8)", "OCTheme.mono(9", "OCTheme.mono(13"] {
            XCTAssertFalse(harnessSection.contains(token), "La sección de arneses contiene \(token)")
        }

        let sheet = source("QuackCode/Views/HarnessConnectionsSheet.swift")
        for marker in [
            "struct HarnessConnectionsSheet: View",
            "struct HarnessConnectionRow: View",
            "NavigationStack",
            ".presentationBackground(OCTheme.canvas)",
            "harness.connection.sheet",
            "SecureField(",
            "OCTextField(",
            "Picker(",
            "Toggle(",
            "ProgressView()",
            "OCPrimaryButtonStyle()",
            "OCSecondaryButtonStyle()",
            "OCTheme.mono(10",
            "OCTheme.mono(11",
            "OCTheme.mono(12",
            ".alert(",
            "HarnessConnection.validate(",
            "parsedPort",
            "validation",
            "canCheck",
            "canAdd",
            "HarnessCheckKey",
            "checkedKey",
            "currentKey",
            "lastResult",
            "lastError",
            "invalidateCheck",
            "checkConnection",
            "addConnection",
            "private func resetForm()",
            "model.checkHarnessConnection(",
            "model.addHarnessConnection(",
            "ForEach(HarnessKind.cliKinds, id: \\.self)",
            "ForEach(HarnessPosture.allCases, id: \\.self)",
            "@State private var modelText = \"\"",
            "$modelText",
            "model: modelText",
            ".onChange(of: kind)",
            ".onChange(of: host)",
            ".onChange(of: port)",
            ".onChange(of: username)",
            ".onChange(of: password)",
            ".onChange(of: directory)",
            ".onChange(of: command)",
            ".onChange(of: modelText)",
            ".onChange(of: isDemo)",
            "if isDemo",
            "if !isDemo",
            "private var infoContent: some View",
            "private var forgetButton: some View",
            ".accessibilityLabel(rowAccessibilityLabel)",
            "Image(systemName: \"checkmark.circle\")",
            "Image(systemName: \"exclamationmark.triangle\")",
            "Image(systemName: \"circle\")",
            "private var validationMessage: String?",
            "error.message",
            "La conexión de ejemplo usa /demo y no necesita SSH ni contraseña.",
            "The demo connection uses /demo and needs no SSH or password."
        ] {
            XCTAssertTrue(sheet.contains(marker), "Falta \(marker) en HarnessConnectionsSheet")
        }
        for identifier in [
            "harness.connection.sheet",
            "harness.connection.kind",
            "harness.connection.name",
            "harness.connection.host",
            "harness.connection.port",
            "harness.connection.user",
            "harness.connection.password",
            "harness.connection.directory",
            "harness.connection.command",
            "harness.connection.model",
            "harness.connection.posture",
            "harness.connection.check",
            "harness.connection.add",
            "harness.connection.demo"
        ] {
            XCTAssertTrue(sheet.contains("\"\(identifier)\""), "Falta el identificador \(identifier)")
        }

        // C3: modelText is the text state; the AppModel environment is never shadowed.
        XCTAssertEqual(matchCount("@State\\s+private\\s+var\\s+model\\b", in: sheet), 0)
        XCTAssertFalse(sheet.contains(".onChange(of: model)"))
        let key = block(startingAt: "private struct HarnessCheckKey: Equatable {", in: sheet)
        XCTAssertTrue(key.contains("let modelText: String"))
        let reset = block(startingAt: "private func resetForm() {", in: sheet)
        for marker in [
            "kind = .claudeCode",
            "name = \"\"",
            "host = \"\"",
            "port = \"22\"",
            "username = \"\"",
            "password = \"\"",
            "directory = \"\"",
            "command = HarnessKind.claudeCode.defaultCommand ?? \"claude\"",
            "modelText = \"\"",
            "posture = .readOnly",
            "isDemo = false",
            "formID = UUID()",
            "invalidateCheck()"
        ] {
            XCTAssertTrue(reset.contains(marker), "Falta \(marker) en resetForm")
        }

        // C4: combined accessibility only on infoContent; forgetButton stays separate.
        let rowBody = slice(
            from: "var body: some View {",
            to: "private var infoContent: some View {",
            in: sheet
        )
        XCTAssertTrue(rowBody.contains("infoContent"))
        XCTAssertTrue(rowBody.contains("forgetButton"))
        XCTAssertFalse(rowBody.contains(".accessibilityElement"))
        XCTAssertFalse(rowBody.contains(".accessibilityLabel"))
        let info = block(startingAt: "private var infoContent: some View {", in: sheet)
        XCTAssertTrue(info.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(info.contains(".accessibilityLabel(rowAccessibilityLabel)"))
        XCTAssertFalse(info.contains("forgetButton"))
        let forget = block(startingAt: "private var forgetButton: some View {", in: sheet)
        for marker in [
            ".frame(minWidth: OCTheme.tapTarget, minHeight: OCTheme.tapTarget)",
            ".contentShape(Rectangle())",
            ".accessibilityLabel(model.t(\"Olvidar conexión\", \"Forget connection\"))"
        ] {
            XCTAssertTrue(forget.contains(marker), "Falta \(marker) en forgetButton")
        }

        // Error glyph priority before lastVersion.
        let statusIcon = block(startingAt: "private var statusIcon: some View {", in: sheet)
        let errorGlyph = try XCTUnwrap(statusIcon.range(of: "Image(systemName: \"exclamationmark.triangle\")"))
        let checkGlyph = try XCTUnwrap(statusIcon.range(of: "Image(systemName: \"checkmark.circle\")"))
        let emptyGlyph = try XCTUnwrap(statusIcon.range(of: "Image(systemName: \"circle\")"))
        XCTAssertLessThan(errorGlyph.lowerBound, checkGlyph.lowerBound)
        XCTAssertLessThan(checkGlyph.lowerBound, emptyGlyph.lowerBound)

        // Copy tokens from the frozen copy summary.
        for copy in [
            "Arneses CLI",
            "CLI harnesses",
            "Conexiones guardadas",
            "Saved connections",
            "Todavía no hay conexiones CLI guardadas.",
            "No CLI connections saved yet.",
            "Añadir conexión",
            "Add connection",
            "Tipo",
            "Kind",
            "Nombre (opcional)",
            "Name (optional)",
            "Conexión de ejemplo",
            "Demo connection",
            "Host SSH",
            "SSH host",
            "Puerto",
            "Port",
            "Usuario",
            "User",
            "Contraseña",
            "Password",
            "Contraseña SSH",
            "SSH password",
            "Carpeta",
            "Directory",
            "Comando",
            "Command",
            "Modelo (opcional)",
            "Model (optional)",
            "Permisos",
            "Permissions",
            "Comprobar",
            "Check",
            "Añadir",
            "Add",
            "Cerrar",
            "Close",
            "Olvidar conexión",
            "Forget connection",
            "Olvidar",
            "Forget",
            "Cancelar",
            "Cancel",
            "Se borrará la conexión y su contraseña del Llavero.",
            "The connection and its password will be removed from the Keychain.",
            "La contraseña se guarda en el Llavero y la clave del servidor SSH se acepta automáticamente. No se admite autenticación con fichero de clave.",
            "The password is kept in the Keychain and the SSH server's key is accepted automatically. Key-file authentication is not supported.",
            "sin comprobar",
            "not checked",
            "versión ",
            "version ",
            "Comprobado:",
            "Checked:",
            "error: ",
            "Demo"
        ] {
            XCTAssertTrue(sheet.contains(copy), "Falta la copia \(copy) en HarnessConnectionsSheet")
        }

        // Directory error copy lives in core and is rendered via error.message.
        let connectionSource = source("QuackCode/Models/HarnessConnection.swift")
        XCTAssertTrue(connectionSource.contains("La carpeta debe ser una ruta absoluta."))
        XCTAssertTrue(connectionSource.contains("The directory must be an absolute path."))
        XCTAssertFalse(sheet.contains("La carpeta debe ser una ruta absoluta."))
        XCTAssertFalse(sheet.contains("The directory must be an absolute path."))

        let close = slice(from: "Image(systemName: \"xmark\")", to: ".accessibilityLabel(", in: sheet)
        XCTAssertTrue(close.contains("OCTheme.tapTarget"))
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))

        for token in [
            "print(",
            "NSLog(",
            "os_log(",
            "debugPrint(",
            "Color(",
            "Color(hex:",
            ".shadow(",
            "OCTheme.mono(7",
            "OCTheme.mono(8)",
            "OCTheme.mono(9",
            "OCTheme.mono(13",
            "Keychain.load",
            "Keychain.save",
            "Keychain.delete"
        ] {
            XCTAssertFalse(sheet.contains(token), "HarnessConnectionsSheet contiene \(token)")
        }
    }

    // MARK: - 5. + menu, README and evaluation doc

    func testRootTabMenuReadmeAndEvaluationDoc() throws {
        let root = source("QuackCode/Views/RootView.swift")
        for marker in [
            "@State private var showHarnessConnections = false",
            ".sheet(isPresented: $showHarnessConnections)",
            "HarnessConnectionsSheet()",
            "onHarnesses: { showHarnessConnections = true }"
        ] {
            XCTAssertTrue(root.contains(marker), "Falta \(marker) en RootView")
        }
        XCTAssertEqual(occurrences(of: "onHarnesses:", in: root), 2)
        XCTAssertEqual(
            matchCount(
                "onGitCLI:\\s*\\{[^}]*\\}\\s*,\\s*onHarnesses:",
                in: root
            ),
            2,
            "onHarnesses debe ir después de onGitCLI en ambos TabStripView"
        )

        let tab = source("QuackCode/Views/TabStripView.swift")
        for marker in [
            "var onHarnesses: (() -> Void)?",
            "onHarnesses: onHarnesses",
            "onHarnesses?()",
            ".disabled(onHarnesses == nil)",
            "\"Arneses CLI\"",
            "\"CLI harnesses\"",
            "systemImage: \"hammer\""
        ] {
            XCTAssertTrue(tab.contains(marker), "Falta \(marker) en TabStripView")
        }
        XCTAssertEqual(occurrences(of: "var onHarnesses: (() -> Void)?", in: tab), 2)
        let strip = block(startingAt: "struct TabStripView: View {", in: tab)
        let stripGit = try XCTUnwrap(strip.range(of: "var onGitCLI: (() -> Void)?"))
        let stripHarnesses = try XCTUnwrap(strip.range(of: "var onHarnesses: (() -> Void)?"))
        XCTAssertLessThan(stripGit.lowerBound, stripHarnesses.lowerBound)
        XCTAssertEqual(
            matchCount("onGitCLI:\\s*onGitCLI\\s*,\\s*onHarnesses:\\s*onHarnesses", in: tab),
            1
        )
        let menu = block(startingAt: "struct NewTabMenu: View {", in: tab)
        let menuGit = try XCTUnwrap(menu.range(of: "var onGitCLI: (() -> Void)?"))
        let menuHarnesses = try XCTUnwrap(menu.range(of: "var onHarnesses: (() -> Void)?"))
        XCTAssertLessThan(menuGit.lowerBound, menuHarnesses.lowerBound)
        let gitEntry = try XCTUnwrap(menu.range(of: "GitLab / GitHub CLI"))
        let harnessEntry = try XCTUnwrap(menu.range(of: "Arneses CLI"))
        let divider = try XCTUnwrap(menu.range(of: "Divider()"))
        XCTAssertLessThan(gitEntry.lowerBound, harnessEntry.lowerBound)
        XCTAssertLessThan(harnessEntry.lowerBound, divider.lowerBound)

        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### Arneses CLI / CLI harnesses"))
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        for token in [
            "Arneses CLI",
            "CLI harnesses",
            "Claude Code",
            "Codex",
            "Antigravity",
            "claude",
            "codex",
            "agy",
            "SSH",
            "Keychain",
            "harness-<uuid>",
            "opencode.harness.connections.v1",
            "Comprobar / Check",
            "command -v",
            "--version",
            "Conexión de ejemplo / Demo connection",
            "/demo",
            "Read only",
            "Allow workspace edits",
            "host key",
            "SFTP",
            "known_hosts",
            "S5",
            "S8",
            "interactive questions",
            "no harness chat",
            "API assumptions and known limitations"
        ] {
            XCTAssertTrue(section.contains(token), "Falta \(token) en README S4")
        }
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        XCTAssertTrue(tabs.contains("Arneses CLI"))
        XCTAssertTrue(tabs.contains("CLI harnesses"))
        let settings = slice(from: "### Settings", to: "### Modelos locales / Local models", in: readme)
        XCTAssertTrue(settings.contains("Arneses CLI"))
        XCTAssertTrue(settings.contains("CLI harnesses"))
        if let knownStart = readme.range(of: "## Known limitations") {
            let known = String(readme[knownStart.lowerBound...])
            for token in ["Harness connections", "password-only", "SFTP", "known_hosts"] {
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
            "### Sprint 4",
            "F4",
            "ShellQuoteTests",
            "HarnessCommandBuilderTests",
            "CommandOutputFramerTests",
            "HarnessConnectionStoreTests",
            "HarnessConnectionValidationTests",
            "HarnessSourceTests",
            "656",
            "swift test",
            "swiftc -frontend -parse",
            "Parsed",
            "Parsed 22 files, 0 failures",
            "Unverified",
            "uncommitted",
            "### Sprint history",
            "S11 (F11)",
            "S12 (F12)",
            "S13 (F13)",
            "push notifications (APNs)",
            "599",
            "12 modified tracked",
            "37 untracked",
            "RelayEngine",
            "S4 CLI harness connections were not started in S3"
        ] {
            XCTAssertTrue(doc.contains(term), "Falta \(term) en la evaluación")
        }
        XCTAssertTrue(
            doc.contains("commit blocked: identity missing") || doc.contains("committed"),
            "La evaluación debe conservar el resultado del commit de S1"
        )
        XCTAssertFalse(doc.contains("S4 CLI harness connections are not started"))
    }

    // MARK: - 6. SelfCheck and SelfCheckTests mirror

    func testSelfCheckAndTestsMirrorHarnessChecks() throws {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Arneses: comillas, framer y validación\", \"Harnesses: quoting, framer and validation\"))",
            in: selfCheck
        )
        for marker in [
            "ShellQuote.single(",
            "CommandOutputFramer(",
            ".consume(",
            "HarnessConnection.validate(",
            "HarnessDemoFixtures.connection(kind: .claudeCode)",
            "kind: .claudeCode",
            "directory == \"/tmp/project\"",
            "exitCode == 0"
        ] {
            XCTAssertTrue(check.contains(marker), "Falta \(marker) en la comprobación de arneses")
        }
        XCTAssertFalse(check.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        for methodName in [
            "testHarnessBoardCheckIsPresentAndPasses",
            "testGitCLICheckIsPresentAndPasses",
            "testGitCLIConsoleCheckIsPresentAndPasses",
            "testHarnessCheckIsPresentAndPasses"
        ] {
            XCTAssertTrue(tests.contains("func \(methodName)() {"), "Falta \(methodName)")
        }
        let method = block(startingAt: "func testHarnessCheckIsPresentAndPasses() {", in: tests)
        for marker in [
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Arneses: comillas, framer y validación",
            "Harnesses: quoting, framer and validation"
        ] {
            XCTAssertTrue(method.contains(marker), "Falta \(marker) en testHarnessCheckIsPresentAndPasses")
        }
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testHarnessCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)

        let board = source("QuackCode/Models/HarnessBoard.swift")
        for token in ["case claudeCode", "case codex", "case antigravity"] {
            XCTAssertTrue(board.contains(token), "Falta \(token) en HarnessBoard")
        }
    }

    // MARK: - Sprint 12 harness board help topics and close-out docs

    func testHarnessBoardHelpTopicsAndCloseOutDocsSource() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        let topics: [(Int, [String])] = [
            (14, [
                "titleES: \"GitLab y GitHub desde la app\"",
                "titleEN: \"GitLab and GitHub from the app\"",
                "Servidores Git", "Git servers", "/user", "Demo GitHub", "Demo GitLab",
                "--request-changes", "There is no OAuth"
            ]),
            (15, [
                "titleES: \"Claude Code\"", "titleEN: \"Claude Code\"",
                "CLI harnesses", "S8", "S11", "denied automatically"
            ]),
            (16, [
                "titleES: \"Codex\"", "titleEN: \"Codex\"", "codex app-server",
                "S9", "S11", "item/tool/requestUserInput", "approvals are not shown"
            ]),
            (17, [
                "titleES: \"Antigravity\"", "titleEN: \"Antigravity\"", "agy acp",
                "S10", "S11", "ask_question", "no native sessions list"
            ]),
            (18, [
                "titleES: \"Preguntas de los arneses\"", "titleEN: \"Harness questions\"",
                "S8", "S9", "S10", "S11", "completion notifications", "••••"
            ])
        ]
        var previousID: Int?
        var previousRange: Range<String.Index>?
        for (id, tokens) in topics {
            let range = try XCTUnwrap(help.range(of: "id: \(id),"), "Falta topic \(id)")
            if let previousID, let previousRange {
                XCTAssertLessThan(previousID, id)
                XCTAssertLessThan(previousRange.lowerBound, range.lowerBound, "Orden de topics \(previousID) < \(id)")
            }
            previousID = id
            previousRange = range
            let topic = slice(from: "id: \(id),", to: "\n        )", in: help)
            for token in tokens {
                XCTAssertTrue(topic.contains(token), "Falta \(token) en Help topic \(id)")
            }
        }
        let topic19 = slice(from: "id: 19,", to: "\n        )", in: help)
        for token in ["OpenCode como arnés", "OpenCode as a harness", "opencode acp", "opencode run --format json", "opencode serve", "modo servidor"] {
            XCTAssertTrue(topic19.contains(token), "Falta \(token) en Help topic 19")
        }

        let topic11 = slice(from: "id: 11,", to: "\n        )", in: help)
        for token in [
            "También reúne las conversaciones con arneses (Claude Code, Codex y Antigravity), con sus preguntas pendientes en Te necesita.",
            "It also lists harness conversations (Claude Code, Codex and Antigravity), with pending questions under Needs you.",
            "No consulta los demás servidores guardados",
            "It does not query the other saved servers"
        ] {
            XCTAssertTrue(topic11.contains(token), "Falta \(token) en Help topic 11")
        }
        let esNew = try XCTUnwrap(topic11.range(of: "También reúne las conversaciones con arneses"))
        let esCaveat = try XCTUnwrap(topic11.range(of: "No consulta los demás servidores guardados"))
        let enNew = try XCTUnwrap(topic11.range(of: "It also lists harness conversations"))
        let enCaveat = try XCTUnwrap(topic11.range(of: "It does not query the other saved servers"))
        XCTAssertLessThan(esNew.lowerBound, esCaveat.lowerBound)
        XCTAssertLessThan(enNew.lowerBound, enCaveat.lowerBound)

        let docs = source("Docs/harness-and-git-cli.md")
        for token in [
            "S11 touched 32 Swift files", "### Provider endpoints",
            "### Unverified on Linux", "Notification rule", "control_request",
            "control_response", "item/tool/requestUserInput", "elicitation/create",
            "UNUserNotificationCenter",
            "No fabricated iOS output: Xcode/iOS build was not run on Linux."
        ] {
            XCTAssertTrue(docs.contains(token), "Falta \(token) en Docs")
        }
    }

}
