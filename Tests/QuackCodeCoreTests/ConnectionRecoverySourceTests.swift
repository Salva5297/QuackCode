import XCTest
@testable import QuackCodeCore

/// Source-level checks for Sprint 8 background/foreground recovery wiring,
/// docs and package rules that cannot run on Linux.
final class ConnectionRecoverySourceTests: XCTestCase {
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

    func testPackageAndPureRecoverySource() {
        let package = source("Package.swift")
        let core = slice(from: "let coreSources = [", to: "#if os(Linux)", in: package)
        XCTAssertTrue(core.contains("\"Support/ConnectionRecovery.swift\""))
        XCTAssertFalse(core.contains("\"Support/BackgroundConnectionProbe.swift\""))
        XCTAssertFalse(core.contains("\"Support/NetworkReachability.swift\""))
        let sharedExclude = slice(from: "exclude: [", to: "] + linuxCoreExcluded.sorted()", in: package)
        XCTAssertTrue(sharedExclude.contains("\"Support/BackgroundConnectionProbe.swift\""))
        XCTAssertTrue(sharedExclude.contains("\"Support/NetworkReachability.swift\""))
        XCTAssertFalse(sharedExclude.contains("\"Support/ConnectionRecovery.swift\""))
        let linuxCore = slice(
            from: "let linuxCoreExcluded: Set<String> = [",
            to: "let linuxTestExcluded: [String] = [",
            in: package
        )
        XCTAssertFalse(linuxCore.contains("ConnectionRecovery.swift"))
        XCTAssertFalse(linuxCore.contains("BackgroundConnectionProbe.swift"))
        XCTAssertFalse(linuxCore.contains("NetworkReachability.swift"))
        let linuxTests = slice(from: "let linuxTestExcluded: [String] = [", to: "]", in: package)
        XCTAssertFalse(linuxTests.contains("ConnectionRecovery"))
        XCTAssertEqual(occurrences(of: ".package(", in: package), 0)

        let pure = source("QuackCode/Support/ConnectionRecovery.swift")
        XCTAssertTrue(pure.contains("import Foundation"))
        XCTAssertTrue(pure.contains("#if canImport(FoundationNetworking)"))
        XCTAssertTrue(pure.contains("import FoundationNetworking"))
        XCTAssertTrue(pure.contains("static let suppressionWindow: TimeInterval = 8"))
        XCTAssertTrue(pure.contains("static let revealDelay: TimeInterval = 20"))
        XCTAssertTrue(pure.contains("static let revealAttempts = 3"))
        XCTAssertTrue(pure.contains("static let backgroundGrace: TimeInterval = 25"))
        XCTAssertTrue(pure.contains("static let backgroundRefreshDelay: TimeInterval = 5 * 60"))
        XCTAssertTrue(pure.contains("static let maxRetryDelay: TimeInterval = EventStreamBackoff.maximumDelay"))
        XCTAssertTrue(pure.contains("static func kind(of error: Error) -> ConnectionErrorKind"))
        XCTAssertTrue(pure.contains("static func failureClass("))
        XCTAssertTrue(pure.contains("mutating func setPhase("))
        XCTAssertTrue(pure.contains("mutating func resetBudget()"))
        XCTAssertTrue(pure.contains("mutating func connectionSucceeded(at now: Date) -> [RecoveryAction]"))
        XCTAssertTrue(pure.contains("mutating func connectionFailed("))
        XCTAssertTrue(pure.contains("mutating func streamConnected(at now: Date) -> [RecoveryAction]"))
        XCTAssertTrue(pure.contains("mutating func streamFailed("))
        XCTAssertTrue(pure.contains("mutating func networkRegained(at now: Date) -> [RecoveryAction]"))
        XCTAssertTrue(pure.contains("mutating func backgroundGraceExpired(at now: Date) -> [RecoveryAction]"))
        XCTAssertTrue(pure.contains("mutating func backgroundProbeSucceeded(at now: Date) -> [RecoveryAction]"))
        XCTAssertTrue(pure.contains("mutating func backgroundProbeFailed(at now: Date) -> [RecoveryAction]"))
    }

