import XCTest
@testable import QuackCodeCore

/// Source-level checks for Sprint 3 local chat UI, session, wiring, docs and
/// transport/server plumbing that cannot run on Linux.
final class LocalChatSourceTests: XCTestCase {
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

    func testLocalChatPaneComposerAndIdentifiers() {
        let pane = source("QuackCode/Chat/LocalChatPane.swift")
        XCTAssertTrue(pane.contains(".submitLabel(.return)"))
        XCTAssertFalse(pane.contains(".onSubmit"))
        let keyReturn = slice(from: "Button(\"⏎\")", to: ".buttonStyle(OCGhostButtonStyle())", in: pane)
        XCTAssertTrue(keyReturn.contains("ComposerTextEditing.insertingNewline(into: chat.draft)"))
        XCTAssertFalse(keyReturn.contains("chat.send()"))
        XCTAssertEqual(occurrences(of: "chat.send()", in: pane), 1, "La flecha es el único emisor")
        XCTAssertEqual(occurrences(of: "chat.stop()", in: pane), 1)
        XCTAssertEqual(occurrences(of: "chat.retry()", in: pane), 1)

        for identifier in [
            "local.composer", "local.send", "local.stop", "local.readout",
            "local.modelInfo", "local.activity", "local.retry", "local.error"
        ] {
            XCTAssertTrue(pane.contains("\"\(identifier)\""), "Falta \(identifier)")
        }
        for text in [
            "Rendimiento del turno", "Turn performance",
            "1.er token", "1st token", "entrada", "prompt", "salida", "output",
            "contexto", "context", "tok/s",
            "La respuesta anterior no terminó.", "The previous answer did not finish.",
            "Respuesta cortada por el límite de tokens.", "Answer cut off at the token limit.",
            "Razonamiento", "Reasoning",
            "CHAT LOCAL", "LOCAL CHAT",
            "Los modelos se ejecutan en tu servidor local; la conversación no sale de tu red.",
            "Models run on your local server; the conversation stays on your network.",
            "Actualizar modelos", "Reload models",
            "Información del modelo", "Model info",
            "Actividad local", "Local activity",
            "Escribe un mensaje…", "Type a message…",
            "listo", "ready", "generando", "generating", "detenida", "stopped"
        ] {
            XCTAssertTrue(pane.contains(text), "Falta copy en LocalChatPane: \(text)")
        }
        XCTAssertTrue(pane.contains("OCEyebrow(text: app.t(\"LOCAL\", \"LOCAL\"))"))
        XCTAssertTrue(pane.contains("LocalFormat.modelSummary(model)"))
        XCTAssertTrue(pane.contains("Image(systemName: \"checkmark\")"))
        XCTAssertTrue(pane.contains(".disabled(chat.model == nil)"))
        XCTAssertTrue(pane.contains("if chat.failure != nil { return OCTheme.red }"))
        XCTAssertTrue(pane.contains("if chat.failure != nil {"))
        XCTAssertTrue(pane.contains("return app.t(\"error\", \"error\")"))
        XCTAssertTrue(pane.contains("if let failure = chat.failure {"))
        let infoIndex = try! XCTUnwrap(pane.range(of: "local.modelInfo"))
        let activityIndex = try! XCTUnwrap(pane.range(of: "local.activity"))
        let infoButtonIndex = try! XCTUnwrap(pane.range(of: "Image(systemName: \"info.circle\")"))
        let activityButtonIndex = try! XCTUnwrap(pane.range(of: "Image(systemName: \"chart.bar\")"))
        XCTAssertLessThan(infoButtonIndex.lowerBound, activityButtonIndex.lowerBound)
        XCTAssertNotNil(infoIndex)
        XCTAssertNotNil(activityIndex)
        XCTAssertTrue(pane.contains("foregroundStyle(OCTheme.accent)"))
        XCTAssertTrue(pane.contains("LocalReadout.make"))
        XCTAssertTrue(pane.contains("TimelineView(.periodic(from: .now, by: 0.5))"))
        XCTAssertGreaterThanOrEqual(occurrences(of: "TimelineView(.periodic(from: .now, by: 0.5))", in: pane), 2)
        XCTAssertTrue(pane.contains("ChatAnswerMarkdown(text: text, isFinished: false)"))
        XCTAssertTrue(pane.contains("ChatAnswerMarkdown(text: message.text, isFinished: true)"))
        XCTAssertTrue(pane.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(pane.contains(".accessibilityLabel(app.t(\"Rendimiento del turno\", \"Turn performance\"))"))
        XCTAssertTrue(pane.contains("OCTheme.mono(10"))
        XCTAssertFalse(pane.contains("OCTheme.mono(9"))
        XCTAssertFalse(pane.contains("Color("))
        XCTAssertFalse(pane.contains(".shadow("))

        let send = slice(from: "Image(systemName: \"arrow.up\")", to: "local.send", in: pane)
        XCTAssertTrue(send.contains(".frame(width: 36, height: 36)"))
        XCTAssertTrue(send.contains(".frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)"))
        XCTAssertTrue(send.contains(".contentShape(Rectangle())"))
        let mic = slice(from: "Image(systemName: voice.isBusy ? \"waveform\" : \"mic\")", to: ".accessibilityLabel", in: pane)
        XCTAssertTrue(mic.contains(".frame(width: 36, height: 36)"))
        XCTAssertTrue(mic.contains(".frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)"))
        XCTAssertTrue(mic.contains(".contentShape(Rectangle())"))
        let stop = slice(from: "Text(app.t(\"parar\", \"stop\"))", to: "local.stop", in: pane)
        XCTAssertFalse(stop.contains("OCTheme.tapTarget"))
        XCTAssertTrue(stop.contains("contentShape(Rectangle())"))
        let retry = slice(from: "Text(app.t(\"Reintentar\", \"Retry\"))", to: "local.retry", in: pane)
        XCTAssertFalse(retry.contains("OCTheme.tapTarget"))
        XCTAssertTrue(retry.contains("contentShape(Rectangle())"))
        let info = slice(from: "Image(systemName: \"info.circle\")", to: "local.modelInfo", in: pane)
        XCTAssertFalse(info.contains("OCTheme.tapTarget"))
        XCTAssertTrue(info.contains("contentShape(Rectangle())"))
        let activity = slice(from: "Image(systemName: \"chart.bar\")", to: "local.activity", in: pane)
        XCTAssertFalse(activity.contains("OCTheme.tapTarget"))
        XCTAssertTrue(activity.contains("contentShape(Rectangle())"))
    }

    func testLocalChatSessionModelStateMachine() {
        let session = source("QuackCode/Chat/LocalChatSessionModel.swift")
        XCTAssertTrue(session.contains("LocalChatPreflight.failure("))
        XCTAssertTrue(session.contains("LocalChatRequestBuilder.request("))
        XCTAssertTrue(session.contains("client.transport.stream(request)"))
        XCTAssertTrue(session.contains("LocalChatStreamDecoder()"))
        XCTAssertTrue(session.contains("case .done"))
        XCTAssertTrue(session.contains("finishTurn(now:"))
        XCTAssertTrue(session.contains("failTurn("))
        XCTAssertTrue(session.contains("cancelTurn(now:"))
        XCTAssertTrue(session.contains("retryPending(now:"))
        XCTAssertTrue(session.contains("LocalTurnEnd.make("))
        XCTAssertTrue(session.contains("var onChange:"))
        XCTAssertTrue(session.contains("var onTurnEnd:"))
        XCTAssertTrue(session.contains("terminalHandled"))
        XCTAssertTrue(session.contains("turnToken"))
        XCTAssertTrue(session.contains("isGenerating = false"))
        XCTAssertTrue(session.contains("streamTask?.cancel()"))
        XCTAssertTrue(session.contains("self.failure = endpoint == nil ? .endpointMissing : nil"))
        XCTAssertTrue(session.contains("failure = engine.failure ?? (endpoint == nil ? .endpointMissing : nil)"))
        XCTAssertTrue(session.contains("isDemo: endpoint?.isDemo ?? false"))
        XCTAssertTrue(session.contains("if error == .cancelled {"))
        XCTAssertTrue(session.contains("finalizeCancelled(token: token)"))
        XCTAssertTrue(session.contains("catch is CancellationError"))
        XCTAssertTrue(
            session.contains("} catch is CancellationError {\n                self.finalizeCancelled(token: token)"),
            "Una cancelación de red cierra el turno en vez de dejarlo en curso"
        )
        XCTAssertTrue(
            session.contains("} catch let error as URLError where error.code == .cancelled {\n                // Una cancelación que no viene de `stop()`"),
            "URLError.cancelled también cierra el turno"
        )
        XCTAssertTrue(session.contains("(receivedContent && mapped == .endpointUnreachable)"))
        XCTAssertTrue(session.contains("? .streamInterrupted"))
        XCTAssertTrue(session.contains(".completed"))
        XCTAssertTrue(session.contains("let outcome: LocalTurnOutcome = (last?.role == .assistant && last?.failure != nil)"))
        XCTAssertTrue(session.contains("? .failed"))
        XCTAssertTrue(session.contains(": .completed"))
        XCTAssertTrue(session.contains("notifyTerminal(outcome: outcome)"))
        XCTAssertTrue(session.contains("notifyTerminal(outcome: .failed)"))
        XCTAssertTrue(session.contains("notifyTerminal(outcome: .stopped)"))
        XCTAssertTrue(session.contains("engine.failTurn(failure, now: Date(), active: isActive())"))
        XCTAssertTrue(session.contains("engine.cancelTurn(now: Date(), active: isActive())"))
        XCTAssertFalse(session.contains("Keychain"))

        let startStreaming = block(startingAt: "private func startStreaming() {", in: session)
        let tokenReset = try! XCTUnwrap(startStreaming.range(of: "turnToken += 1"))
        let handledReset = try! XCTUnwrap(startStreaming.range(of: "terminalHandled = false"))
        let endpointGuard = try! XCTUnwrap(startStreaming.range(of: "guard let endpoint else"))
        let requestGuard = try! XCTUnwrap(startStreaming.range(of: "guard let request = LocalChatRequestBuilder.request"))
        XCTAssertLessThan(tokenReset.lowerBound, endpointGuard.lowerBound)
        XCTAssertLessThan(handledReset.lowerBound, endpointGuard.lowerBound)
        XCTAssertLessThan(tokenReset.lowerBound, requestGuard.lowerBound)
        XCTAssertTrue(startStreaming.contains("finalizeFailure(.endpointMissing, token: token)"))
        XCTAssertTrue(startStreaming.contains("finalizeFailure(.malformedResponse, token: token)"))

        let send = block(startingAt: "func send() {", in: session)
        XCTAssertTrue(send.contains("preflightFailure()"))
        XCTAssertTrue(send.contains("guard engine.beginTurn(prompt: prompt, now: Date())"))
        XCTAssertTrue(send.contains("draft = \"\""))
        let beginIndex = try! XCTUnwrap(send.range(of: "engine.beginTurn"))
        let draftIndex = try! XCTUnwrap(send.range(of: "draft = \"\""))
        XCTAssertLessThan(beginIndex.lowerBound, draftIndex.lowerBound, "El borrador se limpia tras beginTurn")
        XCTAssertTrue(send.contains("onChange?(engine.conversation)"))

        let retry = block(startingAt: "func retry() {", in: session)
        XCTAssertTrue(retry.contains("preflightFailure()"))
        XCTAssertTrue(retry.contains("retryPending(now: Date())"))
        let preflightIndex = try! XCTUnwrap(retry.range(of: "preflightFailure()"))
        let pendingIndex = try! XCTUnwrap(retry.range(of: "retryPending"))
        XCTAssertLessThan(preflightIndex.lowerBound, pendingIndex.lowerBound)

        let stop = block(startingAt: "func stop() {", in: session)
        XCTAssertTrue(stop.contains("terminalHandled = true"))
        XCTAssertTrue(stop.contains("turnToken += 1"))
        XCTAssertTrue(stop.contains("streamTask?.cancel()"))
        XCTAssertTrue(stop.contains("engine.cancelTurn(now: Date(), active: isActive())"))
        XCTAssertTrue(stop.contains("notifyTerminal(outcome: .stopped)"))
        XCTAssertTrue(session.contains("guard token == turnToken, !terminalHandled, engine.isGenerating else { return }"))

        for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(session.contains(token))
        }
    }

