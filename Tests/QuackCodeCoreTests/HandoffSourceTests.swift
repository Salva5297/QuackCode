import XCTest
@testable import QuackCodeCore

/// Source-level checks for Sprint 5 handoff delivery, panes, sheet, docs and
/// package rules that cannot run on Linux.
final class HandoffSourceTests: XCTestCase {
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

    func testAppModelHarnessesAndClientSource() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        XCTAssertTrue(appModel.contains("@Published var handoffRequest: HandoffRequest?"))
        XCTAssertTrue(appModel.contains("@Published var handoffs: [HandoffRecord] = []"))
        XCTAssertTrue(appModel.contains("self.handoffs = HandoffLog.load()"))
        XCTAssertTrue(appModel.contains("func scheduleRefresh(sessionID: String) {"))
        XCTAssertFalse(appModel.contains("private func scheduleRefresh(sessionID: String) {"))

        let harnesses = source("QuackCode/Store/AppModel+Harnesses.swift")
        let request = block(startingAt: "struct HandoffRequest: Identifiable, Equatable {", in: harnesses)
        XCTAssertTrue(request.contains("var id: UUID"))
        XCTAssertTrue(request.contains("var source: HandoffSource"))
        XCTAssertTrue(request.contains("var body: String"))
        XCTAssertTrue(request.contains("var prompt: String?"))

        let begin = block(startingAt: "func beginHandoff(source: HandoffSource, body: String, prompt: String?) {", in: harnesses)
        XCTAssertTrue(begin.contains("handoffRequest = HandoffRequest(id: UUID(), source: source, body: body, prompt: prompt)"))

        let options = block(startingAt: "func handoffOptions(for source: HandoffSource) async -> [HandoffTargetOption] {", in: harnesses)
        XCTAssertTrue(options.contains("if let activeID = activeServerID {"))
        XCTAssertTrue(options.contains("if let client, let fetched = try? await client.sessions() {"))
        XCTAssertTrue(options.contains(".filter { !$0.isTerminalHost && $0.parentID == nil }"))
        XCTAssertTrue(options.contains("HandoffSessionSummary(id: $0.id, title: $0.title ?? \"\")"))
        XCTAssertTrue(options.contains("name: activeBookmark?.displayName ?? t(\"Servidor\", \"Server\")"))
        XCTAssertTrue(options.contains("isActive: true"))
        XCTAssertTrue(options.contains("for bookmark in servers.filter { $0.id != activeServerID } {"))
        XCTAssertTrue(options.contains("name: bookmark.displayName"))
        XCTAssertTrue(options.contains("isActive: false"))
        XCTAssertTrue(options.contains("sessions: []"))
        XCTAssertTrue(options.contains("HandoffLocalInput("))
        XCTAssertTrue(options.contains("models: localProbeOutcome(for: endpoint)?.models ?? []"))
        XCTAssertTrue(options.contains("conversations: localConversations.filter { $0.endpointID == endpoint.id }"))
        XCTAssertTrue(options.contains("HandoffTargetDirectory.options(HandoffTargetInputs("))
        XCTAssertFalse(options.contains("ServerBookmarksStorage"))

        let deliver = block(startingAt: "func deliverHandoff(", in: harnesses)
        XCTAssertTrue(deliver.contains("HandoffDeliveryPlanner.steps("))
        XCTAssertTrue(deliver.contains("envelope: envelope"))
        XCTAssertTrue(deliver.contains("rendered: rendered"))
        XCTAssertTrue(deliver.contains("target: target"))
        XCTAssertTrue(deliver.contains("activeServerID: activeServerID"))
        XCTAssertTrue(deliver.contains("handoffClient(for: serverID)"))
        XCTAssertTrue(deliver.contains("try await client.sendPrompt(sessionID: sessionID, text: text)"))
        XCTAssertTrue(deliver.contains("let created = try await client.createSession("))
        XCTAssertTrue(deliver.contains("title: title"))
        XCTAssertTrue(deliver.contains("directory: bookmark.defaultDirectory"))
        XCTAssertTrue(deliver.contains("agent: serverID == activeServerID ? lastAgentID : nil"))
        XCTAssertTrue(deliver.contains("model: serverID == activeServerID ? lastModel : nil"))
        XCTAssertTrue(deliver.contains("try await client.sendPrompt(sessionID: created.id, text: text)"))
        XCTAssertTrue(deliver.contains("await openSession(sessionID)"))
        XCTAssertTrue(deliver.contains("openChat(created)"))
        XCTAssertTrue(deliver.contains("scheduleRefresh(sessionID: sessionID)"))
        XCTAssertTrue(deliver.contains("scheduleRefresh(sessionID: created.id)"))
        XCTAssertTrue(deliver.contains("HandoffFailureMapper.openCode(error)"))
        XCTAssertTrue(deliver.contains("failure: .unreachable"))
        XCTAssertTrue(deliver.contains("deliverLocalHandoff("))
        XCTAssertFalse(deliver.contains("switchServer"))