    func testAppModelRecoveryStateAndConnect() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        for token in [
            "import UIKit",
            "private var recovery = ConnectionRecovery()",
            "private var recoveryRetryTask: Task<Void, Never>?",
            "private var backgroundTask: UIBackgroundTaskIdentifier = .invalid",
            "private var backgroundGraceTask: Task<Void, Never>?",
            "private var recoveryFailure: Error?",
            "private var networkReachability: NetworkReachability?",
            "case reconnecting(Int)",
            "L(\"Reconectando…\", \"Reconnecting…\")"
        ] {
            XCTAssertTrue(appModel.contains(token), "Falta \(token) en AppModel")
        }
        XCTAssertFalse(appModel.contains("pendingReconnect"))

        let initBlock = block(startingAt: "init() {", in: appModel)
        let observer = slice(
            from: "forName: .backgroundServerReachable,",
            to: "networkReachability?.start()",
            in: initBlock
        )
        for token in [
            "[weak self]",
            "UUID(uuidString: raw)",
            "Task { @MainActor [weak self] in",
            "self.activeServerID == serverID",
            "self.applyRecovery(self.recovery.backgroundProbeSucceeded(at: Date()))",
            "networkReachability = NetworkReachability",
            "self.recovery.networkRegained(at: Date())"
        ] {
            XCTAssertTrue(observer.contains(token), "Falta \(token) en el observer/init de recuperación")
        }
        XCTAssertTrue(initBlock.contains("networkReachability?.start()"))

        let connect = block(startingAt: "func connect(resettingRecovery: Bool = true) async {", in: appModel)
        for token in [
            "if resettingRecovery {",
            "recovery.resetBudget()",
            "recoveryRetryTask?.cancel()",
            "if resettingRecovery {\n            connection = .connecting\n        }",
            "guard !isConnecting else { return }",
            "ensureDemoServer(reportError: false)",
            "recovery.connectionFailed(.offline, at: Date())",
            "recovery.connectionFailed(.invalidConfiguration, at: Date())",
            "recovery.connectionSucceeded(at: Date())",
            "startEvents(active)",
            "await loadCatalog(force: true)",
            "await refreshAll()",
            "scheduleCatalogRefresh()",
            "retryWithoutPasswordIfUnauthorized(error)",
            "recoveryFailure = error",
            "ConnectionErrorClassifier.kind(of: error)"
        ] {
            XCTAssertTrue(connect.contains(token), "Falta \(token) en connect")
        }
        XCTAssertFalse(connect.contains("connection = .failed"))
        XCTAssertFalse(connect.contains("setLastError"))

