import Foundation
import XCTest

/// Source-level checks for Sprint 11 completion notifications.
final class NotificationSourceTests: XCTestCase {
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

    private func data(
        _ relativePath: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> Data {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let value = try? Data(contentsOf: url) else {
            XCTFail("No se pudo leer \(relativePath) en \(url.path)", file: file, line: line)
            return Data()
        }
        return value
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

    // MARK: - 1. OpenCode helper, ChatSessionModel and compaction durable guard

    func testOpenCodeCompletionHelperAndChatSessionModelSource() {
        let gate = source("QuackCode/Models/CompletionNotificationGate.swift")
        assertContains([
            "OpenCodeCompletionEvidence",
            "OpenCodeCompletionClassifier",
            "mainFinalCompleted",
            "finalAnswerSettled",
            "observedActive",
            "resultInThread",
            "heldBySubagents",
            "permissionsEmpty",
            "isCompacting"
        ], in: gate, label: "CompletionNotificationGate.swift")
        for token in [
            "TurnNotifier", "UNUserNotificationCenter", "UserDefaults",
            "FileManager", "Process(", "URLSession", "Keychain", "Relay",
            "print(", "NSLog(", "os_log(", "debugPrint(", "AskUserQuestion"
        ] {
            XCTAssertFalse(gate.contains(token), "CompletionNotificationGate contiene \(token)")
        }
        XCTAssertEqual(matchCount("static\\s+let\\s+\\w+\\s*=\\s*false", in: gate), 0)

        let chat = source("QuackCode/Chat/ChatSessionModel.swift")
        assertContains([
            "CompletionNotificationGate(source: .openCode(",
            "CompletionTurnKey.openCode(",
            "OpenCodeCompletionClassifier.signals(for:",
            "OpenCodeCompletionEvidence(",
            "completionGate.apply(",
            ".mainRunStarted(",
            ".parentWoke(",
            ".subagentStarted(",
            ".subagentFinished(",
            ".reportArrived(",
            ".permissionRequested(",
            ".permissionResolved(",
            ".compactionStarted",
            ".compactionEnded",
            ".mainFailed(",
            "CompletionOutcome(turnOutcome:",
            "compactionTurn",
            "lastCompletionDecision",
            "onTurnStarted",
            "markIdle(allowNotification: Bool = true)"
        ], in: chat, label: "ChatSessionModel.swift")
        XCTAssertFalse(chat.contains("TurnNotifier"), "ChatSessionModel no debe usar TurnNotifier")

        let compact = block(startingAt: "func compact(client: OpenCodeClient) async {", in: chat)
        assertContains([
            "markTurnStarted()",
            "compactionTurn = true",
            "completionTurnKey = nil",
            "lastCompletionDecision = nil"
        ], in: compact, label: "ChatSessionModel.compact")
        XCTAssertFalse(compact.contains(".compactionStarted"), "compact no debe emitir .compactionStarted")
        let compactionHelper = block(startingAt: "private func syncCompactionCompletion(", in: chat)
        assertContains([
            ".compactionStarted(turnKey: key)",
            ".compactionEnded(turnKey: key)"
        ], in: compactionHelper, label: "ChatSessionModel.syncCompactionCompletion")

        let markTurnStarted = block(startingAt: "func markTurnStarted() {", in: chat)
        assertContains(["compactionTurn = false"], in: markTurnStarted, label: "ChatSessionModel.markTurnStarted")
        let cancelTurnStart = block(startingAt: "private func cancelTurnStart() {", in: chat)
        assertContains(["compactionTurn = false"], in: cancelTurnStart, label: "ChatSessionModel.cancelTurnStart")

        let markIdle = block(startingAt: "func markIdle(allowNotification: Bool = true) {", in: chat)
        assertContains([
            "let hadCompaction = isCompacting || activityState.signals.compacting || compactionTurn",
            "isCompacting: hadCompaction",
            "OpenCodeCompletionEvidence(",
            "lastCompletionDecision = decision",
            "compactionTurn = false"
        ], in: markIdle, label: "ChatSessionModel.markIdle")
        if let apply = markIdle.range(of: "completionGate.apply("),
           let reset = markIdle.range(of: "compactionTurn = false"),
           let guardRunning = markIdle.range(of: "guard wasRunning else { return }") {
            XCTAssertLessThan(apply.lowerBound, reset.lowerBound)
            XCTAssertLessThan(reset.lowerBound, guardRunning.lowerBound)
        } else {
            XCTFail("Faltan anclas de compactionTurn en markIdle")
        }

        let parentStarted = block(startingAt: "func parentStarted() {", in: chat)
        assertContains([
            "let wakesParent = !parentExecuting",
            "if wakesParent {",
            "snapshotExecution()",
            "completionGate.apply(.parentWoke(turnKey: key))",
            "turnGate.parentStarted()"
        ], in: parentStarted, label: "ChatSessionModel.parentStarted")
        let parentActive = block(startingAt: "func parentActive() {", in: chat)
        assertContains([
            "if !parentExecuting { snapshotExecution() }",
            "parentExecuting = true"
        ], in: parentActive, label: "ChatSessionModel.parentActive")
        assertAbsent([
            ".parentWoke", "turnGate.parentStarted()"
        ], in: parentActive, label: "ChatSessionModel.parentActive")
        let subagentFinished = block(startingAt: "func subagentFinished(_ id: String) {", in: chat)
        assertContains([
            "if heldBySubagents, !parentExecuting { holdForSubagents() }"
        ], in: subagentFinished, label: "ChatSessionModel.subagentFinished")
        let syncSubagents = block(startingAt: "func syncSubagents(active: Set<String>, parentRunning: Bool) {", in: chat)
        assertContains([
            "if turnGate.awaitingWake {",
            "parentActive()",
            "parentStarted()"
        ], in: syncSubagents, label: "ChatSessionModel.syncSubagents")

        let turnGate = source("QuackCode/Models/ChatModels.swift")
        assertContains([
            "struct TurnGate",
            "mutating func reset()",
            "mutating func parentStarted()",
            "mutating func subagentStarted(_ id: String)",
            "mutating func subagentFinished(_ id: String)",
            "mutating func reportArrived()"
        ], in: turnGate, label: "ChatModels.swift TurnGate")

        let appModel = source("QuackCode/Store/AppModel.swift")
        assertContains([
            "chat.markIdle(allowNotification: false)",
            "private func announceTurnEnd(sessionID: String, outcome: TurnOutcome) {",
            "if let decision = chat.lastCompletionDecision, decision.shouldNotify {",
            "TurnNotifier.shared.announce(",
            "if outcome == .finished {",
            "scheduleOpenCodeRelays(chat: chat, turnToken: chat.turnToken)"
        ], in: appModel, label: "AppModel.swift")
        let handleChatEvent = block(
            startingAt: "private func handleChatEvent(",
            in: appModel
        )
        assertContains([
            "if event.type == \"session.execution.started\" {",
            "chat.parentStarted()",
            "if Self.runningEvents.contains(event.type) {",
            "chat.parentActive()"
        ], in: handleChatEvent, label: "AppModel.handleChatEvent")
        let announceTurnEnd = block(
            startingAt: "private func announceTurnEnd(sessionID: String, outcome: TurnOutcome) {",
            in: appModel
        )
        assertContains([
            "guard !subagents.isSubagent(sessionID) else { return }"
        ], in: announceTurnEnd, label: "AppModel.announceTurnEnd subagent guard")
        if let guardSubagent = announceTurnEnd.range(of: "guard !subagents.isSubagent(sessionID) else { return }"),
           let notify = announceTurnEnd.range(of: "TurnNotifier.shared.announce(") {
            XCTAssertLessThan(guardSubagent.lowerBound, notify.lowerBound)
        } else {
            XCTFail("Falta el orden del guard de subagentes en announceTurnEnd")
        }
        let openChat = block(startingAt: "func openChat(_ session: ServerSession) {", in: appModel)
        assertContains([
            "if let parentID = session.parentID {",
            "subagents.link(",
            "fork: session.isFork",
            "recordSubagentLinks()"
        ], in: openChat, label: "AppModel.openChat subagent link")
    }

    // MARK: - 2. Claude decoder and harness source

    func testClaudeCompletionSignalsAndHarnessSource() {
        let claude = source("QuackCode/Models/ClaudeHarness.swift")
        assertContains([
            "ClaudeStreamDecoder",
            "drainCompletionEvents()",
            "parent_tool_use_id",
            "isSidechain",
            "subagentStarted",
            "subagentFinished",
            "parentWoke",
            "questionAsked",
            "questionSettled",
            "permissionRequested",
            "permissionResolved",
            "mainFinalCompleted",
            "mainFailed",
            "mainCancelled",
            "sawMainSuccessResult"
        ], in: claude, label: "ClaudeHarness.swift")
        assertAbsent([
            "AskUserQuestion", "--dangerously-skip-permissions", "--allowedTools",
            "--continue", "--input-format", "case .questionAsked",
            "case .questionCancelled", "TurnNotifier", "UNUserNotificationCenter",
            "UserDefaults", "FileManager", "Process(", "URLSession", "Keychain",
            "Relay", "print(", "NSLog(", "os_log(", "debugPrint("
        ], in: claude, label: "ClaudeHarness.swift")
        XCTAssertTrue(
            claude.contains("exitCode == nil || (exitCode ?? 0) != 0"),
            "ClaudeHarness debe tratar exitCode nil como fallo de finalización"
        )

        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "drainCompletionEvents(",
            "feedCompletionEvents(",
            "syncQuestionCompletionSignals(",
            "startCompletionTurn("
        ], in: session, label: "HarnessChatSessionModel.swift")
        assertContains([
            "processTransportProvider:",
            "ClaudeInteractiveCommandBuilder.interactiveRun(",
            "ClaudeInteractiveInput.userMessage(prompt: prompt)",
            "ClaudeInteractiveFallback.shouldUseOneShot(",
            "submitQuestion(",
            "skipCurrentQuestion(",
            "case .questionAsked",
            "case .questionCancelled",
            "writeAutoDeny("
        ], in: session, label: "HarnessChatSessionModel.swift preserved Claude tokens")
    }