    func testModelInfoAndActivitySheets() {
        let info = source("QuackCode/Chat/LocalModelInfoSheet.swift")
        XCTAssertTrue(info.contains("\"local.modelInfo.sheet\""))
        XCTAssertTrue(info.contains("OCFormSection(title: app.t(\"MODELO\", \"MODEL\"))"))
        XCTAssertFalse(info.contains("app.t(\"DATOS\", \"DETAILS\")"))
        XCTAssertTrue(info.contains("capabilitiesRow"))
        XCTAssertTrue(info.contains("ForEach(shownModel.capabilities, id: \\.self)"))
        XCTAssertTrue(info.contains("OCTheme.radiusChip"))
        XCTAssertTrue(info.contains("LocalModelCatalog.applyOllamaShow"))
        XCTAssertTrue(info.contains("fetchLocalModelDetails"))
        XCTAssertTrue(info.contains("No se pudieron leer todos los datos."))
        XCTAssertTrue(info.contains("Could not read all details."))
        XCTAssertTrue(info.contains("Información del modelo"))
        XCTAssertTrue(info.contains("Model info"))
        XCTAssertTrue(info.contains(".presentationBackground(OCTheme.canvas)"))
        XCTAssertTrue(info.contains("xmark"))
        XCTAssertTrue(info.contains("\"Cerrar\", \"Close\""))
        XCTAssertTrue(info.contains("LocalFormat.contextDetail"))
        XCTAssertTrue(info.contains("LocalFormat.bytes"))
        for label in [
            "\"Contexto\", \"Context\"", "\"Cuantización\", \"Quantization\"",
            "\"Parámetros\", \"Parameters\"", "\"Tamaño\", \"Size\"",
            "\"Familia\", \"Family\"", "\"Formato\", \"Format\"",
            "\"Capacidades\", \"Capabilities\"", "\"Estado\", \"State\"",
            "\"Servidor\", \"Server\"", "\"Motor\", \"Runtime\"",
            "\"Cargado\", \"Loaded\"", "\"No cargado\", \"Not loaded\""
        ] {
            XCTAssertTrue(info.contains(label), "Falta fila de modelo: \(label)")
        }
        let close = slice(from: "Image(systemName: \"xmark\")", to: ".accessibilityLabel", in: info)
        XCTAssertTrue(close.contains("OCTheme.tapTarget"))
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))
        XCTAssertFalse(info.contains("Color("))
        XCTAssertFalse(info.contains(".shadow("))
        XCTAssertFalse(info.contains("OCTheme.mono(9"))

        let activity = source("QuackCode/Chat/LocalActivitySheet.swift")
        XCTAssertTrue(activity.contains("\"local.activity.sheet\""))
        XCTAssertTrue(activity.contains("LocalRunLog.summary(app.localRuns)"))
        XCTAssertTrue(activity.contains("LocalRunLog.maxRuns"))
        XCTAssertTrue(activity.contains("LocalFormat.rate"))
        XCTAssertTrue(activity.contains(".presentationBackground(OCTheme.canvas)"))
        for text in [
            "Actividad local", "Local activity",
            "RESUMEN", "SUMMARY", "Turnos", "Turns",
            "Tokens de entrada", "Prompt tokens", "Tokens de salida", "Output tokens",
            "Velocidad media", "Average speed",
            "Aún no hay turnos locales.", "No local turns yet."
        ] {
            XCTAssertTrue(activity.contains(text), "Falta copy de actividad: \(text)")
        }
        let activityClose = slice(from: "Image(systemName: \"xmark\")", to: ".accessibilityLabel", in: activity)
        XCTAssertTrue(activityClose.contains("OCTheme.tapTarget"))
        XCTAssertTrue(activityClose.contains("contentShape(Rectangle())"))
        XCTAssertFalse(activity.contains("Color("))
        XCTAssertFalse(activity.contains(".shadow("))
        XCTAssertFalse(activity.contains("OCTheme.mono(9"))
    }

    func testAppModelLocalChatWiringAndKeychain() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        XCTAssertTrue(appModel.contains("@Published var localChats: [UUID: LocalChatSessionModel] = [:]"))
        XCTAssertTrue(appModel.contains("@Published var localConversations: [LocalConversation] = []"))
        XCTAssertTrue(appModel.contains("@Published var localRuns: [LocalRunRecord] = []"))
        XCTAssertTrue(appModel.contains("var lastLocalSelection: LocalSelection?"))
        XCTAssertTrue(appModel.contains("LocalConversationStore.load()"))
        XCTAssertTrue(appModel.contains("LocalRunLog.load()"))
        XCTAssertTrue(appModel.contains("LocalSelectionStore.load()"))
        XCTAssertGreaterThanOrEqual(occurrences(of: "case .localChat", in: appModel), 6)
        XCTAssertTrue(appModel.contains("markLocalChatRead(conversationID)"))
        XCTAssertTrue(appModel.contains("func ensureReady"))
        let ensure = block(startingAt: "func ensureReady(_ item: TabItem) {", in: appModel)
        XCTAssertTrue(ensure.contains("case .localChat(let conversationID, _):"))
        XCTAssertTrue(ensure.contains("localConversations.contains(where: { $0.id == conversationID })"))
        XCTAssertTrue(ensure.contains("_ = localChatModel(for: conversationID)"))
        XCTAssertTrue(ensure.contains("tabs.removeAll { removedIDs.contains($0.id) }"))
        XCTAssertTrue(ensure.contains("persist()"))
        XCTAssertTrue(appModel.contains("installLocalDemo(baseURL: url.absoluteString)"))
        XCTAssertTrue(appModel.contains("cleanupLocalDemo()"))
        XCTAssertTrue(appModel.contains("if bookmark.isDemo {\n            cleanupLocalDemo()\n        }"))

        let exit = block(startingAt: "func exitDemo() async {", in: appModel)
        XCTAssertGreaterThanOrEqual(occurrences(of: "cleanupLocalDemo()", in: exit), 2)
        let firstCleanup = try! XCTUnwrap(exit.range(of: "cleanupLocalDemo()"))
        let switchIndex = try! XCTUnwrap(exit.range(of: "await switchServer(to: next.id)"))
        XCTAssertLessThan(firstCleanup.lowerBound, switchIndex.lowerBound, "cleanup antes de switchServer")
        let secondCleanup = try! XCTUnwrap(exit.range(of: "cleanupLocalDemo()", range: firstCleanup.upperBound..<exit.endIndex))
        let removeIndex = try! XCTUnwrap(exit.range(of: "await removeServer(demo.id)"))
        XCTAssertLessThan(secondCleanup.lowerBound, removeIndex.lowerBound, "cleanup antes de removeServer")

        let local = source("QuackCode/Store/AppModel+Local.swift")
        for signature in [
            "func localClient(for endpoint: LocalEndpoint) -> LocalEndpointClient",
            "func newLocalChat(endpointID: UUID? = nil, modelID: String? = nil) -> UUID?",
            "func openLocalChat(conversationID: UUID, endpointID: UUID)",
            "func localChatModel(for conversationID: UUID) -> LocalChatSessionModel?",
            "func markLocalChatRead(_ conversationID: UUID)",
            "func sendLocalPrompt(conversationID: UUID)",
            "func stopLocalChat(conversationID: UUID)",
            "func refreshLocalModels(endpointID: UUID) async",
            "func selectLocalModel(conversationID: UUID, endpointID: UUID, modelID: String)",
            "func fetchLocalModelDetails(endpointID: UUID, modelID: String) async -> LocalModelDetails?",
            "func isLocalChatActive(conversationID: UUID) -> Bool",
            "func installLocalDemo(baseURL: String)",
            "func cleanupLocalDemo()"
        ] {
            XCTAssertTrue(local.contains(signature), "Falta \(signature)")
        }
        XCTAssertTrue(local.contains("LocalEndpointClient("))
        XCTAssertTrue(local.contains("apiKey: localAPIKey(for: endpoint),"))
        XCTAssertTrue(local.contains("transport: LocalChatBackgroundTransport.shared"))
        XCTAssertTrue(local.contains("localCatalogs[DemoLocalFixtures.demoEndpointID]"))
        XCTAssertTrue(local.contains("DemoLocalFixtures.models()"))
        XCTAssertTrue(local.contains("func localProbeOutcome(for endpoint: LocalEndpoint) -> LocalProbeOutcome?"))
        XCTAssertTrue(local.contains("if endpoint.isDemo {"))
        XCTAssertTrue(local.contains("let resolvedEndpointID = localEndpoints.contains(where: { $0.id == endpointID })"))
        XCTAssertTrue(local.contains("await self?.refreshLocalModels(endpointID: resolvedEndpointID)"))
        let open = block(startingAt: "func openLocalChat(conversationID: UUID, endpointID: UUID) {", in: local)
        XCTAssertTrue(open.contains("activeSection = .work"), "Abrir un chat local lo trae a la sección Sesión")
        let openModel = try! XCTUnwrap(open.range(of: "_ = localChatModel(for: conversationID)"))
        let openRefresh = try! XCTUnwrap(open.range(of: "Task { [weak self] in"))
        XCTAssertLessThan(openModel.lowerBound, openRefresh.lowerBound, "openLocalChat refresca sin bloquear")
        XCTAssertTrue(open.contains("await self?.refreshLocalModels(endpointID: resolvedEndpointID)"))
        let modelBlock = block(startingAt: "func localChatModel(for conversationID: UUID) -> LocalChatSessionModel? {", in: local)
        XCTAssertTrue(modelBlock.contains("if let endpoint {"))
        XCTAssertTrue(modelBlock.contains("await self?.refreshLocalModels(endpointID: endpoint.id)"))
        XCTAssertTrue(modelBlock.contains("if existing.endpoint != endpoint || existing.model != model"))
        XCTAssertTrue(modelBlock.contains("existing?.updateEndpoint(endpoint)"))
        XCTAssertTrue(modelBlock.contains("existing?.updateModel(model)"))
        if let taskRange = modelBlock.range(of: "Task { @MainActor [weak existing] in"),
           let updateRange = modelBlock.range(of: "existing?.updateEndpoint(endpoint)") {
            XCTAssertLessThan(
                taskRange.lowerBound,
                updateRange.lowerBound,
                "El endpoint y el modelo se publican después de la actualización de la vista"
            )
        } else {
            XCTFail("No se encontró la actualización diferida de la sesión")
        }
        XCTAssertFalse(appModel.contains("for endpoint in self.localEndpoints where !endpoint.isDemo"))
        XCTAssertTrue(appModel.contains("for endpoint in self.localEndpoints {"))
        let initBlock = block(startingAt: "init() {", in: appModel)
        XCTAssertTrue(initBlock.contains("for endpoint in self.localEndpoints {"))
        XCTAssertTrue(initBlock.contains("await self.refreshLocalModels(endpointID: endpoint.id)"))
        XCTAssertTrue(local.contains("app.localProbeOutcome(for: endpoint)") || source("QuackCode/Chat/LocalChatPane.swift").contains("app.localProbeOutcome(for: endpoint)"))
        XCTAssertFalse(source("QuackCode/Chat/LocalChatPane.swift").contains("app.localCatalogs[endpoint.id]?.models"))
        XCTAssertTrue(local.contains("localEndpoints.count == 1"))
        XCTAssertTrue(local.contains("localConversations.contains(where: { $0.id == DemoLocalFixtures.sampleConversationID })"))
        XCTAssertTrue(local.contains("localEndpoints.first(where: { $0.id == last.endpointID })"))
        XCTAssertTrue(local.contains("session.onChange ="))
        XCTAssertTrue(local.contains("session.onTurnEnd ="))
        XCTAssertTrue(local.contains("LocalRunLog.record("))
        XCTAssertTrue(local.contains("LocalRunLog.append(record, to: localRuns)"))
        XCTAssertTrue(local.contains("LocalRunLog.save(localRuns)"))
        XCTAssertTrue(local.contains("await self?.refreshLocalModels(endpointID: endpoint.id)"))
        XCTAssertTrue(local.contains("UIApplication.shared.applicationState == .active"))
        XCTAssertTrue(local.contains("if endpoint.isDemo {\n            cleanupLocalDemo()\n            return\n        }"))
        XCTAssertTrue(local.contains("localChats.removeValue(forKey: id)"))
        XCTAssertTrue(local.contains("tabs.removeAll { removedTabs.contains($0.id) }"))
        XCTAssertTrue(local.contains("tabs[tabIndex].tab = .localChat"))
        XCTAssertTrue(local.contains("localCatalogs[id] = LocalProbeOutcome("))
        XCTAssertTrue(local.contains("localEndpointErrors.removeValue(forKey: id)"))
        XCTAssertFalse(local.contains("print("))
        XCTAssertFalse(local.contains("NSLog("))
        XCTAssertFalse(local.contains("os_log("))
        XCTAssertFalse(local.contains("debugPrint("))
    }

    func testRootViewTabStripSettingsAndHelpWiring() {
        let root = source("QuackCode/Views/RootView.swift")
        XCTAssertGreaterThanOrEqual(occurrences(of: "onNewLocalChat: { openLocalChatEntry() }", in: root), 2)
        XCTAssertTrue(root.contains("func openLocalChatEntry()"))
        XCTAssertTrue(root.contains("if model.localEndpoints.isEmpty, !model.isDemoServer"))
        XCTAssertTrue(root.contains("if model.newLocalChat() == nil"))
        XCTAssertTrue(root.contains("showLocalServers = true"))
        XCTAssertTrue(root.contains("LocalServersSheet()"))
        XCTAssertTrue(root.contains("Chat con un modelo local"))
        XCTAssertTrue(root.contains("Chat with a local model"))
        XCTAssertTrue(root.contains("case .localChat(let conversationID, _):"))
        XCTAssertTrue(root.contains("LocalChatPane(chat: chat)"))

        let strip = source("QuackCode/Views/TabStripView.swift")
        XCTAssertTrue(strip.contains("var onNewLocalChat: (() -> Void)?"))
        XCTAssertTrue(strip.contains("Chat con modelo local"))
        XCTAssertTrue(strip.contains("Local model chat"))
        XCTAssertTrue(strip.contains("systemImage: \"cpu\""))
        XCTAssertTrue(strip.contains("if let onNewLocalChat"))
        XCTAssertTrue(strip.contains("onNewLocalChat()"))
        XCTAssertTrue(strip.contains("model.newLocalChat()"))
        let sessionIndex = try! XCTUnwrap(strip.range(of: "Nueva sesión"))
        let localIndex = try! XCTUnwrap(strip.range(of: "Chat con modelo local"))
        let terminalIndex = try! XCTUnwrap(strip.range(of: "Nueva terminal"))
        XCTAssertLessThan(sessionIndex.lowerBound, localIndex.lowerBound)
        XCTAssertLessThan(localIndex.lowerBound, terminalIndex.lowerBound)

        let settings = source("QuackCode/Views/SettingsView.swift")
        XCTAssertTrue(settings.contains("Actividad local"))
        XCTAssertTrue(settings.contains("Local activity"))
        XCTAssertTrue(settings.contains("LocalActivitySheet()"))
        XCTAssertTrue(settings.contains("prefix(3)"))
        XCTAssertTrue(settings.contains("Demo local"))
        XCTAssertTrue(settings.contains("endpoint.isDemo"))

        let servers = source("QuackCode/Views/LocalServersSheet.swift")
        XCTAssertTrue(servers.contains("Actividad local"))
        XCTAssertTrue(servers.contains("LocalActivitySheet()"))
        XCTAssertTrue(servers.contains("Demo local"))
        XCTAssertTrue(servers.contains("Local demo"))
        XCTAssertTrue(servers.contains("endpointAccessibilityLabel(endpoint)"))

        let help = source("QuackCode/Views/HelpSheet.swift")
        XCTAssertTrue(help.contains("titleES: \"Modelos locales\""))
        XCTAssertTrue(help.contains("titleEN: \"Local models\""))
        XCTAssertTrue(help.contains("symbol: \"cpu\""))

        let pane = source("QuackCode/Chat/ChatPane.swift")
        XCTAssertTrue(pane.contains("struct ChatAnswerMarkdown: View, Equatable"))
        XCTAssertFalse(pane.contains("private struct ChatAnswerMarkdown"))
        XCTAssertTrue(pane.contains(".submitLabel(.return)"))
        XCTAssertTrue(pane.contains("ComposerTextEditing.insertingNewline(into: chat.draft)"))
        XCTAssertFalse(pane.contains(".onSubmit"))
    }

    func testLocalModelsSourceUpdatedAndPackageSwift() {
        let modelsSource = source("Tests/QuackCodeCoreTests/LocalModelsSourceTests.swift")
        XCTAssertFalse(modelsSource.contains("XCTAssertFalse(settings.contains(\"Actividad local\")"))
        XCTAssertFalse(modelsSource.contains("XCTAssertFalse(settings.contains(\"Local activity\")"))
        XCTAssertFalse(modelsSource.contains("XCTAssertFalse(sheet.contains(\"Demo local\")"))
        XCTAssertFalse(modelsSource.contains("XCTAssertFalse(sheet.contains(\"Local demo\")"))
        XCTAssertFalse(modelsSource.contains("XCTAssertFalse(sheet.contains(\"isDemo\")"))
        XCTAssertFalse(modelsSource.contains("to: \".disabled(checking)\""))
        XCTAssertFalse(modelsSource.contains("to: \"Button(model.t(\\\"Comprobar\\\", \\\"Check\\\"))\""))
        XCTAssertTrue(modelsSource.contains("Actividad local"))
        XCTAssertTrue(modelsSource.contains("LocalActivitySheet()"))
        XCTAssertTrue(modelsSource.contains("Demo local"))
        XCTAssertTrue(modelsSource.contains("endpoint.isDemo"))
        XCTAssertTrue(modelsSource.contains("endpointAccessibilityLabel(endpoint)"))

        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        for file in [
            "Models/LocalChatModels.swift",
            "Support/LocalChatStreamDecoder.swift", "Support/LocalMetricsTracker.swift",
            "Support/LocalReadout.swift", "Support/LocalChatEngine.swift",
            "Support/LocalConversationStore.swift", "Support/LocalRunLog.swift",
            "Support/LocalDemo.swift", "Networking/LocalChatRequestBuilder.swift",
            "Networking/DemoLocalFixtures.swift"
        ] {
            XCTAssertTrue(core.contains("\"\(file)\""), "Falta \(file) en coreSources")
        }
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in [
            "Chat/LocalChatSessionModel.swift", "Chat/LocalChatPane.swift",
            "Chat/LocalModelInfoSheet.swift", "Chat/LocalActivitySheet.swift",
            "Chat/ChatPane.swift", "Views/HelpSheet.swift", "Store/AppModel.swift",
            "Store/AppModel+Local.swift", "Views/LocalServersSheet.swift"
        ] {
            XCTAssertTrue(sharedExclude.contains("\"\(file)\""), "Falta \(file) en shared exclude")
        }
        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for file in [
            "Models/LocalChatModels.swift", "Chat/LocalChatPane.swift",
            "Chat/LocalChatSessionModel.swift", "Support/LocalChatEngine.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(file), "Linux no debe excluir \(file)")
        }
    }

    func testSelfCheckMetricsUseTolerance() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let metricsCheck = block(
            startingAt: "check(L(\"Chat local: métricas y tok/s\", \"Local chat: metrics and tok/s\"))",
            in: selfCheck
        )
        XCTAssertTrue(metricsCheck.contains("abs((metrics.firstTokenSeconds ?? -1) - 0.41) < 0.001"))
        XCTAssertTrue(metricsCheck.contains("abs((metrics.elapsedSeconds ?? -1) - 3.4) < 0.001"))
        XCTAssertFalse(metricsCheck.contains("firstTokenSeconds == 0.41"))
        XCTAssertFalse(metricsCheck.contains("elapsedSeconds == 3.4"))

        let readoutCheck = block(
            startingAt: "check(L(\"Chat local: lectura y formato\", \"Local chat: readout and formatting\"))",
            in: selfCheck
        )
        XCTAssertTrue(readoutCheck.contains("let expectedContext = L(\"1,2k / 32k\", \"1.2k / 32k\")"))
        XCTAssertTrue(readoutCheck.contains("readout.context == expectedContext"))
        XCTAssertFalse(readoutCheck.contains("readout.context?.contains(\"1.2k / 32k\")"))

        var tracker = LocalMetricsTracker()
        let start = Date(timeIntervalSince1970: 0)
        tracker.start(at: start)
        tracker.recordDelta(at: start.addingTimeInterval(0.41))
        tracker.recordUsage(promptTokens: 58, completionTokens: 58, totalTokens: 116)
        tracker.finish(at: start.addingTimeInterval(3.4), reason: "stop", failed: false)
        let metrics = tracker.metrics
        XCTAssertNotEqual(metrics.firstTokenSeconds, 0.41, "Date-derived 0.41 is 0.409999966621")
        XCTAssertNotEqual(metrics.elapsedSeconds, 3.4, "Date-derived 3.4 is 3.399999976158")
        XCTAssertTrue(abs((metrics.firstTokenSeconds ?? -1) - 0.41) < 0.001)
        XCTAssertTrue(abs((metrics.elapsedSeconds ?? -1) - 3.4) < 0.001)
        XCTAssertTrue(abs((metrics.generationTokensPerSecond ?? 0) - (58.0 / 2.99)) < 0.001)
    }

    func testSelfCheckDocsTransportAndDemoServerSource() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        for name in [
            "Chat local: decodificador SSE", "Local chat: SSE decoder",
            "Chat local: métricas y tok/s", "Local chat: metrics and tok/s",
            "Chat local: motor, no leídos y recuperación", "Local chat: engine, unread and recovery",
            "Chat local: lectura y formato", "Local chat: readout and formatting"
        ] {
            XCTAssertTrue(selfCheck.contains(name), "Falta SelfCheck \(name)")
        }
        XCTAssertTrue(selfCheck.contains("LocalChatStreamDecoder"))
        XCTAssertTrue(selfCheck.contains("LocalMetricsTracker"))
        XCTAssertTrue(selfCheck.contains("LocalChatEngine"))
        XCTAssertTrue(selfCheck.contains("LocalReadout.make"))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let function = block(startingAt: "func testLocalChatChecksArePresentAndPasses() {", in: selfCheckTests)
        XCTAssertTrue(function.contains("SelfCheck.run()"))
        XCTAssertTrue(function.contains("withLanguage(.spanish)"))
        XCTAssertTrue(function.contains("withLanguage(.english)"))
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: function), 8)

        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### Modelos locales / Local models"))
        XCTAssertTrue(readme.contains("### Chat local / Local chat"))
        XCTAssertTrue(readme.contains("API assumptions"))
        XCTAssertTrue(readme.contains("known limitations"))

        let doc = source("Docs/multi-harness-evaluation.md")
        XCTAssertTrue(doc.contains("Sprint 3"))
        for term in ["LocalChatStreamDecoderTests", "LocalChatEngineTests", "LocalChatSourceTests", "Parsed"] {
            XCTAssertTrue(doc.contains(term), "Falta \(term) en la evaluación")
        }

        let transport = source("QuackCode/Networking/LocalEndpointClient.swift")
        XCTAssertGreaterThanOrEqual(occurrences(of: "LocalEndpointError.streamFailure(status:", in: transport), 2)
        XCTAssertTrue(transport.contains("bytes(for: request)"))
        XCTAssertTrue(transport.contains("data(for: request)"))
        XCTAssertGreaterThanOrEqual(occurrences(of: "LocalEndpointError.malformed", in: transport), 2)
        XCTAssertTrue(transport.contains("static func streamMapped(_ error: Error) -> LocalEndpointError"))
        XCTAssertTrue(transport.contains("if error is CancellationError { return .cancelled }"))
        XCTAssertTrue(transport.contains("return urlError.code == .cancelled ? .cancelled : .unreachable"))
        XCTAssertTrue(transport.contains("if let local = error as? LocalEndpointError { return local }"))
        XCTAssertTrue(transport.contains("return .malformed"))

        let demo = source("QuackCode/Networking/DemoServer.swift")
        let modelsRoute = try! XCTUnwrap(demo.range(of: "if method == \"GET\", path == \"/v1/models\""))
        let chatRoute = try! XCTUnwrap(demo.range(of: "if method == \"POST\", path == \"/v1/chat/completions\""))
        let apiGuard = try! XCTUnwrap(demo.range(of: "guard segments.first == \"api\""))
        XCTAssertLessThan(modelsRoute.lowerBound, apiGuard.lowerBound)
        XCTAssertLessThan(chatRoute.lowerBound, apiGuard.lowerBound)
        let modelsSlice = String(demo[modelsRoute.lowerBound..<chatRoute.lowerBound])
        XCTAssertFalse(modelsSlice.contains("\"meta\""))
        XCTAssertFalse(modelsSlice.contains("\"architecture\""))
        XCTAssertTrue(demo.contains("DemoLocalFixtures.sseChunks(for: prompt)"))
        XCTAssertTrue(demo.contains("Content-Type: text/event-stream"))
        XCTAssertTrue(demo.contains("status: 400"))
        XCTAssertTrue(demo.contains("status: 404"))
        XCTAssertTrue(demo.contains("handleLocalChatCompletion"))

        let files = [
            "QuackCode/Models/LocalChatModels.swift",
            "QuackCode/Support/LocalChatStreamDecoder.swift",
            "QuackCode/Support/LocalMetricsTracker.swift",
            "QuackCode/Support/LocalReadout.swift",
            "QuackCode/Support/LocalChatEngine.swift",
            "QuackCode/Support/LocalConversationStore.swift",
            "QuackCode/Support/LocalRunLog.swift",
            "QuackCode/Support/LocalDemo.swift",
            "QuackCode/Networking/LocalChatRequestBuilder.swift",
            "QuackCode/Networking/DemoLocalFixtures.swift",
            "QuackCode/Chat/LocalChatSessionModel.swift",
            "QuackCode/Chat/LocalChatPane.swift",
            "QuackCode/Chat/LocalModelInfoSheet.swift",
            "QuackCode/Chat/LocalActivitySheet.swift",
            "QuackCode/Store/AppModel+Local.swift"
        ]
        for file in files {
            let text = source(file)
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }
    }

    func testLocalChatBackgroundTransportSource() {
        let transport = source("QuackCode/Networking/LocalChatBackgroundTransport.swift")
        for token in [
            "final class LocalChatBackgroundTransport: NSObject, LocalHTTPTransport, URLSessionDataDelegate",
            "static let sessionIdentifier = \"com.salva.QuackCode.localchat\"",
            "URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)",
            "configuration.sessionSendsLaunchEvents = true",
            "func stream(_ request: URLRequest) -> AsyncThrowingStream<Data, Error>",
            "urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data)",
            "urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?)",
            "LocalEndpointError.streamMapped(error)",
            "urlSessionDidFinishEvents(forBackgroundURLSession",
            "func handleLaunchEvents(identifier: String, completionHandler: @escaping () -> Void)"
        ] {
            XCTAssertTrue(transport.contains(token), "Falta \(token) en LocalChatBackgroundTransport.swift")
        }
        for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(transport.contains(token), "LocalChatBackgroundTransport.swift contiene \(token)")
        }

        let app = source("QuackCode/QuackCodeApp.swift")
        for token in [
            "final class QuackCodeAppDelegate: NSObject, UIApplicationDelegate",
            "handleEventsForBackgroundURLSession identifier: String",
            "LocalChatBackgroundTransport.shared.handleLaunchEvents(",
            "@UIApplicationDelegateAdaptor(QuackCodeAppDelegate.self)"
        ] {
            XCTAssertTrue(app.contains(token), "Falta \(token) en QuackCodeApp.swift")
        }
    }
}
