import XCTest
@testable import QuackCodeCore

/// Source-level checks for Sprint 6 relay hooks, UI, docs and package rules.
final class RelaySourceTests: XCTestCase {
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

    func testRelayHooksAndAppModelSource() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        XCTAssertTrue(appModel.contains("@Published var relayRules: [RelayRule] = []"))
        XCTAssertTrue(appModel.contains("self.relayRules = RelayStore.load()"))
        let announce = block(startingAt: "private func announceTurnEnd(sessionID: String, outcome: TurnOutcome) {", in: appModel)
        XCTAssertTrue(announce.contains("TurnNotifier.shared.announce("))
        XCTAssertTrue(announce.contains("if outcome == .finished {"))
        XCTAssertTrue(announce.contains("scheduleOpenCodeRelays(chat: chat, turnToken: chat.turnToken)"))
        XCTAssertEqual(occurrences(of: "scheduleOpenCodeRelays(", in: appModel), 1)

        let harnesses = source("QuackCode/Store/AppModel+Harnesses.swift")
        XCTAssertTrue(harnesses.contains("func scheduleOpenCodeRelays(chat: ChatSessionModel, turnToken: Int)"))
        XCTAssertTrue(harnesses.contains("func scheduleLocalRelays(_ end: LocalTurnEnd)"))
        XCTAssertTrue(harnesses.contains("func runRelays(for turn: RelayTurn) async"))
        XCTAssertFalse(harnesses.contains("private func scheduleOpenCodeRelays"))
        XCTAssertFalse(harnesses.contains("private func scheduleLocalRelays"))

        let open = block(startingAt: "func scheduleOpenCodeRelays(chat: ChatSessionModel, turnToken: Int) {", in: harnesses)
        XCTAssertTrue(open.contains("guard let last = chat.messages.last,"))
        XCTAssertTrue(open.contains("last.role == .assistant,"))
        XCTAssertTrue(open.contains("last.compaction == nil,"))
        XCTAssertTrue(open.contains("chat.lastError == nil"))
        XCTAssertTrue(open.contains("let answer = last.blocks.isEmpty ? last.text : last.answer"))
        XCTAssertTrue(open.contains("chat.messages.last(where: { $0.role == .user })?.text"))
        XCTAssertTrue(open.contains("kind: .openCode"))
        XCTAssertTrue(open.contains("HarnessBoardBuilder.openCodeLabel("))
        XCTAssertTrue(open.contains("activeBookmark?.displayName ?? t(\"Servidor\", \"Server\")"))
        XCTAssertTrue(open.contains("title: visibleTitle(for: chat)"))
        XCTAssertTrue(open.contains("serverID: activeServerID"))
        XCTAssertTrue(open.contains("sessionID: chat.sessionID"))
        XCTAssertTrue(open.contains("hop: HandoffFormatter.containsEnvelope(prompt ?? \"\") ? 1 : 0"))
        XCTAssertTrue(open.contains("RelayTurnBuilder.openCode("))
        XCTAssertTrue(open.contains("turnToken: turnToken"))
        XCTAssertTrue(open.contains("outcome: .completed"))
        XCTAssertTrue(open.contains("answer: answer"))
        XCTAssertTrue(open.contains("prompt: prompt"))
        XCTAssertTrue(open.contains("Task { [weak self] in"))
        XCTAssertTrue(open.contains("await self?.runRelays(for: turn)"))