        let retry = block(
            startingAt: "private func retryWithoutPasswordIfUnauthorized(_ error: Error) async -> Bool {",
            in: appModel
        )
        XCTAssertTrue(retry.contains("Keychain.delete(account: bookmark.keychainAccount)"))
        XCTAssertTrue(retry.contains("recovery.connectionSucceeded(at: Date())"))
        XCTAssertTrue(retry.contains("applyRecovery("))
    }

    func testAppModelRecoveryActionsLifecycleAndDemo() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        let apply = block(startingAt: "private func applyRecovery(_ actions: [RecoveryAction]) {", in: appModel)
        for token in [
            "recoveryRetryTask?.cancel()",
            "guard let self, !Task.isCancelled else { return }",
            "await self.connect(resettingRecovery: false)",
            "if isDemoServer",
            "reconcileDemoRuntime()",
            "restartEvents()",
            "await self.resyncAll()",
            "BackgroundPermissionCheck.schedule()",
            "connectionFailure = nil",
            "recovery.health == .connected, activeServerID != nil",
            "connection = .connected",
            "MessageError(",
            "\"No autorizado. Revisa la contraseña en Ajustes.\"",
            "\"Not authorised. Check the password in Settings.\"",
            "ErrorText.localized(error)",
            "if case .reconnecting(let attempt) = recovery.health",
            "connection = .reconnecting(attempt)",
            "beginBackgroundGrace()",
            "finishBackgroundGrace()"
        ] {
            XCTAssertTrue(apply.contains(token), "Falta \(token) en applyRecovery")
        }
        XCTAssertFalse(apply.contains("setLastError"))
        XCTAssertFalse(apply.contains("Keychain.delete"))
        XCTAssertFalse(apply.contains("clearSessionCookies"))
        if let demoRange = apply.range(of: "reconcileDemoRuntime()"),
           let restartRange = apply.range(of: "restartEvents()") {
            XCTAssertLessThan(demoRange.lowerBound, restartRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar reconcileDemoRuntime antes de restartEvents")
        }
        XCTAssertTrue(apply.contains("connection = .failed(ErrorText.localized(error))"))
        let retrySlice = slice(from: "case .retry(let delay):", to: "case .restartEventStream:", in: apply)
        XCTAssertTrue(retrySlice.contains("self.recoveryRetryTask = nil"))
        let restartSlice = slice(from: "case .restartEventStream:", to: "case .reconnectServer:", in: apply)
        XCTAssertTrue(restartSlice.contains("recoveryRetryTask?.cancel()"))
        XCTAssertTrue(restartSlice.contains("recoveryRetryTask = nil"))
        let reconnectSlice = slice(from: "case .reconnectServer:", to: "case .resyncAll:", in: apply)
        XCTAssertTrue(reconnectSlice.contains("recoveryRetryTask?.cancel()"))
        XCTAssertTrue(reconnectSlice.contains("recoveryRetryTask = nil"))

        let begin = block(startingAt: "private func beginBackgroundGrace() {", in: appModel)
        for token in [
            "UIApplication.shared.beginBackgroundTask(",
            "withName: \"opencode.connection.grace\"",
            "MainActor.assumeIsolated",
            "finishBackgroundGrace()",
            "ConnectionRecovery.backgroundGrace",
            "self.recovery.backgroundGraceExpired(at: Date())"
        ] {
            XCTAssertTrue(begin.contains(token), "Falta \(token) en beginBackgroundGrace")
        }
        let finish = block(startingAt: "private func finishBackgroundGrace() {", in: appModel)
        for token in [
            "backgroundGraceTask?.cancel()",
            "guard backgroundTask != .invalid else { return }",
            "UIApplication.shared.endBackgroundTask(backgroundTask)",
            "backgroundTask = .invalid"
        ] {
            XCTAssertTrue(finish.contains(token), "Falta \(token) en finishBackgroundGrace")
        }

        let scene = block(startingAt: "func handleScenePhase(_ phase: ScenePhase) {", in: appModel)
        XCTAssertTrue(scene.contains("recovery.setPhase(.active, at: Date())"))
        XCTAssertTrue(scene.contains("recovery.setPhase(.inactive, at: Date())"))
        XCTAssertTrue(scene.contains("recovery.setPhase(.background, at: Date())"))
        let active = slice(from: "case .active:", to: "case .inactive:", in: scene)
        let inactive = slice(from: "case .inactive:", to: "case .background:", in: scene)
        let background = slice(from: "case .background:", to: "@unknown default:", in: scene)
        for token in [
            "refreshChatPermissions()",
            "applyRecovery(recovery.setPhase(.active, at: Date()))",
            "scheduleRefresh(sessionID: sessionID)",
            "loadCatalog(force: true)",
            "scheduleCatalogRefresh()",
            "resumeTerminals()",
            "refreshLocalModels(endpointID: endpoint.id)"
        ] {
            XCTAssertTrue(active.contains(token), "Falta \(token) en scene active")
        }
        for token in ["BackgroundPermissionCheck.schedule", "beginBackgroundTask", "pollServer"] {
            XCTAssertFalse(inactive.contains(token), "inactive no debe contener \(token)")
        }
        XCTAssertTrue(background.contains("applyRecovery(recovery.setPhase(.background, at: Date()))"))
        XCTAssertTrue(background.contains("PermissionNotifier.shared.pollServer()"))

        let resync = block(startingAt: "private func resyncAll() async {", in: appModel)
        for token in [
            "await resyncChats()",
            "await refreshChatPermissions()",
            "await loadCatalog(force: true)",
            "scheduleCatalogRefresh()",
            "if recovery.phase == .active",
            "await refreshLocalModels(endpointID: endpoint.id)",
            "await reconcileDemoRuntime()",
            "resumeTerminals()"
        ] {
            XCTAssertTrue(resync.contains(token), "Falta \(token) en resyncAll")
        }
        let resume = block(startingAt: "private func resumeTerminals() {", in: appModel)
        XCTAssertTrue(resume.contains("terminals.values"))
        XCTAssertTrue(resume.contains("sshSessions.values"))
        XCTAssertEqual(occurrences(of: "resumeAfterForeground()", in: resume), 2)

        let reconcile = block(startingAt: "private func reconcileDemoRuntime() async -> Bool {", in: appModel)
        XCTAssertTrue(appModel.contains("@discardableResult\n    private func reconcileDemoRuntime() async -> Bool {"))
        for token in [
            "ensureDemoServer(reportError: false)",
            "let previousBase = settings.baseURL",
            "base != previousBase",
            "settings.baseURL = base",
            "SettingsStorage.save(settings)",
            "updateActiveBookmark",
            "moveDemoBrowserTabs(from: previousBase, to: base)",
            "installLocalDemo(baseURL: base)",
            "recoveryFailure = failure",
            "recovery.connectionFailed(.offline, at: Date())",
            "return true"
        ] {
            XCTAssertTrue(reconcile.contains(token), "Falta \(token) en reconcileDemoRuntime")
        }
        XCTAssertFalse(reconcile.contains("setLastError"))
        XCTAssertFalse(reconcile.contains("Keychain.delete"))
        XCTAssertFalse(reconcile.contains("clearSessionCookies"))
        let ensure = block(startingAt: "private func ensureDemoServer(reportError: Bool = true) async -> URL? {", in: appModel)
        XCTAssertTrue(ensure.contains("guard reportError else { return nil }"))
        XCTAssertTrue(ensure.contains("setLastError"))

        let tearDown = block(startingAt: "private func tearDownRuntime() {", in: appModel)
        for token in [
            "recoveryRetryTask?.cancel()",
            "recoveryRetryTask = nil",
            "finishBackgroundGrace()",
            "recovery = ConnectionRecovery()",
            "recoveryFailure = nil"
        ] {
            XCTAssertTrue(tearDown.contains(token), "Falta \(token) en tearDownRuntime")
        }
        let switchServer = block(startingAt: "func switchServer(to id: UUID) async {", in: appModel)
        XCTAssertTrue(switchServer.contains("tearDownRuntime()"))
    }

    func testAppModelStreamStateAndViews() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        let events = block(startingAt: "private func startEvents(_ client: OpenCodeClient) {", in: appModel)
        for token in [
            "self.applyRecovery(self.recovery.streamConnected(at: Date()))",
            "self.recovery.streamFailed(",
            "ConnectionErrorClassifier.kind(of: error)",
            "self.recovery.streamFailed(.offline, at: Date())"
        ] {
            XCTAssertTrue(events.contains(token), "Falta \(token) en onState")
        }
        XCTAssertFalse(events.contains("setLastError"))
        XCTAssertFalse(events.contains("resyncChats()"))

        let root = source("QuackCode/Views/RootView.swift")
        let symbol = block(startingAt: "private var connectionSymbol: String {", in: root)
        XCTAssertTrue(symbol.contains(".reconnecting"))
        XCTAssertTrue(symbol.contains("\"arrow.triangle.2.circlepath\""))
        let statusIssue = block(startingAt: "private var statusIssue: String? {", in: root)
        XCTAssertFalse(statusIssue.contains("reconnecting"))
        XCTAssertTrue(statusIssue.contains("case .failed(let message) = model.connection"))

        let settings = source("QuackCode/Views/SettingsView.swift")
        XCTAssertTrue(settings.contains("model.connection.summary"))
        XCTAssertTrue(settings.contains("model.connection.tint"))
        XCTAssertFalse(settings.contains("switch model.connection"))
        let serversSheet = source("QuackCode/Views/ServersSheet.swift")
        XCTAssertTrue(serversSheet.contains("model.connection.tint"))
        XCTAssertFalse(serversSheet.contains("switch model.connection"))
        let serverPane = source("QuackCode/Views/ServerPane.swift")
        XCTAssertTrue(serverPane.contains("model.connection.summary"))
        XCTAssertTrue(serverPane.contains("model.connection.tint"))
        XCTAssertFalse(serverPane.contains("switch model.connection"))
    }

    func testEventStreamChatSessionTerminalDemoAndBackgroundSources() {
        let eventStream = source("QuackCode/Networking/EventStream.swift")
        for token in [
            "static let session: URLSession",
            "URLSessionConfiguration.default",
            "waitsForConnectivity = true",
            "httpCookieStorage = .shared",
            "httpShouldSetCookies = true",
            "Self.session.bytes(for: current)",
            "OpenCodeClientError.http(code, \"\")",
            "EventStreamBackoff.nextAttempt",
            "EventStreamBackoff.delay"
        ] {
            XCTAssertTrue(eventStream.contains(token), "Falta \(token) en EventStream")
        }
        XCTAssertFalse(eventStream.contains("URLSession.shared"))
        XCTAssertFalse(eventStream.contains("MessageError"))

        let chat = source("QuackCode/Chat/ChatSessionModel.swift")
        let refresh = block(startingAt: "func refresh(client: OpenCodeClient) async {", in: chat)
        for token in [
            "ConnectionErrorClassifier.kind(of: error)",
            "ConnectionErrorClassifier.failureClass(of: kind, phase: .active, suppressing: false)",
            "if klass == .unauthorized || klass == .terminal {",
            "lastFailure = error",
            "lastError = message"
        ] {
            XCTAssertTrue(refresh.contains(token), "Falta \(token) en ChatSessionModel.refresh")
        }
        XCTAssertEqual(occurrences(of: "lastFailure = error", in: refresh), 1)

        let terminal = source("QuackCode/Terminal/TerminalSession.swift")
        let resume = block(startingAt: "func resumeAfterForeground() {", in: terminal)
        for token in [
            "guard !isClosed else { return }",
            "guard case .disconnected = status else { return }",
            "if sshProfile != nil {",
            "reconnectSSH()",
            "guard let client else { return }",
            "reconnectAttempt = 0",
            "clearLastError()",
            "connect(client: client)"
        ] {
            XCTAssertTrue(resume.contains(token), "Falta \(token) en resumeAfterForeground")
        }
        if let sshRange = resume.range(of: "reconnectSSH()"),
           let ptyRange = resume.range(of: "reconnectAttempt = 0") {
            XCTAssertLessThan(sshRange.lowerBound, ptyRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar el orden SSH/PTY de resumeAfterForeground")
        }

        let demo = source("QuackCode/Networking/DemoServer.swift")
        XCTAssertTrue(demo.contains("private var ready = false"))
        XCTAssertTrue(demo.contains("private var pendingStarts: [CheckedContinuation<URL, Error>] = []"))
        let start = block(startingAt: "func start() async throws -> URL {", in: demo)
        for token in [
            "if let url = self.baseURL, self.listener != nil, self.ready",
            "if self.listener != nil {",
            "self.pendingStarts.append(continuation)",
            "self.pendingStarts = [continuation]",
            "guard self.listener === listener else { return }",
            "self.ready = true",
            "waiter.resume(returning: url)",
            "case .failed(let error):",
            "case .cancelled:",
            "waiter.resume(throwing: error)",
            "waiter.resume(throwing: DemoServerError.stopped)"
        ] {
            XCTAssertTrue(start.contains(token), "Falta \(token) en DemoServer.start")
        }
        let stop = block(startingAt: "private func stopLocked() {", in: demo)
        XCTAssertTrue(stop.contains("ready = false"))
        XCTAssertTrue(stop.contains("baseURL = nil"))
        XCTAssertTrue(stop.contains("pendingStarts"))
        XCTAssertTrue(stop.contains("waiter.resume(throwing: DemoServerError.stopped)"))

        let backgroundCheck = source("QuackCode/Support/BackgroundPermissionCheck.swift")
        let register = block(startingAt: "static func register() {", in: backgroundCheck)
        XCTAssertTrue(register.contains("BackgroundConnectionProbe.run()"))
        XCTAssertTrue(register.contains("PermissionNotifier.shared.pollServer()"))
        XCTAssertTrue(register.contains("Task.isCancelled"))
        XCTAssertTrue(register.contains("CompletionOnce()"))
        XCTAssertTrue(register.contains("refresh.expirationHandler"))
        XCTAssertTrue(register.contains("work.cancel()"))
        if let probeRange = register.range(of: "BackgroundConnectionProbe.run()"),
           let pollRange = register.range(of: "PermissionNotifier.shared.pollServer()") {
            XCTAssertLessThan(probeRange.lowerBound, pollRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar probe antes de pollServer")
        }

        let probe = source("QuackCode/Support/BackgroundConnectionProbe.swift")
        for token in [
            "extension Notification.Name",
            "static let backgroundServerReachable = Notification.Name(\"opencode.backgroundServerReachable\")",
            "enum BackgroundConnectionProbe",
            "static func run() async",
            "ServerBookmarksStorage.load()",
            "ServerBookmarksStorage.loadActiveID()",
            "bookmark.isDemo",
            "Keychain.load(account: bookmark.keychainAccount)",
            "OpenCodeClient(",
            "try await client.serverInfo()",
            "Task.isCancelled",
            "NotificationCenter.default.post(",
            "name: .backgroundServerReachable",
            "object: activeID.uuidString"
        ] {
            XCTAssertTrue(probe.contains(token), "Falta \(token) en BackgroundConnectionProbe")
        }
        for forbidden in [
            "print(", "NSLog(", "os_log(", "debugPrint(", "UserDefaults",
            "@AppStorage", "Keychain.save", "Keychain.delete", "clearSessionCookies",
            "setLastError"
        ] {
            XCTAssertFalse(probe.contains(forbidden), "Token prohibido en BackgroundConnectionProbe: \(forbidden)")
        }

        let reachability = source("QuackCode/Support/NetworkReachability.swift")
        for token in [
            "import Network",
            "@MainActor",
            "final class NetworkReachability",
            "NWPathMonitor()",
            "init(onReachable: @escaping @MainActor () -> Void)",
            "pathUpdateHandler",
            "path.status == .satisfied",
            "Task { @MainActor [weak self] in",
            "lastSatisfied",
            "guard wasSatisfied == false, satisfied else { return }",
            "self.onReachable()",
            "monitor.start(queue: .main)",
            "monitor.cancel()",
            "lastSatisfied = nil"
        ] {
            XCTAssertTrue(reachability.contains(token), "Falta \(token) en NetworkReachability")
        }
        for forbidden in ["print(", "NSLog(", "os_log(", "debugPrint(", "UserDefaults", "@AppStorage"] {
            XCTAssertFalse(reachability.contains(forbidden), "Token prohibido en NetworkReachability: \(forbidden)")
        }
    }

    func testSelfCheckDocsReadmeEvaluationAndCounts() {
        let selfCheck = source("QuackCode/Support/SelfCheck.swift")
        let check = block(
            startingAt: "check(L(\"Conexión: fondo y reconexión silenciosa\", \"Connection: background and silent reconnect\"))",
            in: selfCheck
        )
        for token in [
            "ConnectionErrorClassifier.kind(of:",
            "failureClass(of:",
            "setPhase(.background",
            "connectionFailed(.offline",
            "streamConnected(",
            "networkRegained(",
            "backgroundProbeSucceeded(",
            "reveal == [.showReconnect(.unreachable), .retry(after: 10)]",
            "foreground == [.endBackgroundGrace, .clearUserFacingError, .restartEventStream]"
        ] {
            XCTAssertTrue(check.contains(token), "Falta \(token) en SelfCheck de conexión")
        }
        XCTAssertFalse(check.contains("ConnectionRecovery()."), "SelfCheck no debe mutar un ConnectionRecovery temporal")
        XCTAssertTrue(check.contains("var probeState = ConnectionRecovery()"))
        XCTAssertTrue(check.contains("probeState.backgroundProbeSucceeded(at: t)"))
        for file in [
            "QuackCode/Support/SelfCheck.swift",
            "QuackCode/Store/AppModel.swift",
            "QuackCode/Support/BackgroundConnectionProbe.swift",
            "QuackCode/Support/NetworkReachability.swift"
        ] {
            let text = source(file)
            XCTAssertFalse(text.contains("ConnectionRecovery()."), "\(file) no debe mutar un ConnectionRecovery temporal")
        }
        let sessionBack = "check(L(\"Sesión: volver al agente principal\", \"Session: back to main agent\"))"
        if let backRange = selfCheck.range(of: sessionBack),
           let connectionRange = selfCheck.range(of: "check(L(\"Conexión: fondo y reconexión silenciosa\"") {
            XCTAssertLessThan(backRange.lowerBound, connectionRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar la posición del SelfCheck de conexión")
        }

        let tests = source("Tests/QuackCodeCoreTests/SelfCheckTests.swift")
        let classBlock = block(startingAt: "final class SelfCheckTests: XCTestCase {", in: tests)
        XCTAssertTrue(classBlock.contains("func testConnectionChecksArePresentAndPasses() {"))
        let connectionMethod = block(
            startingAt: "func testConnectionChecksArePresentAndPasses() {",
            in: tests
        )
        for name in [
            "Conexión: fondo y reconexión silenciosa",
            "Connection: background and silent reconnect"
        ] {
            XCTAssertTrue(connectionMethod.contains(name), "Falta \(name)")
        }
        XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: connectionMethod), 2)
        for (marker, expected) in [
            ("func testLocalModelChecksArePresentAndPasses() {", 6),
            ("func testLocalChatChecksArePresentAndPasses() {", 8),
            ("func testHarnessBoardCheckIsPresentAndPasses() {", 2),
            ("func testHandoffChecksArePresentAndPasses() {", 6),
            ("func testRelayChecksArePresentAndPasses() {", 4),
            ("func testSessionChatChecksArePresentAndPasses() {", 6)
        ] {
            let method = block(startingAt: marker, in: tests)
            XCTAssertEqual(occurrences(of: "?.passed,\n                true", in: method), expected, marker)
        }
        let endifRange = try! XCTUnwrap(tests.range(of: "#endif"))
        let classRange = try! XCTUnwrap(tests.range(of: classBlock))
        XCTAssertLessThan(classRange.upperBound, endifRange.lowerBound)

        let readme = source("README.md")
        let performance = slice(from: "## Performance and stability", to: "## Privacy and App Store review", in: readme)
        for token in [
            "background", "foreground", "ConnectionRecovery", "8 s", "3 attempts",
            "20 s", "25 s", "opencode.connection.grace", "waitsForConnectivity",
            "HTTPCookieStorage.shared", "Reconectando…", "Reconnecting…",
            "demo", "loopback", "terminal", "SSH"
        ] {
            XCTAssertTrue(performance.contains(token), "Falta \(token) en README Performance")
        }
        let knownStart = try! XCTUnwrap(readme.range(of: "## Known limitations"))
        let known = String(readme[knownStart.lowerBound...])
        for token in [
            "No autorizado. Revisa la contraseña en Ajustes.",
            "Not authorised. Check the password in Settings.",
            "BGAppRefresh", "5 min", "not guaranteed", "continuous background",
            "APNs", "silent push", "in-flight",
            "last.compaction == nil", "chat.lastError == nil", "chat.turnToken"
        ] {
            XCTAssertTrue(known.contains(token), "Falta \(token) en README Known limitations")
        }
        XCTAssertTrue(readme.contains("- Type in the bottom composer: the arrow sends the message and Return adds a new line."))

        let evaluation = source("Docs/multi-harness-evaluation.md")
        XCTAssertTrue(evaluation.contains("no S7"))
        let unverifiedRange = try! XCTUnwrap(evaluation.range(of: "### What cannot be verified here"))
        let sprint8Range = try! XCTUnwrap(evaluation.range(of: "### Sprint 8"))
        let historyRange = try! XCTUnwrap(evaluation.range(of: "### Sprint history"))
        XCTAssertLessThan(unverifiedRange.lowerBound, sprint8Range.lowerBound)
        XCTAssertLessThan(sprint8Range.lowerBound, historyRange.lowerBound)
        let sprint8 = slice(from: "### Sprint 8", to: "### Sprint history", in: evaluation)
        for token in [
            "Sprint 8", "F9", "ConnectionRecoveryClassifierTests",
            "ConnectionRecoveryPhaseTests", "ConnectionRecoveryFailureTests",
            "ConnectionRecoverySourceTests", "ConnectionRecovery",
            "ConnectionErrorClassifier", "ConnectionState", "reconnecting",
            "AppModel", "applyRecovery", "resyncAll", "reconcileDemoRuntime",
            "resumeTerminals", "BackgroundConnectionProbe", "NetworkReachability",
            "EventStream", "waitsForConnectivity", "HTTPCookieStorage.shared",
            "DemoServer", "BackgroundPermissionCheck", "TerminalSession",
            "resumeAfterForeground", "ChatSessionModel", "SelfCheck", "109",
            "100", "525", "558", "S8-E1", "S8-E2", "S8-E3", "S8-E4",
            "real iOS suspension/resume",
            "beginBackgroundTask duration", "BGAppRefresh timing",
            "real device foreground/background transitions",
            "demo listener restart after real suspension",
            "SwiftUI compile/runtime", "SelfCheckTests"
        ] {
            XCTAssertTrue(sprint8.contains(token), "Falta \(token) en evaluación Sprint 8")
        }
        let s7 = slice(from: "### Sprint 7", to: "### What cannot be verified here", in: evaluation)
        XCTAssertTrue(s7.contains("No S8/S9 completion claims"))
        XCTAssertFalse(s7.contains("Sprint 8"))
        XCTAssertFalse(s7.contains("Sprint 9"))
    }

    func testAutomaticReconnectCancelsArmedRetry() {
        let appModel = source("QuackCode/Store/AppModel.swift")
        let apply = block(startingAt: "private func applyRecovery(_ actions: [RecoveryAction]) {", in: appModel)

        let retry = slice(from: "case .retry(let delay):", to: "case .restartEventStream:", in: apply)
        XCTAssertTrue(retry.contains("self.recoveryRetryTask = nil"))
        XCTAssertTrue(retry.contains("await self.connect(resettingRecovery: false)"))

        let restart = slice(from: "case .restartEventStream:", to: "case .reconnectServer:", in: apply)
        XCTAssertTrue(restart.contains("recoveryRetryTask?.cancel()"))
        XCTAssertTrue(restart.contains("recoveryRetryTask = nil"))
        XCTAssertTrue(restart.contains("reconcileDemoRuntime()"))
        XCTAssertTrue(restart.contains("restartEvents()"))
        if let cancelRange = restart.range(of: "recoveryRetryTask?.cancel()"),
           let restartRange = restart.range(of: "restartEvents()"),
           let reconnectRange = restart.range(of: "connect(resettingRecovery: false)") {
            XCTAssertLessThan(cancelRange.lowerBound, restartRange.lowerBound)
            XCTAssertLessThan(cancelRange.lowerBound, reconnectRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar la cancelación del retry en restartEventStream")
        }

        let reconnect = slice(from: "case .reconnectServer:", to: "case .resyncAll:", in: apply)
        XCTAssertTrue(reconnect.contains("recoveryRetryTask?.cancel()"))
        XCTAssertTrue(reconnect.contains("recoveryRetryTask = nil"))
        if let cancelRange = reconnect.range(of: "recoveryRetryTask?.cancel()"),
           let connectRange = reconnect.range(of: "connect(resettingRecovery: false)") {
            XCTAssertLessThan(cancelRange.lowerBound, connectRange.lowerBound)
        } else {
            XCTFail("No se pudo comprobar la cancelación del retry en reconnectServer")
        }
    }

    func testDemoServerCoalescesConcurrentStartsAndCleansPostReadyState() {
        let demo = source("QuackCode/Networking/DemoServer.swift")
        let start = block(startingAt: "func start() async throws -> URL {", in: demo)

        XCTAssertFalse(start.contains("var resumed"))
        XCTAssertFalse(start.contains("guard !resumed"))
        XCTAssertFalse(start.contains("self.listener?.cancel()"))
        XCTAssertTrue(start.contains("if self.listener != nil {"))
        XCTAssertTrue(start.contains("self.pendingStarts.append(continuation)"))
        XCTAssertTrue(start.contains("self.pendingStarts = [continuation]"))

        let ready = slice(from: "case .ready:", to: "case .failed(let error):", in: start)
        for token in [
            "guard self.listener === listener else { return }",
            "self.ready = true",
            "self.baseURL = url",
            "let waiters = self.pendingStarts",
            "self.pendingStarts.removeAll()",
            "waiter.resume(returning: url)"
        ] {
            XCTAssertTrue(ready.contains(token), "Falta \(token) en DemoServer ready")
        }

        let failed = slice(from: "case .failed(let error):", to: "case .cancelled:", in: start)
        for token in [
            "guard self.listener === listener else { return }",
            "self.listener = nil",
            "self.baseURL = nil",
            "self.ready = false",
            "let waiters = self.pendingStarts",
            "self.pendingStarts.removeAll()",
            "waiter.resume(throwing: error)"
        ] {
            XCTAssertTrue(failed.contains(token), "Falta \(token) en DemoServer failed")
        }
        XCTAssertFalse(failed.contains("resumed"))

        let cancelled = slice(from: "case .cancelled:", to: "default:", in: start)
        for token in [
            "guard self.listener === listener else { return }",
            "self.listener = nil",
            "self.baseURL = nil",
            "self.ready = false",
            "let waiters = self.pendingStarts",
            "self.pendingStarts.removeAll()",
            "waiter.resume(throwing: DemoServerError.stopped)"
        ] {
            XCTAssertTrue(cancelled.contains(token), "Falta \(token) en DemoServer cancelled")
        }
        XCTAssertFalse(cancelled.contains("resumed"))

        let stop = block(startingAt: "private func stopLocked() {", in: demo)
        XCTAssertTrue(stop.contains("ready = false"))
        XCTAssertTrue(stop.contains("baseURL = nil"))
        XCTAssertTrue(stop.contains("listener?.cancel()"))
        XCTAssertTrue(stop.contains("let waiters = pendingStarts"))
        XCTAssertTrue(stop.contains("waiter.resume(throwing: DemoServerError.stopped)"))
    }
}
