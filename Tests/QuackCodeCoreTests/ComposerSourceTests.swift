import XCTest

/// Source-level checks for the Sprint 1 composer rules. They read the files
/// from the repository root derived from `#filePath`, so no absolute path or
/// simulator is needed.
final class ComposerSourceTests: XCTestCase {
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

    /// Returns the first brace-delimited block starting at `marker`.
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

    func testConfigRowsScrollHorizontally() {
        let chatPane = source("QuackCode/Chat/ChatPane.swift")
        let configBar = block(startingAt: "private var configBar: some View {", in: chatPane)
        XCTAssertTrue(configBar.contains("ScrollView(.horizontal, showsIndicators: false)"))
        XCTAssertTrue(configBar.contains(".scrollBounceBehavior(.basedOnSize)"))
        XCTAssertTrue(chatPane.contains(".fixedSize(horizontal: true, vertical: false)"))

        let localPane = source("QuackCode/Chat/LocalChatPane.swift")
        let configRow = block(startingAt: "private var configRow: some View {", in: localPane)
        XCTAssertTrue(configRow.contains("ScrollView(.horizontal, showsIndicators: false)"))
        XCTAssertTrue(configRow.contains(".scrollBounceBehavior(.basedOnSize)"))
        XCTAssertTrue(localPane.contains(".fixedSize(horizontal: true, vertical: false)"))
    }

    func testComposerBlockReturnKeyAndIdentifiers() {
        let chatPane = source("QuackCode/Chat/ChatPane.swift")
        let composer = block(startingAt: "private var composer: some View {", in: chatPane)
        let keyBar = block(startingAt: "private var chatKeyBar: some View {", in: chatPane)

        XCTAssertTrue(composer.contains(".submitLabel(.return)"), "El compositor debe usar .submitLabel(.return)")
        XCTAssertFalse(composer.contains(".submitLabel(.send)"), "El compositor no debe usar .submitLabel(.send)")
        XCTAssertTrue(composer.contains(".accessibilityIdentifier(\"chat.composer\")"))
        XCTAssertTrue(composer.contains(".accessibilityIdentifier(\"chat.send\")"))
        XCTAssertTrue(composer.contains("app.t(\"Mensaje\", \"Message\")"))
        XCTAssertTrue(composer.contains("app.t(\"Enviar\", \"Send\")"))
        XCTAssertEqual(occurrences(of: ".disabled(!canSend)", in: composer), 1, "Solo la flecha de enviar se desactiva sin texto")

        XCTAssertTrue(keyBar.contains("Button(\"⏎\")"))
        XCTAssertTrue(
            keyBar.contains("chat.draft = ComposerTextEditing.insertingNewline(into: chat.draft)"),
            "La tecla ⏎ debe añadir una línea con ComposerTextEditing"
        )
        XCTAssertFalse(keyBar.contains("sendPrompt()"), "La tecla ⏎ no debe enviar")
        XCTAssertFalse(keyBar.contains(".disabled(!canSend)"), "La tecla ⏎ no debe depender de canSend")
    }

    func testChatPaneFileLevelSendRules() {
        let chatPane = source("QuackCode/Chat/ChatPane.swift")

        XCTAssertFalse(chatPane.contains(".onSubmit"), "ChatPane no debe tener .onSubmit")
        XCTAssertFalse(chatPane.contains(".submitLabel(.send)"), "ChatPane no debe usar .submitLabel(.send)")

        let canSend = block(startingAt: "private var canSend: Bool {", in: chatPane)
        XCTAssertTrue(
            canSend.contains("ComposerTextEditing.canSend(chat.draft) && !chat.isSending"),
            "canSend debe usar ComposerTextEditing y respetar isSending"
        )

        let sendSymbol = block(startingAt: "private var sendSymbol: String {", in: chatPane)
        XCTAssertTrue(sendSymbol.contains("if chat.isSending { return \"hourglass\" }"))
        XCTAssertTrue(sendSymbol.contains("if app.matchCommand(in: chat.draft) != nil { return \"return\" }"))
        XCTAssertTrue(sendSymbol.contains("return \"arrow.up\""))

        XCTAssertEqual(occurrences(of: "sendPrompt()", in: chatPane), 2, "Definición y una única llamada a sendPrompt()")
        XCTAssertTrue(chatPane.contains("private func sendPrompt() {"))
        let composer = block(startingAt: "private var composer: some View {", in: chatPane)
        XCTAssertEqual(occurrences(of: "sendPrompt()", in: composer), 1, "Solo la flecha de enviar llama a sendPrompt()")
    }

    func testBrowserAddressOnSubmitUnchanged() {
        let browser = source("QuackCode/Browser/BrowserPane.swift")
        XCTAssertTrue(
            browser.contains(".onSubmit { browser.submitAddress() }"),
            "La dirección del navegador conserva su .onSubmit"
        )
    }