        let client = block(startingAt: "private func handoffClient(for serverID: UUID)", in: harnesses)
        XCTAssertTrue(client.contains("if serverID == activeServerID {"))
        XCTAssertTrue(client.contains("guard let client, let bookmark = activeBookmark else { return nil }"))
        XCTAssertTrue(client.contains("servers.first(where: { $0.id == serverID })"))
        XCTAssertTrue(client.contains("OpenCodeClient("))
        XCTAssertTrue(client.contains("settings: bookmark.connectionSettings"))
        XCTAssertTrue(client.contains("password: Keychain.load(account: bookmark.keychainAccount)"))
        XCTAssertFalse(client.contains("switchServer"))

        let local = block(startingAt: "private func deliverLocalHandoff(", in: harnesses)
        XCTAssertTrue(local.contains("guard let endpoint = localEndpoints.first(where: { $0.id == endpointID }) else {"))
        XCTAssertTrue(local.contains("return .localEndpointMissing"))
        XCTAssertTrue(local.contains("$0.id == conversationID && $0.endpointID == endpointID"))
        XCTAssertTrue(local.contains("return .notFound"))
        XCTAssertTrue(local.contains("let outcome = localProbeOutcome(for: endpoint)"))
        XCTAssertTrue(local.contains("if let outcome {"))
        XCTAssertTrue(local.contains("outcome.models.first(where: { $0.id == conversation.modelID })"))
        XCTAssertTrue(local.contains("model.isChatCapable"))
        XCTAssertTrue(local.contains("return .localModelMissing"))
        XCTAssertTrue(local.contains("if session.isGenerating { return .busy }"))
        XCTAssertTrue(local.contains("openLocalChat(conversationID: conversationID, endpointID: endpointID)"))
        XCTAssertTrue(local.contains("session.receiveHandoff(text: text, origin: origin)"))
        XCTAssertTrue(local.contains("HandoffFailureMapper.localReceive("))
        XCTAssertTrue(local.contains("sessionFailure: session.failure"))
        XCTAssertTrue(local.contains("isGenerating: session.isGenerating"))
        XCTAssertTrue(local.contains("guard let outcome,"))
        XCTAssertTrue(local.contains("HandoffFormatter.sessionTitle(fromTitle: envelope.fromTitle)"))
        XCTAssertTrue(local.contains("LocalConversation("))
        XCTAssertTrue(local.contains("LocalConversationStore.upsert(conversation, in: localConversations)"))
        XCTAssertTrue(local.contains("LocalConversationStore.save(localConversations)"))

        let append = block(startingAt: "private func appendHandoffRecord(", in: harnesses)
        XCTAssertTrue(append.contains("id: UUID()"))
        XCTAssertTrue(append.contains("createdAt: Date()"))
        XCTAssertTrue(append.contains("sourceLabel: envelope.fromLabel"))
        XCTAssertTrue(append.contains("targetLabel: targetLabel"))
        XCTAssertTrue(append.contains("reason: envelope.reason"))
        XCTAssertTrue(append.contains("status: failure == nil ? .delivered : .failed"))
        XCTAssertTrue(append.contains("failure: failure"))
        XCTAssertTrue(append.contains("truncated: envelope.truncated"))
        XCTAssertTrue(append.contains("characters: rendered.count"))
        XCTAssertTrue(append.contains("handoffs = HandoffLog.append(record, to: handoffs)"))
        XCTAssertTrue(append.contains("HandoffLog.save(handoffs)"))
        XCTAssertFalse(append.contains("envelope.body"))
        XCTAssertFalse(append.contains("envelope.prompt"))
        XCTAssertFalse(append.contains("apiKey"))

