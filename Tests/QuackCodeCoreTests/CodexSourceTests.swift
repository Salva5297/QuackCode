import Foundation
import XCTest

/// Source-level checks for Sprint 6: Codex adapter, shared harness chat/detail
/// wiring, demo fixtures, docs, help, SelfCheck and Package.swift.
final class CodexSourceTests: XCTestCase {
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

    func testPackageSwiftRegistersSprint6Files() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Models/CodexHarness.swift\""), "Falta CodexHarness.swift en coreSources")
        let claude = try XCTUnwrap(core.range(of: "\"Models/ClaudeHarness.swift\""))
        let codex = try XCTUnwrap(core.range(of: "\"Models/CodexHarness.swift\""))
        let connectionSettings = try XCTUnwrap(core.range(of: "\"Models/ConnectionSettings.swift\""))
        let chatModels = try XCTUnwrap(core.range(of: "\"Models/ChatModels.swift\""))
        XCTAssertLessThan(claude.lowerBound, codex.lowerBound)
        XCTAssertLessThan(codex.lowerBound, connectionSettings.lowerBound)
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
        XCTAssertFalse(exclude.contains("\"Models/CodexHarness.swift\""))

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        XCTAssertFalse(linuxGate.contains("CodexHarness.swift"), "La lista Linux no debe mencionar CodexHarness.swift")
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

        let codexSource = source("QuackCode/Models/CodexHarness.swift")
        assertAbsent([
            "danger-full-access", "--full-auto", "--approve-for-me", "--trust",
            "--skip-git-repo-check", "--continue", "--dangerously-skip-permissions",
            "--allowedTools", "AskUserQuestion"
        ], in: codexSource, label: "CodexHarness.swift")

        for file in [
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift"
        ] {
            let text = source(file)
            assertAbsent([
                "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
                "scheduleLocalRelays", "Relay", "harness.question",
                "AskUserQuestion", "Keychain", "print(", "NSLog(",
                "os_log(", "debugPrint("
            ], in: text, label: file)
        }
    }

    // MARK: - 2. Pure CodexHarness patterns

    func testCodexHarnessPurePatterns() {
        let codex = source("QuackCode/Models/CodexHarness.swift")
        assertContains([
            "# qc:codex-config",
            "# qc:codex-sessions",
            "# qc:codex-read",
            "# qc:codex-run",
            "${CODEX_HOME:-$HOME/.codex}",
            "exec --json --sandbox",
            "\"read-only\"",
            "\"workspace-write\"",
            "resume \\(ShellQuote.single(resume))",
            "hasPrefix(\"-\")",
            "head -c 524289",
            "ls -t",
            "wc -c < \"$f\" 2>/dev/null | tr -d ' '",
            "head -n 200",
            "head -c \"$size\" \"$f\"",
            "Result<String, CodexPromptError>",
            "case promptStartsWithDash",
            "static func validatePrompt(",
            "static func run(prompt: String, connection: HarnessConnection, resumeSessionID: String?, nonce: String) -> Result<String, CodexPromptError>",
            "struct CodexStreamDecoder",
            "enum HarnessStreamDecoderBox",
            "case claude(ClaudeStreamDecoder)",
            "case codex(CodexStreamDecoder)",
            "static func parseConfig(",
            "static func parseSkill(",
            "static func parseRecords(output: String, nonce: String) -> CodexConfigBundle",
            "static func parseSummaries(output: String, nonce: String) -> [HarnessSessionSummary]",
            "static func parseTranscript(content: String) -> HarnessTranscript",
            "static func argumentsSummary(",
            "static func itemSummary("
        ], in: codex, label: "CodexHarness.swift")

        let runBlock = block(
            startingAt: "static func run(prompt: String, connection: HarnessConnection, resumeSessionID: String?, nonce: String) -> Result<String, CodexPromptError> {",
            in: codex
        )
        assertContains([
            "validatePrompt(prompt)",
            "return .failure(error)",
            "!resume.hasPrefix(\"-\")",
            "containsControl(resume)"
        ], in: runBlock, label: "CodexHarnessCommandBuilder.run")
        let validation = try? XCTUnwrap(runBlock.range(of: "validatePrompt(prompt)"))
        let directory = try? XCTUnwrap(runBlock.range(of: "ShellQuote.single(connection.directory)"))
        if let validation, let directory {
            XCTAssertLessThan(validation.lowerBound, directory.lowerBound)
        }
        XCTAssertFalse(codex.contains("\" -- \""), "No standalone -- argument literal may be built")
    }

    // MARK: - 3. Session model integration

    func testSessionModelSupportsCodexAndPreservesClaude() {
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
            "HarnessCommandRequest(",
            "profile: connection.sshProfile",
            "timeout: nil",
            "streaming: true",
            "let transport = transportProvider(connection)",
            "transport.run(request: request)",
            "ClaudeStreamDecoder()",
            "CodexStreamDecoder()",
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
        if let codexRun = send.range(of: "CodexHarnessCommandBuilder.run"),
           let invalid = send.range(of: ".invalidPrompt"),
           let begin = send.range(of: "engine.beginTurn(prompt: prompt, now: Date())")
        {
            XCTAssertLessThan(codexRun.lowerBound, begin.lowerBound)
            XCTAssertLessThan(invalid.lowerBound, begin.lowerBound)
        } else {
            XCTFail("send() must build and validate the script before engine.beginTurn")
        }
        if let claudeRun = send.range(of: "ClaudeHarnessCommandBuilder.run"),
           let begin = send.range(of: "engine.beginTurn(prompt: prompt, now: Date())")
        {
            XCTAssertLessThan(claudeRun.lowerBound, begin.lowerBound)
        } else {
            XCTFail("send() must build the Claude script before engine.beginTurn")
        }
    }

    // MARK: - 4. Pane and detail sheet

    func testPaneAndDetailSupportCodex() {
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
            "ChatAnswerMarkdown(text: message.text, isFinished: true)",
            "ChatAnswerMarkdown(text: chat.streamingText, isFinished: false)",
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
            "chat.connection?.kind == .codex",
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
            "private func isSupported(_ connection: HarnessConnection) -> Bool {",
            "if !isSupported(connection)",
            ".disabled(!isSupported(connection))",
            "model.t(\"Las conversaciones con arneses están disponibles primero para Claude Code.\", \"Harness conversations are available for Claude Code first.\")",
            "model.t(\"Codex ya está disponible.\", \"Codex is available too.\")",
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
        assertContains(["connection.kind == .claudeCode || connection.kind == .codex"], in: supported, label: "isSupported")
        let load = block(startingAt: "private func loadIfNeeded() async {", in: detail)
        assertContains(["connection.kind == .claudeCode", "connection.kind == .codex"], in: load, label: "loadIfNeeded")
        XCTAssertFalse(detail.contains("loadingSessionID"))
        XCTAssertFalse(detail.contains(".disabled(connection.kind != .claudeCode)"))
        assertAbsent([
            ".alert", "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "AskUserQuestion", "harness.question"
        ], in: detail, label: "HarnessConnectionDetailSheet")
    }

    // MARK: - 5. AppModel+Harness

    func testAppModelHarnessSupportsCodex() {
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
            "connection.kind == .codex",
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

    // MARK: - 6. Shared chat copy and demo integration

    func testSharedChatFailureCopyAndDemoIntegration() {
        let models = source("QuackCode/Models/HarnessChatModels.swift")
        assertContains([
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
            "mutating func beginTurn(prompt: String, now: Date) -> Bool",
            "mutating func apply(_ event: HarnessStreamEvent, now: Date)",
            "mutating func finish(exitCode: Int?, now: Date) -> Bool",
            "private static func failure(forReason reason: String)",
            "streamingText = text"
        ], in: models, label: "HarnessChatModels.swift")

        let demo = source("QuackCode/Support/HarnessDemoFixtures.swift")
        assertContains([
            "codexSessionID",
            "codexModel",
            "codexSessionPath",
            "codexTranscriptJSONL",
            "codexConfigOutput(",
            "codexSessionsOutput(",
            "codexRunLines()",
            "# qc:codex-config",
            "# qc:codex-sessions",
            "# qc:codex-read",
            "# qc:codex-run",
            "if kind == .codex",
            "# qc:claude-config",
            "if kind == .claudeCode",
            "claudeRunLines()",
            "let firstLine = request.script",
            "switch firstLine",
            "maxSplits: 1"
        ], in: demo, label: "HarnessDemoFixtures.swift")
        assertAbsent([
            "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
            "scheduleLocalRelays", "AskUserQuestion", "harness.question",
            "print(", "NSLog(", "os_log(", "debugPrint("
        ], in: demo, label: "HarnessDemoFixtures.swift")
    }

    // MARK: - 7. Help, README, Docs, SelfCheck mirror

    func testReadmeHelpDocsSelfCheckAndTestsMirror() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        assertContains([
            "id: 16,",
            "symbol: \"terminal\"",
            "titleES: \"Codex\"",
            "titleEN: \"Codex\""
        ], in: help, label: "HelpSheet")
        let topic = slice(from: "id: 16,", to: "\n        )", in: help)
        assertContains([
            "Arneses CLI", "CLI harnesses", "config.toml", "AGENTS.md",
            "codex exec --json", "--sandbox read-only", "workspace-write", "resume",
            "S9", "S11", "/demo", "SSH", "preguntas", "questions",
            "notificaciones", "completion notifications",
            "sesiones nativas", "native sessions"
        ], in: topic, label: "Help topic 16")
        XCTAssertTrue(help.contains("id: 14,"))
        XCTAssertTrue(help.contains("id: 15,"))
        XCTAssertTrue(help.contains("titleES: \"Claude Code\""))

        let readme = source("README.md")
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        assertContains([
            "Arneses CLI", "CLI harnesses", "Claude Code", "Codex", "Antigravity",
            "S5", "S8", "interactive questions", "no harness chat",
            "no interactive questions", "API assumptions and known limitations",
            "#### Claude Code (S5)", "end-of-options", "no live binary",
            "opencode.harness.conversations.v1", "Native sessions", "Sesiones nativas",
            "Nueva conversación", "New conversation", "no completion notifications",
            "S11", "never", "--continue",
            "S6 adds", "Codex adapter", "S7 adds",
            "#### Codex (S6)", "config.toml", "${CODEX_HOME:-$HOME/.codex}",
            "AGENTS.md", ".agents/skills", "[mcp_servers.<name>]",
            "codex exec --json", "--sandbox read-only", "workspace-write",
            "resume", "rollout-*.jsonl", "S9", "auth.json"
        ], in: section, label: "README harness section")
        XCTAssertFalse(section.contains("S6/S7 add"), "README intro must not keep the stale S6/S7 add text")
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        XCTAssertTrue(tabs.contains("Arneses CLI"))
        XCTAssertTrue(tabs.contains("CLI harnesses"))
        XCTAssertTrue(tabs.contains("Codex"))
        let settings = slice(from: "### Settings", to: "### Modelos locales / Local models", in: readme)
        XCTAssertTrue(settings.contains("Arneses CLI"))
        XCTAssertTrue(settings.contains("CLI harnesses"))
        XCTAssertTrue(settings.contains("Codex"))
        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        assertContains([
            "Harness connections", "password-only", "SFTP", "known_hosts",
            "S5", "S6/S7", "S8", "S9", "S11", "Claude Code", "Codex"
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
            "14 modified tracked", "49 untracked",
            "end-of-options", "no live binary",
            "Unverified", "uncommitted", "### Sprint history",
            "S6", "S7", "S8", "S11", "S12", "S13", "no S6 work included",
            "### Sprint 6", "F6",
            "CodexHarnessConfigTests.swift", "CodexRolloutTests.swift",
            "CodexStreamDecoderTests.swift", "CodexHarnessCommandTests.swift",
            "CodexSourceTests.swift",
            "757", "Parsed 18 files, 0 failures", "14 modified tracked", "55 untracked",
            "head -c 524289", "ls -t", "ClaudeHarnessCommandBuilder.readSession", "524288",
            "no S7 work included", "CODEX_HOME", "rollout-*.jsonl", "resume"
        ], in: doc, label: "Docs/harness-and-git-cli.md")
        XCTAssertFalse(doc.contains("S4 CLI harness connections are not started"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Codex: configuración, rollout y stream\", \"Codex: config, rollout and stream\"))",
            in: selfCheck
        )
        assertContains([
            "CodexConfigParser.parseConfig(",
            "CodexSessionParser.parseTranscript(",
            "CodexStreamDecoder()",
            ".consume(",
            "CodexHarnessCommandBuilder.run(",
            "HarnessDemoFixtures.connection(kind: .codex)",
            "exec --json --sandbox read-only",
            "'hola'",
            "validatePrompt",
            "promptStartsWithDash"
        ], in: check, label: "SelfCheck Codex block")
        XCTAssertFalse(check.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testCodexHarnessCheckIsPresentAndPasses() {", in: tests)
        assertContains([
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Codex: configuración, rollout y stream",
            "Codex: config, rollout and stream"
        ], in: method, label: "SelfCheckTests Codex method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testCodexHarnessCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
        for existing in [
            "func testEveryInternalCheckPasses() {",
            "func testGitCheckIsPresentAndPasses() {",
            "func testGitCLICheckIsPresentAndPasses() {",
            "func testGitCLIConsoleCheckIsPresentAndPasses() {",
            "func testHarnessCheckIsPresentAndPasses() {",
            "func testClaudeHarnessCheckIsPresentAndPasses() {"
        ] {
            XCTAssertTrue(tests.contains(existing), "Missing existing SelfCheckTests method \(existing)")
        }
    }
}