        let local = block(startingAt: "func scheduleLocalRelays(_ end: LocalTurnEnd) {", in: harnesses)
        XCTAssertTrue(local.contains("let conversation = localConversations.first { $0.id == end.conversationID }"))
        XCTAssertTrue(local.contains("let endpoint = conversation.flatMap { conversation in"))
        XCTAssertTrue(local.contains("localEndpoints.first { $0.id == conversation.endpointID }"))
        XCTAssertTrue(local.contains("guard let assistantMessageID = end.assistantMessageID else { return }"))
        XCTAssertTrue(local.contains("kind: .localModel"))
        XCTAssertTrue(local.contains("HarnessBoardBuilder.localLabel("))
        XCTAssertTrue(local.contains("endpoint?.displayName ?? t(\"Servidor no guardado\", \"Server not saved\")"))
        XCTAssertTrue(local.contains("kind: endpoint?.kind ?? .openAICompatible"))
        XCTAssertTrue(local.contains("title: conversation?.displayTitle ?? t(\"Chat local\", \"Local chat\")"))
        XCTAssertTrue(local.contains("serverID: nil"))
        XCTAssertTrue(local.contains("sessionID: nil"))
        XCTAssertTrue(local.contains("endpointID: conversation?.endpointID"))
        XCTAssertTrue(local.contains("conversationID: end.conversationID"))
        XCTAssertTrue(local.contains("hop: 0"))
        XCTAssertTrue(local.contains("case .completed:"))
        XCTAssertTrue(local.contains("case .failed:"))
        XCTAssertTrue(local.contains("case .stopped:"))
        XCTAssertTrue(local.contains("RelayTurnBuilder.local("))
        XCTAssertTrue(local.contains("assistantMessageID: assistantMessageID"))
        XCTAssertTrue(local.contains("outcome: outcome"))
        XCTAssertTrue(local.contains("answer: end.assistantText"))
        XCTAssertTrue(local.contains("prompt: end.userPrompt"))
        XCTAssertTrue(local.contains("promptOrigin: end.origin"))
        XCTAssertTrue(local.contains("Task { [weak self] in"))

        let run = block(startingAt: "func runRelays(for turn: RelayTurn) async {", in: harnesses)
        XCTAssertTrue(run.contains("let decisions = RelayEngine.decisions(turn: turn, rules: relayRules)"))
        XCTAssertTrue(run.contains("for decision in decisions {"))
        XCTAssertTrue(run.contains("await deliverHandoff("))
        XCTAssertTrue(run.contains("envelope: decision.envelope"))
        XCTAssertTrue(run.contains("rendered: decision.rendered"))
        XCTAssertTrue(run.contains("to: decision.target"))
        XCTAssertTrue(run.contains("targetLabel: decision.target.label"))
        XCTAssertTrue(run.contains("RelayStore.markDelivered("))
        XCTAssertTrue(run.contains("ruleID: decision.ruleID"))
        XCTAssertTrue(run.contains("turnKey: turn.turnKey"))
        XCTAssertTrue(run.contains("RelayStore.markFailed("))
        XCTAssertTrue(run.contains("failure: record.failure ?? .unreachable"))
        XCTAssertTrue(run.contains("RelayStore.save(relayRules)"))
        XCTAssertFalse(run.contains("switchServer"))
        XCTAssertFalse(harnesses.contains("LocalEndpointClient"))
        XCTAssertFalse(harnesses.contains("LocalEndpointError"))

