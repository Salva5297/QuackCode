import Foundation
import XCTest

final class HarnessQuestionSourceTests: XCTestCase {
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

    private let pureForbiddenFlags = [
        "--dangerously-skip-permissions",
        "--allow-dangerously-skip-permissions",
        "--permission-prompt-tool",
        "--allowedTools",
        "--continue",
        "--danger-full-access",
        "--full-auto",
        "--approve-for-me"
    ]

    private let sessionForbidden = [
        "TurnNotifier", "UNUserNotificationCenter", "announceTurnEnd",
        "scheduleLocalRelays", "Relay", "harness.question",
        "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
        "pendingQuestions", "Keychain", "print(", "NSLog(",
        "os_log(", "debugPrint("
    ]

    private func assertSessionModelTokens(_ session: String, file: StaticString = #filePath, line: UInt = #line) {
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
        ], in: session, label: "HarnessChatSessionModel", file: file, line: line)
        XCTAssertFalse(session.contains("activeToken"), file: file, line: line)
    }

    func testPackageSwiftRegistersSprint8Files() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        let chatModels = try XCTUnwrap(core.range(of: "\"Models/HarnessChatModels.swift\""))
        let questionModels = try XCTUnwrap(core.range(of: "\"Models/HarnessQuestionModels.swift\""))
        let codecs = try XCTUnwrap(core.range(of: "\"Models/HarnessQuestionCodecs.swift\""))
        let protocolFile = try XCTUnwrap(core.range(of: "\"Models/HarnessInteractiveProtocol.swift\""))
        let connection = try XCTUnwrap(core.range(of: "\"Models/HarnessConnection.swift\""))
        XCTAssertLessThan(chatModels.lowerBound, questionModels.lowerBound)
        XCTAssertLessThan(questionModels.lowerBound, codecs.lowerBound)
        XCTAssertLessThan(codecs.lowerBound, protocolFile.lowerBound)
        XCTAssertLessThan(protocolFile.lowerBound, connection.lowerBound)

        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(exclude.contains("\"Chat/HarnessQuestionCard.swift\""), "Falta HarnessQuestionCard en exclude")
        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for token in ["HarnessQuestionModels.swift", "HarnessQuestionCodecs.swift", "HarnessInteractiveProtocol.swift", "HarnessQuestionCard.swift"] {
            XCTAssertFalse(linuxGate.contains(token), "Linux gate must not mention \(token)")
        }
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let shipped = shippedSwiftFiles()
        XCTAssertGreaterThan(shipped.count, 50)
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

        for path in [
            "QuackCode/Models/HarnessQuestionModels.swift",
            "QuackCode/Models/HarnessQuestionCodecs.swift",
            "QuackCode/Models/HarnessInteractiveProtocol.swift"
        ] {
            assertAbsent(pureForbiddenFlags, in: source(path), label: path)
        }

        let card = source("QuackCode/Chat/HarnessQuestionCard.swift")
        assertAbsent([
            "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "UNUserNotificationCenter"
        ], in: card, label: "HarnessQuestionCard.swift")

        for file in [
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift"
        ] {
            assertAbsent(sessionForbidden, in: source(file), label: file)
        }

        let demo = source("QuackCode/Support/HarnessDemoFixtures.swift")
        assertAbsent([
            "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
            "pendingQuestions", "harness.question"
        ], in: demo, label: "HarnessDemoFixtures.swift")
        XCTAssertTrue(demo.contains("ClaudeQuestionCodec.askUserQuestionToolName"))
    }

    func testHarnessChatModelsQuestionPersistenceAndEngineSource() throws {
        let models = source("QuackCode/Models/HarnessChatModels.swift")
        assertContains([
            "pendingQuestions",
            "case questionAsked",
            "case questionCancelled",
            "case questionAnswered",
            "case questionSkipped",
            "case questionExpired",
            "settleCurrentQuestion",
            "expirePendingQuestions",
            "pendingQuestionBatches",
            "questionAnswered",
            "questionSkipped",
            "questionExpired",
            "HarnessQuestionPersistence.expireOnLoad",
            "requestID.isEmpty",
            "static func load(defaults: UserDefaults = .standard, now: Date = Date())",
            "conversation.pendingQuestions.isEmpty",
            "case notice(String)",
            "case emptyOutput",
            "mutating func beginTurn(prompt: String, now: Date) -> Bool",
            "mutating func apply(_ event: HarnessStreamEvent, now: Date)",
            "private static func failure(forReason reason: String)"
        ], in: models, label: "HarnessChatModels.swift")

        let connection = source("QuackCode/Models/HarnessConnection.swift")
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: true"
        ], in: connection, label: "HarnessConnection.swift")
        XCTAssertEqual(connection.components(separatedBy: "supportsQuestions: true").count - 1, 3)
        XCTAssertFalse(connection.contains("supportsQuestions: false"))
        XCTAssertEqual(connection.components(separatedBy: "supportsMultiSelectQuestions: true").count - 1, 2)
        XCTAssertTrue(connection.contains("supportsMultiSelectQuestions: false"))

        let validationTests = source("Tests/QuackCodeCoreTests/HarnessConnectionValidationTests.swift")
        assertContains([
            "XCTAssertTrue(claude.supportsQuestions)",
            "XCTAssertTrue(claude.supportsMultiSelectQuestions)"
        ], in: validationTests, label: "HarnessConnectionValidationTests.swift")
    }

    func testClaudeHarnessDecoderAndCodecSources() {
        let claude = source("QuackCode/Models/ClaudeHarness.swift")
        assertContains([
            "sawInit",
            "pendingControlWrites",
            "drainPendingControlWrites()",
            "ClaudeQuestionCodec.parseControlRequest(",
            "\"control_request\"",
            "\"control_cancel_request\"",
            ".questionAsked(batch)",
            ".questionCancelled(requestID:",
            "case .autoDeny"
        ], in: claude, label: "ClaudeHarness.swift")
        assertAbsent([
            "--input-format", "AskUserQuestion",
            "--dangerously-skip-permissions", "--allowedTools", "--continue",
            "case .questionAsked", "case .questionCancelled"
        ], in: claude, label: "ClaudeHarness.swift")

        let codecs = source("QuackCode/Models/HarnessQuestionCodecs.swift")
        assertContains([
            "ClaudeQuestionCodec",
            "ClaudeControlRequestOutcome",
            "ClaudeInteractiveCommandBuilder",
            "ClaudeInteractiveInput",
            "ClaudeInteractiveFallback",
            "HarnessQuestionCopy",
            "static let secretMask = \"••••\"",
            "static let askUserQuestionToolName = \"AskUserQuestion\"",
            "static func answerValue(question: HarnessQuestion, answer: HarnessQuestionAnswer?) -> String",
            "# qc:claude-interactive",
            "-p --input-format stream-json --output-format stream-json --verbose --include-partial-messages",
            "--permission-mode",
            "--resume",
            "AskUserQuestion",
            "control_response",
            "updatedInput",
            "The user declined to answer.",
            "Tool approval is not available in this client.",
            "Questions unavailable",
            "Preguntas no disponibles"
        ], in: codecs, label: "HarnessQuestionCodecs.swift")

        let models = source("QuackCode/Models/HarnessQuestionModels.swift")
        XCTAssertTrue(models.contains("HarnessQuestionCopy.secretMask"))

        let protocolSource = source("QuackCode/Models/HarnessInteractiveProtocol.swift")
        assertContains([
            "struct HarnessProcessRequest: Equatable, Sendable",
            "enum HarnessProcessEvent: Equatable, Sendable",
            "protocol HarnessProcessHandle: AnyObject, Sendable",
            "func write(_ data: Data) async throws",
            "func close() async",
            "protocol HarnessProcessTransport: Sendable",
            "func start(_ request: HarnessProcessRequest, onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) -> HarnessProcessHandle",
            "case output(Data)",
            "case exited(Int)",
            "case missingSentinel",
            "case failed(HarnessRunError)"
        ], in: protocolSource, label: "HarnessInteractiveProtocol.swift")

        let codex = source("QuackCode/Models/CodexHarness.swift")
        assertContains([
            "drainPendingControlWrites()",
            "case claude(ClaudeStreamDecoder)",
            "case codex(CodexStreamDecoder)",
            "case antigravity(AntigravityStreamDecoder)",
            "enum HarnessStreamDecoderBox"
        ], in: codex, label: "CodexHarness.swift")
    }

    func testQuestionCardIdentifiersAccessibilityAndTheme() {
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
        XCTAssertFalse(card.contains("batch.questions[questionIndex]"))
        assertAbsent([
            "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "UNUserNotificationCenter"
        ], in: card, label: "HarnessQuestionCard.swift")
    }

    func testSessionModelPaneAndAppModelQuestionWiring() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertSessionModelTokens(session)
        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")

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
            XCTFail("Missing fallback ordering tokens in handleInteractiveTerminal")
        }
        XCTAssertTrue(terminal.contains("_ = decoder.drainPendingControlWrites()"))
        XCTAssertTrue(terminal.contains("engine = interactiveStartEngine ?? engine"))

        let fallbackEvents = block(startingAt: "private func applyFallbackEvents(", in: session)
        assertContains([
            ".questionAsked",
            ".questionCancelled",
            "engine.apply(",
            "_ = decoder.drainPendingControlWrites()"
        ], in: fallbackEvents, label: "applyFallbackEvents")
        XCTAssertFalse(fallbackEvents.contains("submitQuestion"))
        XCTAssertFalse(fallbackEvents.contains("questionBatches"))

        let fallbackRun = block(startingAt: "private func runOneShotFallback(", in: session)
        assertContains([
            "transportProvider(connection)",
            "fallbackScript",
            "HarnessCommandRequest(",
            "applyFallbackEvents("
        ], in: fallbackRun, label: "runOneShotFallback")

        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        assertContains([
            "HarnessQuestionsPanel(chat:",
            "chat.hasPendingQuestion",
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
        assertAbsent(sessionForbidden, in: pane, label: "HarnessChatPane")
        let statusText = block(startingAt: "private var statusText: String {", in: pane)
        let statusColor = block(startingAt: "private var statusColor: Color {", in: pane)
        for blockText in [statusText, statusColor] {
            if let pending = blockText.range(of: "chat.hasPendingQuestion"),
               let running = blockText.range(of: "chat.isRunning")
            {
                XCTAssertLessThan(pending.lowerBound, running.lowerBound)
            } else {
                XCTFail("Missing pending/running order in status helper")
            }
        }

        let appModel = source("QuackCode/Store/AppModel+Harness.swift")
        assertContains([
            "harnessProcessTransport(for:",
            "processTransportProvider:",
            "DemoHarnessProcessTransport(kind: connection.kind)"
        ], in: appModel, label: "AppModel+Harness.swift")
    }

    func testInteractiveRunnerAndDemoFixturesSource() {
        let runner = source("QuackCode/Networking/SSHCommandRunner.swift")
        assertContains([
            "HarnessProcessTransport",
            "func start(_ request: HarnessProcessRequest, onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) -> HarnessProcessHandle",
            "NIOSSHHandler(",
            "createChannel",
            "type == .session",
            "SSHChannelRequestEvent.ShellRequest(wantReply: true)",
            "CommandOutputFramer(",
            "SSHChannelData(type: .channel",
            "writeAndFlush",
            "func write(_ data: Data) async throws",
            "func close() async",
            "HarnessProcessHandle",
            ".connectionClosed",
            "request.script + \"\\n\"",
            "timeout",
            "func run(request: HarnessCommandRequest)",
            "HarnessCommandTransport"
        ], in: runner, label: "SSHCommandRunner.swift")
        assertAbsent(["PTYRequest", "requestPty", "print(", "NSLog(", "os_log(", "debugPrint("], in: runner, label: "SSHCommandRunner.swift")

        let demo = source("QuackCode/Support/HarnessDemoFixtures.swift")
        assertContains([
            "DemoHarnessProcessTransport",
            "ClaudeQuestionCodec.askUserQuestionToolName",
            "# qc:claude-interactive",
            "control_request",
            "control_response",
            "\"Voy a revisar. Respuestas: \\(joined)\"",
            "\"Voy a revisar. Pregunta omitida.\"",
            "claudeSessionID",
            "fileprivate static func jsonLine(_ object: [String: Any]) -> String",
            "HarnessRunError.unsupportedKind",
            "HarnessRunError.invalidChannel",
            "codexSessionID",
            "antigravityConfigOutput(",
            "claudeRunLines()"
        ], in: demo, label: "HarnessDemoFixtures.swift")
        assertAbsent([
            "AskUserQuestion", "HarnessQuestionCard", "HarnessQuestionBatch",
            "pendingQuestions", "harness.question",
            "TurnNotifier", "print(", "NSLog(", "os_log(", "debugPrint("
        ], in: demo, label: "HarnessDemoFixtures.swift")
    }

    func testReadmeHelpDocsSelfCheckAndSelfCheckTestsMirror() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        assertContains([
            "id: 15,",
            "symbol: \"hammer\"",
            "titleES: \"Claude Code\"",
            "titleEN: \"Claude Code\"",
            "id: 18,",
            "symbol: \"questionmark.bubble\"",
            "titleES: \"Preguntas de los arneses\"",
            "titleEN: \"Harness questions\""
        ], in: help, label: "HelpSheet.swift")
        let topic15 = slice(from: "id: 15,", to: "\n        )", in: help)
        assertContains([
            "Arneses CLI", "CLI harnesses", "stream-json", "--resume",
            "Return", "S8", "S11", "/demo", "SSH",
            "preguntas", "questions", "permisos", "permissions",
            "configuración", "configuration", "sesiones nativas", "native sessions",
            "preguntas interactivas", "interactive questions",
            "se deniegan automáticamente", "denied automatically"
        ], in: topic15, label: "Help topic 15")
        let topic18 = slice(from: "id: 18,", to: "\n        )", in: help)
        assertContains([
            "Siguiente", "Next", "Enviar", "Submit", "Omitir", "Skip",
            "parar", "stop", "pestaña", "tab switches", "caducada", "expired",
            "secretas", "Secret answers", "••••",
            "S8", "S9", "S10", "S11", "Claude Code", "Codex", "Antigravity",
            "aprobaciones", "approvals", "notificaciones", "completion notifications"
        ], in: topic18, label: "Help topic 18")
        let id14 = try XCTUnwrap(help.range(of: "id: 14,"))
        let id15 = try XCTUnwrap(help.range(of: "id: 15,"))
        let id16 = try XCTUnwrap(help.range(of: "id: 16,"))
        let id17 = try XCTUnwrap(help.range(of: "id: 17,"))
        let id18 = try XCTUnwrap(help.range(of: "id: 18,"))
        XCTAssertLessThan(id14.lowerBound, id15.lowerBound)
        XCTAssertLessThan(id15.lowerBound, id16.lowerBound)
        XCTAssertLessThan(id16.lowerBound, id17.lowerBound)
        XCTAssertLessThan(id17.lowerBound, id18.lowerBound)
        XCTAssertTrue(help.contains("titleES: \"Claude Code\""))
        XCTAssertTrue(help.contains("titleES: \"Codex\""))
        XCTAssertTrue(help.contains("titleES: \"Antigravity\""))

        let readme = source("README.md")
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        assertContains([
            "Arneses CLI", "CLI harnesses", "Claude Code", "Codex", "Antigravity",
            "S5", "S8", "interactive questions", "no harness chat",
            "no interactive questions", "API assumptions and known limitations",
            "#### Claude Code (S5)", "#### Codex (S6)", "#### Antigravity (S7)",
            "end-of-options", "no live binary", "no completion notifications",
            "S7 adds", "Antigravity adapter", "S6 adds", "Codex adapter",
            "S9", "S10", "S11", "never", "auth.json", "--continue",
            "question card", "harness.question.card", "options and descriptions",
            "multi-select", "Type your own answer", "Next", "Submit", "Skip", "Stop",
            "tab switches", "expired", "secret", "••••", "never saved",
            "--input-format stream-json", "control_request", "control_response",
            "fallback", "questions unavailable", "--permission-prompt-tool",
            "--dangerously-skip-permissions", "#24594", "no approval UI", "auto-denied",
            "S8 adds interactive questions",
            "interactive questions are available from S8", "denied automatically"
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
            "S5", "S6/S7", "S8", "S9", "S10", "S11", "Claude Code", "Codex", "Antigravity",
            "pending questions expire", "never saved", "no approval UI"
        ], in: known, label: "README Known limitations")

        let doc = source("Docs/harness-and-git-cli.md")
        assertContains([
            "### Sprint 1", "### Sprint 2", "### Sprint 3", "### Sprint 4",
            "Parsed 22 files, 0 failures", "12 modified tracked", "37 untracked",
            "### Sprint 5", "F5", "682", "724", "Parsed 28 files, 0 failures",
            "14 modified tracked", "49 untracked", "no S6 work included",
            "end-of-options", "no live binary", "### Sprint 6", "F6", "757",
            "55 untracked", "Parsed 18 files, 0 failures", "head -c 524289", "ls -t",
            "no S7 work included", "### Sprint 7", "F7", "786",
            "Parsed 19 files, 0 failures", "60 untracked", "no S8 work included",
            "### Sprint 8", "F8",
            "HarnessQuestionModelsTests", "HarnessQuestionQueueTests",
            "ClaudeQuestionCodecTests", "HarnessInteractiveTransportTests",
            "HarnessQuestionSourceTests", "ClaudeStreamDecoderTests",
            "HarnessChatSourceTests", "HarnessDemoTests",
            "HarnessConnectionValidationTests", "GitCLISourceTests", "SelfCheckTests",
            "825", "Parsed 27 files, 0 failures", "14 modified tracked", "69 untracked",
            "Unverified", "uncommitted", "### Sprint history",
            "no S9 work included", "AskUserQuestion", "--input-format stream-json",
            "control_request", "control_response", "--permission-prompt-tool",
            "#24594", "S9", "S10", "S11"
        ], in: doc, label: "Docs/harness-and-git-cli.md")
        XCTAssertFalse(doc.contains("S4 CLI harness connections are not started"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Preguntas de Claude: codec y cola\", \"Claude questions: codec and queue\"))",
            in: selfCheck
        )
        assertContains([
            "ClaudeQuestionCodec.parseControlRequest(",
            "ClaudeQuestionCodec.encodeAllow(",
            "HarnessQuestionQueue()",
            "enqueue(",
            "settle(",
            "ClaudeInteractiveFallback.shouldUseOneShot("
        ], in: check, label: "SelfCheck Claude questions block")
        XCTAssertFalse(check.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testClaudeQuestionsCheckIsPresentAndPasses() {", in: tests)
        assertContains([
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Preguntas de Claude: codec y cola",
            "Claude questions: codec and queue"
        ], in: method, label: "SelfCheckTests Claude questions method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testClaudeQuestionsCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
        for existing in [
            "func testEveryInternalCheckPasses() {",
            "func testHarnessCheckIsPresentAndPasses() {",
            "func testClaudeHarnessCheckIsPresentAndPasses() {",
            "func testCodexHarnessCheckIsPresentAndPasses() {",
            "func testAntigravityHarnessCheckIsPresentAndPasses() {"
        ] {
            XCTAssertTrue(tests.contains(existing), "Missing existing SelfCheckTests method \(existing)")
        }
    }

    func testQAInteractiveOrderingTerminalDedupeSyncClearAndStopCleanupSource() {
        let protocolSource = source("QuackCode/Models/HarnessInteractiveProtocol.swift")
        assertContains([
            "struct HarnessInteractiveTurnCoordinator: Equatable, Sendable",
            "struct HarnessProcessStartLifecycle: Equatable, Sendable"
        ], in: protocolSource, label: "HarnessInteractiveProtocol.swift")

        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "HarnessInteractiveTurnCoordinator",
            "interactiveTurn.beginInteractiveTurn()",
            "interactiveTurn.receive(",
            "interactiveTurn.beginQuestionResponseWrite()",
            "interactiveTurn.endQuestionResponseWrite()",
            "interactiveTurn.claimInteractiveTerminal(",
            "interactiveTurn.finishInteractiveTurn()",
            "processInteractiveEvent(",
            "private func clearInteractiveTurnState()",
            "clearInteractiveTurnState()",
            "if !isRunning || questionBatches.isEmpty",
            "let deferred = self.interactiveTurn.endQuestionResponseWrite()"
        ], in: session, label: "HarnessChatSessionModel.swift")
        let stop = block(startingAt: "func stop() {", in: session)
        assertContains([
            "clearInteractiveTurnState()",
            "interactiveTurn.finishInteractiveTurn()"
        ], in: stop, label: "HarnessChatSessionModel.stop")
        let finish = block(startingAt: "private func finishTerminal(", in: session)
        assertContains(["clearInteractiveTurnState()"], in: finish, label: "HarnessChatSessionModel.finishTerminal")
        let cleanup = block(startingAt: "private func clearInteractiveTurnState()", in: session)
        assertContains([
            "interactiveDecoder = nil",
            "interactiveStartEngine = nil",
            "interactiveFallbackScript = nil",
            "interactiveNonce = nil",
            "interactivePassword = \"\"",
            "interactiveConnection = nil"
        ], in: cleanup, label: "HarnessChatSessionModel.clearInteractiveTurnState")
        let sync = block(startingAt: "private func sync() {", in: session)
        assertContains(["if !isRunning || questionBatches.isEmpty"], in: sync, label: "HarnessChatSessionModel.sync")

        let runner = source("QuackCode/Networking/SSHCommandRunner.swift")
        assertContains([
            "private var lifecycle = HarnessProcessStartLifecycle()",
            "guard !isFinished, lifecycle.begin() else { return }",
            "let startTask = Task { @MainActor in",
            "handle.setStartTask(startTask)",
            "guard handle.attach(session) else { return }",
            "func attach(_ session: SSHInteractiveSession) -> Bool",
            "guard !closed else",
            "session.close()",
            "startTask?.cancel()",
            "lifecycle.advance(to: .authenticating)",
            "lifecycle.advance(to: .openingChannel)",
            "lifecycle.advance(to: .openingShell)",
            "lifecycle.beginWritingScript()",
            "lifecycle.markReady()",
            "lifecycle.isClosed",
            "guard !isFinished, !Task.isCancelled, !lifecycle.isClosed else"
        ], in: runner, label: "SSHCommandRunner.swift")
        assertAbsent(["PTYRequest", "requestPty", "print(", "NSLog(", "os_log(", "debugPrint("], in: runner, label: "SSHCommandRunner.swift")

        let docs = source("Docs/harness-and-git-cli.md")
        assertContains(["S8-E1", "S8-E2", "S8-E3", "S8-E4", "S8-E5", "829"], in: docs, label: "Docs/harness-and-git-cli.md")
    }

    func testCodexAppServerSharesS8CoordinatorAndQuestionCardAnchors() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertSessionModelTokens(session)
        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")
        assertContains([
            "HarnessInteractiveTurnCoordinator",
            "interactiveTurn.beginQuestionResponseWrite()",
            "private func processDeferredQuestionEvents(",
            "connection?.kind == .codex",
            "processCodexAppServerEvent(event, token: token)",
            "processInteractiveEvent(event, token: token)",
            "CodexQuestionCodec.encodeAnswer(",
            "CodexQuestionCodec.encodeSkip(",
            "codexAppServerDriver = nil"
        ], in: session, label: "HarnessChatSessionModel.swift")
        let replayCall = "processDeferredQuestionEvents(deferred, token: token)"
        let replayCount = session.components(separatedBy: replayCall).count - 1
        XCTAssertGreaterThanOrEqual(replayCount, 2, "Both write success and retry replay must use the kind-aware dispatcher")
        let submit = block(startingAt: "func submitQuestion(", in: session)
        assertContains([
            "switch batch.source",
            "case .claudeControlRequest",
            "case .codexServerRequest",
            "case .acpElicitation",
            "ClaudeQuestionCodec.encodeAllow(",
            "CodexQuestionCodec.encodeAnswer("
        ], in: submit, label: "HarnessChatSessionModel.submitQuestion")
        let skip = block(startingAt: "func skipCurrentQuestion(", in: session)
        assertContains([
            "switch batch.source",
            "case .claudeControlRequest",
            "case .codexServerRequest",
            "case .acpElicitation",
            "ClaudeQuestionCodec.encodeDeny(",
            "CodexQuestionCodec.encodeSkip("
        ], in: skip, label: "HarnessChatSessionModel.skipCurrentQuestion")
        XCTAssertTrue(submit.contains("return"))
        XCTAssertTrue(skip.contains("return"))

        let card = source("QuackCode/Chat/HarnessQuestionCard.swift")
        assertContains([
            "harness.question.card",
            "isSecret",
            "SecureField(",
            "private var safeIndex: Int",
            ".id(batch.id)"
        ], in: card, label: "HarnessQuestionCard.swift")
        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        assertContains([
            "HarnessQuestionsPanel(chat:",
            "chat.hasPendingQuestion",
            "ComposerTextEditing.canSend(chat.draft) && !chat.isRunning && chat.connection != nil && !chat.hasPendingQuestion"
        ], in: pane, label: "HarnessChatPane.swift")
    }

    func testAntigravityACPSharedCoordinatorQuestionCardAndNumericValidationSource() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertSessionModelTokens(session)
        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")
        assertContains([
            "HarnessInteractiveTurnCoordinator",
            "interactiveTurn.beginQuestionResponseWrite()",
            "switch batch.source",
            "case .acpElicitation",
            "ACPQuestionCodec.encodeResponse(",
            "ACPQuestionCodec.encodeDecline(",
            "private func processDeferredQuestionEvents(",
            "connection?.kind == .antigravity",
            "processAntigravityACPEvent(event, token: token)",
            "processInteractiveEvent(event, token: token)",
            "acpDriver = nil",
            "acpWriteQueue.removeAll()",
            "acpWriteTask?.cancel()"
        ], in: session, label: "HarnessChatSessionModel.swift")
        let replayCall = "processDeferredQuestionEvents(deferred, token: token)"
        let replayCount = session.components(separatedBy: replayCall).count - 1
        XCTAssertGreaterThanOrEqual(replayCount, 2, "Both write success and retry replay must use the kind-aware dispatcher")
        let submit = block(startingAt: "func submitQuestion(", in: session)
        assertContains([
            "switch batch.source",
            "case .claudeControlRequest",
            "case .codexServerRequest",
            "case .acpElicitation",
            "ClaudeQuestionCodec.encodeAllow(",
            "CodexQuestionCodec.encodeAnswer(",
            "ACPQuestionCodec.encodeResponse("
        ], in: submit, label: "HarnessChatSessionModel.submitQuestion")
        let skip = block(startingAt: "func skipCurrentQuestion(", in: session)
        assertContains([
            "switch batch.source",
            "case .claudeControlRequest",
            "case .codexServerRequest",
            "case .acpElicitation",
            "ClaudeQuestionCodec.encodeDeny(",
            "CodexQuestionCodec.encodeSkip(",
            "ACPQuestionCodec.encodeDecline("
        ], in: skip, label: "HarnessChatSessionModel.skipCurrentQuestion")

        let card = source("QuackCode/Chat/HarnessQuestionCard.swift")
        assertContains([
            "ACPQuestionCodec.numericError(",
            "private var currentNumericError: String?",
            "harness.question.error",
            "OCTheme.amber",
            "OCPrimaryButtonStyle()",
            "OCSecondaryButtonStyle()",
            "OCTheme.tapTarget",
            "isSecret",
            "SecureField(",
            "private var safeIndex: Int",
            "guard !batch.questions.isEmpty else { return 0 }",
            "min(questionIndex, batch.questions.count - 1)",
            "if let question = currentQuestion",
            ".id(batch.id)"
        ], in: card, label: "HarnessQuestionCard.swift")
        assertAbsent([
            "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "UNUserNotificationCenter"
        ], in: card, label: "HarnessQuestionCard.swift")
    }


    func testCompletionNotificationHarnessQuestionBlockersAndCallbacksSource() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")
        assertContains([
            "CompletionNotificationGate(",
            "source: .harness(",
            "CompletionSourceKind(harnessKind: loadedConversation.kind)",
            "completionGate.apply(",
            "startCompletionTurn(",
            "feedCompletionEvents(",
            "feedCompletionFailure(",
            "syncQuestionCompletionSignals(",
            "startCodexTurnIfNeeded(",
            "startAntigravityACPTurnIfNeeded(",
            "drainCompletionEvents()",
            "drainCompletionEvents(",
            ".questionAsked(turnKey: key, batchID: id)",
            ".questionSettled(turnKey: key, batchID: id)",
            "CompletionNotificationNotice(",
            "onCompletionNotification?(notice)",
            "var onCompletionNotification: ((CompletionNotificationNotice) -> Void)?",
            "private(set) var lastCompletionDecision: CompletionNotificationDecision?"
        ], in: session, label: "HarnessChatSessionModel completion blockers")

        let stop = block(startingAt: "func stop() {", in: session)
        assertContains([
            ".mainCancelled(turnKey: key)",
            "completionTurnKey = nil",
            "lastCompletionDecision = nil",
            "turnToken += 1",
            "streamTask?.cancel()"
        ], in: stop, label: "HarnessChatSessionModel.stop")
        if let cancel = stop.range(of: ".mainCancelled(turnKey: key)"),
           let token = stop.range(of: "turnToken += 1") {
            XCTAssertLessThan(cancel.lowerBound, token.lowerBound)
        } else {
            XCTFail("Missing stop cancellation ordering anchors")
        }
        if let increment = stop.range(of: "turnToken += 1"),
           let finishInteractive = stop.range(of: "interactiveTurn.finishInteractiveTurn()"),
           let engineCancel = stop.range(of: "if engine.cancel(now: Date()) {"),
           let clearKey = stop.range(of: "completionTurnKey = nil"),
           let clearDecision = stop.range(of: "lastCompletionDecision = nil") {
            XCTAssertLessThan(increment.lowerBound, finishInteractive.lowerBound)
            XCTAssertLessThan(finishInteractive.lowerBound, engineCancel.lowerBound)
            XCTAssertLessThan(engineCancel.lowerBound, clearKey.lowerBound)
            XCTAssertLessThan(clearKey.lowerBound, clearDecision.lowerBound)
        } else {
            XCTFail("Missing stop cleanup ordering anchors")
        }
        let stopAgain = block(startingAt: "func stop() {", in: session)
        XCTAssertTrue(stopAgain.contains("streamTask?.cancel()"))

        let writeResponse = block(startingAt: "private func writeQuestionResponse(", in: session)
        assertContains([
            "self.engine.settleCurrentQuestion(response: response, now: Date())",
            "self.applyCompletionSignal(",
            ".questionSettled(turnKey: key, batchID: batch.id)",
            "self.questionWriteAttempts.removeValue(forKey: batch.id)"
        ], in: writeResponse, label: "HarnessChatSessionModel.writeQuestionResponse")
        if let settle = writeResponse.range(of: ".questionSettled(turnKey: key, batchID: batch.id)"),
           let remove = writeResponse.range(of: "self.questionWriteAttempts.removeValue(forKey: batch.id)") {
            XCTAssertLessThan(settle.lowerBound, remove.lowerBound)
        } else {
            XCTFail("Missing question settle ordering anchors")
        }

        let failure = block(startingAt: "private func handleQuestionWriteFailure(", in: session)
        assertContains([
            "let previousQuestions = engine.pendingQuestionBatches",
            "_ = engine.expirePendingQuestions(now: Date())",
            "syncQuestionCompletionSignals(previous: previousQuestions, token: token)",
            "finishTerminal(engine.fail(failure, now: Date()), token: token)"
        ], in: failure, label: "HarnessChatSessionModel.handleQuestionWriteFailure")
        XCTAssertFalse(failure.contains(".mainFailed(turnKey:"))

        let interactiveEvent = block(startingAt: "private func processInteractiveEvent(", in: session)
        assertContains([
            "let previousQuestions = engine.pendingQuestionBatches",
            "syncQuestionCompletionSignals(previous: previousQuestions, token: token)",
            "let completionEvents = decoder.drainCompletionEvents()",
            "feedCompletionEvents(completionEvents, token: token)"
        ], in: interactiveEvent, label: "HarnessChatSessionModel.processInteractiveEvent")
        if let sync = interactiveEvent.range(of: "syncQuestionCompletionSignals(previous: previousQuestions, token: token)"),
           let drain = interactiveEvent.range(of: "let completionEvents = decoder.drainCompletionEvents()"),
           let feed = interactiveEvent.range(of: "feedCompletionEvents(completionEvents, token: token)") {
            XCTAssertLessThan(sync.lowerBound, drain.lowerBound)
            XCTAssertLessThan(drain.lowerBound, feed.lowerBound)
        } else {
            XCTFail("Missing interactive drain ordering anchors")
        }

        let terminal = block(startingAt: "private func handleInteractiveTerminal(", in: session)
        assertContains([
            "feedCompletionFailure(",
            ".failed(error.localizedDescription)",
            ".failed(\"missing-exit\")",
            "syncQuestionCompletionSignals(previous: previousQuestions, token: token)",
            "let completionEvents = decoder.drainCompletionEvents()",
            "feedCompletionEvents(completionEvents, token: token)"
        ], in: terminal, label: "HarnessChatSessionModel.handleInteractiveTerminal")
        if let sync = terminal.range(of: "syncQuestionCompletionSignals(previous: previousQuestions, token: token)"),
           let drain = terminal.range(of: "let completionEvents = decoder.drainCompletionEvents()"),
           let feed = terminal.range(of: "feedCompletionEvents(completionEvents, token: token)") {
            XCTAssertLessThan(sync.lowerBound, drain.lowerBound)
            XCTAssertLessThan(drain.lowerBound, feed.lowerBound)
        } else {
            XCTFail("Missing terminal drain ordering anchors")
        }

        let fallback = block(startingAt: "private func runOneShotFallback(", in: session)
        assertContains([
            "let previousQuestions = self.engine.pendingQuestionBatches",
            "self.syncQuestionCompletionSignals(previous: previousQuestions, token: token)",
            "self.feedCompletionEvents(decoder.drainCompletionEvents(), token: token)"
        ], in: fallback, label: "HarnessChatSessionModel.runOneShotFallback")

        let claude = source("QuackCode/Models/ClaudeHarness.swift")
        assertContains([
            "drainCompletionEvents()",
            "parent_tool_use_id",
            "isSidechain",
            "subagentStarted(id:",
            "subagentFinished(id:",
            "parentWoke",
            "questionAsked(batchID:",
            "questionSettled(batchID:",
            "permissionRequested(id:",
            "permissionResolved(id:",
            "mainFinalCompleted",
            "mainFailed",
            "mainCancelled",
            "sawMainSuccessResult"
        ], in: claude, label: "ClaudeHarness completion signals")
    }

}