        let clientSource = source("QuackCode/Networking/OpenCodeClient.swift")
        let send = block(startingAt: "private func send(_ request: URLRequest) async throws -> Data {", in: clientSource)
        XCTAssertTrue(
            send.contains("catch is CancellationError") || send.contains("catch let error as CancellationError")
        )
        XCTAssertTrue(send.contains("throw error"))
        XCTAssertTrue(send.contains("throw urlError"))

        let engine = source("QuackCode/Support/HandoffEngine.swift")
        XCTAssertTrue(engine.contains("#if canImport(FoundationNetworking)"))
        XCTAssertTrue(engine.contains("import FoundationNetworking"))
        let mapper = block(startingAt: "enum HandoffFailureMapper {", in: engine)
        XCTAssertTrue(mapper.contains("case .http(let code, _):"))
        XCTAssertTrue(mapper.contains("case .network(let urlError):"))
        XCTAssertTrue(mapper.contains("case .transport, .invalidConfiguration, .malformed:"))
        XCTAssertTrue(mapper.contains("if error is CancellationError { return .cancelled }"))
        XCTAssertTrue(mapper.contains("return urlError.code == .cancelled ? .cancelled : .unreachable"))
        XCTAssertFalse(harnesses.contains("LocalEndpointClient"))
        XCTAssertFalse(harnesses.contains("LocalEndpointError"))
    }

    func testLocalChatSessionAndPaneMessageMenus() {
        let session = source("QuackCode/Chat/LocalChatSessionModel.swift")
        let receive = block(startingAt: "func receiveHandoff(text: String, origin: LocalMessageOrigin, now: Date = Date()) -> Bool {", in: session)
        XCTAssertTrue(receive.contains("guard !engine.isGenerating else { return false }"))
        XCTAssertTrue(receive.contains("if let failure = preflightFailure() {"))
        XCTAssertTrue(receive.contains("return false"))
        XCTAssertTrue(receive.contains("guard engine.beginTurn(prompt: text, now: now, origin: origin) else { return false }"))
        XCTAssertTrue(receive.contains("syncFromEngine()"))
        XCTAssertTrue(receive.contains("onChange?(engine.conversation)"))
        XCTAssertTrue(receive.contains("startStreaming()"))
        XCTAssertTrue(receive.contains("return true"))

        let chatPane = source("QuackCode/Chat/ChatPane.swift")
        XCTAssertTrue(chatPane.contains(".sheet(item: $app.handoffRequest)"))
        XCTAssertTrue(chatPane.contains("HandoffSheet(request: request)"))
        XCTAssertTrue(chatPane.contains("ChatMessageRow(message: message, sessionID: chat.sessionID)"))
        XCTAssertTrue(chatPane.contains("let sessionID: String"))
        let equality = block(startingAt: "static func == (lhs: ChatMessageRow, rhs: ChatMessageRow) -> Bool {", in: chatPane)
        XCTAssertTrue(equality.contains("lhs.message == rhs.message"))
        XCTAssertFalse(equality.contains("sessionID"))
        let chatMenu = block(startingAt: "private var messageMenu: some View {", in: chatPane)
        XCTAssertTrue(chatMenu.contains("copyMenu"))
        XCTAssertTrue(chatMenu.contains("if message.role == .user || message.role == .assistant {"))
        XCTAssertTrue(chatMenu.contains("app.beginHandoff("))
        XCTAssertTrue(chatMenu.contains("source: handoffSource"))
        XCTAssertTrue(chatMenu.contains("body: message.role == .assistant ? answerText : message.text"))
        XCTAssertTrue(chatMenu.contains("prompt: message.role == .assistant"))
        XCTAssertTrue(chatMenu.contains("HandoffComposer.prompt(before: message.id, in: app.chats[sessionID]?.messages ?? [])"))
        XCTAssertTrue(chatMenu.contains(": nil"))
        XCTAssertTrue(chatMenu.contains("Label(app.t(\"Enviar a…\", \"Send to…\"), systemImage: \"arrowshape.turn.up.right\")"))
        let chatSource = block(startingAt: "private var handoffSource: HandoffSource {", in: chatPane)
        XCTAssertTrue(chatSource.contains("kind: .openCode"))
        XCTAssertTrue(chatSource.contains("HarnessBoardBuilder.openCodeLabel("))
        XCTAssertTrue(chatSource.contains("app.activeBookmark?.displayName ?? app.t(\"Servidor\", \"Server\")"))
        XCTAssertTrue(chatSource.contains("app.chats[sessionID].map { app.visibleTitle(for: $0) } ?? app.t(\"Sesión\", \"Session\")"))
        XCTAssertTrue(chatSource.contains("serverID: app.activeServerID"))
        XCTAssertTrue(chatSource.contains("sessionID: sessionID"))
        XCTAssertTrue(chatSource.contains("hop: 0"))
        let copyMenu = block(startingAt: "private var copyMenu: some View {", in: chatPane)
        XCTAssertTrue(copyMenu.contains("Label(app.t(\"Copiar\", \"Copy\"), systemImage: \"doc.on.doc\")"))
        XCTAssertEqual(occurrences(of: ".contextMenu { messageMenu }", in: chatPane), 2)
        XCTAssertEqual(occurrences(of: ".contextMenu { copyMenu }", in: chatPane), 1)

        let localPane = source("QuackCode/Chat/LocalChatPane.swift")
        XCTAssertTrue(localPane.contains(".sheet(item: $app.handoffRequest)"))
        XCTAssertTrue(localPane.contains("HandoffSheet(request: request)"))
        XCTAssertTrue(localPane.contains("LocalChatMessageRow(message: message, conversationID: chat.conversation.id)"))
        XCTAssertTrue(localPane.contains("let conversationID: UUID"))
        let localMenu = block(startingAt: "private var messageMenu: some View {", in: localPane)
        XCTAssertTrue(localMenu.contains("Button(app.t(\"Copiar\", \"Copy\"))"))
        XCTAssertTrue(localMenu.contains("if message.role == .user || message.role == .assistant {"))
        XCTAssertTrue(localMenu.contains("app.beginHandoff("))
        XCTAssertTrue(localMenu.contains("source: handoffSource"))
        XCTAssertTrue(localMenu.contains("body: message.text"))
        XCTAssertTrue(localMenu.contains("prompt: message.role == .assistant"))
        XCTAssertTrue(localMenu.contains("HandoffComposer.prompt(before: message.id, in: conversation?.messages ?? [])"))
        XCTAssertTrue(localMenu.contains(": nil"))
        XCTAssertTrue(localMenu.contains("Label(app.t(\"Enviar a…\", \"Send to…\"), systemImage: \"arrowshape.turn.up.right\")"))
        XCTAssertEqual(occurrences(of: ".contextMenu { messageMenu }", in: localPane), 2)
        let conversationBlock = block(startingAt: "private var conversation: LocalConversation? {", in: localPane)
        XCTAssertTrue(conversationBlock.contains("app.localConversations.first { $0.id == conversationID } ?? app.localChats[conversationID]?.conversation"))
        let endpointBlock = block(startingAt: "private var endpoint: LocalEndpoint? {", in: localPane)
        XCTAssertTrue(endpointBlock.contains("conversation.flatMap { conversation in"))
        XCTAssertTrue(endpointBlock.contains("app.localEndpoints.first { $0.id == conversation.endpointID }"))
        let localSource = block(startingAt: "private var handoffSource: HandoffSource {", in: localPane)
        XCTAssertTrue(localSource.contains("kind: .localModel"))
        XCTAssertTrue(localSource.contains("HarnessBoardBuilder.localLabel("))
        XCTAssertTrue(localSource.contains("endpoint?.displayName ?? app.t(\"Servidor no guardado\", \"Server not saved\")"))
        XCTAssertTrue(localSource.contains("kind: endpoint?.kind ?? .openAICompatible"))
        XCTAssertTrue(localSource.contains("conversation?.displayTitle ?? app.t(\"Chat local\", \"Local chat\")"))
        XCTAssertTrue(localSource.contains("endpointID: conversation?.endpointID"))
        XCTAssertTrue(localSource.contains("conversationID: conversationID"))
        XCTAssertTrue(localSource.contains("hop: 0"))
    }

    func testHandoffSheetSource() {
        let sheet = source("QuackCode/Views/HandoffSheet.swift")
        XCTAssertTrue(sheet.contains("struct HandoffSheet: View"))
        XCTAssertTrue(sheet.contains("@EnvironmentObject private var app: AppModel"))
        XCTAssertTrue(sheet.contains("@Environment(\\.dismiss) private var dismiss"))
        XCTAssertTrue(sheet.contains("let request: HandoffRequest"))
        XCTAssertTrue(sheet.contains("NavigationStack {"))
        XCTAssertTrue(sheet.contains("ScrollView {"))
        XCTAssertTrue(sheet.contains(".navigationTitle(app.t(\"Enviar a otro arnés\", \"Send to another harness\"))"))
        XCTAssertTrue(sheet.contains(".navigationBarTitleDisplayMode(.inline)"))
        XCTAssertTrue(sheet.contains(".presentationDetents([.medium, .large])"))
        XCTAssertTrue(sheet.contains(".presentationBackground(OCTheme.canvas)"))
        XCTAssertTrue(sheet.contains(".accessibilityIdentifier(\"handoff.sheet\")"))
        XCTAssertTrue(sheet.contains("@State private var includePrompt = true"))

        let close = block(startingAt: "private var closeButton: some View {", in: sheet)
        XCTAssertTrue(close.contains("Image(systemName: \"xmark\")"))
        XCTAssertTrue(close.contains("frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)"))
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))
        XCTAssertTrue(close.contains("app.t(\"Cerrar\", \"Close\")"))

        XCTAssertTrue(sheet.contains("OCEyebrow(text: app.t(\"Mensaje\", \"Message\"))"))
        XCTAssertTrue(sheet.contains("OCEyebrow(text: app.t(\"Destino\", \"Target\"))"))
        XCTAssertTrue(sheet.contains("OCEyebrow(text: app.t(\"Últimos envíos\", \"Recent handoffs\"))"))
        XCTAssertGreaterThanOrEqual(occurrences(of: ".accessibilityAddTraits(.isHeader)", in: sheet), 4)

        let preview = block(startingAt: "private var renderedPreview: String {", in: sheet)
        XCTAssertTrue(preview.contains("HandoffFormatter.makeEnvelope(source: request.source, body: request.body, prompt: request.prompt, includePrompt: includePrompt, reason: .manual, now: Date())"))
        XCTAssertTrue(preview.contains("HandoffFormatter.render(envelope)"))
        let message = block(startingAt: "private var messageSection: some View {", in: sheet)
        XCTAssertTrue(message.contains("OCTheme.mono(11)"))
        XCTAssertTrue(message.contains("OCTheme.textSecondary"))
        XCTAssertTrue(message.contains(".lineLimit(8)"))
        XCTAssertTrue(message.contains(".truncationMode(.tail)"))
        XCTAssertTrue(message.contains("OCTheme.surface"))
        XCTAssertTrue(message.contains("OCTheme.radiusPanel"))
        XCTAssertTrue(message.contains("OCTheme.borderSoft"))
        XCTAssertTrue(message.contains(".padding(10)"))
        XCTAssertTrue(message.contains("if request.prompt != nil {"))
        XCTAssertTrue(message.contains("Toggle(app.t(\"Incluir la pregunta\", \"Include the question\"), isOn: $includePrompt)"))
        XCTAssertTrue(message.contains("OCTheme.mono(12)"))
        XCTAssertTrue(message.contains("OCTheme.accent"))

        let target = block(startingAt: "private var targetSection: some View {", in: sheet)
        XCTAssertTrue(target.contains("ProgressView()"))
        XCTAssertTrue(target.contains("ForEach(optionGroups)"))
        XCTAssertTrue(target.contains("Text(group.title.uppercased())"))
        XCTAssertTrue(target.contains("OCTheme.mono(10, weight: .semibold)"))
        XCTAssertTrue(target.contains("OCTheme.textMuted"))
        XCTAssertTrue(target.contains(".tracking(0.8)"))
        XCTAssertTrue(target.contains("if !isLoading && !options.contains(where: { $0.isEnabled }) {"))
        let groups = block(startingAt: "private var optionGroups: [HandoffOptionGroup] {", in: sheet)
        XCTAssertTrue(groups.contains("for (index, option) in options.enumerated() {"))
        XCTAssertTrue(groups.contains("groups.firstIndex(where: { $0.id == option.groupTitle })"))
        XCTAssertTrue(groups.contains("entries.append"))

        let row = block(startingAt: "private func optionRow(_ option: HandoffTargetOption, index: Int) -> some View {", in: sheet)
        XCTAssertFalse(row.contains("OCTheme.surface"))
        XCTAssertFalse(row.contains("RoundedRectangle"))
        XCTAssertTrue(row.contains("max(48, OCTheme.tapTarget)"))
        XCTAssertTrue(row.contains("contentShape(Rectangle())"))
        XCTAssertTrue(row.contains("Image(systemName: option.symbolName)"))
        XCTAssertTrue(row.contains(".font(.system(size: 12))"))
        XCTAssertTrue(row.contains("Text(option.title)"))
        XCTAssertTrue(row.contains("OCTheme.mono(12)"))
        XCTAssertTrue(row.contains("OCTheme.textPrimary"))
        XCTAssertTrue(row.contains("Text(subtitle)"))
        XCTAssertTrue(row.contains("OCTheme.mono(10)"))
        XCTAssertTrue(row.contains("OCTheme.textMuted"))
        XCTAssertTrue(row.contains(".opacity(option.isEnabled ? 1 : 0.4)"))
        XCTAssertTrue(row.contains("option.disabledNote"))
        XCTAssertTrue(row.contains("ProgressView()"))
        XCTAssertTrue(row.contains("OCTheme.amber"))
        XCTAssertTrue(row.contains("Image(systemName: \"checkmark\")"))
        XCTAssertTrue(row.contains("OCTheme.green"))
        XCTAssertTrue(row.contains("Haptics.selection()"))
        XCTAssertTrue(row.contains("send(option)"))
        XCTAssertTrue(row.contains(".accessibilityIdentifier(\"handoff.target.\\(index)\")"))

        let send = block(startingAt: "private func send(_ option: HandoffTargetOption) {", in: sheet)
        XCTAssertTrue(send.contains("HandoffFormatter.makeEnvelope(source: request.source, body: request.body, prompt: request.prompt, includePrompt: includePrompt, reason: .manual, now: Date())"))
        XCTAssertTrue(send.contains("HandoffFormatter.render(envelope)"))
        XCTAssertTrue(send.contains("let targetLabel = option.target.label"))
        XCTAssertTrue(send.contains("app.deliverHandoff("))
        XCTAssertTrue(send.contains("envelope: envelope"))
        XCTAssertTrue(send.contains("rendered: rendered"))
        XCTAssertTrue(send.contains("to: option.target"))
        XCTAssertTrue(send.contains("targetLabel: targetLabel"))

        let result = block(startingAt: "private func resultView(_ result: HandoffSheetResult) -> some View {", in: sheet)
        XCTAssertTrue(result.contains("app.t(\"Entregado a \\(result.targetLabel).\", \"Delivered to \\(result.targetLabel).\")"))
        XCTAssertTrue(result.contains("OCTheme.green"))
        XCTAssertTrue(result.contains("OCTheme.mono(11)"))
        XCTAssertTrue(result.contains("app.t(\"No se pudo entregar: \\(reason)\", \"Could not deliver: \\(reason)\")"))
        XCTAssertTrue(result.contains("OCTheme.amber"))

        let recent = block(startingAt: "private var recentSection: some View {", in: sheet)
        XCTAssertTrue(recent.contains("HandoffLog.recent(app.handoffs)"))
        XCTAssertTrue(recent.contains("OCDivider()"))
        XCTAssertTrue(sheet.contains("if !app.handoffs.isEmpty {"))
        let recentRow = block(startingAt: "private func recentRow(_ record: HandoffRecord) -> some View {", in: sheet)
        XCTAssertTrue(recentRow.contains("Text(record.targetLabel)"))
        XCTAssertTrue(recentRow.contains("OCTheme.mono(11)"))
        XCTAssertFalse(recentRow.contains("Button"))
        XCTAssertTrue(recentRow.contains("app.t(\"entregado\", \"delivered\")"))
        XCTAssertTrue(recentRow.contains("OCTheme.green"))
        XCTAssertTrue(recentRow.contains("app.t(\"falló\", \"failed\")"))
        XCTAssertTrue(recentRow.contains("OCTheme.red"))
        XCTAssertTrue(recentRow.contains("Text(failure.message)"))
        XCTAssertTrue(recentRow.contains("OCTheme.amber"))
        XCTAssertTrue(recentRow.contains("Text(\"\\(record.sourceLabel) · \\(record.createdAt.formatted(date: .omitted, time: .shortened))\")"))
        XCTAssertTrue(recentRow.contains(".padding(10)"))

        let empty = block(startingAt: "private var emptyTargets: some View {", in: sheet)
        XCTAssertTrue(empty.contains("No hay otro arnés al que enviar."))
        XCTAssertTrue(empty.contains("There is no other harness to send to."))
        XCTAssertTrue(empty.contains("Añadir servidor local…"))
        XCTAssertTrue(empty.contains("Add local server…"))
        XCTAssertTrue(sheet.contains(".sheet(isPresented: $showLocalServers, onDismiss: {"))
        XCTAssertTrue(sheet.contains("Task { await loadOptions() }"))
        XCTAssertTrue(sheet.contains("LocalServersSheet()"))

        let harnesses = source("QuackCode/Store/AppModel+Harnesses.swift")
        let engine = source("QuackCode/Support/HandoffEngine.swift")
        let models = source("QuackCode/Models/HandoffModels.swift")
        let scanned = sheet + "\n" + harnesses + "\n" + engine + "\n" + models
        for token in ["Color(", ".shadow(", "OCTheme.mono(9", "print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(scanned.contains(token), "Token prohibido: \(token)")
        }
    }

    func testSelfCheckDocsHelpAndPackage() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let envelopeCheck = block(
            startingAt: "check(L(\"Arneses: sobre y análisis\", \"Harnesses: envelope and parsing\"))",
            in: selfCheck
        )
        XCTAssertTrue(envelopeCheck.contains("HandoffFormatter.makeEnvelope("))
        XCTAssertTrue(envelopeCheck.contains("HandoffFormatter.render(envelope)"))
        XCTAssertTrue(envelopeCheck.contains("HandoffFormatter.parse(rendered)"))
        XCTAssertTrue(envelopeCheck.contains("envelope.hop == 1"))
        XCTAssertTrue(envelopeCheck.contains("envelope.prompt == \"pregunta\""))
        XCTAssertTrue(envelopeCheck.contains("HandoffFormatter.containsEnvelope(rendered)"))
        XCTAssertTrue(envelopeCheck.contains("meta.from == \"OpenCode · Mac\""))
        XCTAssertTrue(envelopeCheck.contains("meta.title == \"Revisar\""))
        XCTAssertTrue(envelopeCheck.contains("meta.reason == .manual"))
        XCTAssertTrue(envelopeCheck.contains("meta.hop == 1"))
        XCTAssertTrue(envelopeCheck.contains("!meta.truncated"))

        let directoryCheck = block(
            startingAt: "check(L(\"Arneses: destinos y origen\", \"Harnesses: targets and source\"))",
            in: selfCheck
        )
        XCTAssertTrue(directoryCheck.contains("HandoffTargetDirectory.options(inputs)"))
        XCTAssertTrue(directoryCheck.contains("HandoffSource("))
        XCTAssertTrue(directoryCheck.contains("LocalModel(id: \"qwen\", displayName: \"Qwen\")"))
        XCTAssertTrue(directoryCheck.contains("chatModel.capabilities = [.completion]"))
        XCTAssertTrue(directoryCheck.contains("LocalModel(id: \"embed\", displayName: \"Embed\")"))
        XCTAssertTrue(directoryCheck.contains("embedding.capabilities = [.embedding]"))
        XCTAssertTrue(directoryCheck.contains("sourceOption?.isEnabled == false"))
        XCTAssertTrue(directoryCheck.contains("sourceOption?.disabledNote == L(\"origen\", \"source\")"))
        XCTAssertTrue(directoryCheck.contains("embeddingOption == nil"))
        XCTAssertTrue(directoryCheck.contains("newChatOption?.isEnabled == true"))

        let plannerCheck = block(
            startingAt: "check(L(\"Arneses: plan de entrega\", \"Harnesses: delivery plan\"))",
            in: selfCheck
        )
        XCTAssertTrue(plannerCheck.contains("HandoffDeliveryPlanner.steps("))
        XCTAssertTrue(plannerCheck.contains("openAndFocus: true"))
        XCTAssertTrue(plannerCheck.contains("title: \"Handoff: Revisar\""))
        XCTAssertTrue(plannerCheck.contains("conversationID: nil"))
        XCTAssertTrue(plannerCheck.contains("endpointID: endpointID"))
        XCTAssertTrue(plannerCheck.contains("modelID: \"qwen\""))
        XCTAssertTrue(plannerCheck.contains("text: rendered"))
        XCTAssertTrue(plannerCheck.contains("origin: LocalMessageOrigin(isHandoff: true, hop: 1)"))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let classBlock = block(startingAt: "final class SelfCheckTests: XCTestCase {", in: selfCheckTests)
        XCTAssertTrue(classBlock.contains("func testHandoffChecksArePresentAndPasses() {"))
        let method = block(startingAt: "func testHandoffChecksArePresentAndPasses() {", in: selfCheckTests)
        for name in [
            "Arneses: sobre y análisis", "Arneses: destinos y origen", "Arneses: plan de entrega",
            "Harnesses: envelope and parsing", "Harnesses: targets and source", "Harnesses: delivery plan"
        ] {
            XCTAssertTrue(method.contains(name), "Falta \(name)")
        }
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: method), 6)
        let endifRange = try! XCTUnwrap(selfCheckTests.range(of: "#endif"))
        let classRange = try! XCTUnwrap(selfCheckTests.range(of: classBlock))
        XCTAssertLessThan(classRange.upperBound, endifRange.lowerBound)

        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### Enviar a… / Send to…"))
        let handoffSection = slice(from: "### Enviar a… / Send to…", to: "## Architecture", in: readme)
        for token in ["Enviar a…", "Send to…", "question", "target", "result", "recent", "attachments", "retry"] {
            XCTAssertTrue(handoffSection.contains(token), "Falta \(token) en README")
        }

        let help = source("QuackCode/Views/HelpSheet.swift")
        XCTAssertTrue(help.contains("id: 12,"))
        XCTAssertTrue(help.contains("symbol: \"arrowshape.turn.up.right\""))
        XCTAssertTrue(help.contains("titleES: \"Arneses: enviar y recibir\""))
        XCTAssertTrue(help.contains("titleEN: \"Harnesses: sending and receiving\""))
        let helpTopic = slice(from: "id: 12,", to: "\n        )", in: help)
        for token in [
            "textES:", "textEN:", "Enviar a…", "Send to…", "pregunta", "question",
            "destino", "target", "resultado", "result", "últimos envíos", "recent handoffs",
            "adjuntos", "attachments", "reintent", "retry"
        ] {
            XCTAssertTrue(helpTopic.contains(token), "Falta \(token) en HelpSheet")
        }
        XCTAssertTrue(help.contains("id: 11,"))
        XCTAssertTrue(help.contains("titleES: \"Tablero de arneses\""))

        let evaluation = source("Docs/multi-harness-evaluation.md")
        for term in [
            "Sprint 5", "HandoffFormatterTests", "HandoffComposerTests", "HandoffTargetDirectoryTests",
            "HandoffDeliveryPlannerTests", "HandoffLogTests", "HandoffSourceTests", "85",
            "SelfCheckTests", "LocalServersSheet", "S6"
        ] {
            XCTAssertTrue(evaluation.contains(term), "Falta \(term) en la evaluación")
        }

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Models/HandoffModels.swift\""))
        XCTAssertTrue(core.contains("\"Support/HandoffEngine.swift\""))
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(sharedExclude.contains("\"Store/AppModel+Harnesses.swift\""))
        XCTAssertTrue(sharedExclude.contains("\"Views/HandoffSheet.swift\""))
        let linuxCore = slice(
            from: "let linuxCoreExcluded: Set<String> = [",
            to: "let linuxTestExcluded: [String] = [",
            in: package
        )
        XCTAssertFalse(linuxCore.contains("HandoffModels.swift"))
        XCTAssertFalse(linuxCore.contains("HandoffEngine.swift"))
        let linuxTests = slice(from: "let linuxTestExcluded: [String] = [", to: "]", in: package)
        XCTAssertFalse(linuxTests.contains("Handoff"))

        let models = source("QuackCode/Models/HandoffModels.swift")
        XCTAssertTrue(models.contains("struct HandoffSource: Codable, Hashable, Sendable"))
        XCTAssertTrue(models.contains("enum HandoffTarget: Codable, Hashable, Sendable"))
        for file in [
            "QuackCode/Models/HandoffModels.swift",
            "QuackCode/Support/HandoffEngine.swift",
            "QuackCode/Store/AppModel+Harnesses.swift",
            "QuackCode/Views/HandoffSheet.swift",
            "QuackCode/Chat/ChatPane.swift",
            "QuackCode/Chat/LocalChatPane.swift",
            "QuackCode/Chat/LocalChatSessionModel.swift"
        ] {
            let text = source(file)
            for token in ["RelayRule", "RelayEngine", "relay.button", "relay.sheet", "Retransmitir"] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }
    }
}
