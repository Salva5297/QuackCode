import Foundation
import XCTest

/// Source-level checks for Sprint 7: Antigravity adapter, shared harness chat/detail
/// wiring, demo fixtures, docs, help, SelfCheck and Package.swift.
final class AntigravitySourceTests: XCTestCase {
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
        XCTAssertFalse(text.isEmpty, "\(relativePath) está vacío", file: file, line: line)
        return text
    }

    private func shippedSwiftFiles() -> [URL] {
        let root = repoRoot.appendingPathComponent("QuackCode")
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(url)
        }
        return files.sorted { $0.path < $1.path }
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

    private func assertContains(
        _ tokens: [String],
        in text: String,
        label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for token in tokens {
            XCTAssertTrue(text.contains(token), "Falta \(token) en \(label)", file: file, line: line)
        }
    }

    private func assertAbsent(
        _ tokens: [String],
        in text: String,
        label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for token in tokens {
            XCTAssertFalse(text.contains(token), "\(label) contiene \(token)", file: file, line: line)
        }
    }

    // MARK: - 1. Package and forbidden tokens

    func testPackageSwiftRegistersSprint7Files() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Models/AntigravityHarness.swift\""), "Falta AntigravityHarness.swift en coreSources")
        let claude = try XCTUnwrap(core.range(of: "\"Models/ClaudeHarness.swift\""))
        let codex = try XCTUnwrap(core.range(of: "\"Models/CodexHarness.swift\""))
        let antigravity = try XCTUnwrap(core.range(of: "\"Models/AntigravityHarness.swift\""))
        let connectionSettings = try XCTUnwrap(core.range(of: "\"Models/ConnectionSettings.swift\""))
        let chatModels = try XCTUnwrap(core.range(of: "\"Models/ChatModels.swift\""))
        XCTAssertLessThan(claude.lowerBound, codex.lowerBound)
        XCTAssertLessThan(codex.lowerBound, antigravity.lowerBound)
        XCTAssertLessThan(antigravity.lowerBound, connectionSettings.lowerBound)
        XCTAssertLessThan(chatModels.lowerBound, connectionSettings.lowerBound)

        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in [
            "Chat/HarnessChatPane.swift",
            "Chat/HarnessChatSessionModel.swift",
            "Views/HarnessConnectionDetailSheet.swift",
            "Store/AppModel+Harness.swift"
        ] {
            XCTAssertTrue(exclude.contains("\"\(file)\""), "Falta \(file) en exclude")
        }
        XCTAssertFalse(exclude.contains("\"Models/AntigravityHarness.swift\""))

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        XCTAssertFalse(linuxGate.contains("AntigravityHarness.swift"), "La lista Linux no debe mencionar AntigravityHarness.swift")
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let shipped = shippedSwiftFiles()
        XCTAssertGreaterThan(shipped.count, 50, "La lista de Swift enviados no puede estar vacía")
        for url in shipped {
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertEqual(
                matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: text),
                0,
                "\(url.lastPathComponent) contiene static let ... = false"
            )
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(url.path) contiene \(token)")
            }
        }

        let codexSource = source("QuackCode/Models/AntigravityHarness.swift")
        assertAbsent([
            "--dangerously-skip-permissions", "--sandbox", "--continue", "--conversation",
            "--project", "--input-format", "--trust", "--full-auto", "--approve-for-me",
            "--danger-full-access", "--yolo", "AskUserQuestion", "SESSION_PATH", "readSession"
        ], in: codexSource, label: "AntigravityHarness.swift")

        for file in [
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift"
        ] {
            let text = source(file)
            assertAbsent([
                "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
                "scheduleLocalRelays", "Relay", "harness.question",
                "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
                "pendingQuestions", "Keychain", "print(", "NSLog(",
                "os_log(", "debugPrint("
            ], in: text, label: file)
        }
    }

    // MARK: - 2. Pure AntigravityHarness patterns

    func testAntigravityHarnessPurePatterns() {
        let codex = source("QuackCode/Models/AntigravityHarness.swift")
        assertContains([
            "# qc:antigravity-config",
            "# qc:antigravity-run",
            "CONFIG_PRESENT",
            ".agents/hooks.json",
            "~/.gemini/config/hooks.json",
            "mcp_config.json",
            "~/.gemini/config/mcp_config.json",
            ".agents/skills",
            "~/.gemini/config/skills",
            "~/.agents/skills",
            "AGENTS.md",
            "-p ",
            "--mode",
            "--output-format stream-json",
            "--model",
            "plan",
            "accept-edits",
            "AntigravityCapabilities",
            "supportsConfigInventory",
            "static let capabilities",
            "limitationES",
            "limitationEN",
            "headlessQuestionNoticeES",
            "headlessQuestionNoticeEN",
            "enum AntigravityPromptError",
            "case promptStartsWithDash",
            "static func validatePrompt(",
            "static func check(connection: HarnessConnection, nonce: String) -> String",
            "static func run(prompt: String, connection: HarnessConnection, nonce: String) -> Result<String, AntigravityPromptError>",
            "static func config(directory: String, nonce: String) -> String",
            "struct AntigravityStreamDecoder",
            "mutating func consume(_ data: Data) -> [HarnessStreamEvent]",
            "mutating func finish(exitCode: Int?, cancelled: Bool = false) -> [HarnessStreamEvent]",
            "static func parseRecords(output: String, nonce: String) -> AntigravityConfigBundle",
            "static func parseHooks(",
            "static func parseMCP(",
            "static func parseSkill(",
            "static func inventory(output: String, nonce: String) -> [HarnessConfigItem]",
            "hasPrefix(\"-\")"
        ], in: codex, label: "AntigravityHarness.swift")

        let runBlock = block(
            startingAt: "static func run(prompt: String, connection: HarnessConnection, nonce: String) -> Result<String, AntigravityPromptError> {",
            in: codex
        )
        assertContains([
            "validatePrompt(prompt)",
            "return .failure(error)"
        ], in: runBlock, label: "AntigravityHarnessCommandBuilder.run")
        XCTAssertFalse(runBlock.contains("resumeSessionID"))
        if let validation = runBlock.range(of: "validatePrompt(prompt)"),
           let directory = runBlock.range(of: "ShellQuote.single(connection.directory)")
        {
            XCTAssertLessThan(validation.lowerBound, directory.lowerBound)
        } else {
            XCTFail("run must validate the prompt before building the script")
        }
        XCTAssertFalse(codex.contains("\" -- \""), "No standalone -- argument literal may be built")

        XCTAssertFalse(codex.contains("sessions("), "AntigravityHarness must not define session listing")
        XCTAssertFalse(codex.contains("readSession"), "AntigravityHarness must not define session reads")
        XCTAssertFalse(codex.contains("SESSION_PATH"), "AntigravityHarness must not define session paths")
        XCTAssertFalse(codex.contains("resume"), "AntigravityHarness comments/code must not contain lowercase resume")

        let codexHarness = source("QuackCode/Models/CodexHarness.swift")
        assertContains([
            "case antigravity(AntigravityStreamDecoder)",
            "case claude(ClaudeStreamDecoder)",
            "case codex(CodexStreamDecoder)",
            "enum HarnessStreamDecoderBox"
        ], in: codexHarness, label: "CodexHarness decoder box")
    }

    // MARK: - 3. Session model

    func testSessionModelSupportsAntigravityAndPreservesClaudeCodex() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        let declaration = "@MainActor\nfinal class HarnessChatSessionModel: ObservableObject {"
        XCTAssertTrue(session.contains(declaration), "Falta la declaración exacta de HarnessChatSessionModel")
        let classBlock = block(startingAt: declaration, in: session)
        assertContains([
            "ObservableObject",
            "private(set) var engine: HarnessChatEngine",
            "@Published private(set) var conversation",
            "@Published private(set) var connection: HarnessConnection?",
            "@Published var draft = \"\"",
            "@Published private(set) var isRunning",
            "@Published private(set) var streamingText",
            "@Published private(set) var failure: HarnessChatFailure?",
            "conversation: HarnessConversation,",
            "connection: HarnessConnection?,",
            "transportProvider:",
            "passwordProvider:",
            "onChange:",
            "self.failure = connection == nil ? .missingConnection : nil",
            "func updateConnection(_ connection: HarnessConnection?)",
            "func send()",
            "func stop()",
            "ComposerTextEditing.canSend(draft)",
            "guard let connection else",
            "connection.kind == .claudeCode",
            "connection.kind == .codex",
            "connection.kind == .antigravity",
            ".missingConnection",
            ".unsupportedKind",
            ".missingPassword",
            ".invalidPrompt",
            "connection.isDemo ? \"\" : password",
            "let prompt = draft",
            "engine.beginTurn(prompt: prompt, now: Date())",
            "draft = \"\"",
            "onChange?(engine.conversation)",
            "CommandOutputFramer.makeNonce()",
            "ClaudeHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "CodexHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "AntigravityHarnessCommandBuilder.run(prompt: prompt, connection: connection, nonce: nonce)",
            "HarnessCommandRequest(",
            "profile: connection.sshProfile",
            "timeout: nil",
            "streaming: true",
            "let transport = transportProvider(connection)",
            "transport.run(request: request)",
            "ClaudeStreamDecoder()",
            "CodexStreamDecoder()",
            "AntigravityStreamDecoder()",
            "HarnessStreamDecoderBox",
            "decoder.consume(",
            "decoder.finish(exitCode:",
            "engine.apply(",
            "engine.finish(",
            "engine.fail(",
            "engine.cancel(",
            "streamTask?.cancel()",
            "turnToken",
            ".missingSentinel"
        ], in: classBlock, label: "HarnessChatSessionModel")
        let stop = block(startingAt: "func stop() {", in: classBlock)
        assertContains(["streamTask?.cancel()", "engine.cancel(now: Date())"], in: stop, label: "HarnessChatSessionModel.stop")
        XCTAssertFalse(session.contains("guard connection.kind == .claudeCode else"))

        let send = block(startingAt: "func send() {", in: classBlock)
        if let claudeRun = send.range(of: "ClaudeHarnessCommandBuilder.run"),
           let codexRun = send.range(of: "CodexHarnessCommandBuilder.run"),
           let antigravityRun = send.range(of: "AntigravityHarnessCommandBuilder.run"),
           let invalid = send.range(of: ".invalidPrompt"),
           let begin = send.range(of: "engine.beginTurn(prompt: prompt, now: Date())")
        {
            XCTAssertLessThan(claudeRun.lowerBound, begin.lowerBound)
            XCTAssertLessThan(codexRun.lowerBound, begin.lowerBound)
            XCTAssertLessThan(antigravityRun.lowerBound, begin.lowerBound)
            XCTAssertLessThan(invalid.lowerBound, begin.lowerBound)
        } else {
            XCTFail("send() must build and validate all scripts before engine.beginTurn")
        }
        XCTAssertFalse(session.contains("AntigravityHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID"))
    }

    // MARK: - 4. Pane and detail

    func testPaneAndDetailSupportAntigravity() {
        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        assertContains([
            "struct HarnessChatPane: View",
            "@EnvironmentObject private var app: AppModel",
            "@ObservedObject var chat: HarnessChatSessionModel",
            "chat.conversation.displayTitle",
            "chat.connection?.kind.displayName",
            "app.t(\"Arnés\", \"Harness\")",
            "app.t(\"Conexión no disponible\", \"Connection unavailable\")",
            "\" · \"",
            "OCStatusDot",
            "chat.isRunning",
            "chat.stop()",
            "harness.chat.stop",
            "app.t(\"parar\", \"stop\")",
            "OCTheme.tapTarget",
            "harness.chat.transcript",
            "ChatAnswerBlock(text: message.text, isFinished: true)",
            "ChatAnswerBlock(text: chat.streamingText, isFinished: false)",
            "case .tool",
            "case .notice",
            "ProgressView()",
            "app.t(\"Trabajando…\", \"Working…\")",
            ".textSelection(.enabled)",
            "message.usage",
            "usage.summary",
            "app.t(\"Nueva conversación\", \"New conversation\")",
            "app.t(\"Escribe abajo lo que quieres hacer. Claude Code trabaja en tu ordenador y aquí ves la respuesta mientras llega.\", \"Write below what you want done. Claude Code works on your computer and here you see the answer as it arrives.\")",
            "app.t(\"Ejemplos: revisa un fichero, explica un fallo o propone un cambio pequeño.\", \"Examples: review a file, explain a failure or propose a small change.\")",
            "app.t(\"Escribe abajo lo que quieres hacer. Codex trabaja en tu ordenador y aquí ves la respuesta mientras llega.\", \"Write below what you want done. Codex works on your computer and here you see the answer as it arrives.\")",
            "app.t(\"Ejemplos: revisa un repositorio, explica un fallo o propone un cambio pequeño.\", \"Examples: review a repository, explain a failure or propose a small change.\")",
            "app.t(\"Escribe abajo lo que quieres hacer. Antigravity trabaja en tu ordenador y aquí ves la respuesta mientras llega.\", \"Write below what you want done. Antigravity works on your computer and here you see the answer as it arrives.\")",
            "app.t(\"Ejemplos: revisa un proyecto, explica un fallo o propone un cambio pequeño.\", \"Examples: review a project, explain a failure or propose a small change.\")",
            "chat.connection?.kind == .codex",
            "chat.connection?.kind == .antigravity",
            "app.t(\"Return añade una línea nueva; la flecha de enviar manda el mensaje.\", \"Return adds a new line; the send arrow sends the message.\")",
            "chat.failure",
            "chat.failure == .cancelled",
            "app.t(\"detenido\", \"stopped\")",
            "failure.errorDescription",
            "OCTheme.amber",
            "harness.chat.error",
            "TextField(",
            "$chat.draft",
            ".submitLabel(.return)",
            ".accessibilityIdentifier(\"harness.chat\")",
            "ComposerTextEditing.canSend(chat.draft) && !chat.isRunning && chat.connection != nil",
            "chat.send()",
            "harness.chat.send",
            ".disabled(!canSend)",
            "\"arrow.up\""
        ], in: pane, label: "HarnessChatPane")
        let composer = block(startingAt: "private var composer: some View {", in: pane)
        XCTAssertFalse(composer.contains(".onSubmit"))
        assertAbsent([
            ".submitLabel(.send)", "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "TurnNotifier", "UNUserNotificationCenter", "AskUserQuestion",
            "HarnessQuestionCard", "HarnessQuestionBatch", "pendingQuestions",
            "harness.question", "Keychain", "Relay",
            "print(", "NSLog(", "os_log(", "debugPrint("
        ], in: pane, label: "HarnessChatPane")

        let detail = source("QuackCode/Views/HarnessConnectionDetailSheet.swift")
        assertContains([
            "struct HarnessConnectionDetailSheet: View",
            "@EnvironmentObject private var model: AppModel",
            "@Environment(\\.dismiss) private var dismiss",
            "let connectionID: UUID",
            "var onOpenConversation: (() -> Void)? = nil",
            "@State private var loadingConfig = false",
            "@State private var loadingSessions = false",
            "@State private var openingSessionID: String?",
            "openingSessionID = summary.id",
            "openingSessionID == summary.id",
            "NavigationStack",
            ".presentationBackground(OCTheme.canvas)",
            "harness.connection.detail",
            "harness.connection.newChat",
            "harness.sessions",
            "harness.connection.config",
            "harness.connection.config.refresh",
            "harness.connection.sessions.refresh",
            "model.t(\"Conexión\", \"Connection\")",
            "model.t(\"La conexión ya no está guardada.\", \"The connection is no longer saved.\")",
            "model.t(\"Nueva conversación\", \"New conversation\")",
            "OCPrimaryButtonStyle()",
            "model.newHarnessConversation(connectionID: connectionID)",
            "dismiss()",
            "onOpenConversation?()",
            "connection.kind == .claudeCode",
            "connection.kind == .codex",
            "connection.kind == .antigravity",
            "private func isSupported(_ connection: HarnessConnection) -> Bool {",
            "private func hasNativeSessions(_ connection: HarnessConnection) -> Bool {",
            "if !isSupported(connection)",
            ".disabled(!isSupported(connection))",
            "model.t(\"Las conversaciones con arneses están disponibles primero para Claude Code.\", \"Harness conversations are available for Claude Code first.\")",
            "model.t(\"Codex ya está disponible.\", \"Codex is available too.\")",
            "model.t(AntigravityHarness.limitationES, AntigravityHarness.limitationEN)",
            "model.t(\"Configuración descubierta\", \"Discovered configuration\")",
            "model.t(\"Sin configuración descubierta.\", \"No configuration discovered.\")",
            "model.t(\"Sesiones nativas\", \"Native sessions\")",
            "model.t(\"No hay sesiones nativas de Claude Code.\", \"No Claude Code native sessions.\")",
            "model.t(\"No hay sesiones nativas de Codex.\", \"No Codex native sessions.\")",
            "Instrucciones", "Instructions", "Ajustes", "Settings",
            "Hooks", "MCP", "Agentes", "Agents",
            "model.harnessConfigItems[",
            "model.harnessNativeSessions[",
            "model.harnessDetailErrors[",
            "ForEach(",
            "model.refreshHarnessConfig(connectionID:",
            "model.refreshHarnessSessions(connectionID:",
            "model.openNativeHarnessSession(connectionID: connectionID, summary:",
            "ProgressView()",
            "\"arrow.clockwise\"",
            "OCTheme.tapTarget",
            ".accessibilityElement(children: .combine)",
            ".accessibilityLabel(",
            "ForEach",
            "Task"
        ], in: detail, label: "HarnessConnectionDetailSheet")
        let supported = block(startingAt: "private func isSupported(_ connection: HarnessConnection) -> Bool {", in: detail)
        assertContains(["connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity"], in: supported, label: "isSupported")
        let native = block(startingAt: "private func hasNativeSessions(_ connection: HarnessConnection) -> Bool {", in: detail)
        assertContains(["connection.kind == .claudeCode || connection.kind == .codex"], in: native, label: "hasNativeSessions")
        XCTAssertFalse(native.contains(".antigravity"))
        let content = block(startingAt: "private func content(_ connection: HarnessConnection) -> some View {", in: detail)
        assertContains([
            "if connection.kind == .antigravity",
            "AntigravityHarness.limitationES, AntigravityHarness.limitationEN",
            "if isSupported(connection)",
            "configSection(connection)",
            "if hasNativeSessions(connection)",
            "sessionsSection(connection)"
        ], in: content, label: "detail content")
        let load = block(startingAt: "private func loadIfNeeded() async {", in: detail)
        assertContains([
            "connection.kind == .claudeCode",
            "connection.kind == .codex",
            "connection.kind == .antigravity",
            "if hasNativeSessions(connection)",
            "model.refreshHarnessSessions(connectionID:"
        ], in: load, label: "loadIfNeeded")
        assertAbsent([
            "No hay sesiones nativas de Antigravity",
            "No Antigravity native sessions",
            "loadingSessionID",
            ".disabled(connection.kind !=",
            ".alert", "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "AskUserQuestion",
            "HarnessQuestionCard", "HarnessQuestionBatch", "pendingQuestions", "harness.question"
        ], in: detail, label: "HarnessConnectionDetailSheet")
    }

    // MARK: - 5. AppModel+Harness

    func testAppModelHarnessSupportsAntigravity() {
        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        assertContains([
            "func newHarnessConversation(connectionID: UUID)",
            "HarnessConversationStore.upsert(",
            "HarnessConversationStore.save(harnessConversations)",
            "func openHarnessConversation(conversationID: UUID)",
            "$0.tab.harnessConversationID == conversationID",
            "selectTab(existing.id)",
            "activeSection = .work",
            "addsTab(TabItem(tab: .harness(",
            "func updateHarnessConversation(_ conversation: HarnessConversation)",
            "HarnessChatSessionModel(",
            "transportProvider:",
            "passwordProvider:",
            "onChange:",
            "harnessChatModel(for conversationID: UUID)",
            "runHarnessScript(for connection:",
            "harnessPassword(for: connection)",
            "connection.isDemo ? \"\" : password",
            "let transport = harnessTransport(for: connection)",
            "transport.run(request: request)",
            "refreshHarnessConfig(connectionID: UUID)",
            "ClaudeHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)",
            "ClaudeConfigParser.inventory(output: output, nonce: nonce)",
            "CodexHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)",
            "CodexConfigParser.inventory(output: output, nonce: nonce)",
            "AntigravityHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)",
            "AntigravityConfigParser.inventory(output: output, nonce: nonce)",
            "AntigravityHarnessCommandBuilder.configTimeout",
            "connection.kind == .codex",
            "connection.kind == .antigravity",
            "harnessConfigItems[connectionID] =",
            "refreshHarnessSessions(connectionID: UUID)",
            "ClaudeHarnessCommandBuilder.sessions(nonce: nonce)",
            "ClaudeSessionParser.parseSummaries(output: output, nonce: nonce)",
            "ClaudeSessionParser.filter(",
            "CodexHarnessCommandBuilder.sessions(nonce: nonce)",
            "CodexSessionParser.parseSummaries(output: output, nonce: nonce)",
            "CodexSessionParser.filter(",
            "harnessNativeSessions[connectionID] =",
            "readHarnessSession(connectionID: UUID, path: String)",
            "ClaudeHarnessCommandBuilder.readSession(path: path, nonce: nonce)",
            "ClaudeSessionParser.parseTranscript(content: output)",
            "CodexHarnessCommandBuilder.readSession(path: path, nonce: nonce)",
            "CodexSessionParser.parseTranscript(content: output)",
            ".commandFailed(",
            "openNativeHarnessSession(connectionID: UUID, summary: HarnessSessionSummary)",
            "nativeSessionID == summary.id",
            "El historial de la sesión está truncado.",
            "The session history is truncated.",
            "connection.kind == .claudeCode",
            "kind: connection.kind"
        ], in: harness, label: "AppModel+Harness")
        XCTAssertGreaterThanOrEqual(occurrences(of: "kind: connection.kind", in: harness), 2)
        XCTAssertFalse(harness.contains("guard connection.kind == .claudeCode else"))
        XCTAssertFalse(harness.contains("connection.kind == .claudeCode else"))

        let newConversation = block(startingAt: "func newHarnessConversation(connectionID: UUID)", in: harness)
        assertContains([
            "connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity"
        ], in: newConversation, label: "newHarnessConversation guard")

        let refreshConfig = block(startingAt: "func refreshHarnessConfig(connectionID: UUID) async -> [HarnessConfigItem] {", in: harness)
        assertContains([
            "connection.kind == .claudeCode || connection.kind == .codex || connection.kind == .antigravity",
            "AntigravityHarnessCommandBuilder.config(directory: connection.directory, nonce: nonce)",
            "AntigravityConfigParser.inventory(output: output, nonce: nonce)"
        ], in: refreshConfig, label: "refreshHarnessConfig")

        for (marker, label) in [
            ("func refreshHarnessSessions(connectionID: UUID) async -> [HarnessSessionSummary] {", "refreshHarnessSessions"),
            ("func readHarnessSession(connectionID: UUID, path: String) async -> HarnessTranscript? {", "readHarnessSession"),
            ("func openNativeHarnessSession(connectionID: UUID, summary: HarnessSessionSummary) async -> UUID? {", "openNativeHarnessSession")
        ] {
            let functionBlock = block(startingAt: marker, in: harness)
            assertContains(["connection.kind == .claudeCode || connection.kind == .codex"], in: functionBlock, label: label)
            XCTAssertFalse(functionBlock.contains(".antigravity"), "\(label) must stay Claude/Codex-only")
        }

        let remove = block(startingAt: "func removeHarnessConnection(id: UUID) {", in: harness)
        assertContains([
            "Keychain.delete(account: connection.keychainAccount)",
            "HarnessConnectionStore.remove(id: id, from: harnessConnections)",
            "HarnessConnectionStore.save(harnessConnections)",
            "harnessCheckResults.removeValue(forKey: id)",
            "harnessErrors.removeValue(forKey: id)",
            "for conversationID in removedConversationIDs",
            "harnessChats[conversationID]?.stop()",
            "harnessChats.removeValue(forKey: conversationID)",
            "HarnessConversationStore.removeAll(connectionID: id, from: harnessConversations)",
            "HarnessConversationStore.save(harnessConversations)",
            "harnessConfigItems.removeValue(forKey: id)",
            "harnessNativeSessions.removeValue(forKey: id)",
            "harnessDetailErrors.removeValue(forKey: id)",
            "persist()"
        ], in: remove, label: "AppModel+Harness.removeHarnessConnection")
    }

    // MARK: - 6. Shared chat models and demo

    func testSharedChatModelsNoticeAndFailuresAndDemo() {
        let models = source("QuackCode/Models/HarnessChatModels.swift")
        assertContains([
            "case notice(String)",
            "case emptyOutput",
            "case malformed",
            "\"emptyOutput\"",
            "\"malformed\"",
            "\"El arnés no devolvió salida.\"",
            "\"The harness returned no output.\"",
            "\"La salida del arnés no se pudo leer.\"",
            "\"The harness output could not be parsed.\"",
            "case .notice(let text)",
            "kind: .notice(text)",
            "\"empty-output\"",
            "\"malformed\"",
            "case invalidPrompt",
            "\"invalidPrompt\"",
            "\"El mensaje no puede empezar por «-».\"",
            "\"The message cannot start with “-”.\"",
            "\"El arnés falló: \\(reason)\"",
            "\"The harness failed: \\(reason)\"",
            "\"El arnés terminó con código \\(code).\"",
            "\"The harness exited with code \\(code).\"",
            "\"Claude Code devolvió un error",
            "\"Claude Code returned an error",
            "struct HarnessChatEngine",
            "private static func failure(forReason reason: String)"
        ], in: models, label: "HarnessChatModels.swift")

        let demo = source("QuackCode/Support/HarnessDemoFixtures.swift")
        assertContains([
            "antigravityConversationID",
            "antigravityTextFallback",
            "antigravityConfigOutput(",
            "antigravityRunLines()",
            "# qc:antigravity-config",
            "# qc:antigravity-run",
            "# qc:antigravity-text-fallback",
            "if kind == .antigravity",
            "if kind == .codex",
            "if kind == .claudeCode",
            "let firstLine = request.script",
            "switch firstLine",
            "maxSplits: 1"
        ], in: demo, label: "HarnessDemoFixtures.swift")
        assertAbsent([
            "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
            "scheduleLocalRelays", "AskUserQuestion", "HarnessQuestionCard",
            "HarnessQuestionBatch", "pendingQuestions", "harness.question",
            "print(", "NSLog(", "os_log(", "debugPrint("
        ], in: demo, label: "HarnessDemoFixtures.swift")
    }

    // MARK: - 7. Help, README, Docs, SelfCheck mirror

    func testReadmeHelpDocsSelfCheckAndTestsMirror() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        assertContains([
            "id: 17,",
            "symbol: \"sparkles\"",
            "titleES: \"Antigravity\"",
            "titleEN: \"Antigravity\""
        ], in: help, label: "HelpSheet")
        let topic = slice(from: "id: 17,", to: "\n        )", in: help)
        assertContains([
            "Arneses CLI", "CLI harnesses", "agy -p", "--output-format stream-json",
            "--mode plan", "accept-edits", "--model", "ask_question", "headless",
            "hooks", "MCP", "skills", "AGENTS.md", "sesiones nativas", "native sessions",
            "S10", "S11", "/demo", "SSH", "preguntas", "questions",
            "notificaciones", "completion notifications"
        ], in: topic, label: "Help topic 17")
        let id14 = try XCTUnwrap(help.range(of: "id: 14,"))
        let id15 = try XCTUnwrap(help.range(of: "id: 15,"))
        let id16 = try XCTUnwrap(help.range(of: "id: 16,"))
        let id17 = try XCTUnwrap(help.range(of: "id: 17,"))
        XCTAssertLessThan(id14.lowerBound, id15.lowerBound)
        XCTAssertLessThan(id15.lowerBound, id16.lowerBound)
        XCTAssertLessThan(id16.lowerBound, id17.lowerBound)
        XCTAssertTrue(help.contains("titleES: \"Claude Code\""))
        XCTAssertTrue(help.contains("titleES: \"Codex\""))

        let readme = source("README.md")
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        assertContains([
            "Arneses CLI", "CLI harnesses", "Claude Code", "Codex", "Antigravity",
            "S5", "S8", "interactive questions", "no harness chat",
            "no interactive questions", "API assumptions and known limitations",
            "#### Claude Code (S5)", "#### Codex (S6)", "#### Antigravity (S7)",
            "end-of-options", "no live binary", "no completion notifications",
            "S9", "S11", "never", "auth.json", "--continue",
            "S6 adds", "Codex adapter", "S7 adds", "Antigravity adapter",
            "agy -p", "--output-format stream-json", "--mode plan", "accept-edits",
            "--model", "text fallback", "ask_question", "headless",
            ".agents/hooks.json", "~/.gemini/config/hooks.json", "mcp_config.json",
            "~/.gemini/config/mcp_config.json", ".agents/skills",
            "~/.gemini/config/skills", "~/.agents/skills", "AGENTS.md",
            "instructions file present", "URL host only", "no native sessions",
            "no native session list", "no app-server", "S10", "ACP", "/demo", "SSH",
            "no resume", "--sandbox", "--mode auto"
        ], in: section, label: "README harness section")
        XCTAssertFalse(section.contains("S6/S7 add"))
        XCTAssertFalse(section.contains("S7 will add"))
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        XCTAssertTrue(tabs.contains("Arneses CLI"))
        XCTAssertTrue(tabs.contains("CLI harnesses"))
        XCTAssertTrue(tabs.contains("Antigravity"))
        let settings = slice(from: "### Settings", to: "### Modelos locales / Local models", in: readme)
        XCTAssertTrue(settings.contains("Arneses CLI"))
        XCTAssertTrue(settings.contains("CLI harnesses"))
        XCTAssertTrue(settings.contains("Antigravity"))
        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        assertContains([
            "Harness connections", "password-only", "SFTP", "known_hosts",
            "S5", "S6/S7", "S8", "S9", "S10", "S11", "Claude Code", "Codex", "Antigravity"
        ], in: known, label: "README Known limitations")

        let doc = source("Docs/harness-and-git-cli.md")
        assertContains([
            "### Sprint 1", "### Sprint 2", "### Sprint 3", "### Sprint 4",
            "S4 CLI harness connections were not started in S3",
            "Parsed 22 files, 0 failures", "12 modified tracked", "37 untracked",
            "### Sprint 5", "F5",
            "ClaudeHarnessConfigTests.swift", "ClaudeTranscriptTests.swift",
            "ClaudeStreamDecoderTests.swift", "ClaudeHarnessCommandTests.swift",
            "HarnessChatModelTests.swift", "HarnessDemoTests.swift",
            "HarnessChatSourceTests.swift", "SelfCheckTests", "TabTests",
            "682", "724", "Parsed 28 files, 0 failures",
            "14 modified tracked", "49 untracked", "no S6 work included",
            "end-of-options", "no live binary",
            "### Sprint 6", "F6",
            "CodexHarnessConfigTests.swift", "CodexRolloutTests.swift",
            "CodexStreamDecoderTests.swift", "CodexHarnessCommandTests.swift",
            "CodexSourceTests.swift", "757", "55 untracked",
            "Parsed 18 files, 0 failures", "head -c 524289", "ls -t",
            "no S7 work included",
            "Unverified", "uncommitted", "### Sprint history",
            "S6", "S7", "S8", "S11", "S12", "S13",
            "### Sprint 7", "F7",
            "AntigravityHarnessConfigTests.swift", "AntigravityHarnessCommandTests.swift",
            "AntigravityStreamDecoderTests.swift", "AntigravitySourceTests.swift",
            "786", "Parsed 19 files, 0 failures", "60 untracked",
            "no S8 work included", "agy -p", "--output-format stream-json",
            "--input-format stream-json", "init", "step_update", "result",
            "ask_question", "session storage", "rules path", "S10", "S11"
        ], in: doc, label: "Docs/harness-and-git-cli.md")
        XCTAssertFalse(doc.contains("S4 CLI harness connections are not started"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Antigravity: configuración, stream y comando\", \"Antigravity: config, stream and command\"))",
            in: selfCheck
        )
        assertContains([
            "AntigravityConfigParser.parseHooks(",
            "AntigravityConfigParser.parseMCP(",
            "AntigravityStreamDecoder()",
            ".consume(",
            "AntigravityHarnessCommandBuilder.run(",
            "HarnessDemoFixtures.connection(kind: .antigravity)",
            "-p 'hola' --mode plan --output-format stream-json",
            "validatePrompt",
            "promptStartsWithDash"
        ], in: check, label: "SelfCheck Antigravity block")
        XCTAssertFalse(check.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testAntigravityHarnessCheckIsPresentAndPasses() {", in: tests)
        assertContains([
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Antigravity: configuración, stream y comando",
            "Antigravity: config, stream and command"
        ], in: method, label: "SelfCheckTests Antigravity method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testAntigravityHarnessCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
        for existing in [
            "func testEveryInternalCheckPasses() {",
            "func testGitCheckIsPresentAndPasses() {",
            "func testGitCLICheckIsPresentAndPasses() {",
            "func testGitCLIConsoleCheckIsPresentAndPasses() {",
            "func testHarnessCheckIsPresentAndPasses() {",
            "func testClaudeHarnessCheckIsPresentAndPasses() {",
            "func testCodexHarnessCheckIsPresentAndPasses() {"
        ] {
            XCTAssertTrue(tests.contains(existing), "Missing existing SelfCheckTests method \(existing)")
        }
    }

    // MARK: - 8. Sprint 10 ACP source and docs mirror

    private let pureACPForbidden = [
        "--dangerously-skip-permissions", "--sandbox", "--continue",
        "--conversation", "--project", "--input-format", "--trust",
        "--full-auto", "--approve-for-me", "--danger-full-access", "--yolo",
        "--allow-dangerously-skip-permissions", "--allowedTools",
        "--permission-prompt-tool", "--listen", "ws://", "unix://",
        "auth.json", "AskUserQuestion", "SESSION_PATH", "readSession",
        "print(", "NSLog(", "os_log(", "debugPrint(", "Keychain", "Relay",
        "TurnNotifier", "UNUserNotificationCenter", "UserDefaults",
        "FileManager", "Process(", "URLSession"
    ]

    private let demoS8Forbidden = [
        "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
        "pendingQuestions", "harness.question", "TurnNotifier",
        "UNUserNotificationCenter", "announceTurnEnd", "scheduleLocalRelays",
        "print(", "NSLog(", "os_log(", "debugPrint("
    ]

    private let sessionForbidden = [
        "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
        "scheduleLocalRelays", "Relay", "harness.question",
        "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
        "pendingQuestions", "Keychain", "print(", "NSLog(",
        "os_log(", "debugPrint("
    ]

    private let cardForbidden = [
        "Color(", "Color(hex:", ".shadow(",
        "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
        "print(", "NSLog(", "os_log(", "debugPrint(",
        "Keychain", "Relay", "TurnNotifier", "UNUserNotificationCenter"
    ]

    func testSprint10ACPPureSourceScopeAndForbiddenTokens() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        let antigravity = try XCTUnwrap(core.range(of: "\"Models/AntigravityHarness.swift\""))
        let acp = try XCTUnwrap(core.range(of: "\"Models/ACPClient.swift\""))
        let connectionSettings = try XCTUnwrap(core.range(of: "\"Models/ConnectionSettings.swift\""))
        XCTAssertLessThan(antigravity.lowerBound, acp.lowerBound)
        XCTAssertLessThan(acp.lowerBound, connectionSettings.lowerBound)
        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertFalse(exclude.contains("\"Models/ACPClient.swift\""))
        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        XCTAssertFalse(linuxGate.contains("ACPClient.swift"), "La lista Linux no debe mencionar ACPClient.swift")
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let acpSource = source("QuackCode/Models/ACPClient.swift")
        let antigravitySource = source("QuackCode/Models/AntigravityHarness.swift")
        for (path, text) in [
            ("QuackCode/Models/ACPClient.swift", acpSource),
            ("QuackCode/Models/AntigravityHarness.swift", antigravitySource)
        ] {
            assertAbsent(pureACPForbidden, in: text, label: path)
            XCTAssertEqual(
                matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: text),
                0,
                "\(path) contiene static let ... = false"
            )
        }

        assertContains([
            "ACPCodec", "ACPLineFramer", "ACPClientDriver", "ACPStartupFallback",
            "ACPQuestionCodec", "parseElicitation", "encodeResponse", "encodeDecline",
            "encodeCancel", "numericError", "initialize", "session/new",
            "session/load", "session/set_mode", "session/prompt", "session/cancel",
            "session/update", "session/request_permission", "elicitation/create",
            "elicitation/complete", "protocolVersion", "clientCapabilities",
            "elicitation", "form", "-32601", "-32602", "\"reject_once\"",
            "\"reject_always\"", "\"accept\"", "\"decline\"", "\"cancel\"",
            "\"end_turn\"", "\"cancelled\"", "\"refusal\""
        ], in: acpSource, label: "ACPClient.swift")

        assertContains([
            "# qc:antigravity-acp", "acp; printf", "__QC_DONE_",
            "supportsQuestions: true", "supportsMultiSelectQuestions: true",
            "Las conversaciones usan `agy acp`", "formularios ACP",
            "aprobaciones de herramientas se rechazan automáticamente",
            "Conversations use `agy acp`", "ACP forms",
            "Tool approvals are rejected automatically",
            "headlessQuestionNoticeES", "headlessQuestionNoticeEN"
        ], in: antigravitySource, label: "AntigravityHarness.swift")
        XCTAssertFalse(antigravitySource.contains("resume"), "AntigravityHarness.swift must not contain lowercase resume")

        let configTests = source("Tests/QuackCodeCoreTests/AntigravityHarnessConfigTests.swift")
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: true",
            "XCTAssertTrue(kindCapabilities.supportsQuestions)",
            "XCTAssertTrue(kindCapabilities.supportsMultiSelectQuestions)",
            "Las conversaciones usan `agy acp`",
            "Conversations use `agy acp`"
        ], in: configTests, label: "AntigravityHarnessConfigTests.swift")

        let validationTests = source("Tests/QuackCodeCoreTests/HarnessConnectionValidationTests.swift")
        assertContains([
            "XCTAssertTrue(antigravity.supportsQuestions)",
            "XCTAssertTrue(antigravity.supportsMultiSelectQuestions)"
        ], in: validationTests, label: "HarnessConnectionValidationTests.swift")

        let codexQuestionSource = source("Tests/QuackCodeCoreTests/CodexQuestionSourceTests.swift")
        let antigravityCapabilities = slice(
            from: "let antigravityCapabilities = slice(",
            to: "label: \"HarnessConnection.antigravity\"",
            in: codexQuestionSource
        )
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: true"
        ], in: antigravityCapabilities, label: "CodexQuestionSourceTests antigravity capabilities")
        assertContains([
            "XCTAssertTrue(antigravity.supportsQuestions)",
            "XCTAssertTrue(antigravity.supportsMultiSelectQuestions)"
        ], in: codexQuestionSource, label: "CodexQuestionSourceTests validation tokens")

        let scope = source("Tests/QuackCodeCoreTests/GitCLISourceTests.swift")
        let scopeArray = slice(from: "let expectedUntracked = [", to: "].sorted()", in: scope)
        for path in [
            "QuackCode/Models/ACPClient.swift",
            "Tests/QuackCodeCoreTests/ACPClientTests.swift",
            "Tests/QuackCodeCoreTests/ACPQuestionCodecTests.swift",
            "Tests/QuackCodeCoreTests/AntigravityACPDriverTests.swift"
        ] {
            XCTAssertTrue(scopeArray.contains("\"\(path)\""), "Falta \(path) en GitCLISourceTests")
        }
        let untrackedLines = scopeArray.split(separator: "\n").filter {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("\"")
        }
        XCTAssertEqual(untrackedLines.count, 81)

        let demo = source("QuackCode/Support/HarnessDemoFixtures.swift")
        assertAbsent(demoS8Forbidden, in: demo, label: "HarnessDemoFixtures.swift")
        XCTAssertEqual(
            matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: demo),
            0
        )
        XCTAssertFalse(demo.contains("abc-123"))
        assertContains([
            "# qc:antigravity-acp", "# qc:antigravity-acp-auth-required",
            "# qc:antigravity-acp-unavailable", "demo: permission",
            "demo: unsupported", "demo: url",
            #"{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32000,\"message\":\"auth_required\"}}"#
        ], in: demo, label: "HarnessDemoFixtures.swift")
    }

    func testSprint10SessionACPHeadlessFallbackAndDocsCopyMirror() throws {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "runAntigravityACP(", "handleAntigravityACPEvent(",
            "processAntigravityACPEvent(", "handleAntigravityACPTerminal(",
            "runAntigravityHeadlessFallback(", "applyACPStepEvents(",
            "writeACPLines(", "drainACPWriteQueue(", "do {",
            "try await handle.write(next)", "catch {", "ACPWriteError.map(",
            "acpWriteQueue.removeAll()", "acpWriteTask?.cancel()",
            "ACPClientDriver(", "AntigravityHarnessCommandBuilder.acp(",
            "AntigravityHarnessCommandBuilder.run(",
            "ACPStartupFallback.shouldUseHeadless(",
            "ACPQuestionCodec.encodeResponse(", "ACPQuestionCodec.encodeDecline(",
            "acpDriver = nil", "cancel()", "closeInteractiveSession(interrupt:",
            "connection?.kind == .antigravity",
            "processAntigravityACPEvent(event, token: token)",
            "AntigravityStreamDecoder()", ".antigravity(AntigravityStreamDecoder())",
            "applyFallbackEvents(", "engine = interactiveStartEngine ?? engine",
            "HarnessQuestionCopy.questionsUnavailableES",
            "HarnessQuestionCopy.questionsUnavailableEN",
            "runInteractiveClaude(", "runCodexAppServer(",
            "ClaudeInteractiveFallback.shouldUseOneShot(",
            "CodexAppServerFallback.shouldUseExec(",
            "CodexQuestionCodec.encodeAnswer(", "ClaudeQuestionCodec.encodeAllow(",
            "AntigravityHarnessCommandBuilder.run(prompt: prompt, connection: connection, nonce: nonce)",
            "decoder.finish(exitCode:"
        ], in: session, label: "HarnessChatSessionModel.swift")
        let replayCall = "processDeferredQuestionEvents(deferred, token: token)"
        XCTAssertGreaterThanOrEqual(occurrences(of: replayCall, in: session), 2)
        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")

        let card = source("QuackCode/Chat/HarnessQuestionCard.swift")
        assertContains([
            "ACPQuestionCodec.numericError(", "currentNumericError",
            "harness.question.error", "OCTheme.amber", "isSecret",
            "SecureField(", "private var safeIndex: Int",
            "guard !batch.questions.isEmpty else { return 0 }",
            "min(questionIndex, batch.questions.count - 1)",
            "if let question = currentQuestion", ".id(batch.id)"
        ], in: card, label: "HarnessQuestionCard.swift")
        assertAbsent(cardForbidden, in: card, label: "HarnessQuestionCard.swift")

        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        assertContains([
            "chat.hasPendingQuestion", "harness.chat.questionPanel",
            "HarnessQuestionsPanel(chat: chat)",
            "ComposerTextEditing.canSend(chat.draft) && !chat.isRunning && chat.connection != nil && !chat.hasPendingQuestion"
        ], in: pane, label: "HarnessChatPane.swift")
        let detail = source("QuackCode/Views/HarnessConnectionDetailSheet.swift")
        assertContains([
            "AntigravityHarness.limitationES, AntigravityHarness.limitationEN",
            "connection.kind == .antigravity", "hasNativeSessions("
        ], in: detail, label: "HarnessConnectionDetailSheet.swift")

        let help = source("QuackCode/Views/HelpSheet.swift")
        let helpTopic = slice(from: "id: 17,", to: "\n        )", in: help)
        assertContains([
            "Arneses CLI", "CLI harnesses", "agy -p", "--output-format stream-json",
            "--mode plan", "accept-edits", "--model", "ask_question", "headless",
            "hooks", "MCP", "skills", "AGENTS.md", "sesiones nativas",
            "native sessions", "S10", "S11", "/demo", "SSH", "preguntas",
            "questions", "notificaciones", "completion notifications",
            "agy acp", "initialize", "session/new", "session/load",
            "session/set_mode", "session/prompt", "session/cancel",
            "formularios ACP", "ACP forms", "se rechazan automáticamente",
            "rejected automatically"
        ], in: helpTopic, label: "Help topic 17")
        for stale in [
            "los mensajes se envían en modo headless con agy -p",
            "messages run in headless mode with agy -p",
            "las preguntas ACP llegan en S10",
            "ACP questions arrive in S10"
        ] {
            XCTAssertFalse(helpTopic.contains(stale), "Help topic 17 keeps stale copy: \(stale)")
        }

        let readme = source("README.md")
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        assertContains([
            "S10 adds Antigravity ACP questions", "agy acp", "initialize",
            "session/new", "session/load", "session/set_mode", "session/prompt",
            "session/cancel", "elicitation/create", "session/request_permission",
            "reject_once", "reject_always", "-32601", "-32602",
            "ACP form questions are available from S10",
            "S8 adds interactive questions", "S9 adds Codex app-server questions",
            "interactive questions are available from S8",
            "options and descriptions", "multi-select", "Type your own answer",
            "Next", "Submit", "Skip", "Stop", "tab switches", "expired",
            "secret", "••••", "never saved", "no completion notifications",
            "question card", "harness.question.card", "--input-format stream-json",
            "control_request", "control_response", "fallback",
            "questions unavailable", "#24594", "--permission-prompt-tool",
            "--dangerously-skip-permissions", "no approval UI", "auto-denied",
            "denied automatically", "agy -p", "--output-format stream-json",
            "--mode plan", "accept-edits", "--model", "text fallback",
            "ask_question", "headless", "no app-server", "no native sessions",
            "no native session list", "no resume", "S8", "S9", "S10", "S11"
        ], in: section, label: "README harness section")

        let antigravityStart = try XCTUnwrap(readme.range(of: "#### Antigravity (S7)"))
        let antigravityEnd = try XCTUnwrap(readme.range(of: "## Architecture", range: antigravityStart.upperBound..<readme.endIndex))
        let antigravitySection = String(readme[antigravityStart.lowerBound..<antigravityEnd.lowerBound])
        let nueva = try XCTUnwrap(antigravitySection.range(of: "**Nueva conversación / New conversation**"))
        let detailParagraph = String(antigravitySection[..<nueva.lowerBound])
        assertContains([
            "Toca una conexión guardada", "Tap a saved connection",
            ".agents/hooks.json", "~/.gemini/config/hooks.json", "mcp_config.json",
            "~/.gemini/config/mcp_config.json", ".agents/skills",
            "~/.gemini/config/skills", "~/.agents/skills", "AGENTS.md",
            "instructions file present", "URL host only", "no native sessions",
            "no native session list", "no resume"
        ], in: detailParagraph, label: "README Antigravity detail paragraph")
        for stale in [
            "runs are app-side", "one-shot processes using `agy -p",
            "no ACP client yet"
        ] {
            XCTAssertFalse(antigravitySection.contains(stale), "README Antigravity keeps stale copy: \(stale)")
        }

        let questionsStart = try XCTUnwrap(section.range(of: "**Questions (S8):**"))
        let questionsEnd = try XCTUnwrap(section.range(of: "#### Codex (S6)", range: questionsStart.upperBound..<section.endIndex))
        let questionsParagraph = String(section[questionsStart.lowerBound..<questionsEnd.lowerBound])
        assertContains([
            "options and descriptions",
            "multi-select", "Type your own answer", "Next", "Submit", "Skip",
            "Stop", "tab switches", "expired", "secret", "••••", "never saved",
            "no completion notifications", "S8", "S9", "S10", "S11",
            "question card", "harness.question.card", "--input-format stream-json",
            "control_request", "control_response", "fallback",
            "questions unavailable", "#24594", "--permission-prompt-tool",
            "--dangerously-skip-permissions", "no approval UI", "auto-denied",
            "denied automatically", "ACP form questions are available from S10",
            "agy acp", "elicitation/create", "auto-rejected"
        ], in: questionsParagraph, label: "README Questions paragraph")

        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        assertContains([
            "S10 adds Antigravity ACP questions", "ACP form elicitation",
            "approvals auto-rejected", "headless ask_question limit",
            "no native session list", "S5", "S6/S7", "S8", "S9", "S10", "S11",
            "pending questions expire", "never saved", "no approval UI"
        ], in: known, label: "README Known limitations")

        let docs = source("Docs/harness-and-git-cli.md")
        assertContains([
            "### Sprint 10", "F10", "ACPClientTests", "ACPQuestionCodecTests",
            "AntigravityACPDriverTests", "884", "Parsed 39 files, 0 failures",
            "14 modified tracked", "78 untracked", "no S11 work included",
            "agy acp", "session/load", "session/request_permission",
            "elicitation/create", "protocolVersion", "Unverified",
            "uncommitted", "857", "Parsed 32 files, 0 failures",
            "no S10 work included", "### Sprint history"
        ], in: docs, label: "Docs/harness-and-git-cli.md")

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let checkBlock = block(
            startingAt: "check(L(\"Antigravity ACP: formularios y preguntas\", \"Antigravity ACP: forms and questions\"))",
            in: selfCheck
        )
        assertContains([
            "ACPCodec.decode(", "ACPQuestionCodec.parseElicitation(",
            "channels", "notes", "strategy", "ACPQuestionCodec.encodeResponse(",
            "ACPQuestionCodec.encodeDecline(", "ACPQuestionCodec.numericError(",
            "ACPStartupFallback.shouldUseHeadless(", "clientCapabilities",
            "elicitation", "form", "url"
        ], in: checkBlock, label: "SelfCheck Antigravity ACP block")
        XCTAssertFalse(checkBlock.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(
            startingAt: "func testAntigravityACPQuestionsCheckIsPresentAndPasses() {",
            in: tests
        )
        assertContains([
            "SelfCheck.run()", "withLanguage(.spanish)", "withLanguage(.english)",
            "Antigravity ACP: formularios y preguntas",
            "Antigravity ACP: forms and questions"
        ], in: method, label: "SelfCheckTests Antigravity ACP method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testAntigravityACPQuestionsCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
    }
}
