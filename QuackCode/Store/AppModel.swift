import Foundation
import SwiftUI
import UIKit

enum ConnectionState: Equatable {
    case unknown
    case connecting
    case reconnecting(Int)
    case connected
    case failed(String)

    var summary: String {
        switch self {
        case .unknown:
            return L("Sin conectar", "Not connected")
        case .connecting:
            return L("Conectando…", "Connecting…")
        case .reconnecting:
            return L("Reconectando…", "Reconnecting…")
        case .connected:
            return L("Conectado", "Connected")
        case .failed(let message):
            return message
        }
    }

    var tint: Color {
        switch self {
        case .connected:
            return .green
        case .connecting, .reconnecting:
            return .orange
        case .failed:
            return .red
        case .unknown:
            return .secondary
        }
    }
}

enum TabIndicator {
    case running
    case idle
    case permission
    case live
    case offline
    case exited
    case none

    var color: Color {
        switch self {
        case .running:
            return .orange
        case .idle:
            return .green
        case .permission:
            return .purple
        case .live:
            return .green
        case .offline:
            return .orange
        case .exited:
            return .secondary
        case .none:
            return .clear
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: ConnectionSettings
    @Published var password: String

    @Published var tabs: [TabItem] = []
    @Published var activeTabID: UUID?
    @Published var splitTabID: UUID?

    @Published var chats: [String: ChatSessionModel] = [:]
    @Published var terminals: [String: TerminalSession] = [:]
    /// Direct SSH terminals, apart from the server's PTYs: they connect from
    /// the phone even when the OpenCode server is not in the middle.
    @Published var sshSessions: [UUID: TerminalSession] = [:]
    /// SSH servers saved on the device, next to the OpenCode ones. Their
    /// passwords live in the Keychain.
    @Published var sshServers: [SSHProfile] = []

    /// Local model endpoints saved on the device. Their API keys live in the
    /// Keychain under `local-<uuid>`; catalogues and errors are runtime state.
    @Published var localEndpoints: [LocalEndpoint] = []
    @Published var localCatalogs: [UUID: LocalProbeOutcome] = [:]
    @Published var localEndpointErrors: [UUID: LocalEndpointError] = [:]
    @Published var localChats: [UUID: LocalChatSessionModel] = [:]
    @Published var localConversations: [LocalConversation] = []
    @Published var localRuns: [LocalRunRecord] = []
    @Published var handoffRequest: HandoffRequest?
    @Published var handoffs: [HandoffRecord] = []
    @Published var relayRules: [RelayRule] = []
    /// Saved Git hosts (GitHub/GitLab). Their tokens live in the Keychain under
    /// `git-<uuid>`; check errors are runtime state.
    @Published var gitHosts: [GitHost] = []
    @Published var activeGitHostID: UUID?
    @Published var gitHostErrors: [UUID: GitError] = [:]
    /// Host requested when opening the Git CLI console (nil = active/first host).
    @Published var gitConsoleHostID: UUID?
    /// In-memory demo transports keyed by demo host id; never persisted.
    var gitDemoTransports: [UUID: GitDemoTransport] = [:]
    /// Saved CLI-harness SSH connections. Their passwords live in the Keychain
    /// under `harness-<uuid>`; check results/errors are runtime state.
    @Published var harnessConnections: [HarnessConnection] = []
    @Published var harnessCheckResults: [UUID: HarnessCheckResult] = [:]
    @Published var harnessErrors: [UUID: HarnessRunError] = [:]
    @Published var harnessConversations: [HarnessConversation] = []
    @Published var harnessChats: [UUID: HarnessChatSessionModel] = [:]
    @Published var harnessConfigItems: [UUID: [HarnessConfigItem]] = [:]
    @Published var harnessNativeSessions: [UUID: [HarnessSessionSummary]] = [:]
    @Published var harnessDetailErrors: [UUID: HarnessRunError] = [:]
    var lastLocalSelection: LocalSelection?
    @Published var browsers: [UUID: BrowserModel] = [:]
    @Published var files: [UUID: FileDocument] = [:]

    @Published var connection: ConnectionState = .unknown
    @Published var eventsConnected = false
    @Published var lastError: String?
    @Published var serverVersion: String?
    @Published var isBootstrapped = false
    @Published var servers: [ServerBookmark] = []
    @Published var activeServerID: UUID?

    /// Active server's catalogue: models, agents and slash commands. It is the
    /// same for every tab and is reloaded on connect.
    @Published var models: [ModelInfo] = []
    @Published var agents: [AgentInfo] = []
    @Published var commands: [SlashCommand] = []
    @Published var isCatalogLoading = false
    /// When the catalogue was last read. Opening a chat reads it again only
    /// after a while, so the menus pick up an agent installed meanwhile
    /// without asking the server for every tab.
    private var lastCatalogLoad: Date?
    /// Second reading scheduled after connecting: an OpenCode server loads the
    /// project's agents (and its plugins) for a folder the first time it is
    /// asked for it, so the first answer can carry only the built-ins.
    private var catalogRefreshTask: Task<Void, Never>?

    /// Visible section of the app. It lives here so opening a file from Files
    /// leads straight to the code tab.
    @Published var activeSection: RootSection = .work

    /// Language chosen in Settings. Changing it restarts the views.
    @Published var language: AppLanguage = AppLanguage.stored()

    /// Colour style chosen in Settings: the OpenCode look or the QuackCode one.
    @Published var colorStyle: ColorStyleChoice = ColorStyleChoice.stored()

    /// Whether the agent's permissions are announced with notifications, so
    /// they can be answered with the app closed or in the background. On
    /// unless turned off in Settings.
    @Published var notifiesPermissions: Bool = PermissionAlerts.isEnabled()

    /// Whether the end of a turn is announced with a notification when the app
    /// is not showing that chat. On unless turned off in Settings.
    @Published var notifiesTurns: Bool = TurnNotifier.isEnabled()

    /// Último agente elegido por el usuario: al abrir una sesión nueva (o una
    /// que el servidor no ha configurado) se aplica de nuevo, para que no
    /// haya que elegirlo cada vez.
    var lastAgentID: String? {
        get { UserDefaults.standard.string(forKey: Self.lastAgentIDKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.lastAgentIDKey) }
    }

    /// Último modelo y esfuerzo (variante) elegidos por el usuario.
    var lastModel: ModelRef? {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.lastModelKey),
                  let value = try? JSONDecoder().decode(ModelRef.self, from: data)
            else { return nil }
            return value
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.lastModelKey) }
    }

    private static let lastAgentIDKey = "opencode.lastAgent.v1"
    private static let lastModelKey = "opencode.lastModel.v1"

    private var eventStream: EventStream?
    /// Server that runs inside the app to try every feature with no computer.
    private var demoServer: DemoServer?
    private var demoBaseURL: URL?
    private var refreshTasks: [String: Task<Void, Never>] = [:]
    /// Child sessions (subagents) by their parent session.
    private var subagents = SubagentTracker()
    /// Non-fork subagent links, rebuilt from the current tracker roster so
    /// removed and forked entries drop their back button.
    @Published private(set) var subagentParentLinks = SubagentParentLink()
    /// Chats whose subagent tree was already synced in this runtime: opening
    /// another tab does not repeat the BFS; reconnecting does sync them again.
    private var subagentSyncs: Set<String> = []
    private var hasLoadedWorkspace = false
    private var didLoadDeferredStores = false
    private var didLoadLocalConversations = false
    private var deferredStoresTask: Task<DeferredStores, Never>?
    private var isConnecting = false
    private var serverDirectoryCache: String?
    /// The failure behind the connection banner, kept so its text follows a
    /// change of language.
    private var connectionFailure: Error?
    private var recovery = ConnectionRecovery()
    private var recoveryRetryTask: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var backgroundGraceTask: Task<Void, Never>?
    /// Keeps the app running while a local or harness turn is in flight after
    /// the user leaves it, so the answer can still arrive and be announced.
    private var turnBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var isAppForeground = true
    private var recoveryFailure: Error?
    private var networkReachability: NetworkReachability?
    /// How to say `lastError` again: the failure or the message behind it,
    /// kept so its text follows a change of language too.
    private var lastErrorSource: (() -> String)?
    private var knownDirectories: [String: Bool] = [:]

    /// Stores that are not needed to draw the first screen. Reading them off
    /// the main thread keeps launch responsive while the saved tabs and the
    /// active chat are already on screen.
    private struct DeferredStores: @unchecked Sendable {
        let sshServers: [SSHProfile]
        let localConversations: [LocalConversation]
        let localRuns: [LocalRunRecord]
        let gitHosts: [GitHost]
        let activeGitHostID: UUID?
        let lastLocalSelection: LocalSelection?
    }

    /// OpenCode 2.2 brings persistent terminals, which live inside a server
    /// session. `POST /api/pty` (the classic PTY) answers 500 in that
    /// version, so what `capabilities` announces is used.
    private(set) var supportsPersistentPTY = false

    /// Server session that hosts the app's persistent terminals.
    private var terminalHostSessionID: String?

    init() {
        var bookmarks = ServerBookmarksStorage.load()
        var activeID = ServerBookmarksStorage.loadActiveID()

        AppLanguage.current = AppLanguage.stored()

        // Earlier versions stored a single server: it becomes the first
        // bookmark, keeping its password and its tabs.
        if !ServerBookmarksStorage.hasStored(), let legacy = SettingsStorage.load() {
            let bookmark = ServerBookmark(
                baseURL: legacy.baseURL,
                username: legacy.username,
                defaultDirectory: legacy.defaultDirectory
            )
            Keychain.save(Keychain.load(), account: bookmark.keychainAccount)
            if let state = WorkspaceStorage.load() {
                WorkspaceStorage.save(state, for: bookmark.id)
            }
            bookmarks = [bookmark]
            activeID = bookmark.id
            ServerBookmarksStorage.save(bookmarks)
            ServerBookmarksStorage.saveActiveID(activeID)
        }

        if !bookmarks.contains(where: { $0.id == activeID }) {
            activeID = bookmarks.first?.id
        }
        let active = bookmarks.first { $0.id == activeID }

        self.servers = bookmarks
        self.activeServerID = activeID
        self.settings = active?.connectionSettings ?? ConnectionSettings()
        self.password = active.map { Keychain.load(account: $0.keychainAccount) } ?? ""

        PermissionNotifier.shared.configure(serverName: active?.displayName)
        self.localEndpoints = LocalEndpointStore.load()
        self.handoffs = HandoffLog.load()
        self.relayRules = RelayStore.load()
        self.harnessConnections = HarnessConnectionStore.load()
        self.harnessConversations = HarnessConversationStore.load()
        Task { [weak self] in
            guard let self else { return }
            await self.loadDeferredStores()
            for endpoint in self.localEndpoints {
                await self.refreshLocalModels(endpointID: endpoint.id)
            }
        }

        // Una notificación de un turno terminado que se pulsa abre su chat.
        NotificationCenter.default.addObserver(
            forName: .turnNotificationOpened,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let target = note.object as? CompletionNotificationTarget else { return }
            switch target {
            case .openCode(let sessionID):
                Task { await self?.openSession(sessionID) }
            case .localModel(let conversationID):
                Task { @MainActor in
                    guard let self,
                          let conversation = self.localConversations.first(where: { $0.id == conversationID })
                            ?? self.localChats[conversationID]?.conversation
                    else { return }
                    self.openLocalChat(conversationID: conversationID, endpointID: conversation.endpointID)
                }
            case .harness(let conversationID, _):
                Task { @MainActor in
                    self?.openHarnessConversation(conversationID: conversationID)
                }
            }
        }

        // El servidor de fondo ha respondido: si es el activo, se resincroniza
        // en silencio sin mostrar ningún error.
        NotificationCenter.default.addObserver(
            forName: .backgroundServerReachable,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.object as? String,
                  let serverID = UUID(uuidString: raw)
            else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self, self.activeServerID == serverID else { return }
                self.applyRecovery(self.recovery.backgroundProbeSucceeded(at: Date()))
            }
        }

        networkReachability = NetworkReachability { [weak self] in
            guard let self else { return }
            self.applyRecovery(self.recovery.networkRegained(at: Date()))
        }
        networkReachability?.start()

        // The saved tabs and the active chat's cached thread are ready for the
        // first frame, instead of flashing the empty state while the server is
        // asked again.
        loadWorkspace()
    }

    /// Reads the stores that are not needed for the first screen off the main
    /// thread. They are applied once and only once; bootstrap and the local
    /// model refresh share the same task.
    private func loadDeferredStores() async {
        if didLoadDeferredStores { return }
        if deferredStoresTask == nil {
            deferredStoresTask = Task.detached(priority: .userInitiated) {
                AppModel.readDeferredStores()
            }
        }
        guard let task = deferredStoresTask else { return }
        let loaded = await task.value
        guard !didLoadDeferredStores else { return }
        didLoadDeferredStores = true

        self.sshServers = loaded.sshServers
        self.localConversations = loaded.localConversations
        self.localRuns = loaded.localRuns
        self.gitHosts = loaded.gitHosts
        self.activeGitHostID = loaded.gitHosts.contains { $0.id == loaded.activeGitHostID }
            ? loaded.activeGitHostID
            : loaded.gitHosts.first?.id
        self.lastLocalSelection = loaded.lastLocalSelection
        didLoadLocalConversations = true
        ensureActiveConversationPanesReady()
    }

    nonisolated private static func readDeferredStores() -> DeferredStores {
        DeferredStores(
            sshServers: SSHProfileStore.load(),
            localConversations: LocalConversationStore.load(),
            localRuns: LocalRunLog.load(),
            gitHosts: GitHostStore.load(),
            activeGitHostID: GitHostStore.loadActiveID(),
            lastLocalSelection: LocalSelectionStore.load()
        )
    }

    private func ensureActiveConversationPanesReady() {
        for item in [activeTab, splitCompanion].compactMap({ $0 }) {
            switch item.tab {
            case .localChat, .harness:
                ensureReady(item)
            default:
                break
            }
        }
    }

    /// Changes the app's language and saves it for the next launch.
    func setLanguage(_ value: AppLanguage) {
        value.save()
        language = value

        // The server's failure is rewritten in the new language. A chat and a
        // terminal keep the error they failed with and do the same.
        if case .failed = connection, let error = connectionFailure {
            connection = .failed(ErrorText.localized(error))
        }
        if let source = lastErrorSource {
            let message = source()
            if message != lastError { lastError = message }
        }
        for chat in chats.values {
            chat.relocalizeError()
        }
        for session in terminals.values {
            session.relocalizeError()
        }
        for session in sshSessions.values {
            session.relocalizeError()
        }
        PermissionNotifier.shared.relocalizeError()
    }

    func setColorStyle(_ value: ColorStyleChoice) {
        colorStyle = value
        value.save()
        OCTheme.style = value
    }

    /// Text in the app's language.
    func t(_ spanish: String, _ english: String) -> String {
        language.isEnglish ? english : spanish
    }

    /// Version ID built from the marketing version and the build number.
    var appVersionID: String {
        AppVersion.current().identifier
    }

    var client: OpenCodeClient? {
        guard activeServerID != nil else { return nil }
        return OpenCodeClient(settings: settings, password: password)
    }

    var activeBookmark: ServerBookmark? {
        servers.first { $0.id == activeServerID }
    }

    /// Whether the active server is the built-in demo: the app runs it on the
    /// device, with example data, so every feature can be tried with no
    /// computer.
    var isDemoServer: Bool {
        activeBookmark?.isDemo == true
    }

    /// What is needed to pair another device with the active server. The demo
    /// lives on this iPhone, so its address is not shared with another one.
    var activePairing: ServerPairing? {
        guard !isDemoServer,
              let bookmark = activeBookmark,
              let base = ServerPairing.normalizedBaseURL(settings.baseURL)
        else {
            return nil
        }

        return ServerPairing(
            baseURL: base,
            username: settings.username,
            password: password,
            directory: settings.defaultDirectory,
            name: bookmark.name
        )
    }

    /// Starting directory for the file tree: the active terminal's or, if
    /// none, the sessions' default folder. The tree itself shows the whole
    /// system from `/`.
    var filesDirectory: String {
        if let item = activeTab, case .terminal(_, let cwd) = item.tab, !cwd.isEmpty {
            return cwd
        }

        let configured = settings.defaultDirectory
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return configured
    }

    /// File tree root, configurable per server in Settings.
    var filesRootDirectory: String {
        settings.normalizedFilesDirectory
    }

    /// Changes only the tree's root, without reconnecting or touching tabs.
    func setFilesRoot(_ path: String) {
        let value = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value != settings.filesDirectory else { return }

        settings.filesDirectory = value
        SettingsStorage.save(settings)
        updateActiveBookmark { $0.filesDirectory = value }
    }

    /// Opens a server file in its own tab, or focuses the one that already
    /// has it open, and leads to the sessions section to see it.
    func openFile(path: String, directory: String) {
        activeSection = .work

        if let existing = tabs.first(where: {
            guard case .file(let existingPath, let existingDirectory) = $0.tab else {
                return false
            }
            return existingPath == path && existingDirectory == directory
        }) {
            selectTab(existing.id)
            return
        }

        let item = TabItem(tab: .file(path: path, directory: directory))
        files[item.id] = FileDocument(path: path, directory: directory)
        addsTab(item)
    }

    var activeTab: TabItem? {
        guard let activeTabID else { return nil }
        return tab(activeTabID)
    }

    var splitCompanion: TabItem? {
        guard let splitTabID else { return nil }
        return tab(splitTabID)
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !hasLoadedWorkspace else { return }
        hasLoadedWorkspace = true

        await loadDeferredStores()
        await connect()
        isBootstrapped = true

        PermissionNotifier.shared.configure(serverName: activeBookmark?.displayName)
        PermissionNotifier.shared.setForeground(true, visibleSessionID: activeTab?.tab.chatSessionID)
        TurnNotifier.shared.setForeground(true, visibleSessionID: visibleNotificationKey(for: activeTab?.tab))
        TurnNotifier.shared.prepare()
        TurnLiveActivity.shared.setForeground(true, visibleSessionID: activeTab?.tab.chatSessionID)
        TurnLiveActivity.shared.dismissFinished()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isAppForeground = true
            finishTurnBackgroundTask()
            let visible = activeTab?.tab.chatSessionID
            PermissionNotifier.shared.setForeground(true, visibleSessionID: visible)
            TurnNotifier.shared.setForeground(
                true,
                visibleSessionID: visibleNotificationKey(for: activeTab?.tab)
            )
            TurnNotifier.shared.prepare()
            TurnLiveActivity.shared.setForeground(true, visibleSessionID: visible)

            // El usuario abre la app: las tarjetas de los turnos que ya han
            // terminado se retiran. No se van solas, pero al abrir la app sí.
            TurnLiveActivity.shared.dismissFinished()

            // A permission may have been answered from a notification while
            // the app was away: the chat cards are brought in line again.
            Task { await refreshChatPermissions() }
            applyRecovery(recovery.setPhase(.active, at: Date()))

            // The poll of the thread is a task that can be suspended with the
            // app: it is started again for the chats that are still running,
            // so a turn does not stay frozen until the next event.
            for (sessionID, chat) in chats
            where chat.status.isRunning || chat.isAwaitingResult {
                scheduleRefresh(sessionID: sessionID)
            }
            // Los agentes, modelos y comandos pueden haberse instalado o
            // cambiado mientras la app estaba fuera: se vuelve a leer el
            // catálogo del servidor para que aparezcan sin reiniciar, con una
            // segunda lectura por si el servidor aún no los había registrado.
            Task { await loadCatalog(force: true) }
            scheduleCatalogRefresh()
            resumeTerminals()
            for endpoint in localEndpoints {
                Task { await refreshLocalModels(endpointID: endpoint.id) }
            }
        case .inactive:
            PermissionNotifier.shared.setForeground(false, visibleSessionID: nil)
            TurnNotifier.shared.setForeground(false, visibleSessionID: nil)
            TurnLiveActivity.shared.setForeground(false, visibleSessionID: nil)
            applyRecovery(recovery.setPhase(.inactive, at: Date()))
        case .background:
            // On the way out, one last look before iOS suspends the app and
            // the background refresh is queued through the recovery actions.
            isAppForeground = false
            PermissionNotifier.shared.setForeground(false, visibleSessionID: nil)
            TurnNotifier.shared.setForeground(false, visibleSessionID: nil)
            TurnLiveActivity.shared.setForeground(false, visibleSessionID: nil)
            applyRecovery(recovery.setPhase(.background, at: Date()))
            Task { await PermissionNotifier.shared.pollServer() }
            refreshTurnBackgroundTask()
        @unknown default:
            break
        }
    }

    func connect(resettingRecovery: Bool = true) async {
        if resettingRecovery {
            recovery.resetBudget()
            recoveryRetryTask?.cancel()
            recoveryRetryTask = nil
        }

        // Connecting twice at once (the start, a return to the foreground and
        // the reconnect button) opened two event streams and two polls for the
        // same server, and the app was reading everything twice.
        guard !isConnecting else { return }

        guard activeServerID != nil else {
            recoveryFailure = nil
            connectionFailure = nil
            connection = .unknown
            return
        }

        isConnecting = true
        defer { isConnecting = false }

        if resettingRecovery {
            connection = .connecting
        }

        if isDemoServer {
            guard let url = await ensureDemoServer(reportError: false) else {
                let failure = MessageError(
                    spanish: "No se pudo iniciar la demo integrada.",
                    english: "Could not start the built-in demo."
                )
                recoveryFailure = failure
                applyRecovery(recovery.connectionFailed(.offline, at: Date()))
                return
            }

            let base = url.absoluteString
            let directory = DemoServer.projectDirectory
            if settings.baseURL != base
                || settings.username != "demo"
                || settings.defaultDirectory != directory
                || settings.filesDirectory != directory {
                let previous = settings.baseURL
                settings.baseURL = base
                settings.username = "demo"
                settings.defaultDirectory = directory
                settings.filesDirectory = directory
                SettingsStorage.save(settings)
                updateActiveBookmark { bookmark in
                    bookmark.baseURL = base
                    bookmark.username = "demo"
                    bookmark.defaultDirectory = directory
                    bookmark.filesDirectory = directory
                    bookmark.isDemo = true
                }
                moveDemoBrowserTabs(from: previous, to: base)
            }

            // The demo needs no password: a leftover from editing the form
            // is cleared, so no unencrypted-password notice is shown for it.
            if !password.isEmpty {
                password = ""
                if let bookmark = activeBookmark {
                    Keychain.delete(account: bookmark.keychainAccount)
                }
            }
        }

        // The demo server has updated its address with a free port (or it
        // starts even if the saved one was cleared): the client is built
        // after that.
        guard let active = client else {
            let failure = MessageError(
                spanish: "La dirección del servidor no es válida. Revísala en Ajustes.",
                english: "The server address is not valid. Check it in Settings."
            )
            recoveryFailure = failure
            applyRecovery(recovery.connectionFailed(.invalidConfiguration, at: Date()))
            return
        }

        do {
            let info = try await active.serverInfo()
            apply(serverInfo: info)
            connectionFailure = nil
            connection = .connected
            clearLastError()
            recoveryFailure = nil
            applyRecovery(recovery.connectionSucceeded(at: Date()))
        } catch {
            // The server may have stopped asking for a password (for example,
            // when started without OPENCODE_SERVER_PASSWORD). If the saved one
            // gives 401, it is retried without it and, if that works, it is
            // forgotten for this server.
            if await retryWithoutPasswordIfUnauthorized(error) {
                return
            }
            recoveryFailure = error
            applyRecovery(recovery.connectionFailed(
                ConnectionErrorClassifier.kind(of: error),
                at: Date()
            ))
            return
        }

        startEvents(active)
        await loadCatalog(force: true)
        await refreshAll()
        scheduleCatalogRefresh()
    }

    /// Applies the actions produced by the pure recovery policy. Retry,
    /// reconnect and resync work is launched in tasks; the UI state is kept
    /// driven by `recovery.health` and only a revealed failure shows `.failed`.
    private func applyRecovery(_ actions: [RecoveryAction]) {
        for action in actions {
            switch action {
            case .stayQuiet:
                break
            case .retry(let delay):
                recoveryRetryTask?.cancel()
                recoveryRetryTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    guard let self, !Task.isCancelled else { return }
                    self.recoveryRetryTask = nil
                    await self.connect(resettingRecovery: false)
                }
            case .restartEventStream:
                recoveryRetryTask?.cancel()
                recoveryRetryTask = nil
                if isDemoServer {
                    Task { [weak self] in
                        guard let self, !Task.isCancelled else { return }
                        let previousBase = self.settings.baseURL
                        let previousDemoURL = self.demoBaseURL
                        let ensured = await self.reconcileDemoRuntime()
                        guard ensured else { return }
                        if self.settings.baseURL != previousBase
                            || self.demoBaseURL != previousDemoURL {
                            await self.connect(resettingRecovery: false)
                        } else {
                            self.restartEvents()
                        }
                    }
                } else {
                    restartEvents()
                }
            case .reconnectServer:
                recoveryRetryTask?.cancel()
                recoveryRetryTask = nil
                Task { [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    await self.connect(resettingRecovery: false)
                }
            case .resyncAll:
                Task { [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    await self.resyncAll()
                }
            case .beginBackgroundGrace:
                beginBackgroundGrace()
            case .endBackgroundGrace:
                finishBackgroundGrace()
            case .scheduleBackgroundRefresh:
                BackgroundPermissionCheck.schedule()
            case .clearUserFacingError:
                connectionFailure = nil
                if recovery.health == .connected, activeServerID != nil {
                    connection = .connected
                }
            case .showReconnect(let reason):
                let error: Error
                if reason == .unauthorized {
                    error = MessageError(
                        spanish: "No autorizado. Revisa la contraseña en Ajustes.",
                        english: "Not authorised. Check the password in Settings."
                    )
                } else {
                    error = recoveryFailure ?? MessageError(
                        spanish: "No se pudo conectar con el servidor.",
                        english: "Could not connect to the server."
                    )
                }
                connectionFailure = error
                connection = .failed(ErrorText.localized(error))
            }
        }

        if case .reconnecting(let attempt) = recovery.health {
            connection = .reconnecting(attempt)
        }
    }

    private func beginBackgroundGrace() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(
            withName: "opencode.connection.grace"
        ) { [weak self] in
            MainActor.assumeIsolated {
                self?.finishBackgroundGrace()
            }
        }
        backgroundGraceTask?.cancel()
        backgroundGraceTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(ConnectionRecovery.backgroundGrace * 1_000_000_000)
            )
            guard let self, !Task.isCancelled else { return }
            self.backgroundGraceTask = nil
            self.applyRecovery(self.recovery.backgroundGraceExpired(at: Date()))
        }
    }

    private func finishBackgroundGrace() {
        backgroundGraceTask?.cancel()
        backgroundGraceTask = nil
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// Starts or ends the background task that keeps a harness or local-chat
    /// turn running while the app is away. Only in-flight turns that the app
    /// itself drives need it; iOS decides how long the task may last.
    func refreshTurnBackgroundTask() {
        let running = localChats.values.contains { $0.isGenerating }
            || harnessChats.values.contains { $0.isRunning }
        if running, !isAppForeground {
            guard turnBackgroundTask == .invalid else { return }
            turnBackgroundTask = UIApplication.shared.beginBackgroundTask(
                withName: "opencode.turn.background"
            ) { [weak self] in
                MainActor.assumeIsolated {
                    self?.finishTurnBackgroundTask()
                }
            }
        } else if !running {
            finishTurnBackgroundTask()
        }
    }

    private func finishTurnBackgroundTask() {
        guard turnBackgroundTask != .invalid else { return }
        let task = turnBackgroundTask
        turnBackgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    /// Reads the catalogue again a moment after connecting, because a server
    /// registers the project's agents and the plugins' when it resolves the
    /// folder: reading it at once can find the built-ins alone.
    private func scheduleCatalogRefresh(after seconds: Double = 1.5) {
        catalogRefreshTask?.cancel()
        catalogRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            await self.loadCatalog(force: true)
        }
    }

    /// Loads the server's models, agents and commands. A failure here does not
    /// break the app: the chat menus keep whatever they had.
    ///
    /// The agents are read for the folder the app works in and for the
    /// server's own, and both lists are merged: the catalogue is loaded per
    /// location, so a folder the app has not opened leaves its agents out of
    /// the answer and the menu used to show only the built-ins.
    func loadCatalog(force: Bool = false) async {
        guard let client, !isCatalogLoading else { return }
        if !force, let last = lastCatalogLoad, Date().timeIntervalSince(last) < 8 {
            return
        }

        isCatalogLoading = true
        defer { isCatalogLoading = false }

        let directory = await resolveDirectory(settings.defaultDirectory)
        let activeClient = client

        // Models, agents and commands are independent: asking for them one
        // after another made the chat menus wait for four round trips.
        @Sendable func fetchModels() async -> [ModelInfo]? {
            try? await activeClient.models(directory: directory)
        }
        @Sendable func fetchDirectoryAgents() async -> [AgentInfo]? {
            guard !directory.isEmpty else { return nil }
            return try? await activeClient.agents(directory: directory)
        }
        @Sendable func fetchAllAgents() async -> [AgentInfo]? {
            try? await activeClient.agents()
        }
        @Sendable func fetchCommands() async -> [SlashCommand]? {
            try? await activeClient.commands(directory: directory)
        }

        async let modelsResult = fetchModels()
        async let directoryAgentsResult = fetchDirectoryAgents()
        async let allAgentsResult = fetchAllAgents()
        async let commandsResult = fetchCommands()
        let (values, directoryAgents, allAgents, commandValues) =
            await (modelsResult, directoryAgentsResult, allAgentsResult, commandsResult)

        if let values {
            models = values
        }

        var lists: [[AgentInfo]] = []
        if let directoryAgents {
            lists.append(directoryAgents)
        }
        if let allAgents {
            lists.append(allAgents)
        }

        if !lists.isEmpty {
            var merged: [AgentInfo] = []
            var seen: Set<String> = []
            for list in lists {
                for agent in list where seen.insert(agent.id).inserted {
                    merged.append(agent)
                }
            }
            if merged != agents { agents = merged }
        }

        if let commandValues {
            commands = commandValues
        }

        if !lists.isEmpty {
            lastCatalogLoad = Date()
        }
    }

    private func retryWithoutPasswordIfUnauthorized(_ error: Error) async -> Bool {
        guard let clientError = error as? OpenCodeClientError,
              case .http(401, _) = clientError,
              !password.isEmpty,
              let open = OpenCodeClient(settings: settings, password: "")
        else {
            return false
        }

        do {
            let info = try await open.serverInfo()
            if let bookmark = activeBookmark {
                Keychain.delete(account: bookmark.keychainAccount)
            }
            password = ""
            apply(serverInfo: info)
            connectionFailure = nil
            connection = .connected
            clearLastError()
            recoveryFailure = nil
            applyRecovery(recovery.connectionSucceeded(at: Date()))
            startEvents(open)
            await refreshAll()
            return true
        } catch {
            return false
        }
    }

    /// Saves the version and what the server can do, which decides how
    /// terminals are opened.
    private func apply(serverInfo info: JSONValue) {
        serverVersion = info["version"]?.stringValue
        let version = serverVersion
        updateActiveBookmark { $0.serverVersion = version }

        let persistent = info["capabilities"]?["persistentPty"]?.boolValue ?? false
        supportsPersistentPTY = persistent
    }

    func apply(settings newSettings: ConnectionSettings, password newPassword: String) async {
        // Pasting the connect link into the address field: the code is
        // redeemed and only the server is saved, not the path with the code.
        if let pairing = ServerPairing.manual(
            url: newSettings.baseURL,
            username: newSettings.username,
            password: newPassword,
            directory: newSettings.defaultDirectory
        ), pairing.hasConnectCode {
            await addServer(pairing)
            return
        }

        let changed = newSettings != settings || newPassword != password

        settings = newSettings
        password = newPassword
        SettingsStorage.save(newSettings)

        // With no saved server, the form creates the first one.
        guard activeServerID != nil else {
            guard let pairing = ServerPairing.manual(
                url: newSettings.baseURL,
                username: newSettings.username,
                password: newPassword,
                directory: newSettings.defaultDirectory
            ) else {
                let failure = MessageError(
                    spanish: "La dirección del servidor no es válida.",
                    english: "The server address is not valid."
                )
                connectionFailure = failure
                connection = .failed(ErrorText.localized(failure))
                return
            }
            await addServer(pairing)
            return
        }

        let normalized = ServerPairing.normalizedBaseURL(newSettings.baseURL) ?? newSettings.baseURL
        updateActiveBookmark { bookmark in
            bookmark.baseURL = normalized
            bookmark.username = newSettings.username
            bookmark.defaultDirectory = newSettings.defaultDirectory
            bookmark.filesDirectory = newSettings.filesDirectory
        }
        if let bookmark = activeBookmark {
            Keychain.save(newPassword, account: bookmark.keychainAccount)
        }

        guard changed else { return }

        eventStream?.stop()
        eventsConnected = false
        stopRefreshes()

        for chat in chats.values {
            chat.loaded = false
        }

        await connect()
    }

    // MARK: - Events

    /// The events the app asks for. Every name has to be one the server knows:
    /// `GET /api/event` only accepts its list of types and, with any other
    /// (the old `location.reload`, for example), it answers 400 and no event
    /// arrives at all.
    private static let subscribedEvents = [
        "session.created",
        "session.idle",
        "session.status",
        "session.synthetic",
        "session.deleted",
        "session.inbox.enqueued",
        "session.inbox.delivered",
        "session.execution.started",
        "session.execution.succeeded",
        "session.execution.failed",
        "session.execution.interrupted",
        "session.step.started",
        "session.step.first-token",
        "session.step.ended",
        "session.step.failed",
        "session.text.started",
        "session.text.delta",
        "session.text.ended",
        "session.reasoning.started",
        "session.reasoning.delta",
        "session.reasoning.ended",
        "session.tool.input.started",
        "session.tool.input.delta",
        "session.tool.input.ended",
        "session.tool.called",
        "session.tool.progress",
        "session.tool.success",
        "session.tool.failed",
        "session.retry.scheduled",
        "session.compaction.started",
        "session.compaction.delta",
        "session.compaction.ended",
        "session.compaction.failed",
        "session.renamed",
        "session.agent.selected",
        "session.model.selected",
        "agent.updated",
        "model.updated",
        "provider.updated",
        "config.updated",
        "models-dev.refreshed",
        "plugin.updated",
        "command.updated",
        "skill.updated",
        "location.shutdown",
        "permission.asked",
        "permission.replied",
        "form.created",
        "form.replied",
        "form.cancelled",
        "pty.created",
        "pty.updated",
        "pty.exited",
        "pty.deleted"
    ]

    private static let runningEvents: Set<String> = [
        "session.execution.started",
        "session.step.started",
        "session.step.first-token",
        "session.step.failed",
        "session.text.started",
        "session.text.delta",
        "session.text.ended",
        "session.reasoning.started",
        "session.reasoning.delta",
        "session.reasoning.ended",
        "session.tool.input.started",
        "session.tool.input.delta",
        "session.tool.input.ended",
        "session.tool.called",
        "session.tool.progress",
        "session.tool.success",
        "session.tool.failed",
        "session.retry.scheduled",
        "session.compaction.started",
        "session.compaction.delta"
    ]

    private static let idleEvents: Set<String> = [
        "session.execution.succeeded",
        "session.execution.failed",
        "session.execution.interrupted"
    ]

    /// The server's catalogue changed: an agent, a model, a provider or a
    /// location's configuration was installed, removed or edited, also from
    /// another client. They have no session: read at once, so the menus show
    /// them with the app open.
    private static let catalogEvents: Set<String> = [
        "agent.updated",
        "model.updated",
        "provider.updated",
        "config.updated",
        "models-dev.refreshed",
        "plugin.updated",
        "command.updated",
        "skill.updated",
        "location.shutdown"
    ]

    private func startEvents(_ client: OpenCodeClient) {
        eventStream?.stop()

        guard let request = client.eventStreamRequest(types: Self.subscribedEvents) else {
            return
        }

        let stream = EventStream()
        eventStream = stream

        stream.start(
            request: request,
            fallback: client.eventStreamRequest(),
            onEvent: { [weak self] event in
                self?.handle(event: event)
            },
            onState: { [weak self] connected, message in
                guard let self else { return }

                self.eventsConnected = connected
                if connected {
                    self.applyRecovery(self.recovery.streamConnected(at: Date()))
                } else if let error = message {
                    self.recoveryFailure = error
                    self.applyRecovery(self.recovery.streamFailed(
                        ConnectionErrorClassifier.kind(of: error),
                        at: Date()
                    ))
                } else {
                    self.applyRecovery(self.recovery.streamFailed(.offline, at: Date()))
                }
            }
        )
    }

    /// Drops the current event stream and opens a new one. The state goes
    /// through disconnected so opening it resynchronises every chat.
    private func restartEvents() {
        guard let client else { return }
        eventStream?.stop()
        eventStream = nil
        eventsConnected = false
        startEvents(client)
    }

    /// A session's status inside an event, whether it comes as text
    /// (`"idle"`) or inside an object (`{"type": "idle"}`).
    private static func statusString(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        return value.stringValue
            ?? value["type"]?.stringValue
            ?? value["status"]?.stringValue
    }

    private func connectQuestionAlerts(_ chat: ChatSessionModel) {
        chat.onQuestionChange = { [weak chat] form in
            guard let chat else { return }
            if let form {
                TurnNotifier.shared.announceForm(sessionID: chat.sessionID, title: chat.title, form: form)
            } else {
                TurnNotifier.shared.clearQuestion(key: chat.sessionID)
            }
        }
    }

    private func handle(event: ServerEvent) {
        if event.type.hasPrefix("pty.") {
            handlePtyEvent(event)
            return
        }

        // El catálogo cambió en el servidor (un agente, un modelo, un
        // proveedor o la configuración de la carpeta): se vuelve a leer para
        // que los menús lo muestren sin reiniciar la app.
        if Self.catalogEvents.contains(event.type) {
            Task { await loadCatalog(force: true) }
            return
        }

        // Las sesiones hijas (subagentes) trabajan en segundo plano y
        // despiertan a su padre con un informe sintético. Se sigue su estado
        // para no dar por terminado el chat cuando acaba un subagente.
        let change = subagents.apply(event, at: Date())
        if let change {
            applySubagent(change)
        }

        if let child = event.sessionID,
           subagents.isSubagent(child)
            || event.type == "session.created"
            || event.type == "session.forked" {
            recordSubagentLinks()
            for ancestor in subagents.ancestors(of: child) {
                chats[ancestor]?.updateSubagents(subagents.entries(for: ancestor))
            }
        }

        guard let sessionID = event.sessionID, let chat = chats[sessionID] else {
            return
        }
        handleChatEvent(event, chat: chat, sessionID: sessionID)
    }

    /// Applies a subagent start/end to every open ancestor chat. A subagent
    /// finishing never finishes the parent chat: its report wakes the main
    /// agent, which has to finish its own final round.
    private func applySubagent(_ change: SubagentChange) {
        let child: String
        let started: Bool
        switch change {
        case .started(let id):
            child = id
            started = true
        case .finished(let id):
            child = id
            started = false
        }

        for ancestor in subagents.ancestors(of: child) {
            guard let chat = chats[ancestor] else { continue }
            if started {
                chat.subagentStarted(child)
            } else {
                chat.subagentFinished(child)
            }
            chat.updateSubagents(subagents.entries(for: ancestor))
            scheduleRefresh(sessionID: ancestor)
        }
    }

    private func handleChatEvent(
        _ event: ServerEvent,
        chat: ChatSessionModel,
        sessionID: String
    ) {
        // La selección del chat cambió (desde aquí o desde otro cliente): los
        // menús se ponen al día sin volver a leer el hilo.
        if applySelection(event, to: chat) {
            return
        }

        // The pure reducer keeps the whole payload: it decides the turn's
        // phase and the step in progress. The notices below only start or
        // stop the thread's polling.
        chat.apply(event: event)

        if event.type == "permission.asked" {
            handlePermissionAsked(event, chat: chat)
            return
        }

        if event.type == "permission.replied" {
            if let id = event.payload["data"]?["id"]?.stringValue
                ?? event.payload["data"]?["requestID"]?.stringValue {
                chat.removePermission(id: id)
                PermissionNotifier.shared.clear(id: id)
            }
            return
        }

        // Un informe de subagente (mensaje sintético) o su entrega en la
        // bandeja despierta al agente principal: el hilo se vuelve a leer.
        if event.type == "session.synthetic"
            || event.type == "session.inbox.delivered"
            || event.type == "session.inbox.enqueued" {
            scheduleRefresh(sessionID: sessionID)
            return
        }

        if event.type == "session.status" {
            let data = event.payload["data"]
            // The server does not always put the status in the same place: it
            // can come as text, as an object or hanging from `status`. The
            // API's busy state is `busy` (or `retry` while it tries again).
            let status = Self.statusString(data?["status"])
                ?? Self.statusString(data?["type"])
                ?? Self.statusString(data)

            if status == "idle" {
                finishMainRun(chat)
            } else if status == "running" || status == "busy" || status == "retry" {
                chat.parentStarted()
                scheduleRefresh(sessionID: sessionID)
            }
            return
        }

        if event.type == "session.execution.started" {
            chat.parentStarted()
            scheduleRefresh(sessionID: sessionID)
            return
        }

        if Self.runningEvents.contains(event.type) {
            chat.parentActive()
            scheduleRefresh(sessionID: sessionID)
            return
        }

        if Self.idleEvents.contains(event.type) || event.type == "session.idle" {
            let force = event.type == "session.execution.failed"
                || event.type == "session.execution.interrupted"
            finishMainRun(chat, force: force)
            return
        }

        // The compaction ended (or failed): the thread is re-read to show its
        // summary, without declaring the turn finished, because the agent may
        // carry on with what it had in hand.
        if event.type == "session.compaction.ended" || event.type == "session.compaction.failed" {
            scheduleRefresh(sessionID: sessionID)
            return
        }

        if event.type == "session.renamed" {
            let title = event.payload["data"]?["title"]?.stringValue
                ?? event.payload["data"]?["info"]?["title"]?.stringValue
            if let title, !title.isEmpty {
                chat.title = title
            }
            return
        }
    }

    /// The main agent ended its execution. If it still has subagents working
    /// —or a report has to wake it— the chat does not finish: it stays in
    /// progress until the agent that launched them finishes its final round.
    private func finishMainRun(_ chat: ChatSessionModel, force: Bool = false) {
        if force {
            _ = chat.parentEnded()
            finishChatRun(chat, force: true)
            return
        }

        if chat.parentEnded() {
            finishChatRun(chat)
        } else {
            chat.holdForSubagents()
            scheduleRefresh(sessionID: chat.sessionID)
        }
    }

    /// Puts a chat's menus in line with a selection notice, the one this app
    /// sends and the one another client sends. It is not the thread: the turn
    /// is not read again.
    private func applySelection(_ event: ServerEvent, to chat: ChatSessionModel) -> Bool {
        let data = event.payload["data"] ?? event.payload

        if event.type == "session.agent.selected" || event.type == "agent.selected" {
            let agent = data["agent"]?.stringValue
                ?? data["agentID"]?.stringValue
                ?? data["info"]?["agent"]?.stringValue
            if let agent, !agent.isEmpty, agent != chat.agentID {
                chat.agentID = agent
            }
            return true
        }

        if event.type == "session.model.selected" || event.type == "model.selected" {
            let model = ModelRef.parse(data["model"] ?? data["info"]?["model"])
            if let model, model != chat.model {
                chat.model = model
            }
            return true
        }

        return false
    }

    private func finishChatRun(_ chat: ChatSessionModel, force: Bool = false) {
        if !force, chat.hasPendingSubagents {
            // El agente principal acabó su ronda pero sus subagentes siguen
            // trabajando o falta que su informe lo despierte: el chat no se
            // corta aquí.
            chat.holdForSubagents()
            scheduleRefresh(sessionID: chat.sessionID)
            return
        }

        Task {
            // El aviso de fin llega a veces antes que el mensaje final: el
            // hilo se sigue leyendo hasta que trae la respuesta y solo
            // entonces se suelta el turno. Antes se soltaba con una sola
            // lectura, y el chat se quedaba «en espera» sin resultado.
            guard let client else {
                chat.markIdle(allowNotification: false)
                return
            }

            let sessionID = chat.sessionID
            let token = chat.turnToken
            let finished = await chat.settle(client: client, token: token, force: force)
            guard finished else { return }
            await chat.refreshPermissions(client: client)

            // La pestaña que no se está mirando cuenta el turno acabado.
            if !isActiveChat(sessionID) {
                chat.unreadCount += 1
            }
        }
    }

    private func handlePermissionAsked(_ event: ServerEvent, chat: ChatSessionModel) {
        let data = event.payload["data"]
        var value = data ?? .null
        if value.objectValue == nil {
            value = event.payload
        }

        guard let permission = PermissionRequest.parse(value, sessionID: chat.sessionID) else { return }
        chat.addPermission(permission)

        // A notification so it can be answered with the app in the background
        // or closed; the chat card is not on screen when the chat is not shown.
        PermissionNotifier.shared.post(permission, chatTitle: visibleTitle(for: chat))
    }

    private func handlePtyEvent(_ event: ServerEvent) {
        guard let ptyID = EventRouter.ptyID(in: event.payload) else { return }
        let data = event.payload["data"]
        let exitCode = data?["exitCode"]?.intValue

        switch event.type {
        case "pty.exited":
            if let session = terminals[ptyID] {
                session.status = .exited(exitCode)
            }
        case "pty.deleted":
            terminals[ptyID]?.status = .exited(exitCode)
        default:
            break
        }
    }

    /// Thread polling while the turn runs. The event stream draws the phase
    /// and the step of the moment; `/message` is still the thread's truth
    /// (what is read, copied and survives a reconnection), so it is requested
    /// every 1.5 s. It used to be 400 ms per event and, with a turn that never
    /// stopped sending deltas, it never got to refresh.
    func scheduleRefresh(sessionID: String) {
        guard refreshTasks[sessionID] == nil else { return }

        refreshTasks[sessionID] = Task { [weak self] in
            var quiet = 0
            var tick = 0

            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self, !Task.isCancelled else { break }
                guard let chat = self.chats[sessionID] else { break }

                await self.refreshChat(sessionID, countUnread: false)

                // El flujo de eventos puede caerse o quedarse mudo: los
                // permisos se leen también de vez en cuando del servidor,
                // para que su tarjeta no espere a otro prompt.
                tick += 1
                if tick % 3 == 0, let client = self.client {
                    await chat.refreshPermissions(client: client)
                }

                // Se sigue leyendo mientras el turno trabaja **y** hasta que su
                // respuesta está en el hilo: el aviso de fin puede no llegar o
                // llegar antes que el mensaje, y el resultado tiene que salir
                // sin mandar otro prompt.
                if chat.status.isRunning || chat.isAwaitingResult || chat.hasPendingSubagents {
                    quiet = 0
                } else {
                    quiet += 1
                    if quiet >= 2 { break }
                }
            }

            self?.refreshTasks[sessionID] = nil
        }
    }

    /// Reloads the open chats' permissions, after one may have been answered
    /// from a notification with the app away.
    private func refreshChatPermissions() async {
        guard let client else { return }

        for item in tabs {
            guard case .chat(let sessionID) = item.tab, let chat = chats[sessionID] else {
                continue
            }
            await chat.refreshPermissions(client: client)
        }
    }

    /// On reconnect, **all** open chat tabs are resynchronised, not just the
    /// visible one: the stream may have been lost while they were in the
    /// background.
    private func resyncChats() async {
        guard let client else { return }

        var open: [ChatSessionModel] = []
        for item in tabs {
            guard case .chat(let sessionID) = item.tab,
                  let chat = chats[sessionID]
            else {
                continue
            }
            await chat.refresh(client: client)
            await chat.refreshPermissions(client: client)
            open.append(chat)
        }

        // Los subagentes pueden seguir trabajando tras la reconexión: se
        // leen las sesiones activas y las hijas para no dar el turno por
        // terminado antes de que acabe el agente principal.
        await syncSubagents(for: open, client: client)

        for chat in open
        where chat.status.isRunning || chat.isAwaitingResult || chat.hasPendingSubagents {
            scheduleRefresh(sessionID: chat.sessionID)
        }
    }

    /// Full quiet resynchronisation after a stream reconnect or background
    /// probe success. Local endpoints, demo loopback and terminals are only
    /// resumed while the app is active.
    private func resyncAll() async {
        await resyncChats()
        await refreshChatPermissions()
        await loadCatalog(force: true)
        scheduleCatalogRefresh()
        if recovery.phase == .active {
            for endpoint in localEndpoints {
                await refreshLocalModels(endpointID: endpoint.id)
            }
            await reconcileDemoRuntime()
            resumeTerminals()
        }
    }

    private func resumeTerminals() {
        for session in terminals.values {
            session.resumeAfterForeground()
        }
        for session in sshSessions.values {
            session.resumeAfterForeground()
        }
    }

    /// Rebuilds the child-session relation and which subagents are working
    /// from the server's active sessions (on reconnect and when a chat opens).
    private func syncSubagents(
        for openChats: [ChatSessionModel],
        client: OpenCodeClient
    ) async {
        guard !openChats.isEmpty else { return }
        let activeIDs = try? await client.activeSessions()

        for chat in openChats {
            var descendants: [ServerSession] = []
            var queue = [chat.sessionID]
            var seen: Set<String> = []
            var complete = true

            while let parent = queue.popLast(), seen.insert(parent).inserted {
                guard descendants.count < 100 else { break }
                do {
                    let children = try await client.childSessions(parentID: parent)
                    for child in children where child.parentID != nil {
                        subagents.link(
                            child: child.id,
                            parent: parent,
                            fork: child.isFork,
                            title: child.title,
                            agent: child.selection.agent,
                            at: Date()
                        )
                        descendants.append(child)
                        queue.append(child.id)
                    }
                } catch {
                    complete = false
                    break
                }
            }

            recordSubagentLinks()
            chat.updateSubagents(subagents.entries(for: chat.sessionID))

            guard let activeIDs, complete else { continue }
            subagents.setRunning(activeIDs, at: Date())
            let active = subagents.runningDescendants(of: chat.sessionID)
            chat.syncSubagents(
                active: active,
                parentRunning: activeIDs.contains(chat.sessionID)
            )
            chat.updateSubagents(subagents.entries(for: chat.sessionID))
        }
    }

    /// Rebuilds the parent links from the current non-fork roster. Starting
    /// from an empty value drops stale links when an entry is removed or
    /// becomes a fork; the published value only changes when needed.
    private func recordSubagentLinks() {
        var rebuilt = SubagentParentLink()
        for entry in subagents.entries.values {
            if let parent = entry.parentID {
                rebuilt.record(child: entry.id, parent: parent)
            }
        }
        if rebuilt != subagentParentLinks {
            subagentParentLinks = rebuilt
        }
    }

    // MARK: - Refreshes

    func refreshAll() async {
        guard let client else { return }

        if models.isEmpty || agents.isEmpty || commands.isEmpty {
            await loadCatalog(force: true)
        }

        for item in tabs {
            switch item.tab {
            case .chat(let sessionID):
                // A tab opened while the server was unreachable has no model
                // yet: it is built here, now that the connection is back.
                ensureReady(item)
                guard let chat = chats[sessionID] else { continue }
                await chat.refreshInfo(client: client)
                if isActiveChat(sessionID) {
                    await chat.refresh(client: client)
                    await chat.refreshPermissions(client: client)
                }
            case .terminal:
                ensureReady(item)
            case .ssh:
                ensureReady(item)
            case .file:
                // A file tab opened while the server was unreachable keeps its
                // view and is read again once the connection is back.
                ensureReady(item)
            case .browser:
                continue
            case .localChat:
                ensureReady(item)
            case .harness:
                ensureReady(item)
            }
        }

        await refreshTerminalStatuses(client: client)
    }

    private func refreshChat(_ sessionID: String, countUnread: Bool) async {
        guard let client, let chat = chats[sessionID] else { return }

        await chat.refresh(client: client)

        if countUnread && !isActiveChat(sessionID) {
            chat.unreadCount += 1
        }
    }

    private func refreshTerminalStatuses(client: OpenCodeClient) async {
        let live = terminals.values.filter { $0.status.isLive }
        guard !live.isEmpty else { return }

        let persistent = live.filter(\.isPersistent)
        if !persistent.isEmpty {
            var infos: [String: PtyInfo] = [:]
            var listed = false

            if let host = await terminalHostSession(
                client: client,
                directory: "",
                create: false
            ), let values = try? await client.persistentPTYs(sessionID: host) {
                for info in values {
                    infos[info.id] = info
                }
                listed = true
            }

            for session in persistent {
                if let info = infos[session.ptyID] {
                    if !info.isRunning {
                        session.status = .exited(info.exitCode)
                    }
                } else if listed {
                    session.status = .exited(nil)
                }
            }
        }

        let classic = live.filter { !$0.isPersistent }
        let directories = Set(classic.map(\.cwd).filter { !$0.isEmpty })

        for directory in directories {
            guard let infos = try? await client.listPTYs(directory: directory) else { continue }
            var byID: [String: PtyInfo] = [:]
            for info in infos {
                byID[info.id] = info
            }

            for session in classic where session.cwd == directory {
                if let info = byID[session.ptyID] {
                    if !info.isRunning {
                        session.status = .exited(info.exitCode)
                    }
                } else {
                    session.status = .exited(nil)
                }
            }
        }
    }

    /// Server session where the persistent terminals live. One created
    /// earlier by the app is looked up and, if there is none, it is created
    /// with `create: true`.
    private func terminalHostSession(
        client: OpenCodeClient,
        directory: String,
        create: Bool = true
    ) async -> String? {
        if let terminalHostSessionID {
            return terminalHostSessionID
        }

        if let sessions = try? await client.sessions(),
           let host = sessions.first(where: { $0.isTerminalHost }) {
            terminalHostSessionID = host.id
            return host.id
        }

        guard create else { return nil }

        guard let session = try? await client.createSession(
            title: "Terminal",
            directory: directory,
            metadata: ["app": "opencode-ios", "kind": "terminal"]
        ) else {
            return nil
        }

        terminalHostSessionID = session.id
        return session.id
    }

    /// Creates the terminal on the server with the matching endpoint: 2.2's
    /// persistent one or the classic one of earlier versions.
    private func createTerminal(
        client: OpenCodeClient,
        directory: String,
        title: String
    ) async throws -> PtyInfo {
        if supportsPersistentPTY,
           let host = await terminalHostSession(client: client, directory: directory),
           let info = try? await client.createPersistentPTY(
               sessionID: host,
               directory: directory,
               title: title
           ) {
            return info
        }

        if !supportsPersistentPTY {
            do {
                return try await client.createPTY(directory: directory, title: title)
            } catch {
                // A new server that does not announce the capability: the
                // persistent terminal is tried before accepting the error.
                if let host = await terminalHostSession(client: client, directory: directory),
                   let info = try? await client.createPersistentPTY(
                       sessionID: host,
                       directory: directory,
                       title: title
                   ) {
                    supportsPersistentPTY = true
                    return info
                }
                throw error
            }
        }

        return try await client.createPTY(directory: directory, title: title)
    }

    func refreshActiveChatIfNeeded() async {
        guard let sessionID = activeTab?.tab.chatSessionID,
              let chat = chats[sessionID],
              let client
        else {
            return
        }
        await chat.load(client: client)
    }

    // MARK: - Tabs

    func tab(_ id: UUID) -> TabItem? {
        tabs.first { $0.id == id }
    }

    func title(for item: TabItem) -> String {
        if let custom = item.customTitle, !custom.isEmpty {
            return custom
        }
        if let override = item.titleOverride, !override.isEmpty {
            return override
        }

        switch item.tab {
        case .chat(let sessionID):
            return localizedChatTitle(chats[sessionID]?.title ?? "")
        case .terminal(let ptyID, let cwd):
            if let title = terminals[ptyID]?.title, !title.isEmpty {
                return title
            }
            let name = (cwd as NSString).lastPathComponent
            return name.isEmpty ? "Terminal" : name
        case .ssh(let profile):
            if let title = sshSessions[profile.id]?.title, !title.isEmpty {
                return title
            }
            return profile.displayName
        case .browser(_, let title):
            return title.isEmpty ? t("Navegador", "Browser") : title
        case .file(let path, _):
            let name = (path as NSString).lastPathComponent
            return name.isEmpty ? t("Archivo", "File") : name
        case .localChat(let conversationID, _):
            let title = localConversations.first { $0.id == conversationID }?.title
                ?? localChats[conversationID]?.conversation.title
                ?? ""
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? t("Chat local", "Local chat") : title
        case .harness(let conversationID, _):
            let title = harnessConversations.first { $0.id == conversationID }?.title
                ?? harnessChats[conversationID]?.conversation.title
                ?? ""
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? t("Charla con arnés", "Harness chat") : title
        }
    }

    func statusText(for item: TabItem) -> String? {
        switch item.tab {
        case .chat(let sessionID):
            return chats[sessionID]?.status.label
        case .terminal(let ptyID, _):
            return terminals[ptyID]?.status.label
        case .ssh(let profile):
            return sshSessions[profile.id]?.status.label
        case .browser, .file:
            return nil
        case .localChat(let conversationID, _):
            guard let chat = localChats[conversationID] else { return nil }
            if chat.isGenerating { return t("generando", "generating") }
            if chat.failure != nil { return t("error", "error") }
            return nil
        case .harness(let conversationID, _):
            guard let chat = harnessChats[conversationID] else { return nil }
            if chat.isRunning { return t("generando", "generating") }
            if chat.failure == .cancelled { return t("detenido", "stopped") }
            if chat.failure != nil { return t("error", "error") }
            return nil
        }
    }

    func indicator(for item: TabItem) -> TabIndicator {
        switch item.tab {
        case .chat(let sessionID):
            guard let chat = chats[sessionID] else { return .none }
            switch chat.status {
            case .running:
                return .running
            case .awaitingPermission:
                return .permission
            case .idle:
                return .idle
            case .failed:
                return .offline
            case .unknown:
                return .none
            }
        case .terminal(let ptyID, _):
            guard let session = terminals[ptyID] else { return .none }
            switch session.status {
            case .running:
                return .live
            case .connecting:
                return .running
            case .exited:
                return .exited
            case .disconnected:
                return .offline
            }
        case .ssh(let profile):
            guard let session = sshSessions[profile.id] else { return .none }
            switch session.status {
            case .running:
                return .live
            case .connecting:
                return .running
            case .exited:
                return .exited
            case .disconnected:
                return .offline
            }
        case .browser, .file:
            return .none
        case .localChat(let conversationID, _):
            guard let chat = localChats[conversationID] else { return .none }
            if chat.isGenerating { return .running }
            if chat.failure != nil { return .offline }
            if chat.unreadCount > 0 { return .idle }
            return .none
        case .harness(let conversationID, _):
            guard let chat = harnessChats[conversationID] else { return .none }
            if chat.isRunning { return .running }
            if chat.failure == .cancelled { return .none }
            if chat.failure != nil { return .offline }
            return .none
        }
    }

    func unread(for item: TabItem) -> Int {
        switch item.tab {
        case .chat(let sessionID):
            return chats[sessionID]?.unreadCount ?? 0
        case .localChat(let conversationID, _):
            return localChats[conversationID]?.unreadCount ?? 0
        case .harness:
            return 0
        default:
            return 0
        }
    }

    func isActiveChat(_ sessionID: String) -> Bool {
        activeTab?.tab.chatSessionID == sessionID
    }

    private func isVisibleChat(_ sessionID: String) -> Bool {
        activeTab?.tab.chatSessionID == sessionID
            || splitCompanion?.tab.chatSessionID == sessionID
    }

    func visibleNotificationKey(for tab: Tab?) -> String? {
        guard let tab else { return nil }
        if let sessionID = tab.chatSessionID {
            return sessionID
        }
        if let conversationID = tab.harnessConversationID {
            return CompletionSource.harnessKey(conversationID: conversationID)
        }
        if let conversationID = tab.localChatConversationID {
            return CompletionSource.localModelKey(conversationID: conversationID)
        }
        return nil
    }

    func addsTab(_ item: TabItem) {
        // A new tab lives in the Session section, also when it is opened from
        // the Server section or from Settings (the server's web UI button):
        // the tab has to be brought to the front, not left hidden.
        activeSection = .work
        tabs.append(item)
        selectTab(item.id)
    }

    func selectTab(_ id: UUID) {
        guard let item = tab(id) else { return }
        activeTabID = id
        markRead(item)

        // The chat on screen shows its permissions in the chat card, so no
        // banner is posted on top of it.
        PermissionNotifier.shared.setVisibleChat(item.tab.chatSessionID)
        TurnNotifier.shared.setVisibleChat(visibleNotificationKey(for: item.tab))
        TurnLiveActivity.shared.setVisibleChat(item.tab.chatSessionID)

        // El chat se abre: el aviso de su último turno ya no hace falta.
        if let sessionID = item.tab.chatSessionID {
            TurnNotifier.shared.clear(sessionID: sessionID)
        }
        if let conversationID = item.tab.harnessConversationID {
            TurnNotifier.shared.clear(key: CompletionSource.harnessKey(conversationID: conversationID))
        }
        if let conversationID = item.tab.localChatConversationID {
            TurnNotifier.shared.clear(key: CompletionSource.localModelKey(conversationID: conversationID))
        }

        if splitTabID == id { splitTabID = nil }

        ensureReady(item)
        // Coalesce rapid tab switches instead of encoding the entire workspace
        // on the frame that mounts each pane. Persist the latest state only.
        selectionSave?.cancel()
        selectionSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, self.activeTabID == id else { return }
            self.persist()
        }
    }

    private var selectionSave: Task<Void, Never>?

    func selectRelative(_ offset: Int) {
        guard let activeTabID,
              let index = tabs.firstIndex(where: { $0.id == activeTabID }),
              !tabs.isEmpty
        else {
            return
        }

        let count = tabs.count
        let next = (index + offset + count) % count
        selectTab(tabs[next].id)
    }

    func selectIndex(_ number: Int) {
        guard number >= 1, number <= tabs.count else { return }
        selectTab(tabs[number - 1].id)
    }

    private func markRead(_ item: TabItem) {
        switch item.tab {
        case .chat(let sessionID):
            chats[sessionID]?.unreadCount = 0
        case .localChat(let conversationID, _):
            markLocalChatRead(conversationID)
        case .harness:
            break
        default:
            break
        }
    }

    func ensureReady(_ item: TabItem) {
        switch item.tab {
        case .chat(let sessionID):
            let chat: ChatSessionModel
            if let existing = chats[sessionID] {
                chat = existing
            } else {
                chat = ChatSessionModel(sessionID: sessionID)
                chats[sessionID] = chat
                chat.onTitleChange = { [weak self] title in
                    self?.applyChatTitle(title, sessionID: sessionID)
                }
                chat.onTurnEnd = { [weak self] outcome in
                    self?.announceTurnEnd(sessionID: sessionID, outcome: outcome)
                }
                connectQuestionAlerts(chat)
                chat.onTurnStarted = {
                    TurnNotifier.shared.clear(sessionID: sessionID)
                }
            }

            if isVisibleChat(sessionID) {
                chat.loadCachedMessagesIfNeeded()
            }

            // La pestaña se mantiene aunque no haya conexión: si se abrió con
            // el servidor inaccesible, volver a entrar la carga de nuevo.
            guard let client else { return }
            let wasLoaded = chat.loaded
            Task {
                await chat.load(client: client)
                await applyLastSelection(to: chat)
                // Un agente instalado con la app abierta aparece al abrir un
                // chat: el catálogo se vuelve a leer si hace un rato que no
                // se hace (no se pide para cada pestaña).
                await loadCatalog()
                // El árbol de subagentes se lee al cargar el chat por primera
                // vez, no cada vez que se cambia de pestaña: los eventos del
                // flujo y la reconexión cubren lo que cambie después.
                if !wasLoaded, subagentSyncs.insert(sessionID).inserted {
                    await syncSubagents(for: [chat], client: client)
                }

                // Un turno que ya estaba en marcha al abrir la pestaña se
                // sigue leyendo hasta tener su respuesta.
                if chat.status.isRunning || chat.isAwaitingResult || chat.hasPendingSubagents {
                    scheduleRefresh(sessionID: sessionID)
                }
            }

        case .terminal(let ptyID, let cwd):
            // The same with a terminal: it is created with no client so the tab
            // has its view, and it connects when there is a server.
            if terminals[ptyID] == nil {
                terminals[ptyID] = TerminalSession(
                    ptyID: ptyID,
                    cwd: cwd,
                    title: terminalTitle(for: cwd),
                    info: nil
                )
            }

            guard let client else { return }
            terminals[ptyID]?.connect(client: client)

        case .ssh(let profile):
            let session: TerminalSession
            if let existing = sshSessions[profile.id] {
                session = existing
            } else {
                let password = Keychain.load(account: profile.keychainAccount)
                session = TerminalSession(profile: profile, password: password)
                sshSessions[profile.id] = session
                session.connectSSH()
            }
            switch session.status {
            case .connecting:
                session.connectSSH()
            default:
                break
            }

        case .browser:
            if browsers[item.id] == nil, case .browser(let url, _) = item.tab {
                browsers[item.id] = BrowserModel(url: url)
            }

        case .file(let path, let directory):
            let document: FileDocument
            if let existing = files[item.id] {
                document = existing
            } else {
                document = FileDocument(path: path, directory: directory)
                files[item.id] = document
            }
            Task { await document.load(client: client) }

        case .localChat(let conversationID, _):
            // The conversation list is read after the first frame; until then
            // the tab must not be mistaken for a deleted one.
            guard didLoadLocalConversations else { return }
            if localConversations.contains(where: { $0.id == conversationID }) {
                _ = localChatModel(for: conversationID)
            } else {
                localChats.removeValue(forKey: conversationID)
                TurnNotifier.shared.clear(
                    key: CompletionSource.localModelKey(conversationID: conversationID)
                )
                let removedIDs = tabs.filter { $0.tab.localChatConversationID == conversationID }.map(\.id)
                tabs.removeAll { removedIDs.contains($0.id) }
                if let active = activeTabID, removedIDs.contains(active) {
                    activeTabID = tabs.first?.id
                }
                if let split = splitTabID, removedIDs.contains(split) {
                    splitTabID = nil
                }
                persist()
            }

        case .harness(let conversationID, _):
            if harnessConversations.contains(where: { $0.id == conversationID }) {
                _ = harnessChatModel(for: conversationID)
            } else {
                harnessChats.removeValue(forKey: conversationID)
                let removedIDs = tabs.filter { $0.tab.harnessConversationID == conversationID }.map(\.id)
                tabs.removeAll { removedIDs.contains($0.id) }
                if let active = activeTabID, removedIDs.contains(active) {
                    activeTabID = tabs.first?.id
                }
                if let split = splitTabID, removedIDs.contains(split) {
                    splitTabID = nil
                }
                persist()
            }
        }
    }

    /// Aplica al chat el último agente, modelo y esfuerzo elegidos por el
    /// usuario, solo cuando el servidor no ha seleccionado nada propio para esa
    /// sesión. Así cada sesión abierta recupera la elección anterior sin
    /// sobrescribir lo que el servidor ya tiene guardado.
    /// Aplica al chat el último agente y modelo elegidos por el usuario.
    ///
    /// Con `always` los aplica aunque el servidor tenga una selección propia:
    /// una sesión recién creada siempre trae la de serie (`build` y su modelo),
    /// así que sin esto la nueva nunca se abría con lo último usado. Al abrir
    /// una sesión que ya existía se aplican solo si el servidor no tiene nada
    /// guardado para ella, para no pisar lo que ya tiene.
    ///
    /// El modelo lleva su esfuerzo (la variante), así que se aplica con él.
    private func applyLastSelection(to chat: ChatSessionModel, always: Bool = false) async {
        if let last = lastAgentID, isKnown(agent: last),
           always || chat.agentID == nil, chat.agentID != last {
            await selectAgent(last, sessionID: chat.sessionID)
        }

        if let last = lastModel, isKnown(model: last),
           always || chat.model == nil, chat.model != last {
            await selectModel(last, sessionID: chat.sessionID)
        }
    }

    /// `true` si el servidor sigue publicando ese agente. Sin catálogo leído
    /// se da por bueno: lo que importa es aplicar la elección.
    private func isKnown(agent id: String) -> Bool {
        agents.isEmpty || agents.contains { $0.id == id }
    }

    /// `true` si el servidor sigue publicando ese modelo.
    private func isKnown(model ref: ModelRef) -> Bool {
        models.isEmpty || models.contains { $0.id == ref.id && $0.providerID == ref.providerID }
    }

    private func applyChatTitle(_ title: String, sessionID: String) {
        guard let index = tabs.firstIndex(where: { $0.tab.chatSessionID == sessionID }) else {
            return
        }
        tabs[index].titleOverride = title
    }

    /// El turno de un chat ha terminado: con la app fuera —o con otro chat en
    /// pantalla— llega una notificación; con ese chat a la vista no, porque ya
    /// se está viendo. Un subagente nunca avisa por su cuenta: el turno acaba
    /// cuando termina el agente principal, no cada subagente que lanzó.
    private func announceTurnEnd(sessionID: String, outcome: TurnOutcome) {
        guard let chat = chats[sessionID] else { return }
        guard !subagents.isSubagent(sessionID) else { return }
        if let decision = chat.lastCompletionDecision, decision.shouldNotify {
            TurnNotifier.shared.announce(
                decision: decision,
                title: visibleTitle(for: chat)
            )
        }
        if outcome == .finished {
            scheduleOpenCodeRelays(chat: chat, turnToken: chat.turnToken)
        }
    }

    func updateBrowserTab(id: UUID, url: String, title: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }),
              case .browser(let oldURL, let oldTitle) = tabs[index].tab
        else {
            return
        }

        if oldURL == url && oldTitle == title { return }
        tabs[index].tab = .browser(url: url, title: title)
    }

    func moveTab(_ id: UUID, by offset: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let destination = index + offset
        guard destination >= 0, destination < tabs.count else { return }

        let item = tabs.remove(at: index)
        tabs.insert(item, at: destination)
        persist()
    }

    /// Renames a tab. An empty name goes back to the one the server gives. If
    /// it is a chat tab, the name is also sent to the server so the session
    /// list shows it; if the server cannot rename, it stays only in the tab.
    func renameTab(_ id: UUID, to name: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        tabs[index].customTitle = trimmed.isEmpty ? nil : trimmed
        persist()

        guard case .chat(let sessionID) = tabs[index].tab, !trimmed.isEmpty else { return }

        // The chat header also shows the chosen name, whether or not a server
        // knows how to rename sessions.
        chats[sessionID]?.title = trimmed

        Task {
            guard let client else { return }
            _ = try? await client.renameSession(id: sessionID, title: trimmed)
        }
    }

    /// A chat's visible title: if its tab was renamed by hand, the user's name
    /// rules; otherwise, the one the server gives.
    func visibleTitle(for chat: ChatSessionModel) -> String {
        if let item = tabs.first(where: { $0.tab.chatSessionID == chat.sessionID }),
           let custom = item.customTitle, !custom.isEmpty {
            return custom
        }
        return localizedChatTitle(chat.title)
    }

    /// A chat with no title from the server shows "Sesión" or "Session" in the
    /// app's language: the fallback is stored in the chat when it is created,
    /// so switching language did not change it.
    private func localizedChatTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "Sesión" || trimmed == "Session" {
            return t("Sesión", "Session")
        }
        return title
    }

    func closeTab(_ id: UUID, terminate: Bool = false) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let item = tabs[index]

        if case .terminal(let ptyID, _) = item.tab {
            let session = terminals[ptyID]
            session?.close(terminate: terminate, client: client)
            terminals[ptyID] = nil
        }

        if case .ssh(let profile) = item.tab {
            sshSessions[profile.id]?.close(terminate: true, client: nil)
            sshSessions[profile.id] = nil
            if !sshServers.contains(where: { $0.id == profile.id }) {
                Keychain.delete(account: profile.keychainAccount)
            }
        }

        if case .harness(let conversationID, _) = item.tab {
            harnessChats[conversationID]?.stop()
            harnessChats[conversationID] = nil
            TurnNotifier.shared.clear(key: CompletionSource.harnessKey(conversationID: conversationID))
        }

        if case .localChat(let conversationID, _) = item.tab {
            TurnNotifier.shared.clear(key: CompletionSource.localModelKey(conversationID: conversationID))
        }

        browsers[id] = nil
        files[id] = nil
        tabs.remove(at: index)

        if activeTabID == id {
            if tabs.isEmpty {
                activeTabID = nil
            } else {
                activeTabID = tabs[min(index, tabs.count - 1)].id
            }
            // The tab that takes over cannot be the split pane at the same
            // time: it would be drawn twice, one pane beside the other.
            if splitTabID == activeTabID { splitTabID = nil }
            TurnNotifier.shared.setVisibleChat(visibleNotificationKey(for: activeTab?.tab))
        }
        if splitTabID == id { splitTabID = nil }

        persist()
    }

    func setSplit(_ id: UUID?) {
        guard let id, let item = tab(id), item.id != activeTabID else {
            splitTabID = nil
            persist()
            return
        }
        ensureReady(item)
        splitTabID = id
        persist()
    }

    // MARK: - Create

    func newChat() async {
        guard let client else {
            setLastError { L("Configura el servidor en Ajustes.", "Set up the server in Settings.") }
            return
        }

        do {
            // La sesión nueva nace ya con el último agente, modelo y esfuerzo
            // elegidos: `POST /api/session` los acepta, así que no llega a
            // usar los del servidor ni un instante. Si el servidor los
            // ignorara, se aplican después con sus rutas.
            let agent = lastAgentID.flatMap { isKnown(agent: $0) ? $0 : nil }
            let model = lastModel.flatMap { isKnown(model: $0) ? $0 : nil }

            let created = try await client.createSession(
                title: nil,
                directory: settings.defaultDirectory,
                agent: agent,
                model: model
            )

            let chat = ChatSessionModel(sessionID: created.id, title: created.title)
            // Lo que el servidor devuelve al crearla es ya la selección con la
            // que se ha creado: las barras la muestran desde el primer dibujo.
            chat.agentID = created.selection.agent
            chat.model = created.selection.model
            chats[created.id] = chat
            chat.onTitleChange = { [weak self] title in
                self?.applyChatTitle(title, sessionID: created.id)
            }
            chat.onTurnEnd = { [weak self] outcome in
                self?.announceTurnEnd(sessionID: created.id, outcome: outcome)
            }
            connectQuestionAlerts(chat)
            chat.onTurnStarted = {
                TurnNotifier.shared.clear(sessionID: created.id)
            }

            let item = TabItem(tab: .chat(sessionID: created.id))
            addsTab(item)
            await chat.refreshInfo(client: client)
            await applyLastSelection(to: chat, always: true)
        } catch {
            setLastError { ErrorText.localized(error) }
        }
    }

    /// The server's default folder (its `cwd`), for when the configured one
    /// does not exist there. The server answers 500 if the location does not
    /// resolve.
    func serverDirectory(client: OpenCodeClient? = nil) async -> String? {
        if let serverDirectoryCache { return serverDirectoryCache }

        guard let client = client ?? self.client else { return nil }

        if let value = try? await client.defaultDirectory(), !value.isEmpty {
            serverDirectoryCache = value
            return value
        }

        return nil
    }

    /// `true` if the server can open that absolute folder.
    func directoryExists(_ directory: String, client: OpenCodeClient) async -> Bool {
        if let known = knownDirectories[directory] { return known }

        let exists = (try? await client.listFiles(path: "", directory: directory)) != nil
        knownDirectories[directory] = exists
        return exists
    }

    /// Directory sent to the server: the requested one if it exists there;
    /// otherwise its own, because a missing folder makes it answer 500.
    func resolveDirectory(_ requested: String) async -> String {
        let trimmed = requested.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let client else { return trimmed }

        if trimmed.hasPrefix("/"), await directoryExists(trimmed, client: client) {
            return trimmed
        }

        if let fallback = await serverDirectory(client: client) {
            return fallback
        }

        return trimmed
    }

    /// PTYs whose shell is being replaced by `restartTerminal`, so a second
    /// tap does not create two terminals for the same tab.
    private var restartingPTYs: Set<String> = []

    func newTerminal(cwd: String? = nil, title: String? = nil) async {
        guard let client else {
            setLastError { L("Configura el servidor en Ajustes.", "Set up the server in Settings.") }
            return
        }

        let requested = (cwd ?? settings.defaultDirectory)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let directory = await resolveDirectory(requested)
        let name = title ?? terminalTitle(for: directory)

        do {
            let info = try await createTerminal(client: client, directory: directory, title: name)
            let effectiveCwd = info.cwd.isEmpty ? directory : info.cwd

            let session = TerminalSession(
                ptyID: info.id,
                cwd: effectiveCwd,
                title: info.title,
                info: info
            )
            session.connect(client: client)
            terminals[info.id] = session

            addsTab(TabItem(tab: .terminal(ptyID: info.id, cwd: effectiveCwd)))
        } catch {
            setLastError { ErrorText.localized(error) }
        }
    }

    /// Opens a terminal that connects directly from the phone to the device
    /// over SSH, with the host, user and password entered in the sheet. The
    /// password is kept in the Keychain so the tab reconnects after the app
    /// is opened again. With `save` the server is also kept in the saved SSH
    /// servers, with its password.
    func newSSHTerminal(
        profile: SSHProfile,
        password: String,
        save: Bool = false
    ) {
        let stored = save ? saveSSHServer(profile) : profile
        Keychain.save(password, account: stored.keychainAccount)
        let session = TerminalSession(profile: stored, password: password)
        sshSessions[stored.id] = session
        addsTab(TabItem(tab: .ssh(profile: stored)))
        session.connectSSH()
    }

    /// Opens a terminal with a saved SSH server: the password comes from the
    /// Keychain.
    func openSSHTerminal(_ profile: SSHProfile) {
        let password = Keychain.load(account: profile.keychainAccount)
        newSSHTerminal(profile: profile, password: password, save: false)
    }

    /// Saves an SSH server and its password in the Keychain.
    @discardableResult
    func saveSSHServer(_ profile: SSHProfile) -> SSHProfile {
        let stored = SSHProfileStore.upsert(profile)
        sshServers = SSHProfileStore.load()
        return stored
    }

    /// Forgets a saved SSH server. Its password is removed from the Keychain
    /// only when no open tab is using it.
    func removeSSHServer(_ profile: SSHProfile) {
        SSHProfileStore.remove(id: profile.id)
        sshServers = SSHProfileStore.load()
        if !tabs.contains(where: { $0.tab.sshProfile?.id == profile.id }) {
            Keychain.delete(account: profile.keychainAccount)
        }
    }

    /// Reconnects a direct SSH terminal in the same tab and scrollback.
    func reconnectSSH(_ profileID: UUID) {
        sshSessions[profileID]?.reconnectSSH()
    }

    /// Restarts a terminal's shell in the same tab, keeping its folder, title
    /// and place. The old PTY is terminated once the new one exists; if the
    /// new one cannot be created, the tab is left as it was. A tab closed
    /// while the new PTY is being made terminates the new one too.
    func restartTerminal(_ ptyID: String) async {
        guard let client else {
            setLastError { L("Configura el servidor en Ajustes.", "Set up the server in Settings.") }
            return
        }
        guard !restartingPTYs.contains(ptyID) else { return }
        guard let item = tabs.first(where: { $0.tab.terminalPtyID == ptyID }),
              case .terminal(_, let tabCwd) = item.tab
        else {
            return
        }

        restartingPTYs.insert(ptyID)
        defer { restartingPTYs.remove(ptyID) }

        let old = terminals[ptyID]
        let oldCwd = (old?.cwd ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let directory = oldCwd.isEmpty
            ? tabCwd.trimmingCharacters(in: .whitespacesAndNewlines)
            : oldCwd
        let oldTitle = (old?.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let name = oldTitle.isEmpty ? title(for: item) : oldTitle

        do {
            let info = try await createTerminal(client: client, directory: directory, title: name)
            let newCwd = info.cwd.isEmpty ? directory : info.cwd

            // The user may have closed the tab while the new PTY was made.
            guard let index = tabs.firstIndex(where: { $0.id == item.id }) else {
                if info.backend.isPersistent {
                    try? await client.deletePersistentPTY(id: info.id)
                } else {
                    try? await client.deletePTY(id: info.id, directory: newCwd)
                }
                return
            }

            let session = TerminalSession(
                ptyID: info.id,
                cwd: newCwd,
                title: info.title,
                info: info
            )
            session.connect(client: client)

            if let old {
                old.close(terminate: true, client: client)
            } else {
                // The tab was restored with no session yet: its old PTY is
                // still terminated by the identifier the tab keeps.
                let oldBackend = TerminalBackend.detect(ptyID: ptyID)
                let oldDirectory = oldCwd.isEmpty ? tabCwd : oldCwd
                Task {
                    if oldBackend.isPersistent {
                        try? await client.deletePersistentPTY(id: ptyID)
                    } else {
                        try? await client.deletePTY(id: ptyID, directory: oldDirectory)
                    }
                }
            }

            terminals[ptyID] = nil
            terminals[info.id] = session
            tabs[index] = tabs[index].replacingTerminal(ptyID: info.id, cwd: newCwd)
            persist()
        } catch {
            setLastError { ErrorText.localized(error) }
        }
    }

    func newBrowser(rawURL: String) {
        let fallback = settings.normalizedBaseURL?.absoluteString ?? "http://0.0.0.0:3000"
        let candidate = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = candidate.isEmpty ? fallback : candidate

        guard let url = BrowserURL.normalize(value) else {
            setLastError {
                L(
                    "La dirección del navegador no es válida.",
                    "The browser address is not valid."
                )
            }
            return
        }

        let item = TabItem(tab: .browser(url: url.absoluteString, title: ""))
        browsers[item.id] = BrowserModel(url: url.absoluteString)
        addsTab(item)
    }

    /// Address of the server's web UI, where its configuration is.
    ///
    /// With `tailscale serve` the server is published over HTTPS under the
    /// MagicDNS name (`machine.tailnet.ts.net`), so a saved `http://…ts.net`
    /// is opened over HTTPS to avoid the 404 of the wrong port.
    var serverWebUIAddress: String? {
        guard let base = settings.normalizedBaseURL else { return nil }

        let host = base.host ?? ""
        let isMagicDNS = host.lowercased().hasSuffix(".ts.net")
        let isPlainHTTP = base.scheme?.lowercased() == "http"

        if isMagicDNS, isPlainHTTP {
            return "https://" + host
        }
        return base.absoluteString
    }

    /// Opens OpenCode's configuration in a browser tab. If the tab for that
    /// server is already open —even after navigating to another path inside
    /// it— it goes back to that tab instead of opening a second one.
    func openServerWebUI() {
        guard let address = serverWebUIAddress else {
            setLastError {
                L(
                    "La dirección del servidor no es válida. Revísala en Ajustes.",
                    "The server address is not valid. Check it in Settings."
                )
            }
            return
        }

        if let id = BrowserTabMatcher.existingTabID(for: address, in: tabs) {
            activeSection = .work
            selectTab(id)
            return
        }

        newBrowser(rawURL: address)
    }

    /// Opens a web link from an answer or a document in the app's browser. A
    /// tab already showing that exact page is brought back; otherwise a new
    /// browser tab opens. Non-web links keep the system handler.
    @discardableResult
    func openLinkInBrowser(_ url: URL) -> OpenURLAction.Result {
        guard let normalized = BrowserURL.normalize(url.absoluteString) else {
            return .systemAction
        }
        if let id = BrowserTabMatcher.exactTabID(for: normalized.absoluteString, in: tabs) {
            activeSection = .work
            selectTab(id)
            return .handled
        }
        newBrowser(rawURL: normalized.absoluteString)
        return .handled
    }

    /// Reopens the terminals that are still alive on the server and are not
    /// already in a tab.
    func reopenLiveTerminals() async {
        guard let client else { return }

        var directories = Set<String>()
        let configured = settings.defaultDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty {
            directories.insert(await resolveDirectory(configured))
        }
        for item in tabs {
            if let cwd = item.tab.terminalCwd, !cwd.isEmpty {
                directories.insert(cwd)
            }
        }

        var opened = Set(tabs.compactMap { $0.tab.terminalPtyID })

        // Persistent terminals (OpenCode 2.2): they live in the session the
        // app uses for them, not in a specific folder.
        if let host = await terminalHostSession(
            client: client,
            directory: await resolveDirectory(configured),
            create: false
        ), let infos = try? await client.persistentPTYs(sessionID: host) {
            for info in infos where info.isRunning && !opened.contains(info.id) {
                let session = TerminalSession(
                    ptyID: info.id,
                    cwd: info.cwd,
                    title: info.title,
                    info: info
                )
                session.connect(client: client)
                terminals[info.id] = session
                tabs.append(TabItem(tab: .terminal(ptyID: info.id, cwd: info.cwd)))
                opened.insert(info.id)
            }
        }

        for directory in directories {
            guard let infos = try? await client.listPTYs(directory: directory) else { continue }

            for info in infos where info.isRunning && !opened.contains(info.id) {
                let session = TerminalSession(
                    ptyID: info.id,
                    cwd: info.cwd,
                    title: info.title,
                    info: info
                )
                session.connect(client: client)
                terminals[info.id] = session
                tabs.append(TabItem(tab: .terminal(ptyID: info.id, cwd: info.cwd)))
                opened.insert(info.id)
            }
        }

        persist()
    }

    private func terminalTitle(for directory: String) -> String {
        let name = (directory as NSString).lastPathComponent
        return name.isEmpty ? "Terminal" : name
    }

    // MARK: - Chat actions

    func sendPrompt(sessionID: String) async {
        guard let client, let chat = chats[sessionID] else { return }

        // A known slash command runs on the server instead of being sent as
        // a message to the agent.
        if let command = matchCommand(in: chat.draft) {
            switch command.name.lowercased() {
            case "compact":
                await compact(sessionID: sessionID)
                return

            case "new":
                chat.draft = ""
                await newChat()
                return

            default:
                await chat.run(command: command, client: client)
                // A server command (for example `/init`) can start a turn:
                // the thread is read even if the event stream does not
                // announce it.
                scheduleRefresh(sessionID: sessionID)
                return
            }
        }

        await chat.send(client: client)

        // Even if the event stream is slow to announce the start —or misses
        // the end—, the thread is polled: its process is seen from the first
        // moment and its answer arrives without sending another prompt.
        if chat.status.isRunning || chat.status.isAwaitingPermission
            || chat.isAwaitingResult || chat.hasPendingSubagents {
            scheduleRefresh(sessionID: sessionID)
        }
    }

    /// Compacts the conversation: `POST /api/session/{id}/compact` with the
    /// body `{"delivery": "steer"}`. Used by the `/compact` command and the
    /// header's context menu.
    func compact(sessionID: String) async {
        guard let client, let chat = chats[sessionID] else { return }
        await chat.compact(client: client)
        if chat.status.isRunning || chat.hasPendingSubagents {
            scheduleRefresh(sessionID: sessionID)
        }
    }

    /// OpenCode commands that `/api/command` does not publish but the app can
    /// run (compact) or resolve (new session). The server's own commands win on
    /// duplicates: todo lo que ofrece el servidor se lee directamente de
    /// `GET /api/command`; esto solo rellena los habituales de 2.4.3 si el
    /// servidor no los publica.
    static let builtInCommands: [SlashCommand] = [
        SlashCommand(
            name: "new",
            description: L("Nueva sesión", "New session")
        ),
        SlashCommand(
            name: "sessions",
            description: L("Sesiones del servidor", "Server sessions")
        ),
        SlashCommand(
            name: "models",
            description: L("Modelos disponibles", "Available models")
        ),
        SlashCommand(
            name: "agents",
            description: L("Agentes disponibles", "Available agents")
        ),
        SlashCommand(
            name: "undo",
            description: L("Deshacer el último mensaje", "Undo the last message")
        ),
        SlashCommand(
            name: "redo",
            description: L("Rehacer lo deshecho", "Redo")
        ),
        SlashCommand(
            name: "editor",
            description: L("Abrir el editor del mensaje", "Open the message editor")
        ),
        SlashCommand(
            name: "compact",
            description: L("Compactar la conversación", "Compact the conversation")
        ),
        SlashCommand(
            name: "highlights",
            description: L("Novedades de la versión", "Release highlights")
        ),
        SlashCommand(
            name: "btw",
            description: L("Pregunta al hilo", "Ask about the thread")
        ),
        SlashCommand(
            name: "diff",
            description: L("Ver los cambios", "Show the diff")
        ),
        SlashCommand(
            name: "theme",
            description: L("Elegir el tema", "Choose the theme")
        ),
        SlashCommand(
            name: "help",
            description: L("Ayuda", "Help")
        ),
        SlashCommand(
            name: "connect",
            description: L("Conectar un proveedor", "Connect a provider")
        ),
        SlashCommand(
            name: "automation",
            description: L("Automatización", "Automation")
        )
    ]

    /// The server's commands plus the app's own, without duplicates.
    var allCommands: [SlashCommand] {
        var seen: Set<String> = []
        let merged = (commands + Self.builtInCommands).filter { command in
            seen.insert(command.name.lowercased()).inserted
        }
        return merged.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Finds the command the composer text starts with (`/init …`).
    func matchCommand(in draft: String) -> SlashCommand? {
        SlashCommand.match(draft: draft, commands: allCommands)
    }

    /// Changes the session's model (with its power level) and applies it to
    /// the next turns on the server.
    func selectModel(_ ref: ModelRef, sessionID: String) async {
        guard let client, let chat = chats[sessionID] else { return }
        await chat.switchModel(ref, client: client)
        if chat.lastError == nil { lastModel = ref }
    }

    /// Changes the session's agent.
    func selectAgent(_ agentID: String, sessionID: String) async {
        guard let client, let chat = chats[sessionID] else { return }
        await chat.switchAgent(agentID, client: client)
        if chat.lastError == nil { lastAgentID = agentID }
    }

    func interrupt(sessionID: String) async {
        guard let client else { return }
        do {
            try await client.interrupt(sessionID: sessionID)
        } catch {
            setLastError { ErrorText.localized(error) }
        }
    }

    func reply(permission: PermissionRequest, reply: String) async {
        guard let client, let chat = chats[permission.sessionID] else { return }
        await chat.reply(permission: permission, reply: reply, client: client)
        if !chat.permissions.contains(where: { $0.id == permission.id }) {
            PermissionNotifier.shared.clear(id: permission.id)
        }
        // Contestado el permiso, el turno sigue: se vuelve a leer aunque el
        // flujo de eventos no lo anuncie.
        if chat.status.isRunning || chat.isAwaitingResult || chat.hasPendingSubagents {
            scheduleRefresh(sessionID: chat.sessionID)
        }
    }

    /// Turns the permission notifications on or off from Settings. Turning them
    /// off withdraws the ones already posted.
    func setNotifiesPermissions(_ value: Bool) {
        notifiesPermissions = value
        PermissionNotifier.shared.setEnabled(value)
    }

    /// Turns the end-of-turn notifications on or off from Settings; turning
    /// them on asks iOS for permission, as the permissions' switch does.
    func setNotifiesTurns(_ value: Bool) {
        notifiesTurns = value
        TurnNotifier.storeEnabled(value)
        if value { TurnNotifier.shared.prepare() }
    }

    // MARK: - Sessions

    /// Opens a session that already exists on the server, or focuses its tab if it is already open.
    func openChat(_ session: ServerSession) {
        if let existing = tabs.first(where: { $0.tab.chatSessionID == session.id }) {
            selectTab(existing.id)
            return
        }

        let chat = ChatSessionModel(sessionID: session.id, title: session.title)
        chats[session.id] = chat
        if let parentID = session.parentID {
            subagents.link(
                child: session.id,
                parent: parentID,
                fork: session.isFork,
                title: session.title,
                agent: session.selection.agent,
                at: Date()
            )
            recordSubagentLinks()
        }
        chat.onTitleChange = { [weak self] title in
            self?.applyChatTitle(title, sessionID: session.id)
        }
        chat.onTurnEnd = { [weak self] outcome in
            self?.announceTurnEnd(sessionID: session.id, outcome: outcome)
        }
        connectQuestionAlerts(chat)
        chat.onTurnStarted = {
            TurnNotifier.shared.clear(sessionID: session.id)
        }

        addsTab(TabItem(tab: .chat(sessionID: session.id)))
    }

    /// Opens the session a notification points at, or focuses its tab if it is
    /// already open. The session is read from the server when the app does not
    /// know it yet (it was opened from a notification, say).
    func openSession(_ sessionID: String) async {
        if let existing = tabs.first(where: { $0.tab.chatSessionID == sessionID }) {
            activeSection = .work
            selectTab(existing.id)
            Haptics.tap()
            return
        }

        guard let client, let session = try? await client.session(id: sessionID) else {
            return
        }

        activeSection = .work
        openChat(session)
    }

    /// Focuses or opens the child session of a subagent tapped in the bar.
    /// Never switches server and never replaces the parent tab.
    func openSubagent(sessionID: String, title: String?, parentID: String? = nil) async {
        if let parentID,
           subagents.entries[sessionID]?.parentID == parentID {
            recordSubagentLinks()
        }

        if let existing = tabs.first(where: { $0.tab.chatSessionID == sessionID }) {
            activeSection = .work
            selectTab(existing.id)
            Haptics.tap()
            return
        }

        if let client, let session = try? await client.session(id: sessionID) {
            activeSection = .work
            openChat(session)
            return
        }

        guard let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedTitle.isEmpty
        else {
            return
        }

        activeSection = .work
        openChat(ServerSession(
            id: sessionID,
            title: trimmedTitle,
            updated: Date().timeIntervalSince1970 * 1000
        ))
    }

    /// Where the back button of a subagent tab goes: the top-most main-agent
    /// ancestor, or nil for roots, forks and unknown sessions.
    func subagentBackTarget(for sessionID: String) -> String? {
        subagentParentLinks.backTarget(of: sessionID)
    }

    /// Returns from a subagent tab to its top-most main-agent tab. The back
    /// button never mutates or closes the child tab or chat, never switches
    /// server and adds no parent lookup request of its own.
    func backToMainAgent(sessionID: String) {
        guard let target = subagentBackTarget(for: sessionID) else { return }

        if let existing = tabs.first(where: { $0.tab.chatSessionID == target }) {
            activeSection = .work
            selectTab(existing.id)
            Haptics.tap()
            return
        }

        Haptics.tap()
        Task { await openSession(target) }
    }

    /// Deletes a server session. If it is open in a tab, the tab is closed;
    /// if it fails, the reason is left in `lastError`.
    @discardableResult
    func deleteSession(_ session: ServerSession) async -> Bool {
        guard let client else {
            setLastError { L("Configura el servidor en Ajustes.", "Set up the server in Settings.") }
            return false
        }

        do {
            try await client.deleteSession(id: session.id)
        } catch let error as OpenCodeClientError {
            // If it no longer existed (for example, deleted from the
            // computer), the result is what the user wanted: not a failure.
            if case .http(let code, _) = error, code == 404 {
                // Carry on: it is removed from the tabs and the list.
            } else {
                setLastError {
                    L(
                        "No se pudo borrar la sesión: \(ErrorText.localized(error))",
                        "Could not delete the session: \(ErrorText.localized(error))"
                    )
                }
                return false
            }
        } catch {
            setLastError {
                L(
                    "No se pudo borrar la sesión: \(ErrorText.localized(error))",
                    "Could not delete the session: \(ErrorText.localized(error))"
                )
            }
            return false
        }

        if let item = tabs.first(where: { $0.tab.chatSessionID == session.id }) {
            closeTab(item.id)
        }
        chats[session.id] = nil
        ChatMessageCache().remove(sessionID: session.id)
        subagentSyncs.remove(session.id)
        PermissionNotifier.shared.clear(sessionID: session.id)
        return true
    }

    /// Reloads a chat from the server (pull down in the tab).
    func reloadChat(_ sessionID: String) async {
        guard let client, let chat = chats[sessionID] else { return }

        await chat.refresh(client: client)
        await chat.refreshPermissions(client: client)
    }

    func dismissError() {
        clearLastError()
    }

    /// Shows an error and keeps how to say it again, so a change of language
    /// rewrites its text.
    private func setLastError(_ message: @escaping () -> String) {
        lastErrorSource = message
        lastError = message()
    }

    /// Clears the visible error and the message kept behind it.
    private func clearLastError() {
        lastErrorSource = nil
        if lastError != nil { lastError = nil }
    }

    // MARK: - Servers

    /// Switches to another server: saves the current one's tabs, closes its
    /// connections and restores the new one's tabs.
    func switchServer(to id: UUID) async {
        guard let bookmark = servers.first(where: { $0.id == id }) else { return }

        persist()
        tearDownRuntime()

        activeServerID = id
        ServerBookmarksStorage.saveActiveID(id)
        settings = bookmark.connectionSettings
        password = Keychain.load(account: bookmark.keychainAccount)
        SettingsStorage.save(settings)
        updateBookmark(id) { $0.lastUsed = Date() }
        PermissionNotifier.shared.configure(serverName: bookmark.displayName)

        loadWorkspace()
        await connect()
    }

    /// Adds a server read from a QR or the form, or updates the one that
    /// already exists with the same address and user, and connects to it.
    func addServer(_ pairing: ServerPairing) async {
        let id: UUID

        if let existing = servers.first(where: {
            $0.baseURL == pairing.baseURL && $0.username == pairing.username
        }) {
            id = existing.id
            updateBookmark(id) { bookmark in
                if !pairing.name.isEmpty {
                    bookmark.name = pairing.name
                }
                if !pairing.directory.isEmpty {
                    bookmark.defaultDirectory = pairing.directory
                }
            }
        } else {
            let bookmark = ServerBookmark(
                name: pairing.name,
                baseURL: pairing.baseURL,
                username: pairing.username,
                defaultDirectory: pairing.directory
            )
            servers.append(bookmark)
            ServerBookmarksStorage.save(servers)
            id = bookmark.id
        }

        // A QR without a password does not erase the one already saved.
        if let bookmark = servers.first(where: { $0.id == id }), pairing.hasPassword {
            Keychain.save(pairing.password, account: bookmark.keychainAccount)
        }

        // The /auth/connect/<code> link is redeemed before connecting: it
        // leaves the session cookie that HTTP and the WebSockets use later.
        // The code expires in five minutes and the base address alone returns
        // 404.
        var handshakeError: Error?
        if pairing.hasConnectCode {
            do {
                try await PairingHandshake.redeem(pairing.connectURL)
            } catch {
                handshakeError = error
            }
        }

        await switchServer(to: id)

        if let handshakeError {
            connectionFailure = handshakeError
            connection = .failed(ErrorText.localized(handshakeError))
            setLastError { ErrorText.localized(handshakeError) }
        }
    }

    /// Forgets a server: deletes its password, its session cookies and its workspace.
    func removeServer(_ id: UUID) async {
        guard let bookmark = servers.first(where: { $0.id == id }) else { return }
        if bookmark.isDemo {
            cleanupLocalDemo()
        }

        if let base = bookmark.connectionSettings.normalizedBaseURL {
            PairingHandshake.clearSessionCookies(for: base)
        }
        Keychain.delete(account: bookmark.keychainAccount)
        WorkspaceStorage.remove(for: id)
        servers.removeAll { $0.id == id }
        ServerBookmarksStorage.save(servers)
        if bookmark.isDemo {
            stopDemoServer()
        }

        guard activeServerID == id else { return }

        tearDownRuntime()
        activeServerID = nil
        ServerBookmarksStorage.saveActiveID(nil)

        if let next = servers.first {
            await switchServer(to: next.id)
        } else {
            settings = ConnectionSettings()
            password = ""
            connectionFailure = nil
            connection = .unknown
        }
    }

    /// `opencode://pair…` link opened from the iPhone camera or from another
    /// app: the server is registered directly. `opencode://session/<id>` is the
    /// link the turn's Live Activity carries: it brings the app back and shows
    /// the chat that turn belongs to.
    func handle(url: URL) async {
        if url.scheme == "opencode", url.host == "session" {
            let sessionID = url.lastPathComponent

            // La tarjeta del turno que ya ha terminado se retira al abrirla
            // —o al pulsarla, que lleva aquí— y su aviso también.
            TurnLiveActivity.shared.dismissFinished()
            TurnNotifier.shared.clear(sessionID: sessionID)

            Task { await openSession(sessionID) }
            return
        }

        // `opencode://demo` opens the built-in demo, the same as its button
        // on the first screen: a link from Notes or a Shortcut can bring it
        // up without looking for the button.
        if url.scheme == "opencode", url.host == "demo" {
            await startDemo()
            return
        }

        guard let pairing = ServerPairing.parse(url.absoluteString) else {
            setLastError { L("El enlace no es de OpenCode.", "The link is not an OpenCode one.") }
            return
        }

        await addServer(pairing)

        if case .connected = connection {
            Haptics.success()
        }
    }

    private func updateActiveBookmark(_ change: (inout ServerBookmark) -> Void) {
        guard let activeServerID else { return }
        updateBookmark(activeServerID, change)
    }

    private func updateBookmark(_ id: UUID, _ change: (inout ServerBookmark) -> Void) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        change(&servers[index])
        ServerBookmarksStorage.save(servers)
    }

    /// Stops the thread polling of every chat. Switching server or changing its
    /// address leaves nothing to poll: the tasks used to stay alive against the
    /// previous server.
    private func stopRefreshes() {
        for task in refreshTasks.values {
            task.cancel()
        }
        refreshTasks = [:]
    }

    /// Closes everything that depends on the previous server before switching.
    private func tearDownRuntime() {
        eventStream?.stop()
        eventStream = nil
        eventsConnected = false

        stopRefreshes()
        catalogRefreshTask?.cancel()
        catalogRefreshTask = nil
        lastCatalogLoad = nil
        recoveryRetryTask?.cancel()
        recoveryRetryTask = nil
        finishBackgroundGrace()
        finishTurnBackgroundTask()
        recovery = ConnectionRecovery()
        recoveryFailure = nil

        for session in terminals.values {
            session.disconnect()
        }
        terminals = [:]
        for session in sshSessions.values {
            session.disconnect()
        }
        sshSessions = [:]
        chats = [:]
        subagentSyncs = []
        subagents = SubagentTracker()
        subagentParentLinks = SubagentParentLink()
        browsers = [:]
        files = [:]
        serverDirectoryCache = nil
        knownDirectories = [:]
        models = []
        agents = []
        commands = []

        tabs = []
        activeTabID = nil
        splitTabID = nil
        serverVersion = nil
        supportsPersistentPTY = false
        terminalHostSessionID = nil
        clearLastError()
    }

    private func loadWorkspace() {
        let state = WorkspaceStorage.load(for: activeServerID)
        tabs = state?.tabs ?? []
        activeTabID = existingTabID(state?.activeTabID) ?? tabs.first?.id
        splitTabID = existingTabID(state?.splitTabID)

        // Only the visible panes are prepared here. Other restored tabs are
        // created when selected or when the background refresh reaches them,
        // so their caches are not read during launch.
        if let active = activeTab {
            ensureReady(active)
        }
        if let split = splitCompanion {
            ensureReady(split)
        }
    }

    private func existingTabID(_ id: UUID?) -> UUID? {
        guard let id, tabs.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    // MARK: - Built-in demo

    /// Uses the built-in demo: starts its server on the device, saves it as a
    /// server marked as the demo and connects to it. The first time it opens
    /// the sample chat, so every feature is seen at once with no computer.
    func startDemo() async {
        guard let url = await ensureDemoServer() else { return }

        let base = url.absoluteString
        let name = t("Demo local", "Local demo")
        let directory = DemoServer.projectDirectory

        let id: UUID
        if let existing = servers.first(where: { $0.isDemo }) {
            id = existing.id
            updateBookmark(id) { bookmark in
                bookmark.name = name
                bookmark.baseURL = base
                bookmark.username = "demo"
                bookmark.defaultDirectory = directory
                bookmark.filesDirectory = directory
                bookmark.isDemo = true
            }
        } else {
            let bookmark = ServerBookmark(
                name: name,
                baseURL: base,
                username: "demo",
                defaultDirectory: directory,
                filesDirectory: directory,
                isDemo: true
            )
            servers.append(bookmark)
            ServerBookmarksStorage.save(servers)
            id = bookmark.id
        }

        await switchServer(to: id)

        if tabs.isEmpty, case .connected = connection {
            await openSession(DemoServer.welcomeSessionID)
        }
    }

    /// The demo server gets a free loopback port each launch: a browser tab
    /// saved for the demo is moved to the new port so it is not left blank.
    private func moveDemoBrowserTabs(from oldBase: String, to newBase: String) {
        guard let old = URL(string: oldBase), let new = URL(string: newBase),
              let newPort = new.port, old.port != newPort
        else {
            return
        }

        var changed = false
        for index in tabs.indices {
            guard case .browser(let address, let title) = tabs[index].tab,
                  let current = URL(string: address),
                  current.host == "127.0.0.1" || current.host == "localhost"
            else {
                continue
            }

            var components = URLComponents(url: current, resolvingAgainstBaseURL: false)
            components?.host = new.host
            components?.port = newPort
            components?.scheme = new.scheme
            guard let updated = components?.url else { continue }

            tabs[index].tab = .browser(url: updated.absoluteString, title: title)
            browsers[tabs[index].id]?.load(updated)
            changed = true
        }

        if changed { persist() }
    }

    /// Address of the demo's page for the browser: the demo server serves a
    /// small page explaining what can be tried.
    var demoWebAddress: String? {
        guard isDemoServer, let base = settings.normalizedBaseURL else { return nil }
        return base.absoluteString
    }

    /// Leaves the demo: switches to another saved server or, if there is none,
    /// forgets it and goes back to the first screen. The real servers and
    /// their passwords are not touched.
    func exitDemo() async {
        if let next = servers.first(where: { !$0.isDemo }) {
            cleanupLocalDemo()
            await switchServer(to: next.id)
            return
        }

        if let demo = servers.first(where: { $0.isDemo }) {
            cleanupLocalDemo()
            await removeServer(demo.id)
        }
        activeSection = .work
    }

    /// Rebinds the demo loopback server after suspension and keeps the saved
    /// demo server/local demo endpoint in step with its new port. A start
    /// failure during recovery is fed as a quiet `.offline` failure.
    @discardableResult
    private func reconcileDemoRuntime() async -> Bool {
        guard isDemoServer || localEndpoints.contains(where: { $0.isDemo }) else {
            return false
        }
        let previousBase = settings.baseURL
        guard let url = await ensureDemoServer(reportError: false) else {
            let failure = MessageError(
                spanish: "No se pudo iniciar la demo integrada.",
                english: "Could not start the built-in demo."
            )
            recoveryFailure = failure
            applyRecovery(recovery.connectionFailed(.offline, at: Date()))
            return false
        }
        let base = url.absoluteString
        if base != previousBase {
            if isDemoServer {
                settings.baseURL = base
                settings.username = "demo"
                settings.defaultDirectory = DemoServer.projectDirectory
                settings.filesDirectory = DemoServer.projectDirectory
                SettingsStorage.save(settings)
                updateActiveBookmark { bookmark in
                    bookmark.baseURL = base
                    bookmark.username = "demo"
                    bookmark.defaultDirectory = DemoServer.projectDirectory
                    bookmark.filesDirectory = DemoServer.projectDirectory
                    bookmark.isDemo = true
                }
                moveDemoBrowserTabs(from: previousBase, to: base)
            }
            installLocalDemo(baseURL: base)
        }
        return true
    }

    /// Starts the demo server on the loopback interface (or reuses the one
    /// already running) and returns its address.
    private func ensureDemoServer(reportError: Bool = true) async -> URL? {
        let server = demoServer ?? DemoServer()
        demoServer = server

        do {
            let url = try await server.start()
            demoBaseURL = url
            installLocalDemo(baseURL: url.absoluteString)
            return url
        } catch {
            guard reportError else { return nil }
            let message = ErrorText.localized(error)
            setLastError {
                L(
                    "No se pudo iniciar la demo integrada: \(message)",
                    "Could not start the built-in demo: \(message)"
                )
            }
            return nil
        }
    }

    private func stopDemoServer() {
        demoServer?.stop()
        demoServer = nil
        demoBaseURL = nil
    }

    // MARK: - Persistence

    func persist() {
        guard let activeServerID else { return }

        let state = WorkspaceState(
            tabs: tabs,
            activeTabID: activeTabID,
            splitTabID: splitTabID
        )
        WorkspaceStorage.save(state, for: activeServerID)
    }
}