        let localModel = source("QuackCode/Store/AppModel+Local.swift")
        let onTurnEnd = block(startingAt: "session.onTurnEnd = { [weak self] end in", in: localModel)
        XCTAssertTrue(onTurnEnd.contains("self?.recordLocalTurnEnd(end)"))
        XCTAssertTrue(onTurnEnd.contains("self?.scheduleLocalRelays(end)"))
    }

    func testRelayButtonsInPanes() {
        let chat = source("QuackCode/Chat/ChatPane.swift")
        XCTAssertTrue(chat.contains("@State private var showRelay = false"))
        let config = slice(from: "private var configBar: some View {", to: "private var relaySource: HandoffSource {", in: chat)
        let variant = try! XCTUnwrap(config.range(of: "variantMenu"))
        let button = try! XCTUnwrap(config.range(of: "\"relay.button\""))
        let spacer = try! XCTUnwrap(config.range(of: "Spacer(minLength: 0)"))
        XCTAssertLessThan(variant.lowerBound, button.lowerBound)
        XCTAssertLessThan(button.lowerBound, spacer.lowerBound)
        for token in [
            "Image(systemName: \"arrowshape.turn.up.right\")",
            ".font(.system(size: 12, weight: .semibold))",
            "relayRuleCount > 0 ? OCTheme.accent : OCTheme.textSecondary",
            ".contentShape(Rectangle())",
            "app.t(\"Retransmitir la respuesta\", \"Relay the answer\")",
            "app.t(\"\\(relayRuleCount) reglas activas\", \"\\(relayRuleCount) active rules\")",
            "\"relay.button\""
        ] {
            XCTAssertTrue(config.contains(token), "Falta \(token) en ChatPane")
        }
        let chatSource = block(startingAt: "private var relaySource: HandoffSource {", in: chat)
        XCTAssertTrue(chatSource.contains("kind: .openCode"))
        XCTAssertTrue(chatSource.contains("app.visibleTitle(for: chat)"))
        XCTAssertTrue(chatSource.contains("serverID: app.activeServerID"))
        XCTAssertTrue(chatSource.contains("sessionID: chat.sessionID"))
        XCTAssertTrue(chatSource.contains("hop: 0"))
        let chatCount = block(startingAt: "private var relayRuleCount: Int {", in: chat)
        XCTAssertTrue(chatCount.contains("RelayStore.rules(for: relaySource, in: app.relayRules).filter(\\.isEnabled).count"))
        XCTAssertTrue(chat.contains(".sheet(isPresented: $showRelay) {"))
        XCTAssertTrue(chat.contains("RelaySheet(source: relaySource)"))
        XCTAssertTrue(chat.contains("private var handoffSource: HandoffSource {"))

        let local = source("QuackCode/Chat/LocalChatPane.swift")
        XCTAssertTrue(local.contains("@State private var showRelay = false"))
        let configRow = slice(from: "private var configRow: some View {", to: "private var relaySource: HandoffSource {", in: local)
        let menu = try! XCTUnwrap(configRow.range(of: "modelMenu"))
        let localButton = try! XCTUnwrap(configRow.range(of: "\"local.relay\""))
        let modelInfo = try! XCTUnwrap(configRow.range(of: "\"local.modelInfo\""))
        XCTAssertLessThan(menu.lowerBound, localButton.lowerBound)
        XCTAssertLessThan(localButton.lowerBound, modelInfo.lowerBound)
        for token in [
            "Image(systemName: \"arrowshape.turn.up.right\")",
            ".font(.system(size: 12, weight: .semibold))",
            "relayRuleCount > 0 ? OCTheme.accent : OCTheme.textSecondary",
            ".contentShape(Rectangle())",
            "app.t(\"Retransmitir la respuesta\", \"Relay the answer\")",
            "app.t(\"\\(relayRuleCount) reglas activas\", \"\\(relayRuleCount) active rules\")",
            "\"local.relay\""
        ] {
            XCTAssertTrue(configRow.contains(token), "Falta \(token) en LocalChatPane")
        }
        let localSource = block(startingAt: "private var relaySource: HandoffSource {", in: local)
        XCTAssertTrue(localSource.contains("kind: .localModel"))
        XCTAssertTrue(localSource.contains("chat.endpoint?.displayName ?? app.t(\"Servidor no guardado\", \"Server not saved\")"))
        XCTAssertTrue(localSource.contains("kind: chat.endpoint?.kind ?? .openAICompatible"))
        XCTAssertTrue(localSource.contains("title: chat.conversation.displayTitle"))
        XCTAssertTrue(localSource.contains("endpointID: chat.conversation.endpointID"))
        XCTAssertTrue(localSource.contains("conversationID: chat.conversation.id"))
        XCTAssertTrue(localSource.contains("hop: 0"))
        let localCount = block(startingAt: "private var relayRuleCount: Int {", in: local)
        XCTAssertTrue(localCount.contains("RelayStore.rules(for: relaySource, in: app.relayRules).filter(\\.isEnabled).count"))
        XCTAssertTrue(local.contains(".sheet(isPresented: $showRelay) {"))
        XCTAssertTrue(local.contains("RelaySheet(source: relaySource)"))
        XCTAssertTrue(local.contains("\"local.modelInfo\""))
        XCTAssertTrue(local.contains("\"local.activity\""))
        XCTAssertTrue(local.contains("private var handoffSource: HandoffSource {"))
    }

    func testRelaySheetSource() {
        let sheet = source("QuackCode/Views/RelaySheet.swift")
        XCTAssertTrue(sheet.contains("struct RelaySheet: View"))
        XCTAssertTrue(sheet.contains("@EnvironmentObject private var app: AppModel"))
        XCTAssertTrue(sheet.contains("@Environment(\\.dismiss) private var dismiss"))
        XCTAssertTrue(sheet.contains("let source: HandoffSource"))
        for state in [
            "@State private var showPicker = false",
            "@State private var isLoadingOptions = false",
            "@State private var options: [HandoffTargetOption] = []",
            "@State private var showLocalServers = false"
        ] {
            XCTAssertTrue(sheet.contains(state), "Falta \(state)")
        }
        XCTAssertTrue(sheet.contains("NavigationStack {"))
        XCTAssertTrue(sheet.contains("ScrollView {"))
        XCTAssertTrue(sheet.contains(".navigationTitle(app.t(\"Retransmitir al terminar\", \"Relay when finished\"))"))
        XCTAssertTrue(sheet.contains(".navigationBarTitleDisplayMode(.inline)"))
        XCTAssertTrue(sheet.contains(".presentationDetents([.medium, .large])"))
        XCTAssertTrue(sheet.contains(".presentationBackground(OCTheme.canvas)"))
        XCTAssertTrue(sheet.contains(".accessibilityIdentifier(\"relay.sheet\")"))

        let close = block(startingAt: "private var closeButton: some View {", in: sheet)
        XCTAssertTrue(close.contains("Image(systemName: \"xmark\")"))
        XCTAssertTrue(close.contains("frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)"))
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))
        XCTAssertTrue(close.contains("dismiss()"))
        XCTAssertTrue(close.contains("app.t(\"Cerrar\", \"Close\")"))

        let explanation = block(startingAt: "private var explanation: some View {", in: sheet)
        XCTAssertTrue(explanation.contains("Cuando el agente termine un turno en este chat, su respuesta final se enviará al destino elegido. Lo que llega por un envío no se retransmite solo."))
        XCTAssertTrue(explanation.contains("When the agent finishes a turn in this chat, its final answer is sent to the chosen target. Anything received through a handoff is not relayed again."))
        XCTAssertTrue(explanation.contains("OCTheme.mono(11)"))
        XCTAssertTrue(explanation.contains("OCTheme.textSecondary"))

        let rules = block(startingAt: "private var sourceRules: [RelayRule] {", in: sheet)
        XCTAssertTrue(rules.contains("RelayStore.rules(for: source, in: app.relayRules)"))
        let rulesSection = block(startingAt: "private var rulesSection: some View {", in: sheet)
        XCTAssertTrue(rulesSection.contains("Sin destinos. La respuesta final de este chat no se enviará a ningún otro arnés."))
        XCTAssertTrue(rulesSection.contains("No targets. This chat’s final answer will not be sent to another harness."))

        let panel = block(startingAt: "private func rulePanel(_ rule: RelayRule) -> some View {", in: sheet)
        XCTAssertTrue(panel.contains("Text(rule.target.label)"))
        XCTAssertTrue(panel.contains("OCTheme.mono(12, weight: .medium)"))
        XCTAssertTrue(panel.contains("OCTheme.textBright"))
        XCTAssertTrue(panel.contains("rule.target.label.components(separatedBy: \" · \").first ?? rule.target.label"))
        XCTAssertTrue(panel.contains("OCTheme.mono(10)"))
        XCTAssertTrue(panel.contains("OCTheme.textMuted"))
        XCTAssertTrue(panel.contains("Toggle(app.t(\"Incluir la pregunta\", \"Include the question\")"))
        XCTAssertTrue(panel.contains("setIncludePrompt(rule.id, $0)"))
        XCTAssertTrue(panel.contains("Toggle(app.t(\"Activa\", \"Enabled\")"))
        XCTAssertTrue(panel.contains("setEnabled(rule.id, $0)"))
        XCTAssertTrue(panel.contains("Image(systemName: \"trash\")"))
        XCTAssertFalse(panel.contains(".frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)"))
        XCTAssertTrue(panel.contains(".contentShape(Rectangle())"))
        XCTAssertTrue(panel.contains("OCGhostButtonStyle()"))
        XCTAssertTrue(panel.contains("app.t(\"Quitar\", \"Remove\")"))
        XCTAssertTrue(panel.contains("\"relay.remove\""))
        XCTAssertFalse(panel.contains("Text(app.t(\"Quitar\""))
        XCTAssertTrue(panel.contains(".padding(10)"))
        XCTAssertTrue(panel.contains("OCTheme.surface"))
        XCTAssertTrue(panel.contains("OCTheme.radiusPanel"))
        XCTAssertTrue(panel.contains("OCTheme.borderSoft"))

        let status = block(startingAt: "private func statusLine(_ rule: RelayRule) -> some View {", in: sheet)
        XCTAssertTrue(status.contains("app.t(\"Último envío: entregado\", \"Last relay: delivered\")"))
        XCTAssertTrue(status.contains("OCTheme.green"))
        XCTAssertTrue(status.contains("Último envío falló: \\(failure.message)"))
        XCTAssertTrue(status.contains("Last relay failed: \\(failure.message)"))
        XCTAssertTrue(status.contains("OCTheme.amber"))
        XCTAssertTrue(status.contains("Text(at, style: .relative)"))
        XCTAssertTrue(status.contains("app.t(\"Sin envíos todavía\", \"No relays yet\")"))

        let add = block(startingAt: "private var addSection: some View {", in: sheet)
        XCTAssertTrue(add.contains("Text(app.t(\"Añadir destino…\", \"Add target…\"))"))
        XCTAssertFalse(add.contains(".frame(minHeight: OCTheme.tapTarget)"))
        XCTAssertTrue(add.contains(".contentShape(Rectangle())"))
        XCTAssertTrue(add.contains("OCSecondaryButtonStyle()"))
        XCTAssertTrue(add.contains("\"relay.add\""))
        XCTAssertTrue(add.contains("showPicker.toggle()"))
        XCTAssertTrue(add.contains(".task(id: showPicker)"))
        XCTAssertTrue(add.contains("guard showPicker else { return }"))
        XCTAssertTrue(add.contains("await loadOptions()"))

        let picker = block(startingAt: "private var pickerView: some View {", in: sheet)
        XCTAssertTrue(picker.contains("ProgressView()"))
        XCTAssertTrue(picker.contains("!isLoadingOptions && !options.contains(where: { $0.isEnabled })"))
        XCTAssertTrue(picker.contains("emptyTargets"))
        XCTAssertTrue(picker.contains("ForEach(optionGroups)"))
        XCTAssertTrue(picker.contains("Text(group.id.uppercased())"))
        XCTAssertTrue(picker.contains("OCTheme.mono(10, weight: .semibold)"))
        XCTAssertTrue(picker.contains(".tracking(0.8)"))
        XCTAssertTrue(picker.contains("OCTheme.textMuted"))

        let optionRow = block(startingAt: "private func optionRow(_ option: HandoffTargetOption, index: Int) -> some View {", in: sheet)
        XCTAssertTrue(optionRow.contains("Image(systemName: option.symbolName)"))
        XCTAssertTrue(optionRow.contains(".font(.system(size: 12))"))
        XCTAssertTrue(optionRow.contains("Text(option.title)"))
        XCTAssertTrue(optionRow.contains("OCTheme.textPrimary"))
        XCTAssertTrue(optionRow.contains("Text(subtitle)"))
        XCTAssertTrue(optionRow.contains("option.disabledNote"))
        XCTAssertTrue(optionRow.contains("max(48, OCTheme.tapTarget)"))
        XCTAssertTrue(optionRow.contains(".contentShape(Rectangle())"))
        XCTAssertTrue(optionRow.contains(".opacity(option.isEnabled ? 1 : 0.4)"))
        XCTAssertTrue(optionRow.contains(".accessibilityElement(children: .combine)"))
        XCTAssertTrue(optionRow.contains(".accessibilityIdentifier(\"relay.target.\\(index)\")"))

        let empty = block(startingAt: "private var emptyTargets: some View {", in: sheet)
        XCTAssertTrue(empty.contains("No hay otro arnés al que enviar."))
        XCTAssertTrue(empty.contains("There is no other harness to send to."))
        XCTAssertTrue(empty.contains("Añadir servidor local…"))
        XCTAssertTrue(empty.contains("Add local server…"))
        XCTAssertFalse(empty.contains(".frame(minHeight: OCTheme.tapTarget)"))
        XCTAssertTrue(empty.contains(".contentShape(Rectangle())"))
        XCTAssertTrue(sheet.contains(".sheet(isPresented: $showLocalServers, onDismiss: {"))
        XCTAssertTrue(sheet.contains("Task { await loadOptions() }"))
        XCTAssertTrue(sheet.contains("LocalServersSheet()"))

        let load = block(startingAt: "private func loadOptions() async {", in: sheet)
        XCTAssertTrue(load.contains("isLoadingOptions = true"))
        XCTAssertTrue(load.contains("options = await app.handoffOptions(for: source)"))
        XCTAssertTrue(load.contains("isLoadingOptions = false"))

        let addRule = block(startingAt: "private func addRule(_ option: HandoffTargetOption) {", in: sheet)
        XCTAssertTrue(addRule.contains("RelayRule("))
        XCTAssertTrue(addRule.contains("source: source"))
        XCTAssertTrue(addRule.contains("target: option.target"))
        XCTAssertTrue(addRule.contains("includePrompt: true"))
        XCTAssertTrue(addRule.contains("isEnabled: true"))
        XCTAssertTrue(addRule.contains("lastDeliveredTurnKey: nil"))
        XCTAssertTrue(addRule.contains("lastDelivery: nil"))
        XCTAssertTrue(addRule.contains("RelayStore.upsert(rule, in: app.relayRules)"))
        XCTAssertTrue(addRule.contains("RelayStore.save(app.relayRules)"))
        XCTAssertTrue(addRule.contains("showPicker = false"))

        let remove = block(startingAt: "private func removeRule(_ rule: RelayRule) {", in: sheet)
        XCTAssertTrue(remove.contains("RelayStore.remove(id: rule.id, from: app.relayRules)"))
        XCTAssertTrue(remove.contains("RelayStore.save(app.relayRules)"))
        for name in ["setIncludePrompt", "setEnabled"] {
            let setter = block(startingAt: "private func \(name)(_ id: UUID, _ value: Bool) {", in: sheet)
            XCTAssertTrue(setter.contains("var updated = app.relayRules"))
            XCTAssertTrue(setter.contains("app.relayRules = updated"))
            XCTAssertTrue(setter.contains("RelayStore.save(updated)"))
        }

        let relayModels = source("QuackCode/Models/RelayModels.swift")
        let relayEngine = source("QuackCode/Support/RelayEngine.swift")
        let scanned = sheet + "\n" + relayModels + "\n" + relayEngine
        for token in ["Color(", ".shadow(", "OCTheme.mono(9", "print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(scanned.contains(token), "Token prohibido en RelaySheet/fuentes nuevas: \(token)")
        }
    }

    func testSelfCheckDocsHelpReadmeEvaluationPackageAndGuards() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let engineCheck = block(
            startingAt: "check(L(\"Arneses: retransmisión y bucle\", \"Harnesses: relay and loop guard\"))",
            in: selfCheck
        )
        XCTAssertTrue(engineCheck.contains("RelayEngine.decisions("))
        XCTAssertTrue(engineCheck.contains("decision.envelope.reason == .relay"))
        XCTAssertTrue(engineCheck.contains("decision.envelope.hop == 1"))
        XCTAssertTrue(engineCheck.contains("lastDeliveredTurnKey = turn.turnKey"))
        XCTAssertTrue(engineCheck.contains("hopped.source.hop = 1"))
        XCTAssertTrue(engineCheck.contains("enveloped.prompt = decision.rendered"))
        XCTAssertTrue(engineCheck.contains("empty.answer = \"  \\n \""))
        let storeCheck = block(
            startingAt: "check(L(\"Arneses: retransmisión guardada\", \"Harnesses: relay store\"))",
            in: selfCheck
        )
        XCTAssertTrue(storeCheck.contains("RelayStore.markDelivered("))
        XCTAssertTrue(storeCheck.contains("RelayStore.markFailed("))
        XCTAssertTrue(storeCheck.contains("RelayStore.rules(for: source, in: failed)"))
        XCTAssertTrue(storeCheck.contains("lastDeliveredTurnKey == \"opencode:s1:2\""))
        XCTAssertTrue(storeCheck.contains(".delivered(at: at)"))
        XCTAssertTrue(storeCheck.contains(".failed(at: at.addingTimeInterval(1), failure: .busy)"))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let classBlock = block(startingAt: "final class SelfCheckTests: XCTestCase {", in: selfCheckTests)
        XCTAssertTrue(classBlock.contains("func testRelayChecksArePresentAndPasses() {"))
        let relayMethod = block(startingAt: "func testRelayChecksArePresentAndPasses() {", in: selfCheckTests)
        for name in [
            "Arneses: retransmisión y bucle", "Arneses: retransmisión guardada",
            "Harnesses: relay and loop guard", "Harnesses: relay store"
        ] {
            XCTAssertTrue(relayMethod.contains(name), "Falta \(name)")
        }
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: relayMethod), 4)
        let handoffMethod = block(startingAt: "func testHandoffChecksArePresentAndPasses() {", in: selfCheckTests)
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: handoffMethod), 6)
        let boardMethod = block(startingAt: "func testHarnessBoardCheckIsPresentAndPasses() {", in: selfCheckTests)
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: boardMethod), 2)
        let chatMethod = block(startingAt: "func testLocalChatChecksArePresentAndPasses() {", in: selfCheckTests)
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: chatMethod), 8)
        let endifRange = try! XCTUnwrap(selfCheckTests.range(of: "#endif"))
        let classRange = try! XCTUnwrap(selfCheckTests.range(of: classBlock))
        XCTAssertLessThan(classRange.upperBound, endifRange.lowerBound)

        let help = source("QuackCode/Views/HelpSheet.swift")
        XCTAssertTrue(help.contains("id: 13,"))
        XCTAssertTrue(help.contains("symbol: \"arrow.triangle.2.circlepath\""))
        XCTAssertTrue(help.contains("titleES: \"Arneses: retransmitir\""))
        XCTAssertTrue(help.contains("titleEN: \"Harnesses: relaying\""))
        let helpTopic = slice(from: "id: 13,", to: "\n        )", in: help)
        for token in [
            "textES:", "textEN:", "Retransmitir", "Relay", "pregunta", "question",
            "destino", "target", "un solo salto", "one hop", "no se retransmite", "not relayed"
        ] {
            XCTAssertTrue(helpTopic.contains(token), "Falta \(token) en HelpSheet 13")
        }
        XCTAssertTrue(help.contains("id: 12,"))
        XCTAssertTrue(help.contains("id: 11,"))

        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### Retransmitir al terminar / Relay when finished"))
        let section = slice(from: "### Retransmitir al terminar / Relay when finished", to: "## Architecture", in: readme)
        for token in ["API assumptions", "Known limitations", "one hop", "completed", "no automatic retry", "external client", "chat.turnToken", "last.compaction == nil", "chat.lastError == nil", "failed refresh", "compaction"] {
            XCTAssertTrue(section.contains(token), "Falta \(token) en README relay")
        }
        let knownStart = try! XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        XCTAssertTrue(known.contains("last.compaction == nil"))
        XCTAssertTrue(known.contains("chat.lastError == nil"))
        XCTAssertTrue(known.contains("chat.turnToken"))

        let evaluation = source("Docs/multi-harness-evaluation.md")
        for term in [
            "Sprint 6", "RelayEngineTests", "RelayStoreTests", "RelaySourceTests", "91",
            "75", "85", "Sprint 2", "Sprint 3", "Sprint 4", "Sprint 5", "visibleTitle", "nested",
            "endpointMissing", "LocalServersSheet", "Parsed", "## Research matrix", "## Verification",
            "Orca", "Ownlight", "Ollama", "LM Studio", "llama.cpp", "OpenAI-compatible",
            "LocalEndpointURLTests", "LocalEndpointDetectorTests", "LocalEndpointClientTests",
            "swiftc -frontend -parse", "DemoServerTests.swift", "LayoutModeTests.swift",
            "SelfCheckTests", "swift test", "last.compaction == nil", "chat.lastError == nil",
            "chat.turnToken", "failed refresh", "compaction", "no S7"
        ] {
            XCTAssertTrue(evaluation.contains(term), "Falta \(term) en la evaluación")
        }
        let notVerified = slice(from: "### What cannot be verified here", to: "### Sprint history", in: evaluation)
        XCTAssertTrue(notVerified.contains("DemoServerTests.swift"))
        XCTAssertTrue(notVerified.contains("LayoutModeTests.swift"))
        XCTAssertTrue(notVerified.contains("SelfCheckTests"))
        XCTAssertTrue(notVerified.contains("swiftc -frontend -parse"))

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Models/RelayModels.swift\""))
        XCTAssertTrue(core.contains("\"Support/RelayEngine.swift\""))
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(sharedExclude.contains("\"Views/RelaySheet.swift\""))
        let linuxCore = slice(
            from: "let linuxCoreExcluded: Set<String> = [",
            to: "let linuxTestExcluded: [String] = [",
            in: package
        )
        XCTAssertFalse(linuxCore.contains("RelayModels.swift"))
        XCTAssertFalse(linuxCore.contains("RelayEngine.swift"))
        let linuxTests = slice(from: "let linuxTestExcluded: [String] = [", to: "]", in: package)
        XCTAssertFalse(linuxTests.contains("Relay"))

        let nonGoalFiles = [
            "QuackCode/Models/RelayModels.swift",
            "QuackCode/Support/RelayEngine.swift",
            "QuackCode/Views/RelaySheet.swift",
            "QuackCode/Store/AppModel.swift",
            "QuackCode/Store/AppModel+Harnesses.swift",
            "QuackCode/Store/AppModel+Local.swift",
            "QuackCode/Chat/ChatPane.swift",
            "QuackCode/Chat/LocalChatPane.swift",
            "QuackCode/Support/SelfCheck.swift",
            "QuackCode/Views/HelpSheet.swift"
        ]
        let nonGoalTokens = ["RelayTaskGraph", "multiHop", "DecisionGate", "fanIn", "scheduledRelay", "relayRetryTask"]
        for file in nonGoalFiles {
            let text = source(file)
            for token in nonGoalTokens {
                XCTAssertFalse(text.contains(token), "\(file) contiene no-goal \(token)")
            }
        }
        let chatPane = source("QuackCode/Chat/ChatPane.swift")
        let localPane = source("QuackCode/Chat/LocalChatPane.swift")
        XCTAssertTrue(chatPane.contains("private var handoffSource: HandoffSource {"))
        XCTAssertTrue(localPane.contains("private var handoffSource: HandoffSource {"))
    }

    func testCompletionNotificationGateAndRelaySchedulingAreIndependent() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        let announce = block(
            startingAt: "private func announceTurnEnd(sessionID: String, outcome: TurnOutcome) {",
            in: appModel
        )
        XCTAssertTrue(announce.contains("if let decision = chat.lastCompletionDecision, decision.shouldNotify {"))
        XCTAssertTrue(announce.contains("TurnNotifier.shared.announce("))
        XCTAssertTrue(announce.contains("decision: decision,"))
        XCTAssertTrue(announce.contains("title: visibleTitle(for: chat)"))
        XCTAssertTrue(announce.contains("if outcome == .finished {"))
        XCTAssertTrue(announce.contains("scheduleOpenCodeRelays(chat: chat, turnToken: chat.turnToken)"))
        XCTAssertFalse(announce.contains("announce(sessionID:"))
        XCTAssertFalse(announce.contains("outcome: outcome"))
        XCTAssertFalse(announce.contains(".failed("))
        XCTAssertFalse(announce.contains(".interrupted("))
        XCTAssertEqual(occurrences(of: "TurnNotifier.shared.announce(", in: appModel), 1)
        XCTAssertEqual(occurrences(of: "scheduleOpenCodeRelays(", in: appModel), 1)

        let harnesses = source("QuackCode/Store/AppModel+Harnesses.swift")
        XCTAssertFalse(harnesses.contains("TurnNotifier"))
        XCTAssertFalse(harnesses.contains("CompletionNotificationGate"))
        let open = block(startingAt: "func scheduleOpenCodeRelays(chat: ChatSessionModel, turnToken: Int) {", in: harnesses)
        XCTAssertTrue(open.contains("guard let last = chat.messages.last,"))
        XCTAssertTrue(open.contains("chat.lastError == nil"))
        XCTAssertTrue(open.contains("outcome: .completed"))
        XCTAssertTrue(open.contains("await self?.runRelays(for: turn)"))
        XCTAssertFalse(open.contains("shouldNotify"))
        XCTAssertFalse(open.contains("lastCompletionDecision"))
    }

}