    func testBrowserNavigatesNewWindowsAndAnswerLinksStayInTheApp() {
        let browser = source("QuackCode/Browser/BrowserPane.swift")
        for token in [
            "WKNavigationDelegate, WKUIDelegate",
            "webView.uiDelegate = self",
            "createWebViewWith configuration: WKWebViewConfiguration",
            "navigationAction.targetFrame == nil",
            "isEditingAddress",
            "if !isEditingAddress {",
            "private func isCancellation(_ error: Error)",
            ".focused($addressFocused)",
            ".submitLabel(.go)"
        ] {
            XCTAssertTrue(browser.contains(token), "Falta \(token) en BrowserPane")
        }

        let appModel = source("QuackCode/Store/AppModel.swift")
        XCTAssertTrue(appModel.contains("func openLinkInBrowser(_ url: URL) -> OpenURLAction.Result"))
        XCTAssertTrue(appModel.contains("BrowserTabMatcher.exactTabID("))
        XCTAssertTrue(appModel.contains("newBrowser(rawURL: normalized.absoluteString)"))

        let root = source("QuackCode/Views/RootView.swift")
        XCTAssertTrue(root.contains(".environment(\\.openURL, OpenURLAction { url in"))
        XCTAssertTrue(root.contains("model.openLinkInBrowser(url)"))

        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        XCTAssertTrue(
            selfCheck.contains("BrowserTabMatcher.exactTabID(for: \"https://mac.ts.net/docs\", in: tabs)")
        )
    }

    func testBilingualComposerCopyScoped() {
        let readme = source("README.md")
        XCTAssertTrue(readme.contains("- Type in the bottom composer: the arrow sends the message and Return adds a new line."))
        XCTAssertFalse(readme.contains("press the arrow (or Return) to send"))

        let chatPane = source("QuackCode/Chat/ChatPane.swift")
        let emptyState = block(startingAt: "private var emptyState: some View {", in: chatPane)
        XCTAssertTrue(emptyState.contains("Return añade una línea nueva; la flecha de enviar manda el mensaje."))
        XCTAssertTrue(emptyState.contains("Return adds a new line; the send arrow sends the message."))

        let help = source("QuackCode/Views/HelpSheet.swift")
        let topic = slice(from: "id: 2,", to: "id: 3,", in: help)
        XCTAssertTrue(topic.contains("La sesión"))
        XCTAssertTrue(topic.contains("The session"))
        XCTAssertTrue(topic.contains("En el compositor, Return añade una línea nueva y la flecha de enviar manda el mensaje."))
        XCTAssertTrue(topic.contains("In the composer, Return adds a new line and the send arrow sends the message."))
    }

    func testSelfCheckAndTestsMirrorComposerPolicy() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let checkName = "check(L(\"Compositor: Return añade línea y la flecha envía\", \"Composer: Return adds a line and the arrow sends\"))"
        let checkBlock = block(startingAt: checkName, in: selfCheck)
        XCTAssertTrue(checkBlock.contains("ComposerKeyPolicy.action(for: .returnKey) == .insertNewline"))
        XCTAssertTrue(checkBlock.contains("ComposerKeyPolicy.action(for: .sendArrow) == .send"))
        XCTAssertTrue(checkBlock.contains("ComposerTextEditing.insertingNewline(into: \"a\") == \"a\\n\""))
        XCTAssertTrue(checkBlock.contains("ComposerTextEditing.canSend(\"hola\\n\")"))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let function = block(startingAt: "func testComposerPolicyCheckIsPresentAndPasses() {", in: selfCheckTests)
        XCTAssertTrue(function.contains("SelfCheck.run()"), "La prueba debe llamar a SelfCheck.run()")
        XCTAssertTrue(function.contains("withLanguage(.spanish)"), "La prueba debe comprobar el nombre en español")
        XCTAssertTrue(function.contains("withLanguage(.english)"), "La prueba debe comprobar el nombre en inglés")
        XCTAssertTrue(function.contains("Compositor: Return añade línea y la flecha envía"))
        XCTAssertTrue(function.contains("Composer: Return adds a line and the arrow sends"))
    }

    func testEvaluationDocHasResearchMatrixAndVerification() {
        let doc = source("Docs/multi-harness-evaluation.md")
        XCTAssertTrue(doc.contains("## Research matrix"))
        XCTAssertTrue(doc.contains("## Verification"))
        for term in ["Orca", "Ownlight", "Ollama", "LM Studio", "llama.cpp", "OpenAI-compatible"] {
            XCTAssertTrue(doc.contains(term), "La matriz de investigación debe mencionar \(term)")
        }
    }

    func testPackageSwiftRegistersComposerPolicyWithLinuxGate() {
        let package = source("Package.swift")
        XCTAssertTrue(package.contains("\"Support/ComposerKeyPolicy.swift\""))
        XCTAssertTrue(package.contains("#if os(Linux)"))
        XCTAssertTrue(package.contains("\"Chat/ChatPane.swift\""))
        XCTAssertTrue(package.contains("\"Views/HelpSheet.swift\""))

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        XCTAssertTrue(linuxGate.contains("linuxCoreExcluded"))
        XCTAssertTrue(linuxGate.contains("linuxTestExcluded"))
        XCTAssertTrue(linuxGate.contains("\"Networking/DemoServer.swift\""))
        XCTAssertTrue(linuxGate.contains("\"Files/TextLayout.swift\""))
        for protected in [
            "Networking/EventStream.swift",
            "Networking/PtySocket.swift",
            "EventStreamTests.swift",
            "TerminalTests.swift",
            "Support/ComposerKeyPolicy.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(protected), "La exclusión Linux no debe quitar \(protected)")
        }
    }
}