    // MARK: - 3. Codex decoder/driver and harness source

    func testCodexCompletionSignalsAndHarnessSource() {
        let codex = source("QuackCode/Models/CodexHarness.swift")
        let appServer = source("QuackCode/Models/CodexAppServer.swift")
        assertContains([
            "CodexStreamDecoder",
            "drainCompletionEvents()",
            "turn.completed",
            "agent_message",
            "collab",
            "subagent",
            "mainFinalCompleted",
            "mainFailed",
            "mainCancelled"
        ], in: codex, label: "CodexHarness.swift")
        assertContains([
            "CodexAppServerDriver",
            "drainCompletionEvents()",
            "turn/completed",
            "parentWoke",
            "mainFinalCompleted",
            "mainFailed",
            "mainCancelled",
            "permissionRequested",
            "permissionResolved",
            "questionAsked",
            "questionSettled",
            "subagentStarted",
            "subagentFinished",
            "collab",
            "subagent"
        ], in: appServer, label: "CodexAppServer.swift")
        let codexForbidden = [
            "danger-full-access", "--full-auto", "--approve-for-me", "--trust",
            "--skip-git-repo-check", "--continue", "--dangerously-skip-permissions",
            "--allowedTools", "AskUserQuestion", "TurnNotifier", "UNUserNotificationCenter",
            "UserDefaults", "FileManager", "Process(", "URLSession", "Keychain",
            "Relay", "print(", "NSLog(", "os_log(", "debugPrint("
        ]
        assertAbsent(codexForbidden, in: codex, label: "CodexHarness.swift")
        assertAbsent(codexForbidden, in: appServer, label: "CodexAppServer.swift")
        XCTAssertTrue(
            codex.contains("exitCode == nil || (exitCode ?? 0) != 0"),
            "CodexHarness debe tratar exitCode nil como fallo de finalización"
        )
        let interrupt = block(startingAt: "mutating func interrupt() -> Data? {", in: appServer)
        XCTAssertTrue(interrupt.contains(".mainCancelled"))
        XCTAssertTrue(interrupt.contains("turn/interrupt"))
        let turnCompleted = block(startingAt: "private mutating func handleTurnCompleted(", in: appServer)
        let completedCase = slice(from: "case \"completed\":", to: "case \"failed\":", in: turnCompleted)
        assertContains([
            "pendingCompletionEvents.append(.parentWoke)",
            "pendingCompletionEvents.append(.mainFinalCompleted(",
            "outcome: .completed",
            "finalAnswerSettled: true",
            "step.terminal = .completed"
        ], in: completedCase, label: "CodexAppServer completed turn completion events")
        let collabSource = block(startingAt: "private mutating func handleItem(", in: appServer)
        assertContains([
            "if let itemID { startedItemIDs.insert(itemID) }",
            "pendingCompletionEvents.append(.subagentStarted(id: completionID))"
        ], in: collabSource, label: "CodexAppServer collab item tracking")

        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "startCodexTurnIfNeeded(",
            "startCompletionTurn(",
            "CompletionTurnKey.codex(",
            "CompletionTurnKey.codexExec("
        ], in: session, label: "HarnessChatSessionModel.swift Codex")
        let startCodex = block(startingAt: "private func startCodexTurnIfNeeded(", in: session)
        assertContains([
            "driver.threadID",
            "driver.turnID",
            "CompletionTurnKey.codex("
        ], in: startCodex, label: "HarnessChatSessionModel.startCodexTurnIfNeeded")
        XCTAssertFalse(startCodex.contains("phase == .inTurn"), "startCodexTurnIfNeeded no debe depender de phase == .inTurn")
        let processCodex = block(startingAt: "private func processCodexAppServerEvent(", in: session)
        if let start = processCodex.range(of: "startCodexTurnIfNeeded("),
           let drain = processCodex.range(of: "drainCompletionEvents("),
           let feed = processCodex.range(of: "feedCompletionEvents(") {
            XCTAssertLessThan(start.lowerBound, drain.lowerBound)
            XCTAssertLessThan(start.lowerBound, feed.lowerBound)
        } else {
            XCTFail("Faltan anclas de startCodexTurnIfNeeded en processCodexAppServerEvent")
        }
    }

    // MARK: - 4. Antigravity headless/ACP source

    func testAntigravityACPAndHeadlessCompletionSignalsAndHarnessSource() {
        let headless = source("QuackCode/Models/AntigravityHarness.swift")
        let acp = source("QuackCode/Models/ACPClient.swift")
        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertContains([
            "AntigravityStreamDecoder",
            "drainCompletionEvents()",
            "step_update",
            "result",
            "SUCCESS",
            "plainLines",
            "mainRunStarted",
            "mainIntermediateTaskEnded",
            "mainFinalCompleted",
            "mainFailed",
            "mainCancelled"
        ], in: headless, label: "AntigravityHarness.swift")
        assertContains([
            "ACPClientDriver",
            "drainCompletionEvents()",
            "session/prompt",
            "end_turn",
            "parentWoke",
            "mainFinalCompleted",
            "elicitation/create",
            "questionAsked",
            "session/request_permission",
            "permissionRequested",
            "permissionResolved",
            "subagent_update",
            "cancel()",
            "mainCancelled",
            "mainFailed"
        ], in: acp, label: "ACPClient.swift")
        XCTAssertTrue(
            acp.contains("questionSettled") || session.contains("questionSettled"),
            "questionSettled debe existir en ACP/session para resolver el bloqueo de pregunta"
        )
        let pureACPForbidden = [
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
        assertAbsent(pureACPForbidden, in: headless, label: "AntigravityHarness.swift")
        assertAbsent(pureACPForbidden, in: acp, label: "ACPClient.swift")
        assertContains([
            "startAntigravityACPTurnIfNeeded(",
            "startCompletionTurn(",
            "CompletionTurnKey.antigravityACP(",
            "CompletionTurnKey.antigravityHeadless("
        ], in: session, label: "HarnessChatSessionModel.swift Antigravity")
    }

    // MARK: - 5. TurnNotifier API, copy, visibility and tap routing

    func testTurnNotifierCompletionAPIIdentifierCopyVisibilityAndTapRoutingSource() {
        let notifier = source("QuackCode/Support/TurnNotifier.swift")
        assertContains([
            "enabledKey = \"opencode.turn.notifications\"",
            "notificationPrefix = \"opencode.turn.end.\"",
            "UNUserNotificationCenter",
            "sound = .default",
            "threadIdentifier",
            "PermissionNotifier.shared.requestAuthorization()",
            "setForeground(",
            "setVisibleChat(",
            "announce(",
            "decision.shouldNotify",
            "decision.source",
            "Self.body(.finished)",
            "title(chatTitle:",
            "\"Sesión terminada\"",
            "\"Session finished\"",
            "\"El agente ha terminado el turno.\"",
            "\"The agent has finished the turn.\"",
            "target(in",
            "turnConversationID",
            "turnConnectionID",
            "turnKey",
            "turnSessionID",
            "receive(target:",
            "clear(key:",
            "notificationID(forKey:",
            "notificationID(for source:",
            "announceQuestion(",
            "announceForm(",
            "clearQuestion(",
            "questionNotificationID(forKey:",
            "HarnessQuestionAlerts.title(notice)",
            "HarnessQuestionAlerts.body(notice)",
            "case .localModel:",
            "CompletionSource.localModelKey(conversationID: conversationID)"
        ], in: notifier, label: "TurnNotifier.swift")
        XCTAssertFalse(notifier.contains("announce(sessionID:"), "TurnNotifier conserva la API antigua announce(sessionID:)")

        let announce = block(
            startingAt: "func announce(",
            in: notifier
        )
        assertContains([
            "guard decision.shouldNotify",
            "Self.body(.finished)",
            "switch source.kind",
            "guard let conversationID, let connectionID else { return }",
            "case .claudeCode, .codex, .antigravity:"
        ], in: announce, label: "TurnNotifier.announce")
        assertAbsent([".failed(", ".interrupted("], in: announce, label: "TurnNotifier.announce")
        if let guardNil = announce.range(of: "guard let conversationID, let connectionID else { return }"),
           let post = announce.range(of: "UNUserNotificationCenter.current().add(") {
            XCTAssertLessThan(guardNil.lowerBound, post.lowerBound)
        } else {
            XCTFail("Faltan anclas de guard-return y post en announce")
        }

        let permission = source("QuackCode/Support/PermissionNotifier.swift")
        assertContains([
            "TurnNotifier.target(",
            "receive(target:"
        ], in: permission, label: "PermissionNotifier.swift delegate")

        let allowed = Set([
            "QuackCode/Support/TurnNotifier.swift",
            "QuackCode/Support/PermissionNotifier.swift"
        ])
        for url in shippedSwiftFiles() {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = url.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            if text.contains("UNUserNotificationCenter") {
                XCTAssertTrue(
                    allowed.contains(relative),
                    "UNUserNotificationCenter fuera de TurnNotifier/PermissionNotifier: \(relative)"
                )
            }
        }
        let gate = source("QuackCode/Models/CompletionNotificationGate.swift")
        assertAbsent(["import UserNotifications", "UNUserNotificationCenter"], in: gate, label: "CompletionNotificationGate.swift")
    }

    // MARK: - 6. AppModel announcement gate, relays, visible keys and callbacks

    func testAppModelAnnouncementGateRelaysVisibleKeysAndCallbacksSource() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        assertContains([
            "visibleNotificationKey(for",
            "CompletionSource.harnessKey",
            "setForeground(true, visibleSessionID: visibleNotificationKey",
            "setVisibleChat(visibleNotificationKey",
            "lastCompletionDecision",
            "decision.shouldNotify",
            "TurnNotifier.shared.announce(",
            "scheduleOpenCodeRelays",
            ".openCode(",
            ".harness(",
            "openHarnessConversation(conversationID:",
            "clear(key: CompletionSource.harnessKey",
            "onTurnStarted",
            "closeTab",
            "visibleNotificationKey(for: activeTab?.tab)"
        ], in: appModel, label: "AppModel.swift")
        let visible = block(startingAt: "func visibleNotificationKey(for tab: Tab?) -> String? {", in: appModel)
        assertContains([
            "if let sessionID = tab.chatSessionID {",
            "return sessionID",
            "if let conversationID = tab.harnessConversationID {",
            "return CompletionSource.harnessKey(conversationID: conversationID)",
            "if let conversationID = tab.localChatConversationID {",
            "return CompletionSource.localModelKey(conversationID: conversationID)"
        ], in: visible, label: "AppModel.visibleNotificationKey")
        let announce = block(
            startingAt: "private func announceTurnEnd(sessionID: String, outcome: TurnOutcome) {",
            in: appModel
        )
        assertContains([
            "if let decision = chat.lastCompletionDecision, decision.shouldNotify {",
            "TurnNotifier.shared.announce(",
            "decision: decision,",
            "title: visibleTitle(for: chat)",
            "if outcome == .finished {",
            "scheduleOpenCodeRelays(chat: chat, turnToken: chat.turnToken)"
        ], in: announce, label: "AppModel.announceTurnEnd")
        assertAbsent([".failed(", ".interrupted(", "announce(sessionID:"], in: announce, label: "AppModel.announceTurnEnd")
        XCTAssertEqual(occurrences(of: "scheduleOpenCodeRelays(", in: appModel), 1)

        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        assertContains([
            "onCompletionNotification",
            "onTurnStarted",
            "announceHarnessCompletion",
            "clearHarnessNotification",
            "CompletionNotificationNotice",
            "guard notice.decision.shouldNotify",
            "TurnNotifier.shared.announce(",
            "clearHarnessNotification(conversationID:",
            "visibleNotificationKey(for: activeTab?.tab)"
        ], in: harness, label: "AppModel+Harness.swift")
        let clearHarness = block(startingAt: "func clearHarnessNotification(conversationID: UUID) {", in: harness)
        assertContains([
            "TurnNotifier.shared.clear(",
            "key: CompletionSource.harnessKey(conversationID: conversationID)"
        ], in: clearHarness, label: "AppModel.clearHarnessNotification")
        let remove = block(startingAt: "func removeHarnessConnection(id: UUID) {", in: harness)
        assertContains([
            "clearHarnessNotification(conversationID: conversationID)",
            "visibleNotificationKey(for: activeTab?.tab)"
        ], in: remove, label: "AppModel+Harness.removeHarnessConnection")

        let session = source("QuackCode/Chat/HarnessChatSessionModel.swift")
        assertAbsent([
            "TurnNotifier", "announceTurnEnd", "UNUserNotificationCenter"
        ], in: session, label: "HarnessChatSessionModel.swift")
        let root = source("QuackCode/Views/RootView.swift")
        let strip = source("QuackCode/Views/TabStripView.swift")
        assertAbsent(["TurnNotifier"], in: root, label: "RootView.swift")
        assertAbsent(["TurnNotifier"], in: strip, label: "TabStripView.swift")
        let localSession = source("QuackCode/Chat/LocalChatSessionModel.swift")
        let localModel = source("QuackCode/Store/AppModel+Local.swift")
        XCTAssertFalse(localSession.contains("TurnNotifier"), "LocalChatSessionModel no debe usar TurnNotifier")
        assertContains([
            "CompletionNotificationGate(",
            "source: .localModel(conversationID:",
            "CompletionTurnKey.localModel(",
            "var onTurnStarted: (() -> Void)?",
            "var onCompletionNotification: ((CompletionNotificationNotice) -> Void)?",
            "private(set) var lastCompletionDecision: CompletionNotificationDecision?",
            "finishCompletionTurn(outcome:",
            "onCompletionNotification?(notice)",
            "onTurnStarted?()"
        ], in: localSession, label: "LocalChatSessionModel.swift")
        assertContains([
            "session.onCompletionNotification = { [weak self] notice in",
            "self?.announceLocalCompletion(notice)",
            "session.onTurnStarted = { [weak self] in",
            "self?.clearLocalNotification(conversationID: conversationID)",
            "func announceLocalCompletion(_ notice: CompletionNotificationNotice) {",
            "guard notice.decision.shouldNotify else { return }",
            "TurnNotifier.shared.announce(",
            "func clearLocalNotification(conversationID: UUID) {",
            "CompletionSource.localModelKey(conversationID: conversationID)"
        ], in: localModel, label: "AppModel+Local.swift")
        assertContains([
            "func announceHarnessQuestion(_ notice: HarnessQuestionNotice) {",
            "TurnNotifier.shared.announceQuestion(notice)",
            "func clearHarnessQuestionNotification(conversationID: UUID) {",
            "TurnNotifier.shared.clearQuestion(",
            "session.onQuestionNotification = { [weak self] notice in",
            "session.onQuestionCleared = { [weak self] in",
            "session.onTurnEnded = { [weak self] in",
            "refreshTurnBackgroundTask()"
        ], in: harness, label: "AppModel+Harness.swift question notifications")
    }

    // MARK: - 7. PermissionNotifier delegate, local chat and remote-notification boundaries

    func testPermissionNotifierTapRoutingAndLocalChatUnchangedSource() {
        let permission = source("QuackCode/Support/PermissionNotifier.swift")
        assertContains([
            "final class PermissionNotifier: NSObject, UNUserNotificationCenterDelegate",
            "TurnNotifier.target(",
            "in: response.notification.request.content.userInfo",
            "TurnNotifier.shared.receive(target: target)",
            "PermissionAlertStore",
            "pollServer()",
            "pendingPermissions(sessionID: sessionID)",
            "sync(found)",
            "register(_ alert: PendingPermissionAlert)"
        ], in: permission, label: "PermissionNotifier.swift")

        let localSession = source("QuackCode/Chat/LocalChatSessionModel.swift")
        let localModel = source("QuackCode/Store/AppModel+Local.swift")
        XCTAssertFalse(localSession.contains("TurnNotifier"), "LocalChatSessionModel no debe usar TurnNotifier")
        assertContains(["CompletionNotificationGate(", "source: .localModel("], in: localSession, label: "LocalChatSessionModel.swift")
        assertContains(["TurnNotifier.shared.announce(", "TurnNotifier.shared.clear("], in: localModel, label: "AppModel+Local.swift")

        let apsEnvironment = "aps-" + "environment"
        let remoteNotification = "remote-" + "notification"
        let registerRemote = "registerFor" + "RemoteNotifications"
        for url in shippedSwiftFiles() {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for needle in [apsEnvironment, remoteNotification, registerRemote] {
                XCTAssertFalse(text.contains(needle), "\(url.lastPathComponent) contiene \(needle)")
            }
        }
        let plist = source("QuackCode/Info.plist")
        let entitlements = source("QuackCode/QuackCode.entitlements")
        for needle in [apsEnvironment, remoteNotification, registerRemote] {
            XCTAssertFalse(plist.contains(needle), "Info.plist contiene \(needle)")
            XCTAssertFalse(entitlements.contains(needle), "QuackCode.entitlements contiene \(needle)")
        }
        XCTAssertEqual(
            try plistWithoutATSExceptions(data("QuackCode/Info.plist")),
            try plistWithoutATSExceptions(try gitShow("QuackCode/Info.plist")),
            "Info.plist solo puede añadir las excepciones ATS de Tailscale a 2dbb170"
        )
        guard let baseEntitlementsData = try? gitShow("QuackCode/QuackCode.entitlements"),
              let baseEntitlements = (try? PropertyListSerialization.propertyList(from: baseEntitlementsData, format: nil)) as? [String: Any],
              let currentEntitlements = (try? PropertyListSerialization.propertyList(from: data("QuackCode/QuackCode.entitlements"), format: nil)) as? [String: Any]
        else {
            XCTFail("No se pudieron leer los entitlements")
            return
        }
        var expectedEntitlements = baseEntitlements
        let removed = expectedEntitlements.removeValue(forKey: "com.apple.security.application-groups") as? [String]
        XCTAssertEqual(removed, ["group.com.salva.QuackCode.shared"], "La base 2dbb170 declara el App Group")
        XCTAssertEqual(
            currentEntitlements as NSDictionary,
            expectedEntitlements as NSDictionary,
            "QuackCode.entitlements solo puede quitar el App Group sin uso desde 2dbb170"
        )

        let allowed = Set([
            "QuackCode/Support/TurnNotifier.swift",
            "QuackCode/Support/PermissionNotifier.swift"
        ])
        for url in shippedSwiftFiles() {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = url.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            if text.contains("UNUserNotificationCenter") {
                XCTAssertTrue(allowed.contains(relative), "UNUserNotificationCenter fuera de TurnNotifier/PermissionNotifier: \(relative)")
            }
        }
        for file in [
            "QuackCode/Chat/HarnessChatSessionModel.swift",
            "QuackCode/Chat/HarnessChatPane.swift",
            "QuackCode/Views/HarnessConnectionDetailSheet.swift"
        ] {
            let text = source(file)
            XCTAssertFalse(text.contains("TurnNotifier"), "\(file) no debe llamar a TurnNotifier")
        }
        let readme = source("README.md")
        let docs = source("Docs/harness-and-git-cli.md")
        XCTAssertTrue(readme.contains("APNs"), "README debe documentar la ausencia de APNs")
        XCTAssertTrue(docs.contains("APNs"), "Docs debe documentar la ausencia de APNs")
    }

    /// The plist 2dbb170 had, with the ATS exception domains left out: the only
    /// change allowed since then is the scoped Tailscale exceptions the
    /// App Store readiness checks pin.
    private func plistWithoutATSExceptions(_ data: Data) throws -> NSDictionary {
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            "El plist no es un diccionario"
        )
        var result = plist
        if var ats = result["NSAppTransportSecurity"] as? [String: Any] {
            ats.removeValue(forKey: "NSExceptionDomains")
            result["NSAppTransportSecurity"] = ats
        }
        return result as NSDictionary
    }

    private func gitShow(_ path: String) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "show", "2dbb170:\(path)"]
        process.currentDirectoryURL = repoRoot
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "git show 2dbb170:\(path) falló")
        return data
    }

    // MARK: - 8. SelfCheck, Help, Settings, README, Docs, Package and scope

    func testSelfCheckHelpSettingsReadmeDocsPackageAndScopeSource() throws {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        let chatModels = try XCTUnwrap(core.range(of: "\"Models/ChatModels.swift\""))
        let gate = try XCTUnwrap(core.range(of: "\"Models/CompletionNotificationGate.swift\""))
        let claude = try XCTUnwrap(core.range(of: "\"Models/ClaudeHarness.swift\""))
        XCTAssertLessThan(chatModels.lowerBound, gate.lowerBound)
        XCTAssertLessThan(gate.lowerBound, claude.lowerBound)
        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertFalse(exclude.contains("\"Models/CompletionNotificationGate.swift\""))
        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        XCTAssertFalse(linuxGate.contains("CompletionNotificationGate"))
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Notificaciones: solo final completo\", \"Notifications: full completion only\"))",
            in: selfCheck
        )
        assertContains([
            "CompletionSource.openCode(sessionID: \"ses_notify\")",
            "CompletionTurnKey.openCode",
            "CompletionNotificationGate(source: source)",
            ".mainRunStarted(turnKey: key)",
            ".subagentStarted(turnKey: key, id: \"child\")",
            ".subagentFinished(turnKey: key, id: \"child\")",
            ".mainIntermediateTaskEnded(turnKey: key)",
            ".parentWoke(turnKey: key)",
            ".questionAsked(turnKey: key, batchID: \"b1\")",
            ".mainFinalCompleted(",
            "finalAnswerSettled: true",
            ".questionSettled(turnKey: key, batchID: \"b1\")",
            ".duplicate",
            "notifiedTurnKeys == [key]",
            "!gate.hasPendingWork"
        ], in: check, label: "SelfCheck notifications block")
        XCTAssertFalse(check.contains("Date()"), "El bloque de autocomprobación no debe usar Date()")
        let localCheck = block(
            startingAt: "check(L(\"Notificaciones: chat local y preguntas de arneses\", \"Notifications: local chat and harness questions\"))",
            in: selfCheck
        )
        assertContains([
            "CompletionSource.localModel(conversationID: conversationID)",
            "CompletionTurnKey.localModel(",
            "HarnessQuestionNotice(",
            "HarnessQuestionAlerts.body(notice)",
            "HarnessQuestionAlerts.title(notice)",
            "opencode.turn.question.harness-x",
            "!failed.shouldNotify"
        ], in: localCheck, label: "SelfCheck local/question notifications block")
        XCTAssertFalse(localCheck.contains("Date()"), "El bloque de chat local/preguntas no debe usar Date()")

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testCompletionNotificationCheckIsPresentAndPasses() {", in: selfCheckTests)
        assertContains([
            "Notificaciones: solo final completo",
            "Notifications: full completion only",
            "withLanguage(.spanish)",
            "withLanguage(.english)",
            "SelfCheck.run()"
        ], in: method, label: "SelfCheckTests completion method")
        XCTAssertEqual(matchCount("\\?\\.passed\\s*,\\s*true", in: method), 2)
        let classRange = try XCTUnwrap(selfCheckTests.range(of: "final class SelfCheckTests: XCTestCase {"))
        let methodRange = try XCTUnwrap(selfCheckTests.range(of: "func testCompletionNotificationCheckIsPresentAndPasses() {"))
        let endifRange = try XCTUnwrap(selfCheckTests.range(of: "#endif"))
        XCTAssertLessThan(classRange.lowerBound, methodRange.lowerBound)
        XCTAssertLessThan(methodRange.lowerBound, endifRange.lowerBound)

        let help = source("QuackCode/Views/HelpSheet.swift")
        let topic7 = slice(from: "id: 7,", to: "\n        )", in: help)
        assertContains([
            "agente principal termina el turno completo",
            "No llega notificación por subagentes, tareas o pasos intermedios, permisos, compactación, fallos, cancelaciones ni paradas.",
            "main agent fully finishes the turn",
            "Subagents, intermediate tasks or steps, permissions, compaction, failures, cancellations and stops never send a completion notification.",
            "en OpenCode, en un arnés o en un chat local",
            "un aviso",
            "Una vez", "Siempre", "Rechazar",
            "Once", "Always", "Reject"
        ], in: topic7, label: "Help topic 7")
        let topic18 = slice(from: "id: 18,", to: "\n        )", in: help)
        assertContains([
            "S8", "S9", "S10", "S11",
            "Las notificaciones de fin solo llegan cuando el agente principal termina el turno completo (S11); nunca por subagentes, tareas intermedias, preguntas, permisos, fallos ni paradas.",
            "completion notifications",
            "The app posts completion notifications only when the main agent fully finishes the turn (S11); never for subagents, intermediate tasks, questions, permissions, failures or stops.",
            "Las aprobaciones de herramientas no se muestran",
            "Tool approvals are not shown"
        ], in: topic18, label: "Help topic 18")
        let preservedTopics: [(Int, [String])] = [
            (0, ["El servidor", "The server", "OpenCode corre en tu ordenador",
                 "OpenCode runs on your computer", "Tailscale", "Llavero", "Keychain"]),
            (1, ["Las pestañas", "The tabs", "Cada pestaña es una conversación",
                 "Each tab is a conversation", "⌘W"]),
            (2, ["La sesión", "The session", "Cada chat es una sesión del servidor",
                 "Each chat is a server session", "Subagentes", "Subagents"]),
            (3, ["Agente, modelo y nivel", "Agent, model and level",
                 "La fila de encima del teclado", "The row above the keyboard",
                 "Actualizar agentes", "Reload agents"]),
            (4, ["La barra del turno", "The turn bar", "Mientras el agente trabaja",
                 "While the agent works", "«Terminando»", "“Finishing”"]),
            (5, ["El contexto", "The context", "La línea fina bajo el título",
                 "The thin line under the title", "Compactar la conversación",
                 "Compact the conversation"]),
            (6, ["Los permisos", "The permissions", "Antes de ejecutar un comando",
                 "Before running a command", "sin abrir la app", "without opening the app"]),
            (8, ["Archivos y terminal", "Files and terminal",
                 "«Archivos» recorre el árbol", "“Files” walks the server's tree",
                 "Terminal por SSH", "Terminal over SSH"]),
            (9, ["Idioma y estilo de color", "Language and colour style",
                 "Ajustes cambia toda la app", "Settings switches the whole app",
                 "siete paletas", "seven palettes"]),
            (10, ["Modelos locales", "Local models", "Ajustes → Modelos locales",
                  "Settings → Local models", "Ollama", "LM Studio"]),
            (11, ["Tablero de arneses", "Harness board", "El tablero reúne",
                  "The board brings together",
                  "No consulta los demás servidores guardados",
                  "It does not query the other saved servers"]),
            (12, ["Arneses: enviar y recibir", "Harnesses: sending and receiving",
                  "En «Enviar a…»", "In “Send to…”", "No se envían adjuntos",
                  "No attachments are sent"]),
            (13, ["Arneses: retransmitir", "Harnesses: relaying",
                  "Con «Retransmitir la respuesta»", "With “Relay the answer”",
                  "un solo salto", "one hop"]),
            (14, ["GitLab y GitHub desde la app", "GitLab and GitHub from the app",
                  "Ajustes → Servidores Git", "Settings → Git servers",
                  "gh o glab", "gh or glab"]),
            (15, ["Claude Code", "Arneses CLI", "CLI harnesses",
                  "claude -p --output-format stream-json", "--resume", "S8", "S11"]),
            (16, ["Codex", "config.toml", "codex app-server",
                  "item/tool/requestUserInput", "S9", "S11"]),
            (17, ["Antigravity", "agy acp", "session/prompt", "ask_question", "S10", "S11"])
        ]
        for (id, tokens) in preservedTopics {
            let topic = slice(from: "id: \(id),", to: "\n        )", in: help)
            assertContains(tokens, in: topic, label: "HelpSheet topic \(id)")
        }

        let settings = source("QuackCode/Views/SettingsView.swift")
        assertContains([
            "Cuando el agente principal termina el turno completo con la app en segundo plano o cerrada, llega una notificación con el nombre del chat; al pulsarla se abre esa conversación. Vale para los chats de OpenCode, los arneses (Claude Code, Codex y Antigravity) y los chats locales. Si un arnés se queda esperando una respuesta, también llega un aviso. No se avisa de subagentes, tareas intermedias, permisos, fallos ni paradas.",
            "When the main agent fully finishes a turn with the app in the background or closed, a notification arrives with the chat's name; tapping it opens that conversation. It covers OpenCode chats, harnesses (Claude Code, Codex and Antigravity) and local chats. If a harness is waiting for an answer, a notice arrives too. Subagents, intermediate tasks, permissions, failures and stops do not notify.",
            "model.notifiesTurns",
            "model.setNotifiesTurns($0)",
            "Avisar al terminar el turno",
            "Notify when a turn ends"
        ], in: settings, label: "SettingsView notification copy")

        let readme = source("README.md")
        XCTAssertEqual(occurrences(of: "S11 adds main-agent completion notifications.", in: readme), 1)
        XCTAssertFalse(readme.contains("S11 adds completion notifications."), "README no debe conservar la frase introductoria antigua de S11")
        assertContains([
            "S8 adds interactive questions", "S9 adds Codex app-server questions",
            "S10 adds Antigravity ACP questions", "S11 adds main-agent completion notifications.",
            "before S11 there were no completion notifications",
            "S11 adds completion notifications only when the main agent fully completes its turn"
        ], in: readme, label: "README intro/questions")
        let claudeSection = slice(from: "#### Claude Code (S5)", to: "#### Codex (S6)", in: readme)
        let codexSection = slice(from: "#### Codex (S6)", to: "#### Antigravity (S7)", in: readme)
        let antigravitySection = slice(from: "#### Antigravity (S7)", to: "#### Completion notifications (S11)", in: readme)
        assertContains([
            "no completion notifications",
            "Completion notifications arrive only when the main agent fully finishes the turn (`S11`); no relays/handoff",
            "S11"
        ], in: claudeSection, label: "README Claude section")
        assertAbsent(["no completion notifications yet", "There are **no completion notifications** yet"], in: claudeSection, label: "README Claude section")
        assertContains([
            "Completion notifications arrive only when the main agent fully finishes the turn (`S11`); no approval UI, hooks/MCP writes or cost display.",
            "S11"
        ], in: codexSection, label: "README Codex section")
        assertAbsent(["no completion notifications yet", "There is **no app-server**", "There are **no completion notifications** yet"], in: codexSection, label: "README Codex section")
        assertContains([
            "no app-server",
            "Completion notifications arrive only when the main agent fully finishes the turn (`S11`).",
            "S11"
        ], in: antigravitySection, label: "README Antigravity section")
        assertAbsent(["no completion notifications yet", "There is **no app-server**, **no completion notifications** yet"], in: antigravitySection, label: "README Antigravity section")
        let s11Section = slice(
            from: "#### Completion notifications (S11)",
            to: "API assumptions and known limitations: the check script always prints the sentinel",
            in: readme
        )
        assertContains([
            "completion notifications", "main agent", "full completion", "once per turn",
            "subagent", "intermediate", "question", "permission", "compaction",
            "failed", "cancel", "stop", "cold", "visible", "foreground", "Settings",
            "opencode.turn.notifications", "opencode.turn.end.", "harness-<conversationID>",
            "OpenCode", "Claude", "Codex", "Antigravity", "turn/completed",
            "turn.completed", "exit 0", "result", "end_turn", "session/prompt",
            "SUCCESS", "plain text", "parent_tool_use_id", "local-<conversationID>",
            "opencode.turn.question.", "Local-model chats notify",
            "no push", "no APNs", "no new entitlements", "no background modes",
            "no answer text", "no secret", "S11"
        ], in: s11Section, label: "README S11 subsection")
        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        assertContains([
            "S5", "S6/S7", "S8", "S9", "S10", "S11",
            "S11 adds completion notifications only for main-agent full completion",
            "never subagents, intermediate tasks, questions, permissions, compaction, failures, cancels or stops",
            "local chats notify on completed turns and harnesses add question notices",
            "no push/APNs/new entitlements/background modes"
        ], in: known, label: "README Known limitations")

        let docs = source("Docs/harness-and-git-cli.md")
        assertContains([
            "### Sprint 1", "### Sprint 2", "### Sprint 3", "### Sprint 4",
            "### Sprint 5", "### Sprint 6", "### Sprint 7", "### Sprint 8",
            "### Sprint 9", "### Sprint 10",
            "884", "Parsed 39 files, 0 failures", "14 modified tracked",
            "78 untracked", "no S11 work included",
            "### Sprint 11", "F11", "CompletionNotificationGate", "TurnGate",
            "919", "Parsed 50 files, 0 failures", "19 modified tracked",
            "81 untracked", "no S12 work included", "no push", "APNs",
            "local chat", "turn/completed", "turn.completed", "end_turn",
            "session/prompt", "SUCCESS", "parent_tool_use_id", "Unverified",
            "uncommitted"
        ], in: docs, label: "Docs/harness-and-git-cli.md")
        XCTAssertFalse(docs.contains("S4 CLI harness connections are not started"))

        let scopeTests = source("Tests/QuackCodeCoreTests/GitCLISourceTests.swift")
        let expectedChanged = slice(from: "let expectedChanged = [", to: "].sorted()", in: scopeTests)
        assertContains([
            "QuackCode/Chat/ChatSessionModel.swift",
            "QuackCode/Support/PermissionNotifier.swift",
            "QuackCode/Support/TurnNotifier.swift",
            "Tests/QuackCodeCoreTests/RelaySourceTests.swift",
            "Tests/QuackCodeCoreTests/SubagentTests.swift",
            "Tests/QuackCodeCoreTests/TabTests.swift"
        ], in: expectedChanged, label: "GitCLISourceTests.expectedChanged")
        let expectedUntracked = slice(from: "let expectedUntracked = [", to: "].sorted()", in: scopeTests)
        assertContains([
            "QuackCode/Models/CompletionNotificationGate.swift",
            "Tests/QuackCodeCoreTests/CompletionNotificationGateTests.swift",
            "Tests/QuackCodeCoreTests/NotificationSourceTests.swift"
        ], in: expectedUntracked, label: "GitCLISourceTests.expectedUntracked")
        let antigravityTests = source("Tests/QuackCodeCoreTests/AntigravitySourceTests.swift")
        XCTAssertTrue(antigravityTests.contains("XCTAssertEqual(untrackedLines.count, 81)"))
    }
}
