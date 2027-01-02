import XCTest
@testable import QuackCodeCore

/// Source-level checks for Sprint 4 board UI, AppModel wiring, docs and package
/// rules that cannot run on Linux.
final class HarnessBoardSourceTests: XCTestCase {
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

    func testHarnessBoardSheetSource() {
        let sheet = source("QuackCode/Views/HarnessBoardSheet.swift")
        let board = source("QuackCode/Models/HarnessBoard.swift")

        XCTAssertTrue(sheet.contains("struct HarnessBoardSheet: View"))
        XCTAssertTrue(sheet.contains("@EnvironmentObject private var app: AppModel"))
        XCTAssertTrue(sheet.contains("@Environment(\\.dismiss) private var dismiss"))
        XCTAssertTrue(sheet.contains("let items = app.harnessBoardItems()"))
        XCTAssertTrue(sheet.contains("if items.isEmpty {"))
        XCTAssertTrue(sheet.contains("NavigationStack {"))
        XCTAssertTrue(sheet.contains("ScrollView {"))
        XCTAssertTrue(sheet.contains("LazyVStack"))
        XCTAssertTrue(sheet.contains(".navigationTitle(app.t(\"Arneses\", \"Harnesses\"))"))
        XCTAssertTrue(sheet.contains(".navigationBarTitleDisplayMode(.inline)"))
        XCTAssertTrue(sheet.contains(".presentationBackground(OCTheme.canvas)"))

        let close = block(startingAt: "private var closeButton: some View {", in: sheet)
        XCTAssertTrue(close.contains("Image(systemName: \"xmark\")"))
        XCTAssertTrue(close.contains("frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)"))
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))
        XCTAssertTrue(close.contains("app.t(\"Cerrar\", \"Close\")"))
        XCTAssertTrue(close.contains("dismiss()"))

        let section = block(startingAt: "private func sectionView(_ section: HarnessBoardSection) -> some View {", in: sheet)
        XCTAssertTrue(
            section.contains("OCEyebrow(text: HarnessBoardBuilder.presenceLabel(section.presence).uppercased())")
        )
        XCTAssertTrue(section.contains(".accessibilityAddTraits(.isHeader)"))
        XCTAssertTrue(section.contains("Text(\"\\(section.items.count)\")"))
        XCTAssertTrue(section.contains(".font(OCTheme.mono(10))"))
        XCTAssertTrue(section.contains(".foregroundStyle(OCTheme.textMuted)"))
        XCTAssertTrue(section.contains("spacing: 8"))

        let literalHeaders = [
            "\"TE NECESITA\"", "\"NEEDS YOU\"", "\"TRABAJANDO\"", "\"WORKING\"",
            "\"TERMINADOS\"", "\"DONE\"", "\"CON ERROR\"", "\"FAILED\"",
            "\"EN ESPERA\"", "\"IDLE\""
        ]
        for literal in literalHeaders {
            XCTAssertFalse(sheet.contains(literal), "Cabecera literal en la hoja: \(literal)")
            XCTAssertFalse(board.contains(literal), "Cabecera literal en el modelo: \(literal)")
        }

        let row = block(startingAt: "private func row(_ item: HarnessBoardItem) -> some View {", in: sheet)
        XCTAssertTrue(row.contains("Haptics.tap()"))
        XCTAssertTrue(row.contains("dismiss()"))
        XCTAssertTrue(row.contains("app.openHarness(item.target)"))
        let hapticsIndex = try! XCTUnwrap(row.range(of: "Haptics.tap()"))
        let dismissIndex = try! XCTUnwrap(row.range(of: "dismiss()"))
        let openIndex = try! XCTUnwrap(row.range(of: "app.openHarness(item.target)"))
        XCTAssertLessThan(hapticsIndex.lowerBound, dismissIndex.lowerBound)
        XCTAssertLessThan(dismissIndex.lowerBound, openIndex.lowerBound)
        XCTAssertTrue(row.contains("Text(item.harnessLabel.uppercased())"))
        XCTAssertTrue(row.contains(".font(OCTheme.mono(10, weight: .semibold))"))
        XCTAssertTrue(row.contains(".tracking(0.8)"))
        XCTAssertTrue(row.contains(".foregroundStyle(OCTheme.textMuted)"))
        XCTAssertTrue(row.contains("Text(item.title)"))
        XCTAssertTrue(row.contains(".font(OCTheme.mono(12, weight: .medium))"))
        XCTAssertTrue(row.contains(".foregroundStyle(OCTheme.textBright)"))
        XCTAssertTrue(row.contains("Text(subtitle)"))
        XCTAssertTrue(row.contains("Text(detail)"))
        XCTAssertTrue(row.contains(".foregroundStyle(OCTheme.amber)"))
        XCTAssertGreaterThanOrEqual(occurrences(of: ".lineLimit(1)", in: row), 4)
        XCTAssertTrue(row.contains(".padding(10)"))
        XCTAssertTrue(row.contains("minHeight: max(56, OCTheme.tapTarget)"))
        XCTAssertTrue(row.contains("OCTheme.radiusPanel"))
        XCTAssertTrue(row.contains("OCTheme.surface"))
        XCTAssertTrue(row.contains("OCTheme.borderSoft"))
        XCTAssertTrue(row.contains("contentShape(Rectangle())"))
        XCTAssertTrue(row.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(row.contains(".accessibilityLabel(accessibilityLabel(item))"))
        XCTAssertTrue(row.contains(".accessibilityValue(accessibilityValue(item))"))
        XCTAssertTrue(row.contains(".accessibilityAddTraits(.isButton)"))

        let glyph = block(startingAt: "private func glyph(_ presence: HarnessPresence) -> some View {", in: sheet)
        XCTAssertTrue(glyph.contains("Image(systemName: \"questionmark.circle.fill\")"))
        XCTAssertTrue(glyph.contains("OCTheme.amber"))
        XCTAssertTrue(glyph.contains("ProgressView().controlSize(.mini).tint(OCTheme.amber)"))
        XCTAssertTrue(glyph.contains("Image(systemName: \"checkmark.circle.fill\")"))
        XCTAssertTrue(glyph.contains("OCTheme.green"))
        XCTAssertTrue(glyph.contains("Image(systemName: \"exclamationmark.triangle.fill\")"))
        XCTAssertTrue(glyph.contains("OCTheme.red"))
        XCTAssertTrue(glyph.contains("OCStatusDot(color: OCTheme.textFaint, size: 6)"))
        XCTAssertTrue(glyph.contains(".frame(width: 16, height: 16)"))

        let trailing = block(startingAt: "private func trailing(_ item: HarnessBoardItem) -> some View {", in: sheet)
        XCTAssertTrue(trailing.contains("Text(\"\\(item.unread)\")"))
        XCTAssertTrue(trailing.contains("OCTheme.mono(10, weight: .semibold)"))
        XCTAssertTrue(trailing.contains("OCTheme.textBright"))
        XCTAssertTrue(trailing.contains("Capsule().fill(OCTheme.chip)"))
        XCTAssertTrue(trailing.contains("LocalFormat.rate(rate)"))
        XCTAssertTrue(trailing.contains("OCTheme.mono(11)"))
        XCTAssertTrue(trailing.contains("OCTheme.textSecondary"))

        let label = block(startingAt: "private func accessibilityLabel(_ item: HarnessBoardItem) -> String {", in: sheet)
        XCTAssertTrue(label.contains("item.title"))
        XCTAssertTrue(label.contains("HarnessBoardBuilder.presenceLabel(item.presence)"))
        XCTAssertTrue(label.contains("item.harnessLabel"))
        XCTAssertTrue(
            label.contains(
                "\"\\(item.title), \\(HarnessBoardBuilder.presenceLabel(item.presence)), \\(item.harnessLabel)\""
            )
        )

        let value = block(startingAt: "private func accessibilityValue(_ item: HarnessBoardItem) -> String {", in: sheet)
        let detailIndex = try! XCTUnwrap(value.range(of: "if let detail = item.detail"))
        let unreadIndex = try! XCTUnwrap(value.range(of: "if item.unread > 0"))
        let rateIndex = try! XCTUnwrap(value.range(of: "if let rate = item.rate"))
        let emptyIndex = try! XCTUnwrap(value.range(of: "return \"\""))
        XCTAssertLessThan(detailIndex.lowerBound, unreadIndex.lowerBound)
        XCTAssertLessThan(unreadIndex.lowerBound, rateIndex.lowerBound)
        XCTAssertLessThan(rateIndex.lowerBound, emptyIndex.lowerBound)
        XCTAssertTrue(value.contains("return detail"))
        XCTAssertTrue(value.contains("mensajes sin leer"))
        XCTAssertTrue(value.contains("unread messages"))
        XCTAssertTrue(value.contains("return LocalFormat.rate(rate)"))

        let empty = block(startingAt: "private var emptyState: some View {", in: sheet)
        XCTAssertTrue(empty.contains("HarnessBoardCopy.emptyEyebrow"))
        XCTAssertTrue(empty.contains("HarnessBoardCopy.emptyMessage"))
        let newSessionIf = block(startingAt: "if app.client != nil {", in: empty)
        XCTAssertTrue(newSessionIf.contains("Button(HarnessBoardCopy.newSessionLabel)"))
        XCTAssertTrue(newSessionIf.contains("dismiss()"))
        XCTAssertTrue(newSessionIf.contains("Task { await app.newChat() }"))
        XCTAssertFalse(newSessionIf.contains("HarnessBoardCopy.localChatLabel"))
        let localButton = slice(
            from: "Button(HarnessBoardCopy.localChatLabel)",
            to: "harness.board.newLocal",
            in: empty
        )
        XCTAssertTrue(localButton.contains("dismiss()"))
        XCTAssertTrue(localButton.contains("onNewLocal()"))

        XCTAssertTrue(sheet.contains(".accessibilityIdentifier(\"harness.board\")"))
        XCTAssertTrue(sheet.contains(".accessibilityIdentifier(\"harness.board.newLocal\")"))
        XCTAssertGreaterThanOrEqual(occurrences(of: "dismiss()", in: sheet), 4)

        let scanned = sheet + "\n" + board
        for token in ["Color(", ".shadow(", "OCTheme.mono(9", "print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(scanned.contains(token), "Token prohibido en hoja/modelo: \(token)")
        }
        for token in ["Handoff", "handoff", "Relay", "relay", "Enviar a", "Retransmitir", "Relay when"] {
            XCTAssertFalse(scanned.contains(token), "S5/S6 no debe aparecer en el tablero: \(token)")
        }

        let itemBlock = block(
            startingAt: "struct HarnessBoardItem: Identifiable, Equatable, Sendable {",
            in: board
        )
        XCTAssertFalse(itemBlock.contains("L("))
        XCTAssertEqual(occurrences(of: "{", in: itemBlock), 1, "Sin propiedades calculadas localizadas")
    }

    func testMenuRootAndEmptyStateWiring() {
        let strip = source("QuackCode/Views/TabStripView.swift")
        XCTAssertGreaterThanOrEqual(occurrences(of: "var onHarnessBoard: (() -> Void)?", in: strip), 2)
        XCTAssertTrue(strip.contains("onHarnessBoard: onHarnessBoard"))

        let menu = block(startingAt: "struct NewTabMenu: View {", in: strip)
        XCTAssertTrue(menu.contains("onHarnessBoard?()"))
        XCTAssertTrue(menu.contains(".disabled(onHarnessBoard == nil)"))
        XCTAssertTrue(menu.contains("model.t(\"Tablero de arneses\", \"Harness board\")"))
        XCTAssertTrue(menu.contains("systemImage: \"square.grid.2x2\""))
        let order = [
            "Nueva sesión", "Tablero de arneses", "Chat con modelo local",
            "Nueva terminal", "Terminal por SSH", "Nuevo navegador",
            "Servidores", "Reabrir terminales vivas"
        ]
        var previous: String.Index?
        for token in order {
            let range = try! XCTUnwrap(menu.range(of: token), "Falta \(token) en NewTabMenu")
            if let previous {
                XCTAssertLessThan(previous, range.lowerBound, "Orden del menú: \(token)")
            }
            previous = range.lowerBound
        }
        XCTAssertTrue(menu.contains("Terminal por SSH"))
        XCTAssertTrue(menu.contains(".disabled(onNewSSH == nil)"))
        XCTAssertTrue(menu.contains(".disabled(onServers == nil)"))

        let root = source("QuackCode/Views/RootView.swift")
        XCTAssertTrue(root.contains("@State private var showHarnessBoard = false"))
        XCTAssertTrue(root.contains(".sheet(isPresented: $showHarnessBoard)"))
        XCTAssertTrue(root.contains("HarnessBoardSheet(onNewLocal: {"))
        XCTAssertTrue(root.contains("showHarnessBoard = false"))
        XCTAssertTrue(root.contains("openLocalChatEntry()"))
        XCTAssertGreaterThanOrEqual(occurrences(of: "onHarnessBoard: { showHarnessBoard = true }", in: root), 2)

        let welcome = block(startingAt: "private var welcome: some View {", in: root)
        XCTAssertTrue(welcome.contains("Tablero de arneses"))
        XCTAssertTrue(welcome.contains("Harness board"))
        XCTAssertTrue(welcome.contains("showHarnessBoard = true"))
        let ready = block(startingAt: "private var readyState: some View {", in: root)
        XCTAssertTrue(ready.contains("Tablero de arneses"))
        XCTAssertTrue(ready.contains("Harness board"))
        XCTAssertTrue(ready.contains("showHarnessBoard = true"))
    }

    func testAppModelBoardWiring() {
        let local = source("QuackCode/Store/AppModel+Local.swift")
        let open = block(startingAt: "func openHarness(_ target: HarnessTarget) {", in: local)
        XCTAssertTrue(open.contains("case .openCode(let sessionID):"))
        XCTAssertTrue(open.contains("$0.tab.chatSessionID == sessionID"))
        XCTAssertTrue(open.contains("activeSection = .work"))
        XCTAssertTrue(open.contains("selectTab(existing.id)"))
        XCTAssertTrue(open.contains("Task { [weak self] in"))
        XCTAssertTrue(open.contains("await self?.openSession(sessionID)"))
        XCTAssertTrue(open.contains("case .localChat(let conversationID, let endpointID):"))
        XCTAssertTrue(open.contains("localEndpoints.contains(where: { $0.id == endpointID })"))
        XCTAssertTrue(open.contains("localConversations.contains(where: { $0.id == conversationID })"))
        XCTAssertTrue(open.contains("localChats[conversationID] != nil"))
        XCTAssertTrue(open.contains("guard endpointExists || conversationExists else { return }"))
        XCTAssertTrue(open.contains("openLocalChat(conversationID: conversationID, endpointID: endpointID)"))

        let board = block(startingAt: "func harnessBoardItems() -> [HarnessBoardItem] {", in: local)
        XCTAssertTrue(board.contains("if activeServerID != nil {"))
        XCTAssertTrue(board.contains("let serverName = activeBookmark?.displayName ?? settings.normalizedBaseURL?.absoluteString ?? settings.baseURL"))
        XCTAssertTrue(board.contains("serverID: activeServerID"))
        XCTAssertTrue(board.contains("if case .chat(let sessionID) = item.tab, seen.insert(sessionID).inserted"))
        XCTAssertTrue(board.contains("for sessionID in chats.keys where seen.insert(sessionID).inserted"))
        XCTAssertTrue(board.contains("ordered.append((sessionID, item))"))
        XCTAssertTrue(board.contains("ordered.append((sessionID, nil))"))
        XCTAssertTrue(board.contains("chat?.status.isRunning ?? false"))
        XCTAssertTrue(
            board.contains("!(chat?.permissions.isEmpty ?? true) || (chat?.status.isAwaitingPermission ?? false)")
        )
        XCTAssertTrue(board.contains("if let status = chat?.status, case .failed = status"))
        XCTAssertTrue(board.contains("unread(for: $0)"))
        XCTAssertTrue(board.contains("chat?.model?.id"))
        XCTAssertTrue(board.contains("chat?.messages.last?.timestamp"))
        XCTAssertTrue(board.contains("visibleTitle(for: chat)"))
        XCTAssertTrue(board.contains("self.title(for: tab)"))
        XCTAssertTrue(board.contains("localConversations.map(\\.id)"))
        XCTAssertTrue(board.contains("for id in localChats.keys where seenLocal.insert(id).inserted"))
        XCTAssertTrue(board.contains("live?.conversation ?? stored"))
        XCTAssertTrue(board.contains("conversationID: conversation.id"))
        XCTAssertTrue(board.contains("endpointID: conversation.endpointID"))
        XCTAssertTrue(board.contains("title: conversation.title"))
        XCTAssertTrue(board.contains("modelDisplayName: conversation.modelDisplayName"))
        XCTAssertTrue(
            board.contains("let isFailed = endpoint == nil || live?.failure != nil || lastAssistant?.failure != nil")
        )
        XCTAssertTrue(board.contains("lastRate: lastAssistant?.metrics?.generationTokensPerSecond"))
        XCTAssertTrue(
            board.contains("endpointName: endpoint?.displayName ?? L(\"Servidor no guardado\", \"Server not saved\")")
        )
        XCTAssertTrue(board.contains("runtimeKind: endpoint?.kind ?? .openAICompatible"))
        XCTAssertTrue(board.contains("return HarnessBoardBuilder.items(openCode: openCode, local: local, harness: harness)"))
        XCTAssertTrue(board.contains("isGenerating: live?.isGenerating ?? false"))
        XCTAssertTrue(board.contains("unread: live?.unreadCount ?? 0"))
        XCTAssertTrue(board.contains("updatedAt: conversation.updatedAt"))
        XCTAssertFalse(board.contains("switchServer"))
        XCTAssertFalse(board.contains("OpenCodeClient"))
        XCTAssertFalse(board.contains("for server in"))
    }

    func testSelfCheckAndDocsAndPackage() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Tablero de arneses: presencia y orden\", \"Harness board: presence and order\"))",
            in: selfCheck
        )
        XCTAssertTrue(check.contains("HarnessBoardBuilder.items(openCode: [open], local: [local])"))
        XCTAssertTrue(check.contains("HarnessBoardBuilder.grouped(items)"))
        XCTAssertTrue(check.contains("HarnessBoardBuilder.presenceLabel(.needsYou)"))
        XCTAssertTrue(check.contains("HarnessBoardBuilder.presenceLabel(.working)"))
        XCTAssertTrue(check.contains("L(\"Te necesita\", \"Needs you\")"))
        XCTAssertTrue(check.contains("L(\"Trabajando\", \"Working\")"))
        XCTAssertTrue(check.contains("items.map(\\.presence) == [.needsYou, .working]"))
        XCTAssertTrue(check.contains("sections.map(\\.presence) == [.needsYou, .working]"))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let classBlock = block(startingAt: "final class SelfCheckTests: XCTestCase {", in: selfCheckTests)
        XCTAssertTrue(classBlock.contains("func testHarnessBoardCheckIsPresentAndPasses() {"))
        let method = block(
            startingAt: "func testHarnessBoardCheckIsPresentAndPasses() {",
            in: selfCheckTests
        )
        XCTAssertTrue(method.contains("Tablero de arneses: presencia y orden"))
        XCTAssertTrue(method.contains("Harness board: presence and order"))
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: method), 2)
        let endifRange = try! XCTUnwrap(selfCheckTests.range(of: "#endif"))
        let classRange = try! XCTUnwrap(selfCheckTests.range(of: classBlock))
        let methodRange = try! XCTUnwrap(classBlock.range(of: "func testHarnessBoardCheckIsPresentAndPasses() {"))
        XCTAssertLessThan(classRange.upperBound, endifRange.lowerBound)
        XCTAssertNotNil(methodRange)

        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### Tablero de arneses / Harness board"))
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        XCTAssertTrue(tabs.contains("Tablero de arneses"))
        XCTAssertTrue(tabs.contains("Harness board"))
        let boardSection = slice(
            from: "### Tablero de arneses / Harness board",
            to: "## Architecture",
            in: readme
        )
        XCTAssertTrue(boardSection.contains("Needs you"))
        XCTAssertTrue(boardSection.contains("Te necesita"))
        XCTAssertTrue(boardSection.contains("active OpenCode server"))
        XCTAssertTrue(boardSection.contains("other saved OpenCode servers"))
        XCTAssertTrue(boardSection.contains("Local chat"))

        let help = source("QuackCode/Views/HelpSheet.swift")
        XCTAssertTrue(help.contains("id: 11,"))
        XCTAssertTrue(help.contains("symbol: \"square.grid.2x2\""))
        XCTAssertTrue(help.contains("titleES: \"Tablero de arneses\""))
        XCTAssertTrue(help.contains("titleEN: \"Harness board\""))
        XCTAssertTrue(help.contains("titleES: \"Modelos locales\""))

        let evaluation = source("Docs/multi-harness-evaluation.md")
        for term in [
            "Sprint 4", "HarnessBoardBuilderTests", "HarnessBoardSourceTests", "75",
            "visibleTitle", "nested", "endpointMissing", "LocalServersSheet"
        ] {
            XCTAssertTrue(evaluation.contains(term), "Falta \(term) en la evaluación")
        }

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Models/HarnessBoard.swift\""))
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(sharedExclude.contains("\"Views/HarnessBoardSheet.swift\""))
        XCTAssertTrue(sharedExclude.contains("\"Chat/LocalChatPane.swift\""))
        let linuxCore = slice(
            from: "let linuxCoreExcluded: Set<String> = [",
            to: "let linuxTestExcluded: [String] = [",
            in: package
        )
        XCTAssertFalse(linuxCore.contains("Models/HarnessBoard.swift"))
        XCTAssertFalse(linuxCore.contains("Views/HarnessBoardSheet.swift"))
        let linuxTests = slice(from: "let linuxTestExcluded: [String] = [", to: "]", in: package)
        XCTAssertFalse(linuxTests.contains("HarnessBoardSourceTests"))
        XCTAssertFalse(linuxTests.contains("HarnessBoardBuilderTests"))
    }

    // MARK: - Sprint 12 harness board integration and close-out

    func testHarnessBoardAppModelOpenHarnessPaneAndSelfCheckSource() throws {
        let local = source("QuackCode/Store/AppModel+Local.swift")
        let open = block(startingAt: "func openHarness(_ target: HarnessTarget) {", in: local)
        for token in [
            "case .openCode(let sessionID):",
            "case .localChat(let conversationID, let endpointID):",
            "case .harness(let conversationID, _):",
            "openHarnessConversation(conversationID: conversationID)"
        ] {
            XCTAssertTrue(open.contains(token), "Falta \(token) en AppModel.openHarness")
        }
        let board = block(startingAt: "func harnessBoardItems() -> [HarnessBoardItem] {", in: local)
        XCTAssertTrue(board.contains("let harness = harnessBoardInputs()"))
        XCTAssertTrue(board.contains("return HarnessBoardBuilder.items(openCode: openCode, local: local, harness: harness)"))
        XCTAssertTrue(board.contains("seen.insert(sessionID).inserted"))
        XCTAssertTrue(board.contains("localConversations.map(\\.id)"))
        XCTAssertTrue(board.contains("live?.conversation ?? stored"))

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

        let openConv = block(startingAt: "func openHarnessConversation(conversationID: UUID) {", in: harness)
        for token in [
            "if let existing = tabs.first(where: { $0.tab.harnessConversationID == conversationID }) {",
            "activeSection = .work",
            "selectTab(existing.id)",
            "_ = harnessChatModel(for: conversationID)",
            "let stored = harnessConversations.first(where: { $0.id == conversationID })",
            "let live = harnessChats[conversationID]",
            "guard let conversation = stored ?? live?.conversation else { return }",
            "connectionID: conversation.connectionID",
            "addsTab(TabItem(tab: .harness("
        ] {
            XCTAssertTrue(openConv.contains(token), "Falta \(token) en openHarnessConversation")
        }
        let existingTabRange = try XCTUnwrap(openConv.range(of: "if let existing = tabs.first(where: { $0.tab.harnessConversationID == conversationID }) {"))
        let storedRange = try XCTUnwrap(openConv.range(of: "let stored = harnessConversations.first(where: { $0.id == conversationID })"))
        XCTAssertLessThan(existingTabRange.lowerBound, storedRange.lowerBound)

        let model = block(startingAt: "func harnessChatModel(for conversationID: UUID) -> HarnessChatSessionModel? {", in: harness)
        XCTAssertTrue(model.contains("harnessConversations.first(where: { $0.id == conversationID }) ?? harnessChats[conversationID]?.conversation"))
        XCTAssertTrue(model.contains("if existing.connection != connection"))
        XCTAssertTrue(model.contains("existing?.updateConnection(connection)"))
        if let taskRange = model.range(of: "Task { @MainActor [weak existing] in"),
           let updateRange = model.range(of: "existing?.updateConnection(connection)") {
            XCTAssertLessThan(
                taskRange.lowerBound,
                updateRange.lowerBound,
                "La conexión se publica después de la actualización de la vista"
            )
        } else {
            XCTFail("No se encontró la actualización diferida de la sesión del arnés")
        }

        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        let transcript = block(startingAt: "private var transcript: some View {", in: pane)
        XCTAssertTrue(transcript.contains(".onChange(of: chat.currentQuestionID)"))
        XCTAssertTrue(transcript.contains("DispatchQueue.main.async"))
        XCTAssertTrue(transcript.contains("proxy.scrollTo(id, anchor: .bottom)"))
        XCTAssertTrue(transcript.contains(".onAppear"))
        XCTAssertTrue(transcript.contains("guard let id = chat.currentQuestionID else { return }"))
        XCTAssertFalse(transcript.contains("HarnessQuestionsPanel(chat:"))
        XCTAssertTrue(pane.contains("HarnessQuestionsPanel(chat: chat)"))
        XCTAssertTrue(pane.contains("harness.chat.questionPanel"))

        let sheet = source("QuackCode/Views/HarnessBoardSheet.swift")
        for token in [
            "Haptics.tap()",
            "dismiss()",
            "app.openHarness(item.target)",
            "harness.board",
            "harness.board.newLocal"
        ] {
            XCTAssertTrue(sheet.contains(token), "Falta \(token) en HarnessBoardSheet")
        }
        XCTAssertFalse(sheet.contains("Conexiones a arneses"))
        XCTAssertFalse(sheet.contains("HarnessConnectionsSheet"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Tablero de arneses: presencia y orden\", \"Harness board: presence and order\"))",
            in: selfCheck
        )
        for token in [
            "let items = HarnessBoardBuilder.items(openCode: [open], local: [local])",
            "let sections = HarnessBoardBuilder.grouped(items)",
            "let combined = HarnessBoardBuilder.items(openCode: [open], local: [local], harness: [harness])",
            "let harness = HarnessBoardInput(",
            "combined.first?.harnessLabel == \"Claude Code · Mac\"",
            "combined.first?.title == L(\"Conversación\", \"Conversation\")",
            "combined.first?.presence == .needsYou",
            "combined.first?.detail == \"Rama\"",
            "combined.map(\\.presence) == [.needsYou, .needsYou, .working]",
            "items.map(\\.presence) == [.needsYou, .working]",
            "sections.map(\\.presence) == [.needsYou, .working]"
        ] {
            XCTAssertTrue(check.contains(token), "Falta \(token) en SelfCheck board check")
        }
        let harnessArgs = [
            "conversationID: UUID(),",
            "connectionID: UUID(),",
            "connectionName: \"Mac\",",
            "kind: .claudeCode,",
            "title: \"\",",
            "isWorking: true,",
            "isFailed: false,",
            "hasPendingQuestion: true,",
            "pendingQuestionHeader: \"Rama\",",
            "lastFailure: nil,",
            "lastMessageAt: nil,",
            "model: \"sonnet\",",
            "updatedAt: Date(timeIntervalSince1970: 4)"
        ]
        let argsSlice = slice(
            from: "let harness = HarnessBoardInput(",
            to: "\n                )",
            in: check
        )
        var cursor = argsSlice.startIndex
        for arg in harnessArgs {
            let range = try XCTUnwrap(argsSlice.range(of: arg, range: cursor..<argsSlice.endIndex), "Falta o fuera de orden \(arg)")
            cursor = range.upperBound
        }

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let method = block(startingAt: "func testHarnessBoardCheckIsPresentAndPasses() {", in: selfCheckTests)
        XCTAssertTrue(method.contains("Tablero de arneses: presencia y orden"))
        XCTAssertTrue(method.contains("Harness board: presence and order"))
        XCTAssertTrue(method.contains("withLanguage(.spanish)"))
        XCTAssertTrue(method.contains("withLanguage(.english)"))

        let scopeTests = source("Tests/QuackCodeCoreTests/GitCLISourceTests.swift")
        let expectedChanged = slice(from: "let expectedChanged = [", to: "].sorted()", in: scopeTests)
        let changedLines = expectedChanged.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("\"") }
        XCTAssertEqual(changedLines.count, 22)
        for path in [
            "QuackCode/Store/AppModel+Local.swift",
            "Tests/QuackCodeCoreTests/HarnessBoardBuilderTests.swift",
            "Tests/QuackCodeCoreTests/HarnessBoardSourceTests.swift"
        ] {
            XCTAssertTrue(expectedChanged.contains("\"\(path)\"") || expectedChanged.contains(path), "Falta \(path) en expectedChanged")
        }
        let expectedUntracked = slice(from: "let expectedUntracked = [", to: "].sorted()", in: scopeTests)
        let untrackedLines = expectedUntracked.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("\"") }
        XCTAssertEqual(untrackedLines.count, 81)

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Models/HarnessBoard.swift\""))
        let exclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(exclude.contains("\"Views/HarnessBoardSheet.swift\""))
        XCTAssertEqual(package.components(separatedBy: ".package(").count - 1, 0)
    }

    func testHarnessBoardCloseOutHelpReadmeDocsPackageAndScopeSource() throws {
        let help = source("QuackCode/Views/HelpSheet.swift")
        let topic11 = slice(from: "id: 11,", to: "\n        )", in: help)
        for token in [
            "El tablero reúne",
            "The board brings together",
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

        let readme = source("README.md")
        let boardSection = slice(from: "### Tablero de arneses / Harness board", to: "## Architecture", in: readme)
        for token in [
            "harness conversations", "Needs you", "harness tab", "Claude Code",
            "Codex", "Antigravity", "Te necesita", "active OpenCode server",
            "other saved OpenCode servers", "Local chat"
        ] {
            XCTAssertTrue(boardSection.contains(token), "Falta \(token) en README board section")
        }
        let harnessSection = slice(from: "### Arneses CLI / CLI harnesses", to: "## Architecture", in: readme)
        for token in [
            "stdin", "process list", "process argument", "no bypass flags",
            "Arneses CLI", "CLI harnesses", "Claude Code", "Codex", "Antigravity",
            "SSH", "Keychain", "interactive questions", "question card",
            "no completion notifications", "## Known limitations"
        ] where token != "## Known limitations" {
            XCTAssertTrue(harnessSection.contains(token), "Falta \(token) en README harness section")
        }
        let promptStart = try XCTUnwrap(harnessSection.range(of: "Prompt exposure:"))
        let claudeHeading = try XCTUnwrap(harnessSection.range(of: "#### Claude Code (S5)"))
        XCTAssertLessThan(promptStart.lowerBound, claudeHeading.lowerBound)
        let claudeSection = slice(from: "#### Claude Code (S5)", to: "#### Codex (S6)", in: readme)
        XCTAssertFalse(claudeSection.contains("no completion notifications yet"))
        let codexSection = slice(from: "#### Codex (S6)", to: "#### Antigravity (S7)", in: readme)
        XCTAssertFalse(codexSection.contains("There is **no app-server**"))
        XCTAssertFalse(codexSection.contains("no completion notifications yet"))
        let antigravitySection = slice(from: "#### Antigravity (S7)", to: "#### Completion notifications (S11)", in: readme)
        XCTAssertTrue(antigravitySection.contains("no app-server"))
        XCTAssertFalse(antigravitySection.contains("no completion notifications yet"))

        let gitSection = slice(from: "### GitLab and GitHub CLI", to: "### Arneses CLI / CLI harnesses", in: readme)
        for token in [
            "repo", "public_repo", "api", "read_api", "GET /user", "Demo GitHub",
            "Demo GitLab", "--request-changes", "There is no OAuth", "Keychain"
        ] {
            XCTAssertTrue(gitSection.contains(token), "Falta \(token) en README Git section")
        }
        let tabs = slice(from: "### Tabs", to: "### Servers", in: readme)
        for token in ["harness conversations", "pending questions", "Tablero de arneses", "Harness board", "GitLab / GitHub CLI", "Arneses CLI", "CLI harnesses"] {
            XCTAssertTrue(tabs.contains(token), "Falta \(token) en README Tabs")
        }
        let settings = slice(from: "### Settings", to: "### Modelos locales / Local models", in: readme)
        for token in [
            "Help topics 14–19", "Servidores Git / Git servers", "Arneses CLI / CLI harnesses",
            "Nueva conversación / New conversation", "Añadir conexión / Add connection",
            "Conexión de ejemplo / Demo connection"
        ] {
            XCTAssertTrue(settings.contains(token), "Falta \(token) en README Settings")
        }
        let knownStart = try XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        for token in ["harness board", "no handoff/relay targets", "no unread badges"] {
            XCTAssertTrue(known.contains(token), "Falta \(token) en README Known limitations")
        }

        let docs = source("Docs/harness-and-git-cli.md")
        for token in [
            "### Sprint 12", "F12", "HarnessBoardInput", "harnessBoardInputs", "openHarness",
            "929", "Parsed 56 files, 0 failures", "22 modified tracked", "81 untracked",
            "no S13 work included", "S11 touched 32 Swift files", "Parsed 51 files, 0 failures",
            "S11-M1", "stdin", "process list", "No fabricated iOS", "### Provider endpoints",
            "Notification rule", "### Unverified on Linux", "UNUserNotificationCenter",
            "VoiceOver", "Keychain", "Xcode", "code.claude.com/docs",
            "developers.openai.com/codex", "antigravity.google/docs", "agentclientprotocol",
            "docs.github.com/en/rest", "docs.gitlab.com/ee/api", "2026-12-22", "2026-12-23",
            "git diff --stat 2dbb170", "files changed,", "uncommitted",
            "HarnessBoardBuilderTests", "testHarnessPresenceQuestionWorkingFailedIdleAndPrecedence",
            "testHarnessLabelsTitlesSubtitlesDetailSortingAndGrouping",
            "testHarnessTargetCodableAndDefaultHarnessParameter", "HarnessBoardSourceTests",
            "testHarnessBoardAppModelOpenHarnessPaneAndSelfCheckSource",
            "testHarnessBoardCloseOutHelpReadmeDocsPackageAndScopeSource", "HarnessSourceTests",
            "testHarnessBoardHelpTopicsAndCloseOutDocsSource", "HarnessChatSourceTests",
            "testHarnessBoardInputsOpenHarnessAndPaneAutoScrollSource",
            "S11-M1: S11 touched 32 Swift files; cumulative S8–S11 parse is 51 (historical record said 50).",
            "Prompt exposure: interactive stdin vs remote process list.",
            "No fabricated iOS output: Xcode/iOS build was not run on Linux.",
            "Pure HarnessBoardInput fields: conversationID, connectionID, connectionName, kind, title, isWorking, isFailed, hasPendingQuestion, pendingQuestionHeader, lastFailure, lastMessageAt, model, updatedAt.",
            "AppModel harnessBoardInputs() dedupes stored/live conversations and keeps stored failures when a live model exists.",
            "openHarness(.harness(conversationID:connectionID:)) opens or focuses the harness tab.",
            "Parsed 50 files, 0 failures", "no S12 work included", "884",
            "Parsed 39 files, 0 failures", "919", "22 modified tracked"
        ] {
            XCTAssertTrue(docs.contains(token), "Falta \(token) en Docs")
        }
        for token in [
            "### Sprint 13", "F13", "swift --version", "swift test (run 1)",
            "swift test (run 2)", "929 tests, 0 failures", "swift build: exit 0",
            "-Xswiftc -warnings-as-errors", "pre-existing", "PermissionAlertsTests",
            "GitDemoFixturesTests", "Parsed 56 files, 0 failures",
            "22 modified tracked", "81 untracked", "git rev-parse HEAD", "2dbb170",
            "no new commits", "uncommitted at owner request", "no commits/push",
            "no S14 work included", "roadmap complete (S1–S13)",
            "29 modified Swift files", "Token/password leaks",
            "Unbounded output/buffer caps", "Force unwraps/traps on parsed data",
            "Int(...) on JSON doubles", "Date equality/tolerance in SelfCheck",
            "SwiftUI typecheck hazards", "10 pt floor", "44 pt", "bilingual copy",
            "Question validation", "Notification validation",
            "CompletionNotificationGateTests", "TurnGateTests", "compactionTurn",
            "nil-exit", "no push", "APNs", "Verified vs unverified", "xcodebuild",
            "simulator", "SelfCheck.run()", "UNUserNotificationCenter",
            "git diff --stat 2dbb170", "files changed,"
        ] {
            XCTAssertTrue(docs.contains(token), "Falta \(token) en Docs S13")
        }
        XCTAssertFalse(docs.contains("28 modified Swift files"), "Docs no debe conservar 28 modified Swift files")
        XCTAssertFalse(docs.contains("Final validation S13 remains"), "Docs no debe conservar la frase futura obsoleta de S13")
    }

    func testHarnessBoardDeletionSourceAndDocs() throws {
        let board = source("QuackCode/Models/HarnessBoard.swift")
        XCTAssertTrue(board.contains("extension HarnessBoardItem {"))
        XCTAssertTrue(board.contains("var isRemovable: Bool {"))
        XCTAssertTrue(board.contains("case .openCode:"))
        XCTAssertTrue(board.contains("case .localChat(_, _), .harness(_, _):"))
        XCTAssertTrue(board.contains("HarnessBoardCopy"))

        let sheet = source("QuackCode/Views/HarnessBoardSheet.swift")
        for token in [
            "@State private var isSelecting = false",
            "@State private var selection: Set<String> = []",
            "@State private var pendingDeletion: HarnessBoardItem?",
            "@State private var confirmingSelectionDeletion = false",
            "let removableIDs = items.filter { $0.isRemovable }.map(\\.id)",
            "HarnessBoardCopy.doneLabel",
            "HarnessBoardCopy.selectLabel",
            "HarnessBoardCopy.deleteCountLabel(selection.count)",
            "HarnessBoardCopy.selectionCountLabel(selection.count)",
            "HarnessBoardCopy.deleteConfirmTitle",
            "HarnessBoardCopy.deleteSelectionConfirmTitle(selection.count)",
            "HarnessBoardCopy.deleteRowLabel",
            "if !isSelecting && item.isRemovable {",
            "Image(systemName: \"trash\")",
            "pendingDeletion = item",
            "app.deleteHarnessBoardItem(item)",
            "private func toggleSelection(_ id: String) {",
            "private func deleteSelection() {",
            "harness.board.select",
            "harness.board.delete",
            "harness.board.deleteSelection",
            "safeAreaInset(edge: .bottom)"
        ] {
            XCTAssertTrue(sheet.contains(token), "Falta \(token) en HarnessBoardSheet")
        }
        let deleteSelection = block(startingAt: "private func deleteSelection() {", in: sheet)
        XCTAssertTrue(deleteSelection.contains("selection.contains($0.id) && $0.isRemovable"))
        XCTAssertTrue(deleteSelection.contains("app.deleteHarnessBoardItem(item)"))
        XCTAssertTrue(deleteSelection.contains("selection.removeAll()"))
        XCTAssertTrue(deleteSelection.contains("isSelecting = false"))
        XCTAssertFalse(sheet.contains("handoff"))
        XCTAssertFalse(sheet.contains("relay"))

        let local = source("QuackCode/Store/AppModel+Local.swift")
        let deleteLocal = block(startingAt: "func deleteLocalConversation(conversationID: UUID) {", in: local)
        for token in [
            "session.stop()",
            "session.onChange = nil",
            "session.onTurnEnd = nil",
            "session.onTurnStarted = nil",
            "session.onCompletionNotification = nil",
            "localChats.removeValue(forKey: conversationID)",
            "clearLocalNotification(conversationID: conversationID)",
            "LocalConversationStore.remove(",
            "LocalConversationStore.save(localConversations)",
            "let tabIDs = tabs.filter { $0.tab.localChatConversationID == conversationID }.map(\\.id)",
            "closeTab(id)",
            "persist()"
        ] {
            XCTAssertTrue(deleteLocal.contains(token), "Falta \(token) en deleteLocalConversation")
        }
        let deleteItem = block(startingAt: "func deleteHarnessBoardItem(_ item: HarnessBoardItem) {", in: local)
        for token in [
            "case .localChat(let conversationID, _):",
            "deleteLocalConversation(conversationID: conversationID)",
            "case .harness(let conversationID, _):",
            "deleteHarnessConversation(conversationID: conversationID)",
            "case .openCode:",
            "break"
        ] {
            XCTAssertTrue(deleteItem.contains(token), "Falta \(token) en deleteHarnessBoardItem")
        }

        let harness = source("QuackCode/Store/AppModel+Harness.swift")
        let deleteHarness = block(startingAt: "func deleteHarnessConversation(conversationID: UUID) {", in: harness)
        for token in [
            "session.stop()",
            "session.onChange = nil",
            "session.onTurnStarted = nil",
            "session.onTurnEnded = nil",
            "session.onCompletionNotification = nil",
            "session.onQuestionNotification = nil",
            "session.onQuestionCleared = nil",
            "harnessChats.removeValue(forKey: conversationID)",
            "clearHarnessQuestionNotification(conversationID: conversationID)",
            "clearHarnessNotification(conversationID: conversationID)",
            "HarnessConversationStore.remove(",
            "HarnessConversationStore.save(harnessConversations)",
            "let tabIDs = tabs.filter { $0.tab.harnessConversationID == conversationID }.map(\\.id)",
            "closeTab(id)",
            "persist()"
        ] {
            XCTAssertTrue(deleteHarness.contains(token), "Falta \(token) en deleteHarnessConversation")
        }
        XCTAssertTrue(source("QuackCode/Chat/HarnessChatSessionModel.swift").contains("var onChange: ((HarnessConversation) -> Void)?"))

        let help = source("QuackCode/Views/HelpSheet.swift")
        let topic11 = slice(from: "id: 11,", to: "\n        )", in: help)
        XCTAssertTrue(topic11.contains("borrar una conversación local o de arnés"))
        XCTAssertTrue(topic11.contains("delete one local or harness conversation"))

        let readme = source("README.md")
        let boardSection = slice(from: "### Tablero de arneses / Harness board", to: "## Architecture", in: readme)
        for token in ["trash button", "Seleccionar", "Borrar (n)", "stored history"] {
            XCTAssertTrue(boardSection.contains(token), "Falta \(token) en README board section")
        }
    }

}
