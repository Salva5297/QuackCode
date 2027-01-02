import Foundation
import XCTest

/// Source-level checks for Sprint 5: Claude adapter, harness chat, detail sheet,
/// tab extension, docs and Package.swift. App-only files are parsed but not
/// compiled on Linux, so these checks pin their required wiring and copy.
final class HarnessChatSourceTests: XCTestCase {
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

    // MARK: - 1. Package and forbidden tokens

    func testPackageSwiftRegistersSprint5Files() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        for file in ["Models/ClaudeHarness.swift", "Models/HarnessChatModels.swift"] {
            XCTAssertTrue(core.contains("\"\(file)\""), "Falta \(file) en coreSources")
        }
        let board = try XCTUnwrap(core.range(of: "\"Models/HarnessBoard.swift\""))
        let connection = try XCTUnwrap(core.range(of: "\"Models/HarnessConnection.swift\""))
        let script = try XCTUnwrap(core.range(of: "\"Models/HarnessScript.swift\""))
        let locals = try XCTUnwrap(core.range(of: "\"Models/LocalChatModels.swift\""))
        XCTAssertLessThan(board.lowerBound, connection.lowerBound)
        XCTAssertLessThan(connection.lowerBound, script.lowerBound)
        XCTAssertLessThan(script.lowerBound, locals.lowerBound)
        let chatModels = try XCTUnwrap(core.range(of: "\"Models/ChatModels.swift\""))
        let connectionSettings = try XCTUnwrap(core.range(of: "\"Models/ConnectionSettings.swift\""))
        XCTAssertLessThan(chatModels.lowerBound, connectionSettings.lowerBound)

        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in [
            "Chat/HarnessChatPane.swift",
            "Chat/HarnessChatSessionModel.swift",
            "Views/HarnessConnectionDetailSheet.swift"
        ] {
            XCTAssertTrue(exclude.contains("\"\(file)\""), "Falta \(file) en exclude")
        }
        let boardSheet = try XCTUnwrap(exclude.range(of: "\"Views/HarnessBoardSheet.swift\""))
        let detailSheet = try XCTUnwrap(exclude.range(of: "\"Views/HarnessConnectionDetailSheet.swift\""))
        let connectionsSheet = try XCTUnwrap(exclude.range(of: "\"Views/HarnessConnectionsSheet.swift\""))
        let helpSheet = try XCTUnwrap(exclude.range(of: "\"Views/HelpSheet.swift\""))
        XCTAssertLessThan(boardSheet.lowerBound, detailSheet.lowerBound)
        XCTAssertLessThan(detailSheet.lowerBound, connectionsSheet.lowerBound)
        XCTAssertLessThan(connectionsSheet.lowerBound, helpSheet.lowerBound)
        let appModelGit = try XCTUnwrap(exclude.range(of: "\"Store/AppModel+Git.swift\""))
        let appModelHarness = try XCTUnwrap(exclude.range(of: "\"Store/AppModel+Harness.swift\""))
        let appModelHarnesses = try XCTUnwrap(exclude.range(of: "\"Store/AppModel+Harnesses.swift\""))
        XCTAssertLessThan(appModelGit.lowerBound, appModelHarness.lowerBound)
        XCTAssertLessThan(appModelHarness.lowerBound, appModelHarnesses.lowerBound)
        let sshRunner = try XCTUnwrap(exclude.range(of: "\"Networking/SSHCommandRunner.swift\""))
        let sshConnection = try XCTUnwrap(exclude.range(of: "\"Networking/SSHConnection.swift\""))
        XCTAssertLessThan(sshRunner.lowerBound, sshConnection.lowerBound)

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for token in [
            "ClaudeHarness.swift", "HarnessChatModels.swift",
            "HarnessChatPane.swift", "HarnessChatSessionModel.swift",
            "HarnessConnectionDetailSheet.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(token), "La lista Linux no debe mencionar \(token)")
        }
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let productionFiles = [
            "QuackCode/Models/ClaudeHarness.swift",
            "QuackCode/Models/HarnessChatModels.swift",
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift",
            "QuackCode/Models/HarnessScript.swift",
            "QuackCode/Networking/SSHCommandRunner.swift",
            "QuackCode/Support/HarnessDemoFixtures.swift",
            "QuackCode/Store/AppModel+Harness.swift",
            "QuackCode/Views/HarnessConnectionsSheet.swift",
            "QuackCode/Store/AppModel.swift",
            "QuackCode/Views/SettingsView.swift",
            "QuackCode/Views/RootView.swift",
            "QuackCode/Views/HelpSheet.swift",
            "QuackCode/Support/SelfCheck.swift",
            "QuackCode/Models/Tab.swift"
        ]
        for file in productionFiles {
            let text = source(file)
            XCTAssertEqual(
                matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: text),
                0,
                "\(file) contiene static let ... = false"
            )
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }

        let claude = source("QuackCode/Models/ClaudeHarness.swift")
        for token in [
            "--dangerously-skip-permissions",
            "--allowedTools",
            "--continue",
            "--input-format",
            "AskUserQuestion"
        ] {
            XCTAssertFalse(claude.contains(token), "ClaudeHarness.swift contiene \(token)")
        }

        for file in [
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift"
        ] {
            let text = source(file)
            for token in [
                "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
                "scheduleLocalRelays", "Relay", "harness.question",
                "AskUserQuestion", "Keychain", "print(", "NSLog(",
                "os_log(", "debugPrint("
            ] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }
    }

    // MARK: - 2. Incremental framer and runner

    func testIncrementalFramerAndSSHRunnerStreamingMarkers() {
        let script = source("QuackCode/Models/HarnessScript.swift")
        assertContains([
            "streaming: Bool = false",
            "let streaming: Bool",
            "init(nonce: String, maxPayloadBytes: Int = CommandOutputFramer.maxPayloadBytes, streaming: Bool = false)",
            "var isTruncated: Bool { didTruncate }",
            "if streaming {",
            "// Streaming: emit complete payload lines as they arrive.",
            "case unsupportedKind",
            "case commandFailed(Int)"
        ], in: script, label: "HarnessScript.swift")

        let runner = source("QuackCode/Networking/SSHCommandRunner.swift")
        assertContains([
            "CommandOutputFramer(nonce: request.nonce, streaming: request.streaming)",
            "NIOSSHHandler(",
            "SSHChannelRequestEvent.ShellRequest(wantReply: true)",
            "CommandOutputFramer(",
            ".missingSentinel",
            "request.timeout"
        ], in: runner, label: "SSHCommandRunner.swift")

        let framerTests = source("Tests/QuackCodeCoreTests/CommandOutputFramerTests.swift")
        assertContains([
            "testFramePayloadAndExitCodes",
            "testByteByByteAndSplitChunks",
            "testWrongNonceOrMalformedMarkerIsPayload",
            "testMissingSentinelAndFinish",
            "testTruncationCap",
            "testNonceFormatAndDefaults",
            "testStreamingModeEmitsLinesBeforeSentinelAndTruncates",
            "testStreamingModeHandlesSplitLinesCRLFAndMissingSentinel"
        ], in: framerTests, label: "CommandOutputFramerTests.swift")
    }

    // MARK: - 3. Tab and exhaustive switches

    func testTabHarnessAndExhaustiveSwitches() throws {
        let tab = source("QuackCode/Models/Tab.swift")
        assertContains([
            "case harness(conversationID: UUID, connectionID: UUID)",
            "case harness",
            "L(\"Arnés\", \"Harness\")",
            "return \"hammer\"",
            "var harnessConversationID: UUID?",
            "var harnessConnectionID: UUID?",
            "case .harness:",
            "self = .harness(",
            "try container.decode(UUID.self, forKey: .conversationID)",
            "try container.decode(UUID.self, forKey: .connectionID)",
            "try container.encode(Kind.harness, forKey: .kind)",
            "try container.encode(conversationID, forKey: .conversationID)",
            "try container.encode(connectionID, forKey: .connectionID)"
        ], in: tab, label: "Tab.swift")

        let appModel = source("QuackCode/Store/AppModel.swift")
        let refreshAll = block(startingAt: "func refreshAll() async {", in: appModel)
        assertContains(["case .harness", "ensureReady(item)"], in: refreshAll, label: "AppModel.refreshAll")
        let title = block(startingAt: "func title(for item: TabItem) -> String {", in: appModel)
        assertContains([
            "case .harness(let conversationID, _)",
            "t(\"Charla con arnés\", \"Harness chat\")"
        ], in: title, label: "AppModel.title")
        let status = block(startingAt: "func statusText(for item: TabItem) -> String? {", in: appModel)
        assertContains([
            "case .harness",
            "t(\"generando\", \"generating\")",
            "t(\"detenido\", \"stopped\")",
            "t(\"error\", \"error\")"
        ], in: status, label: "AppModel.statusText")
        let indicator = block(startingAt: "func indicator(for item: TabItem) -> TabIndicator {", in: appModel)
        assertContains([
            "case .harness",
            ".running",
            "chat.failure == .cancelled",
            ".offline"
        ], in: indicator, label: "AppModel.indicator")
        let unread = block(startingAt: "func unread(for item: TabItem) -> Int {", in: appModel)
        assertContains(["case .harness", "return 0"], in: unread, label: "AppModel.unread")
        let markRead = block(startingAt: "private func markRead(_ item: TabItem) {", in: appModel)
        assertContains(["case .harness"], in: markRead, label: "AppModel.markRead")
        let ensure = block(startingAt: "func ensureReady(_ item: TabItem) {", in: appModel)
        assertContains([
            "case .harness(let conversationID, _)",
            "harnessConversations.contains",
            "harnessChats.removeValue(forKey: conversationID)",
            "persist()"
        ], in: ensure, label: "AppModel.ensureReady")
        let close = block(startingAt: "func closeTab(_ id: UUID, terminate: Bool = false) {", in: appModel)
        assertContains([
            "if case .harness(let conversationID, _) = item.tab",
            "harnessChats[conversationID]?.stop()",
            "harnessChats[conversationID] = nil"
        ], in: close, label: "AppModel.closeTab")
        XCTAssertFalse(close.contains("HarnessConversationStore.remove"))
        assertContains([
            "@Published var harnessConversations: [HarnessConversation] = []",
            "@Published var harnessChats: [UUID: HarnessChatSessionModel] = [:]",
            "@Published var harnessConfigItems: [UUID: [HarnessConfigItem]] = [:]",
            "@Published var harnessNativeSessions: [UUID: [HarnessSessionSummary]] = [:]",
            "@Published var harnessDetailErrors: [UUID: HarnessRunError] = [:]",
            "self.harnessConversations = HarnessConversationStore.load()"
        ], in: appModel, label: "AppModel published state")
        XCTAssertFalse(appModel.contains("@Published var harnessPassword"))

        let root = source("QuackCode/Views/RootView.swift")
        let pane = slice(from: "private func pane(_ item: TabItem)", to: "private func openLocalChatEntry", in: root)
        assertContains([
            "case .harness(let conversationID, _)",
            "HarnessChatPane(chat: chat)",
            "model.harnessChatModel(for: conversationID)",
            ".onAppear { model.ensureReady(item) }"
        ], in: pane, label: "RootView.pane")
    }

    // MARK: - 4. Session model and AppModel+Harness

    func testHarnessChatSessionModelSendStopAndPersistenceMarkers() {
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
            ".missingConnection",
            ".unsupportedKind",
            ".missingPassword",
            "connection.isDemo ? \"\" : password",
            "let prompt = draft",
            "engine.beginTurn(prompt: prompt, now: Date())",
            "draft = \"\"",
            "onChange?(engine.conversation)",
            "CommandOutputFramer.makeNonce()",
            "ClaudeHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "HarnessCommandRequest(",
            "profile: connection.sshProfile",
            "timeout: nil",
            "streaming: true",
            "let transport = transportProvider(connection)",
            "transport.run(request: request)",
            "ClaudeStreamDecoder()",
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
            "harnessConfigItems[connectionID] =",
            "refreshHarnessSessions(connectionID: UUID)",
            "ClaudeHarnessCommandBuilder.sessions(nonce: nonce)",
            "ClaudeSessionParser.parseSummaries(output: output, nonce: nonce)",
            "ClaudeSessionParser.filter(",
            "harnessNativeSessions[connectionID] =",
            "readHarnessSession(connectionID: UUID, path: String)",
            "ClaudeHarnessCommandBuilder.readSession(path: path, nonce: nonce)",
            "ClaudeSessionParser.parseTranscript(content: output)",
            ".commandFailed(",
            "openNativeHarnessSession(connectionID: UUID, summary: HarnessSessionSummary)",
            "nativeSessionID == summary.id",
            "El historial de la sesión está truncado.",
            "The session history is truncated."
        ], in: harness, label: "AppModel+Harness")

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

        let script = source("QuackCode/Models/HarnessScript.swift")
        assertContains(["case unsupportedKind", "case commandFailed"], in: script, label: "HarnessScript")
    }

    // MARK: - 5. Pane, composer, accessibility and theme

    func testHarnessChatPaneComposerAccessibilityAndTheme() {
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
        for token in [
            ".submitLabel(.send)", "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9"
        ] {
            XCTAssertFalse(pane.contains(token), "HarnessChatPane contiene \(token)")
        }
    }

    // MARK: - 6. Connection detail sheet and entry points

    func testConnectionDetailSheetIdentifiersAndActions() {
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
            "model.t(\"Las conversaciones con arneses están disponibles primero para Claude Code.\", \"Harness conversations are available for Claude Code first.\")",
            "model.t(\"Configuración descubierta\", \"Discovered configuration\")",
            "model.t(\"Sin configuración descubierta.\", \"No configuration discovered.\")",
            "model.t(\"Sesiones nativas\", \"Native sessions\")",
            "model.t(\"No hay sesiones nativas de Claude Code.\", \"No Claude Code native sessions.\")",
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
        XCTAssertFalse(detail.contains("loadingSessionID"))
        for token in [
            ".alert", "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay"
        ] {
            XCTAssertFalse(detail.contains(token), "HarnessConnectionDetailSheet contiene \(token)")
        }

        let settings = source("QuackCode/Views/SettingsView.swift")
        assertContains([
            "@State private var detailConnection: HarnessConnection?",
            "onOpen: { detailConnection = connection }",
            ".sheet(item: $detailConnection)",
            "HarnessConnectionDetailSheet(connectionID: connection.id)"
        ], in: settings, label: "SettingsView")

        let sheet = source("QuackCode/Views/HarnessConnectionsSheet.swift")
        assertContains([
            "var onOpen: (() -> Void)? = nil",
            "@State private var detailConnection: HarnessConnection?",
            "HarnessConnectionDetailSheet(connectionID: connection.id, onOpenConversation: { detailConnection = nil; dismiss() })"
        ], in: sheet, label: "HarnessConnectionsSheet")
        let row = block(startingAt: "struct HarnessConnectionRow: View {", in: sheet)
        assertContains(["var onOpen", "onOpen()", "infoContent", "Button"], in: row, label: "HarnessConnectionRow")
        let rowBody = slice(from: "var body: some View {", to: "private var infoContent: some View {", in: row)
        XCTAssertTrue(rowBody.contains("infoContent"))
        XCTAssertTrue(rowBody.contains("forgetButton"))
        XCTAssertFalse(rowBody.contains(".accessibilityElement"))
        XCTAssertFalse(rowBody.contains(".accessibilityLabel"))
        for token in [
            "Keychain.load", "Keychain.save", "Keychain.delete",
            "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8)", "OCTheme.mono(9",
            "OCTheme.mono(13", "print(", "NSLog(", "os_log(", "debugPrint("
        ] {
            XCTAssertFalse(sheet.contains(token), "HarnessConnectionsSheet contiene \(token)")
        }
    }

    // MARK: - 7. README, Help topic 15, Docs, SelfCheck mirror

    func testReadmeHelpDocsSelfCheckAndTestsMirror() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        assertContains([
            "id: 15,",
            "symbol: \"hammer\"",
            "titleES: \"Claude Code\"",
            "titleEN: \"Claude Code\""
        ], in: help, label: "HelpSheet")
        let topic = slice(from: "id: 15,", to: "\n        )", in: help)
        assertContains([
            "Arneses CLI", "CLI harnesses", "stream-json", "--resume",
            "Return", "S8", "S11", "/demo", "SSH",
            "preguntas", "questions", "permisos", "permissions",
            "configuración", "configuration", "sesiones nativas", "native sessions"
        ], in: topic, label: "Help topic 15")
        XCTAssertTrue(help.contains("id: 14,"))
        XCTAssertTrue(help.contains("GitLab y GitHub desde la app"))

        let readme = source("README.md")
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        assertContains([
            "Arneses CLI", "CLI harnesses", "Claude Code", "Codex", "Antigravity",
            "claude", "codex", "agy", "SSH", "Keychain", "harness-<uuid>",
            "opencode.harness.connections.v1", "Comprobar / Check", "command -v",
            "--version", "Conexión de ejemplo / Demo connection", "/demo",
            "Read only", "Allow workspace edits", "host key", "SFTP", "known_hosts",
            "S5", "S8", "interactive questions", "no harness chat",
            "API assumptions and known limitations",
            "#### Claude Code (S5)",
            "claude -p --output-format stream-json",
            "--verbose", "--include-partial-messages", "--resume",
            "--permission-mode plan", "acceptEdits", "end-of-options", "no live binary",
            "opencode.harness.conversations.v1",
            "Native sessions", "Sesiones nativas",
            "Nueva conversación", "New conversation",
            "no completion notifications", "S11", "S8", "never", "--continue"
        ], in: section, label: "README harness section")
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        XCTAssertTrue(tabs.contains("Arneses CLI"))
        XCTAssertTrue(tabs.contains("CLI harnesses"))
        let settings = slice(from: "### Settings", to: "### Modelos locales / Local models", in: readme)
        XCTAssertTrue(settings.contains("Arneses CLI"))
        XCTAssertTrue(settings.contains("CLI harnesses"))
        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        assertContains([
            "Harness connections", "password-only", "SFTP", "known_hosts",
            "S5", "S6/S7", "S8", "S11", "Claude Code"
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
            "S6", "S7", "S8", "S11", "S12", "S13", "no S6 work included"
        ], in: doc, label: "Docs/harness-and-git-cli.md")
        XCTAssertFalse(doc.contains("S4 CLI harness connections are not started"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Claude Code: configuración, stream y comando\", \"Claude Code: config, stream and command\"))",
            in: selfCheck
        )
        assertContains([
            "ClaudeConfigParser.inventory(",
            "ClaudeStreamDecoder()",
            ".consume(",
            "ClaudeHarnessCommandBuilder.run(",
            "HarnessDemoFixtures.connection(kind: .claudeCode)",
            "--output-format stream-json",
            "--include-partial-messages",
            "--permission-mode plan",
            "-- 'hola'",
            "!script.contains(\"bypass\")",
            "!script.contains(\"--continue\")"
        ], in: check, label: "SelfCheck Claude block")
        XCTAssertFalse(check.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testClaudeHarnessCheckIsPresentAndPasses() {", in: tests)
        assertContains([
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Claude Code: configuración, stream y comando",
            "Claude Code: config, stream and command"
        ], in: method, label: "SelfCheckTests claude method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testClaudeHarnessCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
        for existing in [
            "func testEveryInternalCheckPasses() {",
            "func testGitCheckIsPresentAndPasses() {",
            "func testGitCLICheckIsPresentAndPasses() {",
            "func testGitCLIConsoleCheckIsPresentAndPasses() {",
            "func testHarnessCheckIsPresentAndPasses() {"
        ] {
            XCTAssertTrue(tests.contains(existing), "Missing existing SelfCheckTests method \(existing)")
        }
    }

    // MARK: - 8. Interactive questions

    func testClaudeQuestionCardAndPaneQuestionWiring() {
        let card = source("QuackCode/Chat/HarnessQuestionCard.swift")
        assertContains([
            "struct HarnessQuestionCard: View",
            "struct HarnessQuestionsPanel: View",
            "@ObservedObject var chat: HarnessChatSessionModel",
            "harness.question.card",
            "harness.question.header",
            "harness.question.progress",
            "harness.question.text",
            "harness.question.option.",
            "harness.question.multi.hint",
            "harness.question.other",
            "harness.question.otherField",
            "harness.question.next",
            "harness.question.skip",
            "harness.question.pending",
            "harness.question.error",
            "Puedes elegir varias.",
            "Select all that apply.",
            "Escribir mi propia respuesta",
            "Type your own answer",
            "Escribe tu respuesta",
            "Siguiente",
            "Next",
            "Enviar",
            "Submit",
            "Omitir",
            "Skip",
            "SecureField(",
            "TextField(",
            "OCPrimaryButtonStyle()",
            "OCSecondaryButtonStyle()",
            "OCTheme.tapTarget",
            ".contentShape(Rectangle())",
            ".accessibilityAddTraits(.isSelected)",
            ".accessibilityLabel(",
            "ProgressView()",
            "checkmark.square.fill",
            "square",
            "largecircle.fill.circle",
            "circle",
            "isSecret",
            "allowsMultiple",
            "allowsOther",
            "onChange(of: batch.id)",
            "questionSubmissionInFlight",
            "submitQuestion(",
            "skipCurrentQuestion(",
            "canAdvance",
            "private var safeIndex: Int",
            "guard !batch.questions.isEmpty else { return 0 }",
            "min(questionIndex, batch.questions.count - 1)",
            "private var currentQuestion: HarnessQuestion?",
            "if let question = currentQuestion",
            ".id(batch.id)"
        ], in: card, label: "HarnessQuestionCard.swift")
        for token in [
            "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "UNUserNotificationCenter"
        ] {
            XCTAssertFalse(card.contains(token), "HarnessQuestionCard contiene \(token)")
        }

        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        assertContains([
            "chat.currentQuestionID",
            "ScrollViewReader",
            "proxy.scrollTo(",
            "Responde la pregunta para continuar",
            "Answer the question to continue",
            "harness.chat.pendingHint",
            "ComposerTextEditing.canSend(chat.draft) && !chat.isRunning && chat.connection != nil && !chat.hasPendingQuestion",
            "Respondida",
            "Answered",
            "Omitida",
            "Skipped",
            "Caducada",
            "Expired",
            "questionAnswered",
            "questionSkipped",
            "questionExpired"
        ], in: pane, label: "HarnessChatPane")
        assertContains([
            "harness.chat.questionPanel", "HarnessQuestionsPanel(chat: chat)"
        ], in: pane, label: "HarnessChatPane question panel")
        for token in [
            "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
            "scheduleLocalRelays", "Relay",
            "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
            "pendingQuestions", "Keychain", "print(", "NSLog(",
            "os_log(", "debugPrint("
        ] {
            XCTAssertFalse(pane.contains(token), "HarnessChatPane contiene \(token)")
        }

        let detail = source("QuackCode/Views/HarnessConnectionDetailSheet.swift")
        for token in [
            "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
            "scheduleLocalRelays", "Relay", "harness.question",
            "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
            "pendingQuestions", "Keychain", "print(", "NSLog(",
            "os_log(", "debugPrint("
        ] {
            XCTAssertFalse(detail.contains(token), "HarnessConnectionDetailSheet contiene \(token)")
        }
    }

    func testClaudeQuestionsSessionModelAndFallbackSource() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "processTransportProvider:",
            "ClaudeInteractiveCommandBuilder.interactiveRun(connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "ClaudeHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "ClaudeInteractiveInput.userMessage(prompt: prompt)",
            "HarnessProcessRequest(",
            "processTransport.start(",
            "try await handle.write(",
            "handle?.close()",
            "HarnessStreamDecoderBox",
            "ClaudeStreamDecoder()",
            "decoder.consume(",
            "decoder.finish(exitCode:",
            "drainPendingControlWrites()",
            "case .questionAsked",
            "case .questionCancelled",
            "sawInit",
            "askedQuestion",
            "usedOneShotFallback",
            "ClaudeInteractiveFallback.shouldUseOneShot(",
            "HarnessQuestionCopy.questionsUnavailableES",
            "HarnessQuestionCopy.questionsUnavailableEN",
            "submitQuestion(",
            "skipCurrentQuestion(",
            "settleCurrentQuestion(",
            "expirePendingQuestions(",
            "questionError",
            "questionSubmissionInFlight",
            "questionWriteAttempts",
            "questionBatches",
            "hasPendingQuestion",
            "currentQuestionID",
            "HarnessPendingQuestion",
            "expireOnLoad(",
            "engine.cancel(now: Date())",
            "streamTask?.cancel()",
            ".missingSentinel",
            "turnToken",
            "handleInteractiveTerminal(",
            "interactiveStartEngine",
            "runOneShotFallback(",
            "applyFallbackEvents(",
            "if case .questionAsked = event",
            "if case .questionCancelled = event",
            "_ = decoder.drainPendingControlWrites()",
            "usedOneShotFallback = true",
            "engine = interactiveStartEngine ?? engine",
            "writeAutoDeny(",
            "HarnessChatFailure.from(error)"
        ], in: session, label: "HarnessChatSessionModel")
        XCTAssertFalse(session.contains("activeToken"), "HarnessChatSessionModel contiene activeToken")
        for token in [
            "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
            "scheduleLocalRelays", "Relay", "harness.question",
            "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
            "pendingQuestions", "Keychain", "print(", "NSLog(",
            "os_log(", "debugPrint("
        ] {
            XCTAssertFalse(session.contains(token), "HarnessChatSessionModel contiene \(token)")
        }

        let terminal = block(startingAt: "private func handleInteractiveTerminal(", in: session)
        if let fallback = terminal.range(of: "ClaudeInteractiveFallback.shouldUseOneShot("),
           let finish = terminal.range(of: "decoder.finish(exitCode:"),
           let engineFinish = terminal.range(of: "engine.finish("),
           let engineFail = terminal.range(of: "engine.fail(")
        {
            XCTAssertLessThan(fallback.lowerBound, finish.lowerBound)
            XCTAssertLessThan(fallback.lowerBound, engineFinish.lowerBound)
            XCTAssertLessThan(fallback.lowerBound, engineFail.lowerBound)
        } else {
            XCTFail("Missing fallback ordering anchors")
        }

        let fallbackEvents = block(startingAt: "private func applyFallbackEvents(", in: session)
        assertContains([".questionAsked", ".questionCancelled", "engine.apply(", "_ = decoder.drainPendingControlWrites()"], in: fallbackEvents, label: "applyFallbackEvents")
        XCTAssertFalse(fallbackEvents.contains("submitQuestion"))
        XCTAssertFalse(fallbackEvents.contains("questionBatches"))

        let fallbackRun = block(startingAt: "private func runOneShotFallback(", in: session)
        assertContains(["transportProvider(connection)", "fallbackScript", "HarnessCommandRequest(", "applyFallbackEvents("], in: fallbackRun, label: "runOneShotFallback")

        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        assertContains([
            "harnessProcessTransport(for:",
            "processTransportProvider:",
            "DemoHarnessProcessTransport(kind: connection.kind)",
            "HarnessChatSessionModel(",
            "transportProvider:",
            "passwordProvider:",
            "onChange:"
        ], in: harness, label: "AppModel+Harness.swift")
    }

    // MARK: - Sprint 11 completion notification callback and visible harness key

    func testCompletionNotificationCallbackAndVisibleHarnessKeySource() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "var onTurnStarted: (() -> Void)?",
            "var onCompletionNotification: ((CompletionNotificationNotice) -> Void)?",
            "private var completionGate: CompletionNotificationGate",
            "private var completionTurnKey: String?",
            "private(set) var lastCompletionDecision: CompletionNotificationDecision?",
            "private func deliverCompletion(_ decision: CompletionNotificationDecision)",
            "CompletionNotificationNotice(",
            "onCompletionNotification?(notice)"
        ], in: session, label: "HarnessChatSessionModel completion callbacks")
        for token in ["TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd"] {
            XCTAssertFalse(session.contains(token), "HarnessChatSessionModel contiene \(token)")
        }
        let notification = source("QuackCode/Models/CompletionNotificationGate.swift")
        assertContains([
            "struct CompletionNotificationNotice",
            "let decision: CompletionNotificationDecision",
            "let title: String",
            "let conversationID: UUID",
            "let connectionID: UUID",
            "let kind: CompletionSourceKind"
        ], in: notification, label: "CompletionNotificationNotice")

        let appModel = source("QuackCode/Store/AppModel.swift")
        let visible = block(startingAt: "func visibleNotificationKey(for tab: Tab?) -> String? {", in: appModel)
        assertContains([
            "guard let tab else { return nil }",
            "if let sessionID = tab.chatSessionID {",
            "return sessionID",
            "if let conversationID = tab.harnessConversationID {",
            "return CompletionSource.harnessKey(conversationID: conversationID)"
        ], in: visible, label: "AppModel.visibleNotificationKey")
        let select = block(startingAt: "func selectTab(_ id: UUID)", in: appModel)
        assertContains([
            "TurnNotifier.shared.setVisibleChat(visibleNotificationKey(for: item.tab))",
            "if let conversationID = item.tab.harnessConversationID {",
            "TurnNotifier.shared.clear(",
            "key: CompletionSource.harnessKey(conversationID: conversationID)"
        ], in: select, label: "AppModel.selectTab")
        let close = block(startingAt: "func closeTab(_ id: UUID, terminate: Bool = false) {", in: appModel)
        assertContains([
            "TurnNotifier.shared.clear(",
            "key: CompletionSource.harnessKey(conversationID: conversationID)",
            "TurnNotifier.shared.setVisibleChat(visibleNotificationKey(for: activeTab?.tab))"
        ], in: close, label: "AppModel.closeTab")

        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        assertContains([
            "session.onCompletionNotification = { [weak self] notice in",
            "self?.announceHarnessCompletion(notice)",
            "session.onTurnStarted = { [weak self] in",
            "self?.clearHarnessNotification(conversationID: conversationID)",
            "func announceHarnessCompletion(_ notice: CompletionNotificationNotice) {",
            "guard notice.decision.shouldNotify else { return }",
            "TurnNotifier.shared.announce(",
            "decision: notice.decision,",
            "title: notice.title,",
            "conversationID: notice.conversationID,",
            "connectionID: notice.connectionID",
            "func clearHarnessNotification(conversationID: UUID) {",
            "clearHarnessNotification(conversationID: conversationID)",
            "visibleNotificationKey(for: activeTab?.tab)"
        ], in: harness, label: "AppModel+Harness completion callbacks")

        let root = source("QuackCode/Views/RootView.swift")
        let strip = source("QuackCode/Views/TabStripView.swift")
        XCTAssertFalse(root.contains("TurnNotifier"), "RootView no debe llamar a TurnNotifier")
        XCTAssertFalse(strip.contains("TurnNotifier"), "TabStripView no debe llamar a TurnNotifier")
    }


    // MARK: - Sprint 12 harness board inputs and deferred scroll

    func testHarnessBoardInputsOpenHarnessAndPaneAutoScrollSource() {
        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        let inputs = block(startingAt: "func harnessBoardInputs() -> [HarnessBoardInput] {", in: harness)
        for token in [
            "var ids: [UUID] = []",
            "var seen = Set<UUID>()",
            "for id in harnessConversations.map(\\.id) where seen.insert(id).inserted {",
            "ids.append(id)",
            "for id in harnessChats.keys.sorted(by: { $0.uuidString < $1.uuidString }) where seen.insert(id).inserted {",
            "guard let conversation = live?.conversation ?? harnessConversations.first(where: { $0.id == id }) else { return nil }",
            "let connection = harnessConnections.first(where: { $0.id == conversation.connectionID })",
            "connection?.name ?? L(\"Conexión no disponible\", \"Connection unavailable\")",
            "let liveFailure = live?.failure",
            "let hasStoredFailure = conversation.lastFailure != nil && conversation.lastFailure != \"cancelled\"",
            "let isFailed = connection == nil || (liveFailure != nil && liveFailure != .cancelled) || (liveFailure == nil && hasStoredFailure)",
            "lastFailure = HarnessChatFailure.missingConnection.message",
            "} else if let liveFailure, liveFailure != .cancelled {",
            "lastFailure = liveFailure.message",
            "} else if liveFailure == nil, hasStoredFailure {",
            "lastFailure = L(\"El último turno falló.\", \"The last turn failed.\")",
            "live?.isRunning ?? false",
            "live?.hasPendingQuestion ?? false",
            "live?.currentQuestion?.questions.first?.header",
            "HarnessBoardInput("
        ] {
            XCTAssertTrue(inputs.contains(token), "Falta \(token) en harnessBoardInputs")
        }
        XCTAssertTrue(inputs.contains("let isFailed = connection == nil || (liveFailure != nil && liveFailure != .cancelled) || (liveFailure == nil && hasStoredFailure)"))
        XCTAssertTrue(inputs.contains("} else if liveFailure == nil, hasStoredFailure {"))
        XCTAssertTrue(inputs.contains("lastFailure = liveFailure.message"))
        XCTAssertTrue(inputs.contains("lastFailure = HarnessChatFailure.missingConnection.message"))
        XCTAssertTrue(inputs.contains("lastFailure = L(\"El último turno falló.\", \"The last turn failed.\")"))
        XCTAssertTrue(inputs.contains("let hasStoredFailure = conversation.lastFailure != nil && conversation.lastFailure != \"cancelled\""))
        XCTAssertTrue(inputs.contains("let liveFailure = live?.failure"))

        let local = source("QuackCode/Store/AppModel+Local.swift")
        XCTAssertTrue(local.contains("case .harness(let conversationID, _):"))
        XCTAssertTrue(local.contains("openHarnessConversation(conversationID: conversationID)"))

        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        let transcript = block(startingAt: "private var transcript: some View {", in: pane)
        XCTAssertTrue(transcript.contains("DispatchQueue.main.async"))
        XCTAssertTrue(transcript.contains("proxy.scrollTo(id, anchor: .bottom)"))
        XCTAssertTrue(transcript.contains(".onChange(of: chat.currentQuestionID)"))
    }

}
