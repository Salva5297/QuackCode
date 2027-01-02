import Foundation
import XCTest

final class CodexQuestionSourceTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private let pureCodexForbidden = [
        "--dangerously-bypass-approvals-and-sandbox",
        "--dangerously-skip-permissions",
        "--allow-dangerously-skip-permissions",
        "danger-full-access",
        "--full-auto",
        "--approve-for-me",
        "--trust",
        "--skip-git-repo-check",
        "--continue",
        "--allowedTools",
        "--permission-prompt-tool",
        "--listen",
        "ws://",
        "unix://",
        "auth.json",
        "AskUserQuestion",
        "print(",
        "NSLog(",
        "os_log(",
        "debugPrint(",
        "Keychain",
        "Relay",
        "TurnNotifier",
        "UNUserNotificationCenter",
        "UserDefaults",
        "FileManager",
        "Process(",
        "URLSession"
    ]

    private let demoS8Forbidden = [
        "AskUserQuestion",
        "HarnessQuestionCard",
        "HarnessQuestionBatch",
        "pendingQuestions",
        "harness.question",
        "TurnNotifier",
        "UNUserNotificationCenter",
        "announceTurnEnd",
        "scheduleLocalRelays",
        "print(",
        "NSLog(",
        "os_log(",
        "debugPrint("
    ]

    private let sessionForbidden = [
        "TurnNotifier",
        "UNUserNotificationCenter",
        "announceTurnEnd",
        "scheduleLocalRelays",
        "Relay",
        "harness.question",
        "AskUserQuestion",
        "HarnessQuestionCard",
        "HarnessQuestionBatch",
        "pendingQuestions",
        "Keychain",
        "print(",
        "NSLog(",
        "os_log(",
        "debugPrint("
    ]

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

    // MARK: - 1. Package, capabilities and frozen scope

    func testPackageCapabilitiesAndFrozenScopeRegistration() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        let codex = try XCTUnwrap(core.range(of: "\"Models/CodexHarness.swift\""))
        let appServer = try XCTUnwrap(core.range(of: "\"Models/CodexAppServer.swift\""))
        let antigravity = try XCTUnwrap(core.range(of: "\"Models/AntigravityHarness.swift\""))
        XCTAssertLessThan(codex.lowerBound, appServer.lowerBound)
        XCTAssertLessThan(appServer.lowerBound, antigravity.lowerBound)
        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertFalse(exclude.contains("Models/CodexAppServer.swift"))
        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for token in ["CodexAppServer.swift", "CodexAppServerTests.swift", "CodexQuestionCodecTests.swift"] {
            XCTAssertFalse(linuxGate.contains(token), "Linux gate must not mention \(token)")
        }
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let connection = source("QuackCode/Models/HarnessConnection.swift")
        let capabilities = slice(
            from: "var capabilities: HarnessCapabilities? {",
            to: "var postures: [HarnessPosture]",
            in: connection
        )
        let claudeCapabilities = slice(from: "case .claudeCode:", to: "case .codex:", in: capabilities)
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: true"
        ], in: claudeCapabilities, label: "HarnessConnection.claudeCode")
        let codexCapabilities = slice(from: "case .codex:", to: "case .antigravity:", in: capabilities)
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: false"
        ], in: codexCapabilities, label: "HarnessConnection.codex")
        let antigravityCapabilities = slice(from: "case .antigravity:", to: "case .openCode:", in: capabilities)
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: true"
        ], in: antigravityCapabilities, label: "HarnessConnection.antigravity")

        let openCodeCapabilities = slice(from: "case .openCode:", to: "case .localModel:", in: capabilities)
        assertContains([
            "supportsQuestions: true",
            "supportsMultiSelectQuestions: true",
            "defaultCommand: \"opencode\""
        ], in: openCodeCapabilities, label: "HarnessConnection.openCode")
        let validation = source("Tests/QuackCodeCoreTests/HarnessConnectionValidationTests.swift")
        assertContains([
            "XCTAssertTrue(claude.supportsQuestions)",
            "XCTAssertTrue(claude.supportsMultiSelectQuestions)",
            "XCTAssertTrue(codex.supportsQuestions)",
            "XCTAssertFalse(codex.supportsMultiSelectQuestions)",
            "XCTAssertTrue(antigravity.supportsQuestions)",
            "XCTAssertTrue(antigravity.supportsMultiSelectQuestions)"
        ], in: validation, label: "HarnessConnectionValidationTests")

        let scope = source("Tests/QuackCodeCoreTests/GitCLISourceTests.swift")
        assertContains([
            "QuackCode/Models/CodexAppServer.swift",
            "Tests/QuackCodeCoreTests/CodexAppServerTests.swift",
            "Tests/QuackCodeCoreTests/CodexQuestionCodecTests.swift",
            "Tests/QuackCodeCoreTests/CodexAppServerDriverTests.swift",
            "Tests/QuackCodeCoreTests/CodexQuestionSourceTests.swift"
        ], in: scope, label: "GitCLISourceTests")
    }

    // MARK: - 2. Pure source and forbidden tokens

    func testCodexAppServerPureSourceAndForbiddenTokens() {
        let appServer = source("QuackCode/Models/CodexAppServer.swift")
        assertContains([
            "enum CodexAppServerMessage: Equatable, Sendable",
            "case request(id: JSONValue, method: String, params: JSONValue?)",
            "case notification(method: String, params: JSONValue?)",
            "case response(id: JSONValue, result: JSONValue)",
            "case error(id: JSONValue, code: Int, message: String)",
            "enum CodexAppServerCodec",
            "static let methodNotFoundCode = -32601",
            "static let invalidParamsCode = -32602",
            "static func encodeRequest(id: JSONValue, method: String, params: JSONValue?) -> Data",
            "static func encodeNotification(method: String, params: JSONValue?) -> Data",
            "static func encodeResult(id: JSONValue, result: JSONValue) -> Data",
            "static func encodeError(id: JSONValue, code: Int, message: String) -> Data",
            "static func decode(_ value: JSONValue) -> CodexAppServerMessage?",
            "struct CodexAppServerLineFramer: Equatable, Sendable",
            "private(set) var malformedLineCount",
            "init()",
            "struct CodexAppServerStep: Equatable, Sendable",
            "enum CodexAppServerTerminal: Equatable, Sendable",
            "struct CodexAppServerDriver: Sendable",
            "private(set) var sawTurnStarted",
            "mutating func start() -> [Data]",
            "mutating func consume(_ data: Data, now: Date = Date(timeIntervalSince1970: 0)) -> CodexAppServerStep",
            "mutating func interrupt() -> Data?",
            "enum CodexServerRequestOutcome: Equatable, Sendable",
            "enum CodexAppServerCopy",
            "enum CodexQuestionCodec",
            "static func parseServerRequest(",
            "static func parseRequestUserInput(",
            "static func requestIDString(_ value: JSONValue) -> String?",
            "static func answerValue(question: HarnessQuestion, answer: HarnessQuestionAnswer?) -> String",
            "static func encodeAnswer(batch: HarnessQuestionBatch, response: HarnessQuestionResponse) -> Data",
            "static func encodeSkip(batch: HarnessQuestionBatch) -> Data",
            "\"initialize\"",
            "\"initialized\"",
            "\"thread/start\"",
            "\"thread/resume\"",
            "\"turn/start\"",
            "\"turn/interrupt\"",
            "\"item/tool/requestUserInput\"",
            "\"item/commandExecution/requestApproval\"",
            "\"item/fileChange/requestApproval\"",
            "\"item/permissions/requestApproval\"",
            "\"mcpServer/elicitation/request\"",
            "\"serverRequest/resolved\"",
            "\"item/agentMessage/delta\"",
            "\"turn/completed\"",
            "\"turn/failed\"",
            "\"experimentalApi\"",
            "\"approvalPolicy\"",
            "\"sandboxPolicy\"",
            "\"readOnly\"",
            "\"workspaceWrite\"",
            "\"decline\"",
            "\"never\"",
            "\"answers\"",
            "allowsMultiple: false",
            "isOther",
            "isSecret",
            "HarnessQuestionBatch",
            "-32601",
            "-32602"
        ], in: appServer, label: "CodexAppServer.swift")

        XCTAssertFalse(pureCodexForbidden.contains("HarnessQuestionBatch"))
        assertAbsent(pureCodexForbidden, in: appServer, label: "CodexAppServer.swift")
        XCTAssertEqual(matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: appServer), 0)
        assertAbsent(["abc-123"], in: appServer, label: "CodexAppServer.swift")

        let codex = source("QuackCode/Models/CodexHarness.swift")
        assertAbsent(pureCodexForbidden, in: codex, label: "CodexHarness.swift")
        XCTAssertEqual(matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: codex), 0)
        assertContains([
            "static func appServer(connection: HarnessConnection, nonce: String) -> String",
            "# qc:codex-app-server",
            "app-server; printf",
            "__QC_DONE_",
            "enum CodexAppServerFallback",
            "static func shouldUseExec(",
            "!sawTurnStarted && !cancelled && !askedQuestion && !alreadyFellBack",
            "exec --json --sandbox",
            "static func run(prompt: String, connection: HarnessConnection, resumeSessionID: String?, nonce: String) -> Result<String, CodexPromptError>",
            "struct CodexStreamDecoder",
            "enum HarnessStreamDecoderBox"
        ], in: codex, label: "CodexHarness.swift")
    }

    // MARK: - 3. Session model branch and shared queue

    func testSessionModelCodexAppServerBranchAndSharedQuestionQueueSource() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "runCodexAppServer(",
            "handleCodexAppServerEvent(",
            "processCodexAppServerEvent(",
            "handleCodexAppServerTerminal(",
            "runCodexOneShotFallback(",
            "CodexAppServerDriver(",
            "CodexHarnessCommandBuilder.appServer(",
            "CodexAppServerFallback.shouldUseExec(",
            "CodexQuestionCodec.encodeAnswer(",
            "CodexQuestionCodec.encodeSkip(",
            "writeCodexAppServerLines(",
            "closeInteractiveSession(interrupt:",
            "interrupt()",
            "codexAppServerDriver = nil",
            "engine = interactiveStartEngine ?? engine",
            "CodexStreamDecoder()",
            ".codex(",
            "private func processDeferredQuestionEvents(",
            "connection?.kind == .codex",
            "processCodexAppServerEvent(event, token: token)",
            "processInteractiveEvent(event, token: token)"
        ], in: session, label: "HarnessChatSessionModel.swift")

        let replayCall = "processDeferredQuestionEvents(deferred, token: token)"
        XCTAssertGreaterThanOrEqual(
            session.components(separatedBy: replayCall).count - 1,
            2,
            "writeQuestionResponse success and retry replay must both use the per-kind dispatcher"
        )

        assertContains([
            "ClaudeInteractiveCommandBuilder.interactiveRun(connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "ClaudeHarnessCommandBuilder.run(prompt: prompt, connection: connection, resumeSessionID: engine.conversation.nativeSessionID, nonce: nonce)",
            "ClaudeInteractiveInput.userMessage(prompt: prompt)",
            "processTransport.start(",
            "try await handle.write(",
            "handle?.close()",
            "HarnessStreamDecoderBox",
            "ClaudeStreamDecoder()",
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
        ], in: session, label: "HarnessChatSessionModel.swift S8 tokens")

        let submit = block(startingAt: "func submitQuestion(", in: session)
        assertContains([
            "switch batch.source",
            "case .claudeControlRequest",
            "case .codexServerRequest",
            "case .acpElicitation",
            "ClaudeQuestionCodec.encodeAllow(",
            "CodexQuestionCodec.encodeAnswer("
        ], in: submit, label: "HarnessChatSessionModel.submitQuestion")
        XCTAssertTrue(submit.contains("return"))
        let skip = block(startingAt: "func skipCurrentQuestion(", in: session)
        assertContains([
            "switch batch.source",
            "case .claudeControlRequest",
            "case .codexServerRequest",
            "case .acpElicitation",
            "ClaudeQuestionCodec.encodeDeny(",
            "CodexQuestionCodec.encodeSkip("
        ], in: skip, label: "HarnessChatSessionModel.skipCurrentQuestion")
        XCTAssertTrue(skip.contains("return"))

        let claudeTerminal = block(startingAt: "private func handleInteractiveTerminal(", in: session)
        if let fallback = claudeTerminal.range(of: "ClaudeInteractiveFallback.shouldUseOneShot("),
           let finish = claudeTerminal.range(of: "decoder.finish(exitCode:"),
           let engineFinish = claudeTerminal.range(of: "engine.finish("),
           let engineFail = claudeTerminal.range(of: "engine.fail(")
        {
            XCTAssertLessThan(fallback.lowerBound, finish.lowerBound)
            XCTAssertLessThan(fallback.lowerBound, engineFinish.lowerBound)
            XCTAssertLessThan(fallback.lowerBound, engineFail.lowerBound)
        } else {
            XCTFail("Claude fallback ordering anchors missing")
        }

        let fallbackEvents = block(startingAt: "private func applyFallbackEvents(", in: session)
        assertContains([
            ".questionAsked",
            ".questionCancelled",
            "engine.apply(",
            "_ = decoder.drainPendingControlWrites()"
        ], in: fallbackEvents, label: "applyFallbackEvents")
        XCTAssertFalse(fallbackEvents.contains("submitQuestion"))
        XCTAssertFalse(fallbackEvents.contains("questionBatches"))

        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")
    }

    // MARK: - 4. Fallback, Stop, forbidden arrays and secret safety

    func testFallbackNoCardStopInterruptAndSecretSafetySource() {
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        let send = block(startingAt: "func send() {", in: session)
        if let codexRun = send.range(of: "CodexHarnessCommandBuilder.run"),
           let appServer = send.range(of: "CodexHarnessCommandBuilder.appServer("),
           let invalid = send.range(of: ".invalidPrompt"),
           let begin = send.range(of: "engine.beginTurn(prompt: prompt, now: Date())")
        {
            XCTAssertLessThan(codexRun.lowerBound, begin.lowerBound)
            XCTAssertLessThan(appServer.lowerBound, begin.lowerBound)
            XCTAssertLessThan(invalid.lowerBound, begin.lowerBound)
        } else {
            XCTFail("send() must build Codex scripts and reject invalid prompts before beginTurn")
        }
        if let begin = send.range(of: "engine.beginTurn(prompt: prompt, now: Date())"),
           let codexBranch = send.range(of: "runCodexAppServer(")
        {
            XCTAssertLessThan(begin.lowerBound, codexBranch.lowerBound)
        } else {
            XCTFail("Codex app-server branch must run after beginTurn")
        }

        let run = block(startingAt: "private func runCodexAppServer(", in: session)
        assertContains([
            "HarnessProcessRequest(",
            "password: connection.isDemo ? \"\" : password",
            "timeout: 15",
            "processTransportProvider(connection)",
            "CodexAppServerDriver(",
            "interactiveTurn.beginInteractiveTurn()",
            "interactiveStartEngine = engine",
            "try await handle.write(initializeLine)",
            "catch let error as HarnessRunError",
            "catch is CancellationError",
            "HarnessRunError.cancelled",
            "HarnessRunError.connectionClosed",
            "handleCodexAppServerTerminal("
        ], in: run, label: "runCodexAppServer")

        let writeQueue = block(startingAt: "private func writeCodexAppServerLines(", in: session)
        assertContains([
            "codexWriteQueue.append(contentsOf: lines)",
            "codexWriteTask = Task { @MainActor [weak self] in",
            "guard let self else { return }",
            "await self.drainCodexWriteQueue(token: token)"
        ], in: writeQueue, label: "writeCodexAppServerLines")
        let drain = block(startingAt: "private func drainCodexWriteQueue(", in: session)
        assertContains([
            "while !codexWriteQueue.isEmpty",
            "try await handle.write(next)",
            "codexWriteQueue.removeAll()",
            "catch let error as HarnessRunError",
            "catch is CancellationError",
            "HarnessRunError.cancelled",
            "HarnessRunError.connectionClosed",
            "handleCodexAppServerTerminal("
        ], in: drain, label: "drainCodexWriteQueue")

        let fallbackRun = block(startingAt: "private func runCodexOneShotFallback(", in: session)
        assertContains([
            "transportProvider(connection)",
            "HarnessCommandRequest(",
            ".codex(CodexStreamDecoder())",
            "applyFallbackEvents("
        ], in: fallbackRun, label: "runCodexOneShotFallback")
        XCTAssertFalse(fallbackRun.contains("submitQuestion"))
        XCTAssertFalse(fallbackRun.contains("questionBatches"))

        let terminal = block(startingAt: "private func handleCodexAppServerTerminal(", in: session)
        if let fallback = terminal.range(of: "CodexAppServerFallback.shouldUseExec("),
           let engineFinish = terminal.range(of: "engine.finish("),
           let engineFail = terminal.range(of: "engine.fail(")
        {
            XCTAssertLessThan(fallback.lowerBound, engineFinish.lowerBound)
            XCTAssertLessThan(fallback.lowerBound, engineFail.lowerBound)
        } else {
            XCTFail("Codex fallback decision must precede engine finish/fail")
        }
        assertContains([
            "CodexAppServerFallback.shouldUseExec(",
            "claimInteractiveTerminal(",
            "engine = interactiveStartEngine ?? engine",
            "HarnessQuestionCopy.questionsUnavailableES",
            "HarnessQuestionCopy.questionsUnavailableEN",
            "runCodexOneShotFallback(",
            "engine.finish(exitCode: 0",
            "engine.finish(exitCode: nil",
            "engine.fail(.missingSentinel",
            "engine.cancel(now: Date())",
            "HarnessChatFailure.from(error)"
        ], in: terminal, label: "handleCodexAppServerTerminal")
        XCTAssertFalse(terminal.contains("HarnessQuestionCard"))
        XCTAssertFalse(terminal.contains("submitQuestion"))
        XCTAssertFalse(terminal.contains("questionBatches"))

        let stop = block(startingAt: "func stop() {", in: session)
        assertContains([
            "streamTask?.cancel()",
            "interrupt()",
            "closeInteractiveSession(interrupt:",
            "clearInteractiveTurnState()",
            "interactiveTurn.finishInteractiveTurn()",
            "engine.cancel(now: Date())"
        ], in: stop, label: "HarnessChatSessionModel.stop")
        let close = block(startingAt: "private func closeInteractiveSession(", in: session)
        assertContains([
            "try await handle.write(interrupt)",
            "await handle.close()",
            "_ = await handle?.close()"
        ], in: close, label: "closeInteractiveSession")
        let cleanup = block(startingAt: "private func clearInteractiveTurnState()", in: session)
        assertContains([
            "interactiveDecoder = nil",
            "interactiveStartEngine = nil",
            "interactiveFallbackScript = nil",
            "interactiveNonce = nil",
            "interactivePassword = \"\"",
            "interactiveConnection = nil",
            "codexAppServerDriver = nil",
            "codexWriteQueue.removeAll()"
        ], in: cleanup, label: "clearInteractiveTurnState")
        let sync = block(startingAt: "private func sync() {", in: session)
        assertContains(["if !isRunning || questionBatches.isEmpty"], in: sync, label: "HarnessChatSessionModel.sync")
        XCTAssertFalse(sync.contains("abc-123"))

        let card = source("QuackCode/Chat/HarnessQuestionCard.swift")
        assertContains([
            "struct HarnessQuestionCard: View",
            "harness.question.card",
            "isSecret",
            "SecureField(",
            "private var safeIndex: Int",
            ".id(batch.id)"
        ], in: card, label: "HarnessQuestionCard.swift")
        assertAbsent([
            "Color(", "Color(hex:", ".shadow(",
            "OCTheme.mono(7", "OCTheme.mono(8", "OCTheme.mono(9",
            "print(", "NSLog(", "os_log(", "debugPrint(",
            "Keychain", "Relay", "TurnNotifier", "UNUserNotificationCenter"
        ], in: card, label: "HarnessQuestionCard.swift")

        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        assertContains([
            "chat.hasPendingQuestion",
            "harness.chat.questionPanel",
            "HarnessQuestionsPanel(chat: chat)",
            "ComposerTextEditing.canSend(chat.draft) && !chat.isRunning && chat.connection != nil && !chat.hasPendingQuestion"
        ], in: pane, label: "HarnessChatPane.swift")
        assertAbsent(sessionForbidden, in: pane, label: "HarnessChatPane.swift")
        assertAbsent(sessionForbidden, in: source("QuackCode/Views/HarnessConnectionDetailSheet.swift"), label: "HarnessConnectionDetailSheet.swift")
        assertAbsent(sessionForbidden, in: session, label: "HarnessChatSessionModel.swift")

        let demo = source("QuackCode/Support/HarnessDemoFixtures.swift")
        assertAbsent(demoS8Forbidden, in: demo, label: "HarnessDemoFixtures.swift")
        XCTAssertEqual(matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: demo), 0)
        assertContains([
            "# qc:codex-app-server",
            "# qc:codex-app-server-fallback",
            "CodexAppServerCodec.decode",
            "item/tool/requestUserInput",
            "item/commandExecution/requestApproval",
            "serverRequest/resolved",
            "Voy a revisar. Respuestas:",
            "Voy a revisar. Pregunta omitida.",
            "Aprobación denegada.",
            "demo: approval",
            "fileprivate static func jsonLine"
        ], in: demo, label: "HarnessDemoFixtures.swift")
        assertAbsent(["abc-123"], in: demo, label: "HarnessDemoFixtures.swift")

        assertAbsent(pureCodexForbidden, in: source("QuackCode/Models/CodexAppServer.swift"), label: "CodexAppServer.swift")
        assertAbsent(pureCodexForbidden, in: source("QuackCode/Models/CodexHarness.swift"), label: "CodexHarness.swift")
    }

    // MARK: - 5. Help, README, Docs, SelfCheck and SelfCheckTests

    func testHelpReadmeDocsSelfCheckAndSelfCheckTestsMirror() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        assertContains([
            "id: 16,",
            "symbol: \"terminal\"",
            "titleES: \"Codex\"",
            "titleEN: \"Codex\""
        ], in: help, label: "HelpSheet.swift")
        let topic = slice(from: "id: 16,", to: "\n        )", in: help)
        assertContains([
            "Arneses CLI", "CLI harnesses", "config.toml", "AGENTS.md",
            "codex exec --json", "--sandbox read-only", "workspace-write", "resume",
            "S9", "S11", "/demo", "SSH", "preguntas", "questions",
            "notificaciones", "completion notifications",
            "sesiones nativas", "native sessions",
            "codex app-server", "initialize", "initialized", "thread/start",
            "thread/resume", "turn/start", "turn/interrupt",
            "item/tool/requestUserInput", "aprobaciones", "approvals",
            "deniegan automáticamente", "denied automatically",
            "preguntas no disponibles", "questions unavailable"
        ], in: topic, label: "Help topic 16")
        for stale in [
            "los mensajes se envían con codex exec --json --sandbox read-only o workspace-write y se reanudan con resume",
            "messages run with codex exec --json --sandbox read-only or workspace-write and resume with resume",
            "La app-server y las preguntas llegan en S9",
            "The app-server and questions arrive in S9"
        ] {
            XCTAssertFalse(topic.contains(stale), "Help topic 16 keeps stale primary-path copy: \(stale)")
        }

        let readme = source("README.md")
        let section = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        assertContains([
            "Arneses CLI", "CLI harnesses", "Claude Code", "Codex", "Antigravity",
            "S5", "S8", "S9", "S10", "S11", "interactive questions",
            "no harness chat", "no interactive questions", "API assumptions and known limitations",
            "#### Claude Code (S5)", "#### Codex (S6)", "#### Antigravity (S7)",
            "end-of-options", "no live binary", "no completion notifications",
            "S7 adds", "Antigravity adapter", "S6 adds", "Codex adapter",
            "never", "auth.json", "--continue",
            "S8 adds interactive questions", "interactive questions are available from S8",
            "question card", "harness.question.card", "options and descriptions",
            "multi-select", "Type your own answer", "Next", "Submit", "Skip", "Stop",
            "tab switches", "expired", "secret", "••••", "never saved",
            "--input-format stream-json", "control_request", "control_response",
            "fallback", "questions unavailable", "--permission-prompt-tool",
            "--dangerously-skip-permissions", "#24594", "no approval UI", "auto-denied",
            "denied automatically",
            "codex exec --json", "--sandbox read-only", "workspace-write", "resume",
            "codex app-server", "thread/start", "thread/resume", "turn/start",
            "turn/interrupt", "item/tool/requestUserInput", "serverRequest/resolved",
            "approvalPolicy", "experimentalApi", "-32601", "-32602",
            "auto-declined", "S9 adds Codex app-server questions"
        ], in: section, label: "README harness section")
        let codexParagraph = slice(from: "#### Codex (S6)", to: "#### Antigravity (S7)", in: readme)
        assertFalse(
            codexParagraph.contains("Runs use `codex exec --json`"),
            "README Codex paragraph keeps stale exec primary-path sentence"
        )
        assertFalse(codexParagraph.contains("There is **no app-server**"), "README Codex paragraph keeps stale no-app-server copy")
        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        assertContains([
            "Harness connections", "password-only", "SFTP", "known_hosts",
            "S5", "S6/S7", "S8", "S9", "S10", "S11", "Claude Code", "Codex", "Antigravity",
            "S9 adds Codex app-server questions", "pending questions expire", "never saved", "no approval UI"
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
            "### Sprint 8", "F8", "825", "829", "Parsed 27 files, 0 failures",
            "69 untracked", "no S9 work included",
            "HarnessQuestionModelsTests", "HarnessQuestionQueueTests",
            "ClaudeQuestionCodecTests", "HarnessInteractiveTransportTests",
            "HarnessQuestionSourceTests", "ClaudeStreamDecoderTests",
            "HarnessChatSourceTests", "HarnessDemoTests",
            "HarnessConnectionValidationTests", "GitCLISourceTests", "SelfCheckTests",
            "S8-E1", "S8-E2", "S8-E3", "S8-E4", "S8-E5",
            "Unverified", "uncommitted", "### Sprint history",
            "### Sprint 9", "F9",
            "CodexAppServerTests", "CodexQuestionCodecTests",
            "CodexAppServerDriverTests", "CodexQuestionSourceTests",
            "857", "Parsed 32 files, 0 failures", "14 modified tracked",
            "74 untracked", "no S10 work included",
            "experimentalApi", "thread/start", "approvalPolicy", "sandboxPolicy",
            "codex exec --json", "sawTurnStarted", "item/tool/requestUserInput",
            "serverRequest/resolved", "S9", "S10", "S11"
        ], in: doc, label: "Docs/harness-and-git-cli.md")
        XCTAssertFalse(doc.contains("S4 CLI harness connections are not started"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Codex app-server: JSON-RPC y preguntas\", \"Codex app-server: JSON-RPC and questions\"))",
            in: selfCheck
        )
        assertContains([
            "CodexAppServerCodec.decode(",
            "CodexQuestionCodec.parseServerRequest(",
            "CodexQuestionCodec.encodeAnswer(",
            "CodexQuestionCodec.encodeSkip(",
            "CodexAppServerFallback.shouldUseExec(",
            "item/tool/requestUserInput",
            "experimentalApi"
        ], in: check, label: "SelfCheck Codex app-server block")
        XCTAssertFalse(check.contains("Date()"))

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testCodexAppServerQuestionsCheckIsPresentAndPasses() {", in: tests)
        assertContains([
            "SelfCheck.run()",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "Codex app-server: JSON-RPC y preguntas",
            "Codex app-server: JSON-RPC and questions"
        ], in: method, label: "SelfCheckTests Codex app-server method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(tests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(tests.range(of: "func testCodexAppServerQuestionsCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(tests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)
        for existing in [
            "func testEveryInternalCheckPasses() {",
            "func testHarnessCheckIsPresentAndPasses() {",
            "func testClaudeHarnessCheckIsPresentAndPasses() {",
            "func testCodexHarnessCheckIsPresentAndPasses() {",
            "func testAntigravityHarnessCheckIsPresentAndPasses() {",
            "func testClaudeQuestionsCheckIsPresentAndPasses() {"
        ] {
            XCTAssertTrue(tests.contains(existing), "Missing existing SelfCheckTests method \(existing)")
        }
    }

    private func assertFalse(
        _ condition: Bool,
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(condition, message, file: file, line: line)
    }
}
