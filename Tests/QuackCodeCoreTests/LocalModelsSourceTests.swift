import XCTest

/// Source-level checks for Sprint 2 UI, AppModel, SelfCheck and documentation.
final class LocalModelsSourceTests: XCTestCase {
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

    func testSettingsHasLocalModelsSectionAndRowTap() {
        let settings = source("QuackCode/Views/SettingsView.swift")
        XCTAssertTrue(settings.contains("OCFormSection(title: model.t(\"Modelos locales\", \"Local models\"))"))
        XCTAssertTrue(settings.contains("\"Añadir servidor local\""))
        XCTAssertTrue(settings.contains("\"Add local server\""))
        XCTAssertTrue(settings.contains("Conecta Ollama, LM Studio, llama.cpp o un servidor compatible con OpenAI."))
        XCTAssertTrue(settings.contains("Connect Ollama, LM Studio, llama.cpp or an OpenAI-compatible server."))
        XCTAssertTrue(settings.contains("OCSecondaryButtonStyle()"))
        XCTAssertTrue(settings.contains("endpoint.kind.displayName"))
        XCTAssertTrue(settings.contains("LocalEndpointURL.displayHost(endpoint.baseURL)"))
        XCTAssertTrue(settings.contains("model.localCatalogs[endpoint.id]"))
        XCTAssertTrue(settings.contains("model.localEndpointErrors[endpoint.id]"))
        XCTAssertTrue(settings.contains("OCTheme.green"))
        XCTAssertTrue(settings.contains("OCTheme.red"))
        XCTAssertTrue(settings.contains("OCTheme.textFaint"))
        XCTAssertGreaterThanOrEqual(occurrences(of: "OCTheme.tapTarget", in: settings), 1)
        XCTAssertTrue(settings.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(settings.contains(".sheet(isPresented: $showLocalServers)"))
        XCTAssertTrue(settings.contains("LocalServersSheet()"))
        XCTAssertTrue(settings.contains("Actividad local"))
        XCTAssertTrue(settings.contains("Local activity"))
        XCTAssertTrue(settings.contains("showLocalActivity = true"))
        XCTAssertTrue(settings.contains("LocalActivitySheet()"))
        XCTAssertTrue(settings.contains("prefix(3)"))
        XCTAssertTrue(settings.contains("Demo local"))
        XCTAssertTrue(settings.contains("Local demo"))
        XCTAssertTrue(settings.contains("endpoint.isDemo"))

        let row = block(startingAt: "private func localEndpointRow(_ endpoint: LocalEndpoint) -> some View {", in: settings)
        XCTAssertTrue(row.contains("showLocalServers = true"), "Tocar una fila debe abrir LocalServersSheet")
        XCTAssertTrue(row.contains("localEndpointAccessibilityLabel(endpoint)"), "La etiqueta VoiceOver debe incluir estado, modelos y demo")
        XCTAssertTrue(row.contains(".accessibilityHidden(true)"), "La insignia demo no debe leerse suelta")
        XCTAssertTrue(row.contains("OCTheme.mono(10)"))
        XCTAssertFalse(row.contains("OCTheme.mono(9"), "Sin etiquetas nuevas de 9 pt")
        XCTAssertTrue(row.contains("OCTheme.tapTarget"))
        let addButton = slice(from: "showLocalServers = true", to: ".buttonStyle(OCSecondaryButtonStyle())", in: settings)
        XCTAssertFalse(addButton.contains("OCTheme.tapTarget"))
        XCTAssertTrue(addButton.contains("contentShape(Rectangle())"))
        let activityButton = slice(from: "showLocalActivity = true", to: ".buttonStyle(OCGhostButtonStyle())", in: settings)
        XCTAssertFalse(activityButton.contains("OCTheme.tapTarget"))
        XCTAssertTrue(activityButton.contains("contentShape(Rectangle())"))

        let status = block(startingAt: "private func localEndpointStatusText(_ endpoint: LocalEndpoint) -> String {", in: settings)
        XCTAssertTrue(status.contains("model.localCatalogs[endpoint.id]"))
        XCTAssertTrue(status.contains("model.localEndpointErrors[endpoint.id]"))
        XCTAssertTrue(status.contains("conectado"))
        XCTAssertTrue(status.contains("reachable"))
        XCTAssertTrue(status.contains("sin comprobar"))
        XCTAssertTrue(status.contains("not checked"))
        let label = block(startingAt: "private func localEndpointAccessibilityLabel(_ endpoint: LocalEndpoint) -> String {", in: settings)
        XCTAssertTrue(label.contains("endpoint.isDemo"))
        XCTAssertTrue(label.contains("Demo local"))
        XCTAssertTrue(label.contains("Local demo"))
    }

    func testLocalServersSheetIdentifiersAndVisualRules() {
        let sheet = source("QuackCode/Views/LocalServersSheet.swift")
        for identifier in [
            "localServers.sheet",
            "localServers.address",
            "localServers.apiKey",
            "localServers.check",
            "localServers.add"
        ] {
            XCTAssertTrue(sheet.contains("\"\(identifier)\""), "Falta el identificador \(identifier)")
        }
        XCTAssertTrue(sheet.contains("SecureField("))
        XCTAssertTrue(sheet.contains("0.0.0.0:11434"))
        XCTAssertTrue(sheet.contains("OCPrimaryButtonStyle()"))
        XCTAssertTrue(sheet.contains("OCSecondaryButtonStyle()"))
        XCTAssertTrue(sheet.contains("OCGhostButtonStyle()"))
        XCTAssertTrue(sheet.contains("OCTheme.tapTarget"))
        XCTAssertTrue(sheet.contains("OCTheme.canvas"))
        XCTAssertTrue(sheet.contains("OCTheme.surface"))
        XCTAssertTrue(sheet.contains("OCTheme.radiusPanel"))
        XCTAssertTrue(sheet.contains("OCTheme.mono"))
        XCTAssertTrue(sheet.contains(".presentationBackground(OCTheme.canvas)"))
        XCTAssertTrue(sheet.contains("NavigationStack"))
        XCTAssertTrue(sheet.contains(".navigationBarTitleDisplayMode(.inline)"))
        XCTAssertTrue(sheet.contains("xmark"))
        XCTAssertTrue(sheet.contains("ProgressView()"))
        XCTAssertTrue(sheet.contains(".accessibilityElement(children: .combine)"))
        XCTAssertTrue(sheet.contains(".accessibilityLabel("))
        XCTAssertFalse(sheet.contains("Color("), "Sin colores literales")
        XCTAssertFalse(sheet.contains("Color(hex:"))
        XCTAssertFalse(sheet.contains(".shadow("), "Sin sombras")
        XCTAssertFalse(sheet.contains("OCTheme.mono(9"), "Sin etiquetas nuevas de 9 pt")
        XCTAssertTrue(sheet.contains("Demo local"))
        XCTAssertTrue(sheet.contains("Local demo"))
        XCTAssertTrue(sheet.contains("isDemo"))
        XCTAssertTrue(sheet.contains(".accessibilityHidden(true)"))
        XCTAssertTrue(sheet.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(sheet.contains("endpointAccessibilityLabel(endpoint)"))

        XCTAssertGreaterThanOrEqual(occurrences(of: "OCTheme.tapTarget", in: sheet), 5)
        XCTAssertTrue(sheet.contains(".accessibilityHidden(true)"))
        let close = slice(from: "Image(systemName: \"xmark\")", to: ".accessibilityLabel", in: sheet)
        XCTAssertTrue(close.contains("OCTheme.tapTarget"), "El cierre debe alcanzar 44 pt")
        XCTAssertTrue(close.contains("contentShape(Rectangle())"))
        let savedCheck = slice(from: "refresh(endpoint.id)", to: "Image(systemName: \"trash\")", in: sheet)
        XCTAssertFalse(savedCheck.contains("OCTheme.tapTarget"), "Comprobar sigue el formato común de los botones")
        XCTAssertTrue(savedCheck.contains("contentShape(Rectangle())"))
        let checkButton = slice(from: "checkLocal()", to: "localServers.check", in: sheet)
        XCTAssertFalse(checkButton.contains("OCTheme.tapTarget"), "Comprobar sigue el formato común de los botones")
        XCTAssertTrue(checkButton.contains("contentShape(Rectangle())"))
        let addButton = slice(from: "addLocal()", to: "localServers.add", in: sheet)
        XCTAssertFalse(addButton.contains("OCTheme.tapTarget"), "Añadir sigue el formato común de los botones")
        XCTAssertTrue(addButton.contains("contentShape(Rectangle())"))
        let loadButton = slice(from: "Descargar de memoria", to: ".buttonStyle(OCGhostButtonStyle())", in: sheet)
        XCTAssertFalse(loadButton.contains("OCTheme.tapTarget"), "Cargar sigue el formato común de los botones")
        XCTAssertTrue(loadButton.contains("contentShape(Rectangle())"))
    }

    func testLocalServersSheetCopyAndControls() {
        let sheet = source("QuackCode/Views/LocalServersSheet.swift")
        let required = [
            "Servidores locales", "Local servers",
            "Nombre (opcional)", "Name (optional)",
            "Detectar automáticamente", "Detect automatically",
            "Dirección", "Address",
            "Clave API (opcional)", "API key (optional)",
            "Comprobar", "Check", "Añadir", "Add",
            "Cargado", "Loaded", "Cargar", "Load",
            "Descargar de memoria", "Unload",
            "Olvidar servidor local", "Forget local server",
            "Conecta Ollama, LM Studio, llama.cpp o un servidor compatible con OpenAI.",
            "Connect Ollama, LM Studio, llama.cpp or an OpenAI-compatible server.",
            "La clave API viajará sin cifrar por http://. Usa https:// o una red privada.",
            "The API key will travel unencrypted over http://. Use https:// or a private network.",
            "¿Olvidar «", "Forget “",
            "Detectado: ", "Detected: ",
            "1 modelo", "1 model",
            "modelos", "models",
            "LocalFormat.modelSummary(",
            "loadedExpiresAt",
            "errorDescription",
            "LocalEndpointSecurity.sendsKeyUnencrypted(baseURL: address, hasKey: !apiKey.isEmpty)",
            "endpoint.kind == .ollama",
            ".disabled(!canAdd)",
            ".onChange(of: address)",
            ".onChange(of: selectedKind)",
            ".onChange(of: apiKey)",
            "Cerrar", "Close",
            "Actividad local", "Local activity", "LocalActivitySheet()",
            "Demo local", "Local demo", "endpoint.isDemo"
        ]
        for text in required {
            XCTAssertTrue(sheet.contains(text), "Falta en LocalServersSheet: \(text)")
        }

        let canAdd = block(startingAt: "private var canAdd: Bool {", in: sheet)
        XCTAssertTrue(canAdd.contains("checkedAddress == normalizedAddress"))
        XCTAssertTrue(canAdd.contains("checkedKind == selectedKind"))
        XCTAssertTrue(canAdd.contains("checkedKey == apiKey"))

        let checkLocal = block(startingAt: "private func checkLocal() {", in: sheet)
        XCTAssertTrue(checkLocal.contains("model.checkLocalEndpoint("))
        XCTAssertTrue(checkLocal.contains("forcedKind: kind"))
        XCTAssertTrue(checkLocal.contains("checkedAddress = normalized"))
        XCTAssertTrue(checkLocal.contains("checkedKind = kind"))
        XCTAssertTrue(checkLocal.contains("checkedKey = key"))

        let addLocal = block(startingAt: "private func addLocal() {", in: sheet)
        XCTAssertTrue(addLocal.contains("model.addLocalEndpoint("))
        XCTAssertFalse(addLocal.contains("kind:"), "addLocalEndpoint ya no recibe kind redundante")
        XCTAssertTrue(addLocal.contains("outcome: outcome"))

        let status = block(startingAt: "private func endpointStatusText(_ endpoint: LocalEndpoint) -> String {", in: sheet)
        XCTAssertTrue(status.contains("model.localCatalogs[endpoint.id]"))
        XCTAssertTrue(status.contains("model.localEndpointErrors[endpoint.id]"))
        XCTAssertTrue(status.contains("modelCount(outcome.models.count)"))
        XCTAssertTrue(status.contains("sin comprobar"))
        XCTAssertTrue(status.contains("not checked"))

        let header = slice(from: "OCStatusDot(color: endpointTint(endpoint), size: 5)", to: "Image(systemName: \"trash\")", in: sheet)
        XCTAssertTrue(header.contains(".accessibilityHidden(true)"))
        XCTAssertTrue(header.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(header.contains("endpointAccessibilityLabel(endpoint)"))
        XCTAssertTrue(header.contains("Demo local"))
        XCTAssertTrue(header.contains("Local demo"))
        XCTAssertTrue(sheet.contains("\"Sin cargar\", \"Not loaded\""), "VoiceOver del modelo incluye su estado")
        XCTAssertTrue(sheet.contains("if let error = model.localEndpointErrors[endpoint.id]"))
        XCTAssertFalse(sheet.contains("} else if let error = model.localEndpointErrors[endpoint.id]"), "El error se muestra también con catálogo obsoleto")

        let invalidate = block(startingAt: "private func invalidateCheck() {", in: sheet)
        XCTAssertTrue(invalidate.contains("lastOutcome = nil"))
        XCTAssertTrue(invalidate.contains("checkedAddress = nil"))
        XCTAssertTrue(invalidate.contains("checkedKind = nil"))
        XCTAssertTrue(invalidate.contains("checkedKey = nil"))
    }

    func testAppModelLocalStoreAndKeychain() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        XCTAssertTrue(appModel.contains("@Published var localEndpoints: [LocalEndpoint] = []"))
        XCTAssertTrue(appModel.contains("@Published var localCatalogs: [UUID: LocalProbeOutcome] = [:]"))
        XCTAssertTrue(appModel.contains("@Published var localEndpointErrors: [UUID: LocalEndpointError] = [:]"))
        XCTAssertTrue(appModel.contains("LocalEndpointStore.load()"))

        let local = source("QuackCode/Store/AppModel+Local.swift")
        XCTAssertTrue(local.contains("func localAPIKey(for endpoint: LocalEndpoint) -> String"))
        XCTAssertTrue(local.contains("Keychain.load(account: endpoint.keychainAccount)"))
        XCTAssertTrue(local.contains("func checkLocalEndpoint("))
        XCTAssertTrue(local.contains("forcedKind: LocalRuntimeKind?"))

        let check = block(startingAt: "func checkLocalEndpoint(", in: local)
        XCTAssertTrue(check.contains("LocalEndpointURL.validate(baseURL)"))
        XCTAssertTrue(check.contains("return .failure(error)"))
        XCTAssertTrue(check.contains("LocalEndpointClient(endpoint: endpoint, apiKey: apiKey)"))
        XCTAssertTrue(check.contains(".check(forcedKind: forcedKind)"))

        let add = block(startingAt: "func addLocalEndpoint(", in: local)
        XCTAssertFalse(add.contains("kind: LocalRuntimeKind"), "addLocalEndpoint no debe recibir kind redundante")
        XCTAssertTrue(add.contains("outcome.kind"))
        XCTAssertTrue(add.contains("LocalEndpointStore.upsert(candidate, in: localEndpoints)"))
        XCTAssertTrue(add.contains("guard let saved = updated.first(where: { $0.id == id })"))
        XCTAssertTrue(add.contains("Keychain.save(apiKey, account: saved.keychainAccount)"))
        XCTAssertTrue(add.contains("Keychain.delete(account: saved.keychainAccount)"))
        XCTAssertTrue(add.contains("localEndpoints = updated"))
        XCTAssertTrue(add.contains("LocalEndpointStore.save(updated)"))
        XCTAssertTrue(add.contains("localCatalogs[saved.id] = outcome"))
        XCTAssertTrue(add.contains("localEndpointErrors.removeValue(forKey: saved.id)"))
        XCTAssertTrue(add.contains("return saved"))
        XCTAssertFalse(add.contains("candidate.keychainAccount"))

        let remove = block(startingAt: "func removeLocalEndpoint(id: UUID) {", in: local)
        XCTAssertTrue(remove.contains("Keychain.delete(account: endpoint.keychainAccount)"))
        XCTAssertTrue(remove.contains("LocalEndpointStore.remove(id: id, from: localEndpoints)"))
        XCTAssertTrue(remove.contains("localEndpoints = updated"))
        XCTAssertTrue(remove.contains("LocalEndpointStore.save(updated)"))
        XCTAssertTrue(remove.contains("localCatalogs.removeValue(forKey: id)"))
        XCTAssertTrue(remove.contains("localEndpointErrors.removeValue(forKey: id)"))

        let refresh = block(startingAt: "func refreshLocalEndpoint(id: UUID) async {", in: local)
        XCTAssertTrue(refresh.contains("localAPIKey(for: endpoint)"))
        XCTAssertTrue(refresh.contains(".models()"))
        XCTAssertTrue(refresh.contains("localCatalogs[id] = outcome"))
        XCTAssertTrue(refresh.contains("localEndpointErrors.removeValue(forKey: id)"))
        XCTAssertTrue(refresh.contains("localEndpointErrors[id] = error"))

        let load = block(startingAt: "func setOllamaModelLoaded(endpointID: UUID, modelID: String, loaded: Bool) async {", in: local)
        XCTAssertTrue(load.contains("endpoint.kind == .ollama"))
        XCTAssertTrue(load.contains("setOllamaLoaded(loaded, modelID: modelID)"))
        XCTAssertTrue(load.contains("refreshLocalEndpoint(id: endpointID)"))

        let models = source("QuackCode/Models/LocalEndpointModels.swift")
        let endpointStruct = block(startingAt: "struct LocalEndpoint: Identifiable, Codable, Equatable, Sendable {", in: models)
        XCTAssertFalse(endpointStruct.contains("apiKey"), "LocalEndpoint no debe tener campo apiKey")

        let files = [
            "QuackCode/Models/LocalEndpointModels.swift",
            "QuackCode/Models/LocalEndpointStore.swift",
            "QuackCode/Models/LocalModelCatalog.swift",
            "QuackCode/Models/LocalEndpointDetector.swift",
            "QuackCode/Networking/LocalEndpointClient.swift",
            "QuackCode/Support/LocalFormat.swift",
            "QuackCode/Store/AppModel+Local.swift",
            "QuackCode/Views/LocalServersSheet.swift"
        ]
        for file in files {
            let text = source(file)
            for token in ["print(", "NSLog(", "os_log(", "debugPrint("] {
                XCTAssertFalse(text.contains(token), "\(file) contiene \(token)")
            }
        }
    }

    func testSelfCheckBlocksAndTestsMirrorLocalModels() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let endpointCheck = block(
            startingAt: "check(L(\"Endpoint local: normaliza la dirección\", \"Local endpoint: normalizes the address\"))",
            in: selfCheck
        )
        XCTAssertTrue(endpointCheck.contains("LocalEndpointURL"))

        let catalogCheck = block(
            startingAt: "check(L(\"Catálogo local: Ollama tags y show\", \"Local catalogue: Ollama tags and show\"))",
            in: selfCheck
        )
        XCTAssertTrue(catalogCheck.contains("LocalModelCatalog"))
        XCTAssertTrue(catalogCheck.contains("parseOllamaTags"))
        XCTAssertTrue(catalogCheck.contains("parseOllamaShow"))

        let detectionCheck = block(
            startingAt: "check(L(\"Detección local: Ollama por sus rutas\", \"Local detection: Ollama by its routes\"))",
            in: selfCheck
        )
        XCTAssertTrue(detectionCheck.contains("LocalEndpointDetector"))
        XCTAssertTrue(detectionCheck.contains("detect("))

        let selfCheckTests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let function = block(startingAt: "func testLocalModelChecksArePresentAndPasses() {", in: selfCheckTests)
        XCTAssertTrue(function.contains("SelfCheck.run()"))
        XCTAssertTrue(function.contains("withLanguage(.spanish)"))
        XCTAssertTrue(function.contains("withLanguage(.english)"))
        for name in [
            "Endpoint local: normaliza la dirección",
            "Catálogo local: Ollama tags y show",
            "Detección local: Ollama por sus rutas",
            "Local endpoint: normalizes the address",
            "Local catalogue: Ollama tags and show",
            "Local detection: Ollama by its routes"
        ] {
            XCTAssertTrue(function.contains(name), "Falta la aserción para \(name)")
        }
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: function), 6, "Las seis comprobaciones deben afirmar passed == true")
    }

    func testPackageSwiftRegistersSprint2Files() {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        for file in [
            "Models/LocalEndpointModels.swift",
            "Models/LocalEndpointStore.swift",
            "Models/LocalModelCatalog.swift",
            "Models/LocalEndpointDetector.swift",
            "Networking/LocalEndpointClient.swift",
            "Support/LocalFormat.swift"
        ] {
            XCTAssertTrue(core.contains("\"\(file)\""), "Falta \(file) en coreSources")
        }

        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        for file in [
            "Store/AppModel+Local.swift",
            "Views/LocalServersSheet.swift",
            "Chat/ChatPane.swift",
            "Views/HelpSheet.swift",
            "Store/AppModel.swift"
        ] {
            XCTAssertTrue(sharedExclude.contains("\"\(file)\""), "Falta \(file) en la lista compartida de exclude")
        }

        let linuxGate = slice(from: "#if os(Linux)", to: "#endif", in: package)
        for file in [
            "Store/AppModel+Local.swift",
            "Views/LocalServersSheet.swift",
            "Models/LocalEndpointModels.swift",
            "Models/LocalEndpointStore.swift",
            "Models/LocalModelCatalog.swift",
            "Models/LocalEndpointDetector.swift",
            "Networking/LocalEndpointClient.swift",
            "Support/LocalFormat.swift"
        ] {
            XCTAssertFalse(linuxGate.contains(file), "La lista Linux no debe excluir \(file)")
        }
        XCTAssertTrue(linuxGate.contains("Networking/DemoServer.swift"))
        XCTAssertTrue(linuxGate.contains("Files/TextLayout.swift"))
        XCTAssertTrue(linuxGate.contains("DemoServerTests.swift"))
        XCTAssertTrue(linuxGate.contains("LayoutModeTests.swift"))
    }

    func testReadmeAndEvaluationDocUpdated() {
        let readme = source("README.md")
        XCTAssertTrue(readme.contains("### Modelos locales / Local models"))
        XCTAssertTrue(readme.contains("### Chat local / Local chat"))
        for term in ["Ollama", "LM Studio", "llama.cpp", "Keychain", "Modelos locales", "Chat local"] {
            XCTAssertTrue(readme.contains(term), "README debe mencionar \(term)")
        }
        XCTAssertTrue(readme.contains("Local endpoint") || readme.contains("local endpoint"))

        let doc = source("Docs/multi-harness-evaluation.md")
        XCTAssertTrue(doc.contains("Sprint 2"))
        for term in [
            "LocalEndpointURLTests",
            "LocalEndpointDetectorTests",
            "LocalEndpointClientTests",
            "swiftc -frontend -parse",
            "Parsed"
        ] {
            XCTAssertTrue(doc.contains(term), "La evaluación debe mencionar \(term)")
        }
    }
}
