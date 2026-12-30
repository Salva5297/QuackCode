import SwiftUI
import UIKit

/// The app's sections. They live in a native `TabView`: on the iPhone Duo the
/// system places that bar in the vertical rail on the right, below the time,
/// Wi-Fi, signal and battery. Each section's actions are declared with
/// `.toolbar`, so they go up to the rail too; the custom chrome (the chat tab
/// strip) never moves.
enum RootSection: Hashable {
    case work
    case files
    case server
    case settings
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var showPair = false
    @State private var showSessions = false
    @State private var showBrowserPrompt = false
    @State private var showSSHPrompt = false
    @State private var showServers = false
    @State private var showLocalServers = false
    @State private var showHarnessBoard = false
    @State private var showGitCLI = false
    @State private var showHarnessConnections = false
    @State private var newBrowserURL = ""

    var body: some View {
        GeometryReader { proxy in
            let mode = LayoutMode.resolve(
                width: proxy.size.width,
                height: proxy.size.height,
                compactWidth: sizeClass == .compact
            )

            TabView(selection: $model.activeSection) {
                SwiftUI.Tab(model.t("Sesión", "Session"), systemImage: "bubble.left.and.text.bubble.right", value: RootSection.work) {
                    sessionSection(mode: mode)
                }

                SwiftUI.Tab(model.t("Archivos", "Files"), systemImage: "folder", value: RootSection.files) {
                    FilesPane()
                }

                SwiftUI.Tab(model.t("Servidor", "Server"), systemImage: "network", value: RootSection.server) {
                    ServerPane(
                        onPair: { showPair = true },
                        onSettings: { model.activeSection = .settings }
                    )
                }

                SwiftUI.Tab(model.t("Ajustes", "Settings"), systemImage: "slider.horizontal.3", value: RootSection.settings) {
                    SettingsView(embedded: true, onOpenGitCLI: { hostID in
                        openGitCLI(hostID: hostID)
                    })
                }
            }
            .duoSidebarTabBar()
        }
        // A tap anywhere that does not receive the keyboard (neither a text
        // field nor the terminal) dismisses it. It lives here, at the root, so
        // it is always installed, also over the navigation bar.
        .tapOutsideDismissesKeyboard()
        .onChange(of: scenePhase) { _, phase in
            model.handleScenePhase(phase)
        }
        .onOpenURL { url in
            Task { await model.handle(url: url) }
        }
        .sheet(isPresented: $showPair) {
            PairServerSheet()
        }
        .sheet(isPresented: $showSessions) {
            SessionsSheet()
        }
        .sheet(isPresented: $showBrowserPrompt) {
            NewBrowserSheet(url: $newBrowserURL) {
                model.newBrowser(rawURL: newBrowserURL)
                newBrowserURL = ""
                showBrowserPrompt = false
            } onCancel: {
                showBrowserPrompt = false
            }
            .presentationDetents([.height(model.isDemoServer ? 370 : 230)])
            .presentationBackground(OCTheme.canvas)
        }
        .sheet(isPresented: $showSSHPrompt) {
            NewSSHSheet { profile, password, save in
                showSSHPrompt = false
                model.newSSHTerminal(profile: profile, password: password, save: save)
            } onCancel: {
                showSSHPrompt = false
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(OCTheme.canvas)
        }
        .sheet(isPresented: $showServers) {
            ServersSheet()
        }
        .sheet(isPresented: $showLocalServers) {
            LocalServersSheet()
        }
        .sheet(isPresented: $showHarnessBoard) {
            HarnessBoardSheet(onNewLocal: {
                showHarnessBoard = false
                openLocalChatEntry()
            })
        }
        .sheet(isPresented: $showGitCLI) {
            GitCLISheet()
        }
        .sheet(isPresented: $showHarnessConnections) {
            HarnessConnectionsSheet()
        }
        .background(alignment: .topLeading) {
            ShortcutLayer()
                .frame(width: 1, height: 1)
                .opacity(0.01)
        }
        .preferredColorScheme(OCTheme.isDark ? .dark : .light)
        .environment(\.openURL, OpenURLAction { url in
            model.openLinkInBrowser(url)
        })
    }

    /// Main column: the system navigation bar carries the title and the
    /// actions; below it go the sessions tab strip and the content.
    @ViewBuilder
    private func sessionSection(mode: LayoutMode) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                if model.isDemoServer {
                    demoBanner
                }

                if mode != .folded {
                    TabStripView(
                        onNewBrowser: { showBrowserPrompt = true },
                        onNewSSH: { showSSHPrompt = true },
                        onServers: { showServers = true },
                        onNewLocalChat: { openLocalChatEntry() },
                        onHarnessBoard: { showHarnessBoard = true },
                        onGitCLI: { openGitCLI(hostID: nil) },
                        onHarnesses: { showHarnessConnections = true }
                    )
                        .dismissAllKeyboardsOnTap()
                }

                if model.activeTab != nil, let issue = statusIssue {
                    statusBanner(issue)
                }

                content(mode: mode)

                if mode == .folded {
                    TabStripView(
                        compact: true,
                        onNewBrowser: { showBrowserPrompt = true },
                        onNewSSH: { showSSHPrompt = true },
                        onServers: { showServers = true },
                        onNewLocalChat: { openLocalChatEntry() },
                        onHarnessBoard: { showHarnessBoard = true },
                        onGitCLI: { openGitCLI(hostID: nil) },
                        onHarnesses: { showHarnessConnections = true }
                    )
                        .dismissAllKeyboardsOnTap()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(OCTheme.canvas)
            .navigationTitle("QuackCode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The Duo's vertical bar places these items below the status
                // indicators. They all go in the main group and carry a symbol
                // and a title: the system uses the symbol in the rail and the
                // title in the overflow menus.
                ToolbarItemGroup(placement: .topBarTrailing) {
                    serverMenu

                    Button {
                        showSessions = true
                    } label: {
                        Label(model.t("Sesiones", "Sessions"), systemImage: "list.bullet")
                    }
                    .disabled(model.activeServerID == nil)

                    Button {
                        Task { await model.connect() }
                    } label: {
                        Label(model.t("Reconectar", "Reconnect"), systemImage: "arrow.clockwise")
                    }

                    if mode == .open {
                        splitMenu
                    }
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
    }

    /// A slim notice while the built-in demo is active: the data is sample
    /// data and the way back to a real server is one tap away.
    private var demoBanner: some View {
        HStack(spacing: OCTheme.spaceS) {
            Text(model.t("Demo", "Demo"))
                .font(OCTheme.mono(10, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(OCTheme.accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                        .fill(OCTheme.accent.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                        .stroke(OCTheme.accent.opacity(0.3), lineWidth: 1)
                )

            Text(model.t(
                "Local · datos de ejemplo en tu iPhone",
                "Local · sample data on your iPhone"
            ))
            .font(OCTheme.mono(10, weight: .medium))
            .foregroundStyle(OCTheme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            Spacer(minLength: 0)

            Button(model.t("Salir", "Exit")) {
                Task { await model.exitDemo() }
            }
            .buttonStyle(OCGhostButtonStyle())
        }
        .padding(.horizontal, OCTheme.spaceM)
        .padding(.vertical, 5)
        .background(OCTheme.surface)
        .overlay(alignment: .bottom) { OCDivider() }
    }

    @ViewBuilder
    private func content(mode: LayoutMode) -> some View {
        if let active = model.activeTab {
            // The active pane always occupies the same place, also when the
            // window changes between folded, semi-open and open or when the
            // split companion comes and goes: a mode switch used to tear the
            // chat down and draw it again, so it disappeared for a moment
            // when coming back to the app.
            HStack(spacing: 1) {
                pane(active)
                    .id(active.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if mode == .open, let second = model.splitCompanion {
                    Rectangle()
                        .fill(OCTheme.borderSoft)
                        .frame(width: 1)

                    pane(second)
                        .id(second.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            emptyState
        }
    }

    @ViewBuilder
    private func pane(_ item: TabItem) -> some View {
        switch item.tab {
        case .chat(let sessionID):
            if let chat = model.chats[sessionID] {
                ChatPane(chat: chat)
                    .onAppear { model.ensureReady(item) }
            } else {
                // The chat is built on appearing too: without it the tab
                // stayed on "Preparando pestaña" and never tried again.
                loading
                    .onAppear { model.ensureReady(item) }
            }

        case .terminal(let ptyID, _):
            if let session = model.terminals[ptyID] {
                TerminalPane(session: session)
                    .onAppear { model.ensureReady(item) }
            } else {
                loading
                    .onAppear { model.ensureReady(item) }
            }

        case .ssh(let profile):
            if let session = model.sshSessions[profile.id] {
                TerminalPane(session: session)
                    .onAppear { model.ensureReady(item) }
            } else {
                loading
                    .onAppear { model.ensureReady(item) }
            }

        case .browser:
            if let browser = model.browsers[item.id] {
                BrowserPane(browser: browser) { url, title in
                    model.updateBrowserTab(id: item.id, url: url, title: title)
                }
                .onAppear { model.ensureReady(item) }
            } else {
                loading
                    .onAppear { model.ensureReady(item) }
            }

        case .file:
            if let document = model.files[item.id] {
                FilePane(document: document)
                    .onAppear { model.ensureReady(item) }
            } else {
                loading
                    .onAppear { model.ensureReady(item) }
            }

        case .localChat(let conversationID, _):
            if let chat = model.localChatModel(for: conversationID) {
                LocalChatPane(chat: chat)
                    .onAppear { model.ensureReady(item) }
            } else {
                loading
                    .onAppear { model.ensureReady(item) }
            }

        case .harness(let conversationID, _):
            if let chat = model.harnessChatModel(for: conversationID) {
                HarnessChatPane(chat: chat)
                    .onAppear { model.ensureReady(item) }
            } else {
                loading
                    .onAppear { model.ensureReady(item) }
            }
        }
    }

    private func openLocalChatEntry() {
        if model.localEndpoints.isEmpty, !model.isDemoServer {
            showLocalServers = true
            return
        }
        if model.newLocalChat() == nil {
            showLocalServers = true
        }
    }

    private func openGitCLI(hostID: UUID?) {
        model.gitConsoleHostID = hostID
        showGitCLI = true
    }

    private var loading: some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(OCTheme.textSecondary)
            OCEyebrow(text: model.t("Preparando pestaña", "Preparing tab"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OCTheme.canvas)
    }

    /// Connection notice over the content: the last thing that failed, or the
    /// server status. It can be retried or dismissed without opening Settings.
    private var statusIssue: String? {
        if let error = model.lastError {
            return error
        }
        if case .failed(let message) = model.connection {
            return message
        }
        return nil
    }

    private func statusBanner(_ text: String) -> some View {
        HStack(spacing: OCTheme.spaceS) {
            OCStatusDot(color: OCTheme.amber, size: 5)

            Text(text)
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textSecondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(model.t("Reintentar", "Retry")) {
                Task {
                    model.dismissError()
                    await model.connect()
                }
            }
            .buttonStyle(OCGhostButtonStyle())

            Button {
                model.dismissError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(OCTheme.textMuted)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, OCTheme.spaceM)
        .padding(.vertical, OCTheme.spaceS)
        .background(OCTheme.surface)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.amber.opacity(0.35))
                .frame(height: 1)
        }
        .overlay(alignment: .bottom) { OCDivider() }
    }

    // MARK: - Top bar menus

    /// Active server name and connection status. A tap allows switching server
    /// or adding another one with a QR. Being a `Label` (symbol and text), only
    /// the symbol is left in the vertical rail.
    private var serverMenu: some View {
        Menu {
            Section(model.t("Servidores de OpenCode", "OpenCode servers")) {
                if model.servers.isEmpty {
                    Text(model.t("No hay servidores de OpenCode guardados.", "No saved OpenCode servers."))
                } else {
                    ForEach(model.servers) { server in
                        Button {
                            guard server.id != model.activeServerID else { return }
                            Haptics.selection()
                            Task { await model.switchServer(to: server.id) }
                        } label: {
                            Label(
                                server.displayName,
                                systemImage: server.id == model.activeServerID ? "checkmark" : "server.rack"
                            )
                        }
                    }
                }
            }

            Section(model.t("Servidores SSH", "SSH servers")) {
                if model.sshServers.isEmpty {
                    Text(model.t("No hay servidores SSH guardados.", "No saved SSH servers."))
                } else {
                    ForEach(model.sshServers) { profile in
                        Button {
                            Haptics.selection()
                            model.openSSHTerminal(profile)
                        } label: {
                            Label(profile.displayName, systemImage: "network")
                        }
                    }
                }
            }

            Divider()

            Button {
                showSSHPrompt = true
            } label: {
                Label(model.t("Terminal SSH…", "SSH terminal…"), systemImage: "network")
            }

            Button {
                showPair = true
            } label: {
                Label(model.t("Añadir servidor con QR", "Add server with QR"), systemImage: "qrcode.viewfinder")
            }

            Button {
                showServers = true
            } label: {
                Label(model.t("Gestionar servidores", "Manage servers"), systemImage: "list.bullet")
            }

            Button {
                model.activeSection = .settings
            } label: {
                Label(model.t("Ajustes del servidor", "Server settings"), systemImage: "slider.horizontal.3")
            }

            if model.isDemoServer {
                Button {
                    Task { await model.exitDemo() }
                } label: {
                    Label(model.t("Salir de la demo", "Exit the demo"), systemImage: "arrow.uturn.backward")
                }
            } else {
                Button {
                    Task { await model.startDemo() }
                } label: {
                    Label(model.t("Probar la demo", "Try the demo"), systemImage: "sparkles")
                }
            }
        } label: {
            Label(
                model.activeBookmark?.displayName ?? model.t("Sin servidor", "No server"),
                systemImage: connectionSymbol
            )
        }
    }

    private var connectionSymbol: String {
        switch model.connection {
        case .connected:
            return "checkmark.circle"
        case .connecting, .reconnecting:
            return "arrow.triangle.2.circlepath"
        case .failed:
            return "exclamationmark.triangle"
        case .unknown:
            return "server.rack"
        }
    }

    private var splitMenu: some View {
        Menu {
            Button(model.t("Sin panel dividido", "No split pane")) {
                model.setSplit(nil)
            }

            ForEach(model.tabs.filter { $0.id != model.activeTabID }) { item in
                Button(model.title(for: item)) {
                    model.setSplit(item.id)
                }
            }
        } label: {
            Label(
                model.t("Panel", "Pane"),
                systemImage: model.splitCompanion == nil ? "rectangle" : "rectangle.split.2x1"
            )
        }
    }

    // MARK: - Screen without tabs

    private var emptyState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OCTheme.spaceL) {
                OCMark(size: 24)
                    .frame(width: 46, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                            .fill(OCTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                            .stroke(OCTheme.border, lineWidth: 1)
                    )

                if model.activeServerID == nil {
                    welcome
                } else {
                    readyState
                }
            }
            .padding(OCTheme.spaceXL)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(OCTheme.canvas)
    }

    /// First use: there is no saved server, so the first thing is to pair one.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceL) {
            OCEyebrow(text: "QuackCode for iOS")

            Text(model.t("Conecta tu QuackCode", "Connect your QuackCode"))
                .font(OCTheme.mono(24, weight: .medium))
                .foregroundStyle(OCTheme.textBright)

            Text(model.t("Escanea el código QR que muestra tu ordenador o pega su enlace. La app guarda la dirección y la contraseña en el Llavero.", "Scan the QR code your computer shows or paste its link. The app keeps the address and password in the Keychain."))
                .font(OCTheme.mono(13))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: OCTheme.spaceS) {
                OCSectionHeader(title: model.t("Empieza", "Get started"))

                Button {
                    Task { await model.startDemo() }
                } label: {
                    Label(model.t("Probar la demo", "Try the demo"), systemImage: "play.circle")
                }
                .buttonStyle(OCPrimaryButtonStyle(fullWidth: true))

                Text(model.t(
                    "Chat con el agente, terminales, archivos y navegador. La demo integrada te deja probarlo todo sin ordenador.",
                    "Chat with the agent, terminals, files and browser. The built-in demo lets you try everything with no computer."
                ))
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)

                OCActionRow(symbol: "cpu", title: model.t("Chat con un modelo local", "Chat with a local model")) {
                    openLocalChatEntry()
                }

                OCActionRow(symbol: "square.grid.2x2", title: model.t("Tablero de arneses", "Harness board")) {
                    showHarnessBoard = true
                }

                OCActionRow(symbol: "qrcode.viewfinder", title: model.t("Escanear QR del servidor", "Scan server QR")) {
                    showPair = true
                }
            }

            TailscaleStatusRow()

            VStack(alignment: .leading, spacing: OCTheme.spaceS) {
                OCSectionHeader(title: model.t("En tu ordenador", "On your computer"))

                // The command is the first thing anyone needs: it can be copied
                // instead of typed, which is what the reference does with a
                // selection handle alone.
                HStack(spacing: OCTheme.spaceS) {
                    Image(systemName: "terminal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(OCTheme.accent)
                        .frame(width: 16)

                    Text("opencode serve --hostname 0.0.0.0 --port 4096")
                        .font(OCTheme.mono(11))
                        .foregroundStyle(OCTheme.textPrimary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 0)

                    Button {
                        UIPasteboard.general.string = "opencode serve --hostname 0.0.0.0 --port 4096"
                        Haptics.success()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(OCGhostButtonStyle())
                    .accessibilityLabel(model.t("Copiar el comando", "Copy the command"))
                }
                .padding(OCTheme.spaceM)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ocPanel(fill: OCTheme.surfaceRaised, border: OCTheme.borderSoft, radius: OCTheme.radiusControl)

                Text(model.t("En el ordenador, el script pair-qr.sh del repositorio muestra el QR de emparejamiento. También puedes compartir el QR desde otro iPhone que ya use la app.", "On the computer, the repository's pair-qr.sh script shows the pairing QR. You can also share the QR from another iPhone already using the app."))
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(model.t("Escribir los datos a mano", "Type the details by hand")) {
                showPair = true
            }
            .buttonStyle(OCGhostButtonStyle())
        }
    }

    /// Server ready and no tabs open: a starting point to work.
    private var readyState: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceL) {
            OCEyebrow(text: "QuackCode")

            Text(model.t("Sin pestañas", "No tabs"))
                .font(OCTheme.mono(24, weight: .medium))
                .foregroundStyle(OCTheme.textBright)

            Text(model.t("Abre una sesión, una terminal o un navegador. Cada pestaña mantiene su propio estado.", "Open a session, a terminal or a browser. Each tab keeps its own state."))
                .font(OCTheme.mono(13))
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if case .failed(let message) = model.connection {
                VStack(alignment: .leading, spacing: OCTheme.spaceS) {
                    HStack(alignment: .top, spacing: OCTheme.spaceS) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(OCTheme.amber)
                            .frame(width: 16)

                        Text(message)
                            .font(OCTheme.mono(11))
                            .foregroundStyle(OCTheme.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(model.t("Reintentar", "Retry")) {
                        Task { await model.connect() }
                    }
                    .buttonStyle(OCSecondaryButtonStyle())
                }
                .padding(OCTheme.spaceM)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ocPanel(fill: OCTheme.surface, border: OCTheme.amber.opacity(0.35))
            }

            if let error = model.lastError {
                Text(error)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: OCTheme.spaceS) {
                OCSectionHeader(title: model.t("Abrir", "Open"))

                Button {
                    Task { await model.newChat() }
                } label: {
                    Label(model.t("Nueva sesión", "New session"), systemImage: "plus.bubble")
                }
                .buttonStyle(OCPrimaryButtonStyle(fullWidth: true))

                OCActionRow(symbol: "list.bullet", title: model.t("Sesiones del servidor", "Server sessions")) {
                    showSessions = true
                }

                OCActionRow(symbol: "square.grid.2x2", title: model.t("Tablero de arneses", "Harness board")) {
                    showHarnessBoard = true
                }

                OCActionRow(symbol: "terminal", title: model.t("Nueva terminal", "New terminal")) {
                    Task { await model.newTerminal() }
                }

                OCActionRow(symbol: "network", title: model.t("Terminal por SSH", "Terminal over SSH")) {
                    showSSHPrompt = true
                }

                OCActionRow(symbol: "globe", title: model.t("Nuevo navegador", "New browser")) {
                    showBrowserPrompt = true
                }
            }
        }
    }
}

private struct NewBrowserSheet: View {
    @EnvironmentObject private var model: AppModel

    @Binding var url: String
    let onOpen: () -> Void
    let onCancel: () -> Void

    @State private var tailscale = TailscaleStatus.Report(connected: false, address: nil)
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            OCEyebrow(text: model.t("Nuevo navegador", "New browser"))

            HStack(spacing: 8) {
                OCTextField(
                    placeholder: "http://0.0.0.0:3000",
                    text: $url,
                    keyboard: .URL
                )

                Button {
                    if let text = UIPasteboard.general.string, !text.isEmpty {
                        url = text
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(OCGhostButtonStyle())
                .accessibilityLabel(model.t("Pegar enlace", "Paste link"))
            }

            if let address = tailscaleAddress {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        OCEyebrow(text: "Tailscale")
                        Spacer()
                        OCStatusDot(color: .green, size: 4)
                    }

                    Text(address)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textSecondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 8) {
                        Button(copied ? model.t("Copiada", "Copied") : model.t("Copiar", "Copy")) {
                            UIPasteboard.general.string = address
                            copied = true
                            Haptics.success()
                        }
                        .buttonStyle(OCSecondaryButtonStyle())

                        Button(model.t("Pegar", "Paste")) {
                            if let text = UIPasteboard.general.string, !text.isEmpty {
                                url = text
                            }
                        }
                        .buttonStyle(OCGhostButtonStyle())

                        Button(model.t("Usar", "Use")) {
                            url = address
                        }
                        .buttonStyle(OCGhostButtonStyle())
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .fill(OCTheme.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .stroke(OCTheme.borderSoft, lineWidth: 1)
                )
            }

            Text(model.t("Una dirección de la LAN o la VPN. localhost es el propio iPhone.", "A LAN or VPN address. localhost is the iPhone itself."))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            if let demo = model.demoWebAddress {
                VStack(alignment: .leading, spacing: 6) {
                    OCEyebrow(text: model.t("Demo integrada", "Built-in demo"))

                    Text(model.t(
                        "La demo sirve su propia página en \(demo). Ábrela para probar el navegador sin ordenador.",
                        "The demo serves its own page at \(demo). Open it to try the browser with no computer."
                    ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)

                    Button(model.t("Usar la página de la demo", "Use the demo page")) {
                        url = demo
                    }
                    .buttonStyle(OCGhostButtonStyle())
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .fill(OCTheme.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .stroke(OCTheme.borderSoft, lineWidth: 1)
                )
            }

            HStack(spacing: 8) {
                Button(model.t("Cancelar", "Cancel"), action: onCancel)
                    .buttonStyle(OCGhostButtonStyle())

                Spacer()

                Button(model.t("Abrir", "Open"), action: onOpen)
                    .buttonStyle(OCPrimaryButtonStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OCTheme.canvas)
        .onAppear {
            tailscale = TailscaleStatus.current()
            if url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let demo = model.demoWebAddress {
                url = demo
            }
        }
    }

    /// The server's address inside the tailnet, to copy or paste it without
    /// typing it by hand. It only appears if the server is reachable over
    /// Tailscale and the VPN is on for this device.
    private var tailscaleAddress: String? {
        guard tailscale.connected,
              let address = model.serverWebUIAddress,
              let host = URL(string: address)?.host,
              TailscaleStatus.isTailscaleHost(host)
        else {
            return nil
        }
        return address
    }
}

private struct ShortcutLayer: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Button(model.t("Nueva sesión", "New session")) {
                Task { await model.newChat() }
            }
            .keyboardShortcut("t", modifiers: .command)

            Button(model.t("Nueva terminal", "New terminal")) {
                Task { await model.newTerminal() }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])

            Button(model.t("Nuevo navegador", "New browser")) {
                model.newBrowser(rawURL: "")
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])

            Button(model.t("Cerrar pestaña", "Close tab")) {
                if let id = model.activeTabID {
                    model.closeTab(id)
                }
            }
            .keyboardShortcut("w", modifiers: .command)

            Button(model.t("Siguiente pestaña", "Next tab")) {
                model.selectRelative(1)
            }
            .keyboardShortcut(.tab, modifiers: .control)

            Button(model.t("Pestaña anterior", "Previous tab")) {
                model.selectRelative(-1)
            }
            .keyboardShortcut(.tab, modifiers: [.control, .shift])

            Button(model.t("Siguiente pestaña", "Next tab")) {
                model.selectRelative(1)
            }
            .keyboardShortcut("]", modifiers: [.command, .shift])

            Button(model.t("Pestaña anterior", "Previous tab")) {
                model.selectRelative(-1)
            }
            .keyboardShortcut("[", modifiers: [.command, .shift])

            ForEach(1...9, id: \.self) { number in
                Button(model.t("Pestaña \(number)", "Tab \(number)")) {
                    model.selectIndex(number)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: .command)
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

extension View {
    /// On the iPhone Duo the system tab bar lives in the vertical rail, below
    /// the status indicators, next to the navigation bar items.
    /// `defaultTabBarPlacement(.sidebar)` asks for that placement; on a regular
    /// iPhone there is no sidebar and the usual bottom bar stays.
    ///
    /// It is also the reason for using the native `TabView` instead of a custom
    /// bar: the system only moves native container bars into the rail, never
    /// handmade chrome.
    @ViewBuilder
    func duoSidebarTabBar() -> some View {
        if #available(iOS 27.0, *) {
            self.defaultTabBarPlacement(.sidebar)
        } else {
            self
        }
    }
}
