import XCTest
@testable import QuackCodeCore

/// Source-level checks for Sprint 7 pending prompts, subagent bar, parent
/// links, docs and package rules that cannot run on Linux.
final class SessionChatSourceTests: XCTestCase {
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

    private func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return haystack.components(separatedBy: needle).count - 1
    }

    func testPendingPromptQueueAndChatSessionModelSource() {
        let pure = source("QuackCode/Support/PendingPromptQueue.swift")
        XCTAssertTrue(pure.contains("import Foundation"))
        XCTAssertTrue(pure.contains("enum PendingPromptState: Equatable, Sendable"))
        XCTAssertTrue(pure.contains("struct PendingPrompt: Identifiable, Equatable, Sendable"))
        XCTAssertTrue(pure.contains("enum PendingPromptError: Error, Equatable, Sendable, LocalizedError"))
        XCTAssertTrue(pure.contains("L(\"Demasiados mensajes en cola.\", \"Too many queued messages.\")"))
        XCTAssertTrue(pure.contains("struct PendingPromptQueue: Equatable, Sendable"))
        XCTAssertTrue(pure.contains("static let maxPending = 20"))
        XCTAssertTrue(pure.contains("init(messages: [ChatMessage] = [])"))
        XCTAssertTrue(pure.contains("mutating func enqueue(_ text: String, at: Date, id: UUID = UUID()) -> PendingPrompt?"))
        XCTAssertTrue(pure.contains("mutating func markSent(id: UUID)"))
        XCTAssertTrue(pure.contains("@discardableResult\n    mutating func remove(id: UUID) -> PendingPrompt?"))
        XCTAssertTrue(pure.contains("@discardableResult\n    mutating func reconcile(with messages: [ChatMessage]) -> [PendingPrompt]"))
        XCTAssertTrue(pure.contains("func displayMessages(server: [ChatMessage]) -> [ChatMessage]"))
        XCTAssertTrue(pure.contains("enum TurnStartPolicy"))
        XCTAssertTrue(pure.contains("static func startsNewTurn("))
        XCTAssertTrue(pure.contains("activityActive: Bool"))

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Support/PendingPromptQueue.swift\""))
        XCTAssertFalse(core.contains("\"Chat/SubagentBar.swift\""))
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(sharedExclude.contains("\"Chat/SubagentBar.swift\""))
        XCTAssertFalse(sharedExclude.contains("\"Support/PendingPromptQueue.swift\""))
        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        XCTAssertFalse(linuxGate.contains("PendingPromptQueue.swift"))
        XCTAssertFalse(linuxGate.contains("SubagentBar.swift"))

        let session = source("QuackCode/Chat/ChatSessionModel.swift")
        XCTAssertTrue(session.contains("@Published private(set) var pendingPromptQueue = PendingPromptQueue()"))
        XCTAssertTrue(session.contains("@Published private(set) var subagentItems: [SubagentEntry] = []"))
        XCTAssertTrue(session.contains("pendingPromptQueue = PendingPromptQueue(messages: messages)"))

        let pendingPrompts = block(startingAt: "var pendingPrompts: [PendingPrompt] {", in: session)
        XCTAssertTrue(pendingPrompts.contains("pendingPromptQueue.items"))

        let transcript = block(startingAt: "var transcript: [ChatMessage] {", in: session)
        XCTAssertTrue(transcript.contains("ChatOverlay.merge("))
        XCTAssertTrue(transcript.contains("pendingPromptQueue.displayMessages(server: server)"))
        XCTAssertTrue(transcript.contains("for form in questions { form.attach(to: &rows) }"))

        let refresh = block(startingAt: "func refresh(client: OpenCodeClient) async {", in: session)
        XCTAssertTrue(refresh.contains("var queue = pendingPromptQueue"))
        XCTAssertTrue(refresh.contains("queue.reconcile(with: messages)"))
        XCTAssertTrue(refresh.contains("if queue != pendingPromptQueue"))
        XCTAssertTrue(refresh.contains("pendingPromptQueue = queue"))

        let updateSubagents = block(startingAt: "func updateSubagents(_ entries: [SubagentEntry]) {", in: session)
        XCTAssertTrue(updateSubagents.contains("let sorted = SubagentRoster.sorted(entries)"))
        XCTAssertTrue(updateSubagents.contains("if sorted != subagentItems"))
        XCTAssertTrue(updateSubagents.contains("subagentItems = sorted"))

        let send = block(startingAt: "func send(client: OpenCodeClient) async {", in: session)
        XCTAssertTrue(send.contains("TurnStartPolicy.startsNewTurn("))
        XCTAssertTrue(send.contains("activityActive: activity.isActive"))
        XCTAssertTrue(send.contains("guard let pending = pendingPromptQueue.enqueue(text, at: Date()) else {"))
        XCTAssertTrue(send.contains("setError(PendingPromptError.tooMany)"))
        XCTAssertTrue(send.contains("if startsNewTurn {\n            markTurnStarted()\n            status = .running\n        }"))
        XCTAssertEqual(occurrences(of: "markTurnStarted()", in: send), 1)
        XCTAssertEqual(occurrences(of: "cancelTurnStart()", in: send), 1)
        XCTAssertTrue(send.contains("try await client.sendPrompt(sessionID: sessionID, text: text)"))
        XCTAssertTrue(send.contains("pendingPromptQueue.markSent(id: pending.id)"))
        XCTAssertTrue(send.contains("draft = \"\""))
        XCTAssertTrue(send.contains("await refresh(client: client)"))
        if let catchStart = send.range(of: "} catch {"),
           let catchEnd = send.range(of: "isSending = false", range: catchStart.upperBound..<send.endIndex) {
            let catchBlock = String(send[catchStart.lowerBound..<catchEnd.lowerBound])
            XCTAssertTrue(catchBlock.contains("pendingPromptQueue.remove(id: pending.id)"))
            XCTAssertTrue(catchBlock.contains("setError(error)"))
            XCTAssertFalse(catchBlock.contains("draft = \"\""))
            XCTAssertTrue(catchBlock.contains("if startsNewTurn {"))
            XCTAssertTrue(catchBlock.contains("cancelTurnStart()"))
            XCTAssertTrue(catchBlock.contains("status = previousStatus"))
        } else {
            XCTFail("No se encontró el catch de ChatSessionModel.send")
        }

        let client = source("QuackCode/Networking/OpenCodeClient.swift")
        let clientSend = block(startingAt: "func sendPrompt(sessionID: String, text: String) async throws {", in: client)
        XCTAssertTrue(clientSend.contains("JSONValue.data(from: [\"text\": text])"))
        XCTAssertFalse(clientSend.contains("\"delivery\""))
        XCTAssertFalse(clientSend.contains("\"steer\""))
        XCTAssertFalse(clientSend.contains("\"queue\""))

        let appModel = source("QuackCode/Store/AppModel.swift")
        let appSend = block(startingAt: "func sendPrompt(sessionID: String) async {", in: appModel)
        XCTAssertTrue(appSend.contains("chat.status.isAwaitingPermission"))
        XCTAssertTrue(appSend.contains("scheduleRefresh(sessionID: sessionID)"))
    }

    func testChatPanePendingRowsSubagentBarAndBackButtonSource() {
        let pane = source("QuackCode/Chat/ChatPane.swift")
        let body = block(startingAt: "var body: some View {", in: pane)
        XCTAssertTrue(body.contains("if app.subagentBackTarget(for: chat.sessionID) != nil {"))
        XCTAssertTrue(body.contains("backToParentButton"))
        XCTAssertTrue(body.contains("if !chat.subagentItems.isEmpty {"))
        XCTAssertTrue(body.contains("SubagentBar(chat: chat)"))

        let header = body.range(of: "            header")
        let back = body.range(of: "if app.subagentBackTarget(for: chat.sessionID) != nil {")
        let activity = body.range(of: "if chat.activity.isActive {")
        let bar = body.range(of: "if !chat.subagentItems.isEmpty {")
        let transcript = body.range(of: "            transcript")
        if let header, let back, let activity, let bar, let transcript {
            XCTAssertLessThan(header.lowerBound, back.lowerBound)
            XCTAssertLessThan(back.lowerBound, activity.lowerBound)
            XCTAssertLessThan(activity.lowerBound, bar.lowerBound)
            XCTAssertLessThan(bar.lowerBound, transcript.lowerBound)
        } else {
            XCTFail("No se pudo comprobar el orden del cuerpo de ChatPane")
        }

        let backButton = block(startingAt: "private var backToParentButton: some View {", in: pane)
        for token in [
            "Image(systemName: \"arrow.uturn.backward\")",
            "app.t(\"Volver al agente principal\", \"Back to main agent\")",
            "app.backToMainAgent(sessionID: chat.sessionID)",
            ".contentShape(Rectangle())",
            "OCGhostButtonStyle()",
            ".accessibilityLabel(app.t(\"Volver al agente principal\", \"Back to main agent\"))",
            ".accessibilityHint(app.t(",
            "\"Vuelve a la pestaña del agente principal\"",
            "\"Returns to the main agent tab\"",
            ".accessibilityIdentifier(\"chat.backToParent\")"
        ] {
            XCTAssertTrue(backButton.contains(token), "Falta \(token) en el botón de volver")
        }
        XCTAssertFalse(backButton.contains(".frame(minHeight: 44)"))

        let transcriptView = block(startingAt: "private var transcript: some View {", in: pane)
        XCTAssertTrue(transcriptView.contains("if chat.messages.isEmpty && chat.pendingPrompts.isEmpty {"))
        XCTAssertTrue(transcriptView.contains("emptyState"))
        XCTAssertTrue(transcriptView.contains("ForEach(chat.transcript.filter { !$0.id.hasPrefix(\"pending-\") }) { message in"))
        XCTAssertTrue(transcriptView.contains("ChatMessageRow(message: message, sessionID: chat.sessionID)"))
        XCTAssertTrue(transcriptView.contains("ForEach(chat.pendingPrompts) { pending in"))
        XCTAssertTrue(transcriptView.contains("pendingPromptRow(pending)"))
        XCTAssertTrue(transcriptView.contains(".id(\"pending-\\(pending.id.uuidString)\")"))
        XCTAssertTrue(transcriptView.contains("ChatWorkingRow()"))

        if let normal = transcriptView.range(of: "ForEach(chat.transcript.filter"),
           let pending = transcriptView.range(of: "ForEach(chat.pendingPrompts)"),
           let working = transcriptView.range(of: "ChatWorkingRow()") {
            XCTAssertLessThan(normal.lowerBound, pending.lowerBound)
            XCTAssertLessThan(pending.lowerBound, working.lowerBound)
        } else {
            XCTFail("No se pudo comprobar el orden de las filas pendientes")
        }

        let pendingRow = block(
            startingAt: "private func pendingPromptRow(_ pending: PendingPrompt) -> some View {",
            in: pane
        )
        for token in [
            "Text(app.t(\"usuario\", \"user\"))",
            ".font(OCTheme.mono(10, weight: .semibold))",
            ".textCase(.uppercase)",
            ".tracking(1.2)",
            ".foregroundStyle(OCTheme.accent)",
            "app.t(\"Enviando…\", \"Sending…\")",
            "app.t(\"En cola\", \"Queued\")",
            ".font(OCTheme.mono(10, weight: .semibold))",
            ".foregroundStyle(OCTheme.textMuted)",
            ".accessibilityElement(children: .ignore)",
            "app.t(",
            "\"Mensaje en cola: \\(pending.text)\"",
            "\"Queued message: \\(pending.text)\"",
            ".accessibilityIdentifier(\"chat.pendingPrompt\")"
        ] {
            XCTAssertTrue(pendingRow.contains(token), "Falta \(token) en la fila pendiente")
        }

        let signature = block(startingAt: "private var scrollSignature: String {", in: pane)
        XCTAssertTrue(signature.contains("let rows = chat.transcript.filter { !$0.id.hasPrefix(\"pending-\") }"))
        XCTAssertTrue(signature.contains("let last = rows.last"))
        XCTAssertTrue(signature.contains("String(rows.count)"))
        XCTAssertTrue(signature.contains("String(chat.pendingPrompts.count)"))
        XCTAssertTrue(signature.contains("$0.id.uuidString"))
        XCTAssertTrue(signature.contains("$0.state == .sending ? \"sending\" : \"queued\""))
        XCTAssertTrue(signature.contains("$0.text"))
        XCTAssertTrue(signature.contains("joined(separator: \",\")"))
        XCTAssertFalse(signature.contains("let transcript = chat.transcript"))

        XCTAssertTrue(pane.contains(".onChange(of: scrollSignature) {"))
        XCTAssertTrue(pane.contains("if scrollPolicy.followsLatest {"))
        XCTAssertTrue(pane.contains("scrollToBottom()"))
        XCTAssertTrue(pane.contains("scrollPolicy.contentChanged()"))
        XCTAssertTrue(pane.contains(".defaultScrollAnchor(restoresReadingPoint ? nil : UnitPoint.bottom, for: .initialOffset)"))
        XCTAssertTrue(pane.contains(".defaultScrollAnchor(.bottom, for: .alignment)"))
        XCTAssertTrue(pane.contains(".scrollPosition($scrollPosition)"))
        XCTAssertTrue(pane.contains("if new.isPastBottom, sizeChanged {"))
        XCTAssertFalse(pane.contains(".onSubmit"))
        XCTAssertFalse(pane.contains(".submitLabel(.send)"))
        XCTAssertEqual(occurrences(of: "sendPrompt()", in: pane), 2)
    }

    func testReadingPositionsSurviveRotationAndTabSwitches() {
        let pane = source("QuackCode/Chat/ChatPane.swift")
        for token in [
            "ScrollPosition(idType: String.self, edge: .bottom)",
            "init(chat: ChatSessionModel)",
            "ScrollPosition(idType: String.self, point: CGPoint(x: 0, y: pointY))",
            "_restoresReadingPoint = State(initialValue: true)",
            "restoresReadingPoint ? nil : UnitPoint.bottom",
            "chat.scrollPolicy = scrollPolicy",
            "chat.scrollPointY = pointY",
            ".scrollTargetLayout()",
            ".scrollPosition($scrollPosition)",
            "containerWidth: geometry.containerSize.width",
            "new.changedWidth(from: old)",
            "if new.isPastBottom, sizeChanged {"
        ] {
            XCTAssertTrue(pane.contains(token), "Falta \(token) en ChatPane")
        }
        XCTAssertTrue(pane.contains("MarkdownBlockCache.shared.blocks(for: text)"))
        XCTAssertTrue(pane.contains("MarkdownBlockCache.shared.store(parsedBlocks, for: value)"))

        let local = source("QuackCode/Chat/LocalChatPane.swift")
        for token in [
            "ScrollPosition(idType: String.self, edge: .bottom)",
            "init(chat: LocalChatSessionModel)",
            "ScrollPosition(idType: String.self, point: CGPoint(x: 0, y: pointY))",
            "chat.scrollMemory.remember(",
            "pointY: new.contentOffsetY + new.topInset",
            ".scrollTargetLayout()",
            ".scrollPosition($scrollPosition)"
        ] {
            XCTAssertTrue(local.contains(token), "Falta \(token) en LocalChatPane")
        }

        let harness = source("QuackCode/Chat/HarnessChatPane.swift")
        for token in [
            "ScrollPosition(idType: String.self, edge: .bottom)",
            "init(chat: HarnessChatSessionModel)",
            "ScrollPosition(idType: String.self, point: CGPoint(x: 0, y: pointY))",
            "chat.scrollMemory.remember(",
            "pointY: new.contentOffsetY + new.topInset",
            ".scrollTargetLayout()",
            ".scrollPosition($scrollPosition)"
        ] {
            XCTAssertTrue(harness.contains(token), "Falta \(token) en HarnessChatPane")
        }

        let sessionModel = source("QuackCode/Chat/ChatSessionModel.swift")
        XCTAssertTrue(sessionModel.contains("var scrollPolicy = ChatScrollPolicy()"))
        XCTAssertTrue(sessionModel.contains("var scrollPointY: CGFloat?"))
        XCTAssertTrue(source("QuackCode/Chat/LocalChatSessionModel.swift").contains("var scrollMemory = ChatScrollMemory()"))
        XCTAssertTrue(source("QuackCode/Chat/HarnessChatSessionModel.swift").contains("var scrollMemory = ChatScrollMemory()"))

        let preview = source("QuackCode/Files/MarkdownPreview.swift")
        for token in [
            "ScrollPosition(idType: Int.self, edge: .top)",
            ".scrollTargetLayout()",
            ".scrollPosition($scrollPosition)"
        ] {
            XCTAssertTrue(preview.contains(token), "Falta \(token) en MarkdownPreview")
        }

        let file = source("QuackCode/Files/FilePane.swift")
        for token in [
            "ScrollPosition(idType: Int.self, edge: .top)",
            ".scrollTargetLayout()",
            ".scrollPosition($sourcePosition)"
        ] {
            XCTAssertTrue(file.contains(token), "Falta \(token) en FilePane")
        }

        let strip = source("QuackCode/Views/TabStripView.swift")
        for token in [
            "private final class TabStripGeometry",
            "func isVisible(_ id: UUID) -> Bool",
            "if geometry.isVisible(id) { return }",
            "proxy.scrollTo(id, anchor: .center)"
        ] {
            XCTAssertTrue(strip.contains(token), "Falta \(token) en TabStripView")
        }
    }

    func testSubagentBarAndAppModelSource() {
        let bar = source("QuackCode/Chat/SubagentBar.swift")
        XCTAssertTrue(bar.contains("struct SubagentBar: View"))
        XCTAssertTrue(bar.contains("@EnvironmentObject private var app: AppModel"))
        XCTAssertTrue(bar.contains("@ObservedObject var chat: ChatSessionModel"))
        XCTAssertTrue(bar.contains("private var workingCount: Int"))
        XCTAssertTrue(bar.contains("chat.subagentItems.filter { $0.status == .working }.count"))
        XCTAssertTrue(bar.contains("OCEyebrow(text: app.t(\"Subagentes\", \"Subagents\"))"))
        XCTAssertTrue(bar.contains(".accessibilityAddTraits(.isHeader)"))
        XCTAssertTrue(bar.contains("Text(app.t(\"\\(workingCount) trabajando\", \"\\(workingCount) working\")).font(OCTheme.mono(10)).foregroundStyle(OCTheme.textMuted)"))
        XCTAssertTrue(bar.contains(".accessibilityElement(children: .contain)"))
        XCTAssertTrue(bar.contains(".accessibilityLabel(app.t(\"Subagentes\", \"Subagents\"))"))
        XCTAssertTrue(bar.contains(".accessibilityIdentifier(\"chat.subagents\")"))
        XCTAssertTrue(bar.contains(".accessibilityIdentifier(\"chat.subagent.\\(entry.id)\")"))
        XCTAssertTrue(bar.contains(".buttonStyle(.plain)"))
        XCTAssertTrue(bar.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(bar.contains(".accessibilityLabel(\"\\(SubagentRoster.displayName(entry)), \\(SubagentRoster.statusLabel(entry.status)), \\(entry.id)\")"))
        XCTAssertTrue(bar.contains(".accessibilityHint(app.t(\"Abre la sesión del subagente\", \"Opens the subagent session\"))"))
        XCTAssertTrue(bar.contains("await app.openSubagent("))
        XCTAssertTrue(bar.contains("sessionID: entry.id"))
        XCTAssertTrue(bar.contains("title: entry.title"))
        XCTAssertTrue(bar.contains("parentID: entry.parentID"))
        XCTAssertTrue(bar.contains("ProgressView().controlSize(.mini).tint(OCTheme.amber)"))
        XCTAssertTrue(bar.contains("Image(systemName: \"checkmark.circle.fill\").foregroundStyle(OCTheme.green)"))
        XCTAssertTrue(bar.contains("Image(systemName: \"exclamationmark.triangle.fill\").foregroundStyle(OCTheme.red)"))
        XCTAssertTrue(bar.contains("Text(SubagentRoster.displayName(entry)).font(OCTheme.mono(11, weight: .medium)).foregroundStyle(OCTheme.textBright)"))
        XCTAssertTrue(bar.contains("Text(\"\\(SubagentRoster.shortID(entry.id)) · \\(SubagentRoster.statusLabel(entry.status))\").font(OCTheme.mono(10)).foregroundStyle(OCTheme.textMuted)"))
        XCTAssertTrue(bar.contains(".frame(minHeight: OCTheme.tapTarget)"))
        XCTAssertTrue(bar.contains(".contentShape(Rectangle())"))
        for forbidden in ["Color(", ".shadow(", "OCTheme.mono(9", "print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(bar.contains(forbidden), "Token prohibido en SubagentBar: \(forbidden)")
        }

        let appModel = source("QuackCode/Store/AppModel.swift")
        XCTAssertTrue(appModel.contains("@Published private(set) var subagentParentLinks = SubagentParentLink()"))
        XCTAssertFalse(appModel.contains("subagentParentLinks.record"))

        let handle = block(startingAt: "private func handle(event: ServerEvent) {", in: appModel)
        XCTAssertTrue(handle.contains("subagents.apply(event, at: Date())"))
        XCTAssertTrue(handle.contains("if let change {"))
        XCTAssertTrue(handle.contains("applySubagent(change)"))
        XCTAssertTrue(handle.contains("subagents.isSubagent(child)"))
        XCTAssertTrue(handle.contains("event.type == \"session.created\""))
        XCTAssertTrue(handle.contains("event.type == \"session.forked\""))
        XCTAssertTrue(handle.contains("recordSubagentLinks()"))
        XCTAssertTrue(handle.contains("chats[ancestor]?.updateSubagents(subagents.entries(for: ancestor))"))
        XCTAssertFalse(handle.contains("subagentStarted("))
        XCTAssertFalse(handle.contains("subagentFinished("))

        let apply = block(startingAt: "private func applySubagent(_ change: SubagentChange) {", in: appModel)
        XCTAssertTrue(apply.contains("chat.subagentStarted(child)"))
        XCTAssertTrue(apply.contains("chat.subagentFinished(child)"))
        XCTAssertTrue(apply.contains("chat.updateSubagents(subagents.entries(for: ancestor))"))

        let sync = block(startingAt: "private func syncSubagents(", in: appModel)
        XCTAssertTrue(sync.contains("subagents.link("))
        XCTAssertTrue(sync.contains("fork: child.isFork"))
        XCTAssertTrue(sync.contains("title: child.title"))
        XCTAssertTrue(sync.contains("agent: child.selection.agent"))
        XCTAssertTrue(sync.contains("at: Date()"))
        XCTAssertTrue(sync.contains("recordSubagentLinks()"))
        XCTAssertTrue(sync.contains("chat.updateSubagents(subagents.entries(for: chat.sessionID))"))
        XCTAssertTrue(sync.contains("subagents.setRunning(activeIDs, at: Date())"))
        XCTAssertTrue(sync.contains("chat.syncSubagents("))
        if let guardRange = sync.range(of: "guard let activeIDs, complete else { continue }"),
           let recordRange = sync.range(of: "recordSubagentLinks()"),
           let setRange = sync.range(of: "subagents.setRunning(activeIDs, at: Date())") {
            XCTAssertLessThan(recordRange.lowerBound, guardRange.lowerBound)
            XCTAssertLessThan(guardRange.lowerBound, setRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar el orden de syncSubagents")
        }

        let record = block(startingAt: "private func recordSubagentLinks() {", in: appModel)
        XCTAssertTrue(record.contains("var rebuilt = SubagentParentLink()"))
        XCTAssertTrue(record.contains("for entry in subagents.entries.values"))
        XCTAssertTrue(record.contains("if let parent = entry.parentID"))
        XCTAssertTrue(record.contains("rebuilt.record(child: entry.id, parent: parent)"))
        XCTAssertTrue(record.contains("if rebuilt != subagentParentLinks"))
        XCTAssertTrue(record.contains("subagentParentLinks = rebuilt"))

        let open = block(
            startingAt: "func openSubagent(sessionID: String, title: String?, parentID: String? = nil) async {",
            in: appModel
        )
        XCTAssertTrue(open.contains("if let parentID,"))
        XCTAssertTrue(open.contains("subagents.entries[sessionID]?.parentID == parentID"))
        XCTAssertTrue(open.contains("recordSubagentLinks()"))
        XCTAssertTrue(open.contains("activeSection = .work"))
        XCTAssertTrue(open.contains("selectTab(existing.id)"))
        XCTAssertTrue(open.contains("Haptics.tap()"))
        XCTAssertTrue(open.contains("client.session(id: sessionID)"))
        XCTAssertTrue(open.contains("openChat(session)"))
        XCTAssertTrue(open.contains("let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)"))
        XCTAssertTrue(open.contains("!trimmedTitle.isEmpty"))
        XCTAssertTrue(open.contains("title: trimmedTitle"))
        XCTAssertTrue(open.contains("updated: Date().timeIntervalSince1970 * 1000"))
        XCTAssertFalse(open.contains("switchServer"))
        XCTAssertFalse(open.contains("removeValue"))
        XCTAssertFalse(open.contains("closeTab"))
        XCTAssertFalse(open.contains("tabs.remove"))

        let back = block(startingAt: "func backToMainAgent(sessionID: String) {", in: appModel)
        XCTAssertTrue(back.contains("guard let target = subagentBackTarget(for: sessionID) else { return }"))
        XCTAssertTrue(back.contains("tabs.first(where: { $0.tab.chatSessionID == target })"))
        XCTAssertTrue(back.contains("activeSection = .work"))
        XCTAssertTrue(back.contains("selectTab(existing.id)"))
        XCTAssertTrue(back.contains("Haptics.tap()"))
        XCTAssertTrue(back.contains("Task { await openSession(target) }"))
        XCTAssertFalse(back.contains("client.session"))
        XCTAssertFalse(back.contains("switchServer"))
        XCTAssertFalse(back.contains("removeValue"))
        XCTAssertFalse(back.contains("closeTab"))
        XCTAssertFalse(back.contains("tabs.remove"))
        XCTAssertFalse(back.contains("chats["))

        let target = block(
            startingAt: "func subagentBackTarget(for sessionID: String) -> String? {",
            in: appModel
        )
        XCTAssertTrue(target.contains("subagentParentLinks.backTarget(of: sessionID)"))

        let tearDown = block(startingAt: "private func tearDownRuntime() {", in: appModel)
        XCTAssertTrue(tearDown.contains("subagentParentLinks = SubagentParentLink()"))
    }

    func testSelfCheckTestsDocsHelpAndReadme() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let pendingCheck = block(
            startingAt: "check(L(\"Sesión: prompts en cola y reconciliación\", \"Session: queued prompts and reconcile\"))",
            in: selfCheck
        )
        for token in [
            "let messages", "PendingPromptQueue(", "enqueue(", "reconcile(with: messages)",
            "displayMessages(server: messages)", "isSynthetic: true",
            "pending-\\(second.id.uuidString)", "knownUserMessageIDs"
        ] {
            XCTAssertTrue(pendingCheck.contains(token), "Falta \(token) en SelfCheck de prompts")
        }

        let rosterCheck = block(
            startingAt: "check(L(\"Sesión: subagentes, estado y orden\", \"Session: subagents, status and order\"))",
            in: selfCheck
        )
        for token in [
            "SubagentTracker", "tracker.link(", "SubagentRoster.sorted(",
            "SubagentRoster.displayName(", "SubagentRoster.statusLabel(",
            "entries(for: \"main\")", "fork: true"
        ] {
            XCTAssertTrue(rosterCheck.contains(token), "Falta \(token) en SelfCheck de subagentes")
        }

        let linkCheck = block(
            startingAt: "check(L(\"Sesión: volver al agente principal\", \"Session: back to main agent\"))",
            in: selfCheck
        )
        for token in [
            "SubagentParentLink", "record(child: ", "backTarget(of: ",
            "links.record(child: \"a\", parent: \"b\")",
            "links.backTarget(of: \"grand\") == \"main\""
        ] {
            XCTAssertTrue(linkCheck.contains(token), "Falta \(token) en SelfCheck de volver al agente")
        }

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let classBlock = block(startingAt: "final class SelfCheckTests: XCTestCase {", in: selfCheckTests)
        XCTAssertTrue(classBlock.contains("func testSessionChatChecksArePresentAndPasses() {"))
        let sessionMethod = block(
            startingAt: "func testSessionChatChecksArePresentAndPasses() {",
            in: selfCheckTests
        )
        for name in [
            "Sesión: prompts en cola y reconciliación",
            "Sesión: subagentes, estado y orden",
            "Sesión: volver al agente principal",
            "Session: queued prompts and reconcile",
            "Session: subagents, status and order",
            "Session: back to main agent"
        ] {
            XCTAssertTrue(sessionMethod.contains(name), "Falta \(name)")
        }
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: sessionMethod), 6)
        for (name, expected) in [
            ("func testLocalModelChecksArePresentAndPasses() {", 6),
            ("func testLocalChatChecksArePresentAndPasses() {", 8),
            ("func testHarnessBoardCheckIsPresentAndPasses() {", 2),
            ("func testHandoffChecksArePresentAndPasses() {", 6),
            ("func testRelayChecksArePresentAndPasses() {", 4)
        ] {
            let method = block(startingAt: name, in: selfCheckTests)
            XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: method), expected, name)
        }
        let endifRange = try! XCTUnwrap(selfCheckTests.range(of: "#endif"))
        let classRange = try! XCTUnwrap(selfCheckTests.range(of: classBlock))
        XCTAssertLessThan(classRange.upperBound, endifRange.lowerBound)

        let help = source("QuackCode/Views/HelpSheet.swift")
        XCTAssertTrue(help.contains("id: 2,"))
        XCTAssertTrue(help.contains("id: 14,"))
        let topic = slice(from: "id: 2,", to: "id: 3,", in: help)
        for token in [
            "La sesión", "The session",
            "En el compositor, Return añade una línea nueva y la flecha de enviar manda el mensaje.",
            "In the composer, Return adds a new line and the send arrow sends the message.",
            "en cola", "queued", "Subagentes", "Subagents",
            "barra de subagentes", "subagent bar",
            "Volver al agente principal", "Back to main agent"
        ] {
            XCTAssertTrue(topic.contains(token), "Falta \(token) en HelpSheet id 2")
        }

        let readme = source("README.md")
        let chatSection = slice(from: "### Chat", to: "### Voice", in: readme)
        XCTAssertTrue(chatSection.contains("- Type in the bottom composer: the arrow sends the message and Return adds a new line."))
        for token in [
            "En cola", "Queued", "Enviando…", "Sending…", "chat.pendingPrompt",
            "Subagentes", "Subagents", "chat.subagents", "chat.subagent.",
            "Volver al agente principal", "Back to main agent",
            "Vuelve a la pestaña del agente principal", "Returns to the main agent tab",
            "chat.backToParent", "API assumptions", "Known limitations",
            "payload text-only", "no delivery/steer/queue", "pending memory-only",
            "no retry", "fork-descendant no button", "openSubagent",
            "backToMainAgent", "openSession", "silent"
        ] {
            XCTAssertTrue(chatSection.contains(token), "Falta \(token) en README Chat")
        }

        let evaluation = source("Docs/multi-harness-evaluation.md")
        XCTAssertTrue(evaluation.contains("no S7"))
        let sprint7 = slice(from: "### Sprint 7", to: "### What cannot be verified here", in: evaluation)
        for token in [
            "Sprint 7", "PendingPromptQueueTests", "TurnStartPolicyTests",
            "SubagentRosterTests", "SubagentParentLinkTests", "SessionChatSourceTests",
            "100", "91", "payload text-only", "no delivery/steer/queue",
            "pending memory-only", "no retry", "fork-descendant no button",
            "openSubagent", "backToMainAgent", "openSession", "silent",
            "xcodebuild", "SwiftUI", "VoiceOver", "real taps", "44 pt",
            "DemoServer", "SelfCheckTests", "tearDownRuntime",
            "rebuild/fork-pruning", "No S8/S9 completion claims"
        ] {
            XCTAssertTrue(sprint7.contains(token), "Falta \(token) en la evaluación Sprint 7")
        }
        XCTAssertFalse(sprint7.contains("Sprint 8"))
        XCTAssertFalse(sprint7.contains("Sprint 9"))
    }
}
