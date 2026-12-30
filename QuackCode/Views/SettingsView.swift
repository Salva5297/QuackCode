import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    /// Inside the native tab there is no sheet to close.
    var embedded = false
    var onOpenGitCLI: ((UUID) -> Void)? = nil

    @State private var draft = ConnectionSettings()
    @State private var password = ""
    @State private var testing = false
    /// What the connection test found: the version, an invalid address or
    /// the failure, kept so its text follows a change of language.
    @State private var testOutcome: TestOutcome?
    @State private var checks: [SelfCheckResult] = []
    @State private var showPair = false
    @State private var showQR = false
    @State private var saveMessage: String?
    @State private var showSaveAlert = false
    /// What iOS says about this app's notifications, so the switch can explain
    /// itself instead of looking broken.
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var showHelp = false
    @State private var showLocalServers = false
    @State private var showLocalActivity = false
    @State private var showGitHosts = false
    @State private var showHarnessConnections = false
    @State private var detailConnection: HarnessConnection?
    @State private var refreshingGitHosts: Set<UUID> = []
    @State private var copiedDiagnostics = false
    @State private var copiedVersionID = false

    private var appVersion: AppVersion.Info {
        AppVersion.current()
    }

    private enum TestOutcome {
        case ok(String)
        case invalidURL
        case failure(Error)
    }

    private var testResultText: String? {
        switch testOutcome {
        case .none:
            return nil
        case .ok(let version):
            return model.t(
                "Correcto. Servidor v\(version).",
                "OK. Server v\(version)."
            )
        case .invalidURL:
            return model.t("La URL no es válida.", "The URL is not valid.")
        case .failure(let error):
            return ErrorText.localized(error)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(model.t("Servidores, conexión y comprobaciones internas.", "Servers, connection and internal checks."))
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        // The first thing anyone needs when something is not
                        // obvious: what each part of the app is for.
                        Button(model.t("Cómo funciona la app", "How the app works")) {
                            showHelp = true
                        }
                        .buttonStyle(OCSecondaryButtonStyle())
                        .accessibilityHint(model.t(
                            "Explica el servidor, las pestañas, el agente, el contexto y los permisos.",
                            "Explains the server, the tabs, the agent, the context and the permissions."
                        ))

                        OCFormSection(title: model.t("Demo integrada", "Built-in demo")) {
                            Text(model.t(
                                "La demo corre dentro del iPhone, con un proyecto de ejemplo en /Demo: el chat, la terminal, los archivos y el navegador se prueban sin ordenador y nada sale del dispositivo.",
                                "The demo runs inside the iPhone, with a sample project in /Demo: the chat, the terminal, the files and the browser can be tried with no computer and nothing leaves the device."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            if model.isDemoServer {
                                Button(model.t("Salir de la demo", "Exit the demo")) {
                                    Task { await model.exitDemo() }
                                }
                                .buttonStyle(OCSecondaryButtonStyle())
                            } else {
                                Button(model.t("Probar la demo", "Try the demo")) {
                                    Task { await model.startDemo() }
                                }
                                .buttonStyle(OCPrimaryButtonStyle())
                            }
                        }

                        OCFormSection(title: model.t("Idioma", "Language")) {
                            Picker(model.t("Idioma", "Language"), selection: Binding(
                                get: { model.language },
                                set: { model.setLanguage($0) }
                            )) {
                                ForEach(AppLanguage.allCases) { language in
                                    Text(language.label).tag(language)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(OCTheme.textPrimary)

                            Text(model.t(
                                "La app cambia de idioma al momento.",
                                "The app switches language immediately."
                            ))
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                        }

                        OCFormSection(title: model.t("Estilo de color", "Color style")) {
                            Picker(model.t("Estilo de color", "Color style"), selection: Binding(
                                get: { model.colorStyle },
                                set: { model.setColorStyle($0) }
                            )) {
                                ForEach(ColorStyleChoice.allCases) { style in
                                    Text(style.label).tag(style)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(OCTheme.textPrimary)

                            Text(model.colorStyle.detail)
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Servidores de OpenCode", "OpenCode servers")) {
                            if model.servers.isEmpty {
                                Text(model.t(
                                    "Todavía no hay ningún servidor de OpenCode. Escanea su QR para añadirlo.",
                                    "There is no OpenCode server yet. Scan its QR to add one."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(model.servers) { server in
                                    serverRow(server)
                                }
                            }

                            HStack(spacing: 8) {
                                Button(model.t("Añadir con QR", "Add with QR")) { showPair = true }
                                    .buttonStyle(OCSecondaryButtonStyle())

                                if model.activeServerID != nil, !model.isDemoServer {
                                    Button(model.t("Compartir QR", "Share QR")) { showQR = true }
                                        .buttonStyle(OCGhostButtonStyle())
                                }
                            }

                            Text(model.t(
                                "Mantén pulsado un servidor para olvidarlo. Cada uno guarda su contraseña en el Llavero y sus pestañas.",
                                "Long-press a server to forget it. Each one keeps its password in the Keychain and its tabs."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Modelos locales", "Local models")) {
                            if model.localEndpoints.isEmpty {
                                Text(model.t(
                                    "Conecta Ollama, LM Studio, llama.cpp o un servidor compatible con OpenAI.",
                                    "Connect Ollama, LM Studio, llama.cpp or an OpenAI-compatible server."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(Array(model.localEndpoints.prefix(3))) { endpoint in
                                    localEndpointRow(endpoint)
                                }
                            }

                            HStack(spacing: 8) {
                                Button {
                                    showLocalServers = true
                                } label: {
                                    Text(model.t("Añadir servidor local", "Add local server"))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(OCSecondaryButtonStyle())

                                Button {
                                    showLocalActivity = true
                                } label: {
                                    Text(model.t("Actividad local", "Local activity"))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(OCGhostButtonStyle())
                            }
                        }

                        OCFormSection(title: model.t("Servidores Git", "Git servers")) {
                            if model.gitHosts.isEmpty {
                                Text(model.t(
                                    "Guarda un servidor de GitHub o GitLab con su token para consultar incidencias y MR/PR desde la app.",
                                    "Save a GitHub or GitLab server with its token to review issues and PRs/MRs from the app."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(model.gitHosts) { host in
                                    gitServerRow(host)
                                }
                            }

                            Button {
                                showGitHosts = true
                            } label: {
                                Text(model.t("Añadir servidor Git", "Add Git server"))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(OCSecondaryButtonStyle())
                            .accessibilityIdentifier("git.servers.add")

                            Text(model.t(
                                "El token se guarda en el Llavero. Mantén pulsado un servidor para olvidarlo.",
                                "The token is kept in the Keychain. Long-press a server to forget it."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("git.servers")

                        OCFormSection(title: model.t("Servidores SSH", "SSH servers")) {
                            if model.sshServers.isEmpty {
                                Text(model.t(
                                    "No hay servidores SSH guardados. En «Terminal por SSH» activa «Guardar servidor SSH».",
                                    "No saved SSH servers. Turn on “Save SSH server” in “Terminal over SSH”."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(model.sshServers) { profile in
                                    sshServerRow(profile)
                                }
                            }

                            Text(model.t(
                                "Pulsa un servidor SSH para abrir su terminal. Mantenlo pulsado para olvidarlo; la contraseña se guarda en el Llavero.",
                                "Tap an SSH server to open its terminal. Long-press it to forget it; the password is kept in the Keychain."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Arneses CLI", "CLI harnesses")) {
                            if model.harnessConnections.isEmpty {
                                Text(model.t(
                                    "Sin conexiones CLI. Añade Claude Code, Codex, Antigravity u OpenCode por SSH.",
                                    "No CLI connections. Add Claude Code, Codex, Antigravity or OpenCode over SSH."
                                ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(model.harnessConnections) { connection in
                                    HarnessConnectionRow(
                                        connection: connection,
                                        result: model.harnessCheckResults[connection.id],
                                        error: model.harnessErrors[connection.id],
                                        onOpen: { detailConnection = connection }
                                    )
                                }
                            }

                            Button {
                                showHarnessConnections = true
                            } label: {
                                Text(model.t("Añadir conexión", "Add connection"))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(OCSecondaryButtonStyle())
                            .accessibilityIdentifier("harness.connections.add")

                            Text(model.t(
                                "La contraseña se guarda en el Llavero; la clave del servidor SSH se acepta automáticamente.",
                                "The password is kept in the Keychain; the SSH server's key is accepted automatically."
                            ))
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("harness.connections")

                        OCFormSection(title: model.activeServerID == nil
                            ? model.t("Nuevo servidor", "New server")
                            : model.t("Servidor activo", "Active server")) {
                            if model.isDemoServer {
                                Text(model.t(
                                    "Estás en la demo: la dirección y la carpeta las pone la app. Para conectar tu ordenador, añade un servidor con «Añadir con QR» o pega su enlace de conexión.",
                                    "You are in the demo: the app sets its address and folder. To connect your computer, add a server with “Add with QR” or paste its connect link."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            OCTextField(
                                placeholder: "http://0.0.0.0:4096",
                                text: $draft.baseURL,
                                keyboard: .URL
                            )

                            Text(model.t(
                                "También vale pegar el enlace de conexión https://…/auth/connect/<código>: se canjea y se guarda solo el servidor.",
                                "Pasting the connect link https://…/auth/connect/<code> also works: it is redeemed and only the server is saved."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            OCTextField(placeholder: model.t("Usuario", "User"), text: $draft.username)

                            OCTextField(
                                placeholder: model.t("Contraseña (opcional)", "Password (optional)"),
                                text: $password,
                                secure: true
                            )

                            if draft.sendsPasswordUnencrypted(password) {
                                Text(model.t(
                                    "La contraseña viaja sin cifrar en esta conexión (http://).",
                                    "The password travels unencrypted on this connection (http://)."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.amber)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Text(model.t(
                                "La contraseña se guarda en el Llavero, nunca en claro, y solo para este servidor.",
                                "The password is kept in the Keychain, never in clear text, and only for this server."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Carpeta por defecto", "Default folder")) {
                            OCTextField(
                                placeholder: model.t("/Users/tu/Proyecto", "/Users/your/Project"),
                                text: $draft.defaultDirectory
                            )

                            Text(model.t(
                                "Se usa para sesiones nuevas y terminales. Vacía significa la carpeta del servidor.",
                                "Used for new sessions and terminals. Empty means the server's folder."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Raíz del árbol de archivos", "File tree root")) {
                            OCTextField(
                                placeholder: model.t("/Users/tu/Proyecto", "/Users/your/Project"),
                                text: $draft.filesDirectory
                            )

                            HStack(spacing: 8) {
                                Button(model.t("Actualizar path", "Update path")) {
                                    applyFilesRoot()
                                }
                                .buttonStyle(OCSecondaryButtonStyle())

                                if draft.filesDirectory != model.settings.filesDirectory {
                                    Text(model.t("sin aplicar", "not applied"))
                                        .font(OCTheme.mono(9))
                                        .foregroundStyle(OCTheme.amber)
                                }
                            }

                            Text(model.t(
                                "Carpeta donde se abre la sección Archivos; el árbol no sube por encima de ella. Vacía o / enseña todo el sistema del servidor.",
                                "Folder where the Files section opens; the tree does not go above it. Empty or / shows the server's whole system."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Conexión", "Connection")) {
                            HStack(spacing: 6) {
                                OCStatusDot(color: model.connection.tint, size: 4)
                                Text(model.connection.summary)
                                    .font(OCTheme.mono(11))
                                    .foregroundStyle(OCTheme.textPrimary)
                                    .lineLimit(2)
                                Spacer()
                                if let version = model.serverVersion {
                                    Text("v\(version)")
                                        .font(OCTheme.mono(9))
                                        .foregroundStyle(OCTheme.textMuted)
                                }
                            }

                            TailscaleStatusRow()

                            // Lo que el servidor publica ahora mismo: con un
                            // agente que no aparece en el chat, aquí se ve si
                            // el servidor no lo lista o si la app no lo lee.
                            HStack(spacing: 8) {
                                Text(model.t(
                                    "\(model.agents.count) agentes · \(model.models.count) modelos · \(model.commands.count) comandos",
                                    "\(model.agents.count) agents · \(model.models.count) models · \(model.commands.count) commands"
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)

                                Spacer()

                                Button(model.t("Recargar", "Reload")) {
                                    Task { await model.loadCatalog(force: true) }
                                }
                                .buttonStyle(OCSecondaryButtonStyle())
                                .disabled(model.isCatalogLoading || model.connection != .connected)
                            }

                            Button(testing ? model.t("Probando…", "Testing…") : model.t("Probar conexión", "Test connection")) {
                                Task { await testConnection() }
                            }
                            .buttonStyle(OCSecondaryButtonStyle())
                            .disabled(testing)

                            if let testResultText {
                                Text(testResultText)
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        OCFormSection(title: model.t("Terminal", "Terminal")) {
                            Text(model.t(
                                "La terminal corre donde corre opencode serve, con la cuenta y el entorno de ese servidor. Si un comando funciona en el ordenador pero no aquí, copia el diagnóstico y ejecútalo en las dos terminales para comparar el shell, la cuenta y el PATH.",
                                "The terminal runs where opencode serve runs, with that server's account and environment. If a command works on the computer but not here, copy the diagnostic and run it in both terminals to compare the shell, the account and the PATH."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            Button(copiedDiagnostics
                                ? model.t("Diagnóstico copiado", "Diagnostics copied")
                                : model.t("Copiar diagnóstico de terminal", "Copy terminal diagnostics")) {
                                UIPasteboard.general.string = PtyLaunch.diagnosticCommand
                                copiedDiagnostics = true
                                Haptics.success()
                            }
                            .buttonStyle(OCSecondaryButtonStyle())

                            Text(PtyLaunch.diagnosticCommand)
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textSecondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(model.t(
                                "Una terminal abierta antes de arreglar el shell sigue con el antiguo: «Reiniciar shell», en el menú de la pestaña o en la barra al terminar, la abre de nuevo en la misma carpeta. «Cerrar y terminar» y «Nueva terminal» hacen lo mismo a mano.",
                                "A terminal opened before the shell was fixed keeps the old one: “Restart shell”, in the tab's menu or in the bar once it ends, opens a new one in the same folder. “Close and terminate” and “New terminal” do the same by hand."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Permisos del agente", "Agent permissions")) {
                            Toggle(isOn: Binding(
                                get: { model.notifiesPermissions },
                                set: { model.setNotifiesPermissions($0) }
                            )) {
                                Text(model.t("Avisar con notificaciones", "Notify with notifications"))
                                    .font(OCTheme.mono(11))
                                    .foregroundStyle(OCTheme.textPrimary)
                            }
                            .tint(OCTheme.accent)

                            // El turno de un agente también termina con la app
                            // fuera: sin esto había que abrirla para saberlo.
                            Toggle(isOn: Binding(
                                get: { model.notifiesTurns },
                                set: { model.setNotifiesTurns($0) }
                            )) {
                                Text(model.t(
                                    "Avisar al terminar el turno",
                                    "Notify when a turn ends"
                                ))
                                    .font(OCTheme.mono(11))
                                    .foregroundStyle(OCTheme.textPrimary)
                            }
                            .tint(OCTheme.accent)

                            Text(model.t(
                                "Cuando el agente principal termina el turno completo con la app en segundo plano o cerrada, llega una notificación con el nombre del chat; al pulsarla se abre esa conversación. Vale para los chats de OpenCode, los arneses (Claude Code, Codex y Antigravity) y los chats locales. Si un arnés se queda esperando una respuesta, también llega un aviso. No se avisa de subagentes, tareas intermedias, permisos, fallos ni paradas.",
                                "When the main agent fully finishes a turn with the app in the background or closed, a notification arrives with the chat's name; tapping it opens that conversation. It covers OpenCode chats, harnesses (Claude Code, Codex and Antigravity) and local chats. If a harness is waiting for an answer, a notice arrives too. Subagents, intermediate tasks, permissions, failures and stops do not notify."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            // A switch that is on with no notification ever
                            // arriving had no explanation anywhere.
                            notificationNotice

                            Text(model.t(
                                "Cuando el agente pide permiso con la app en segundo plano o cerrada, llega una notificación con «Una vez», «Siempre» y «Rechazar»: la respuesta se envía sin abrir la app, y al abrirla el permiso sigue en la tarjeta del chat.",
                                "When the agent asks for permission with the app in the background or closed, a notification arrives with “Once”, “Always” and “Reject”: the answer is sent without opening the app, and opening it leaves the permission in the chat card."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(model.t(
                                "Con la app cerrada del todo, iOS decide cuándo la despierta para mirar el servidor: la notificación puede tardar unos minutos. Lo que llega mientras la app corre se avisa al instante. Los chats de arneses y locales corren dentro de la app: al salir a otra app siguen mientras iOS da tiempo y avisan al terminar.",
                                "With the app fully closed, iOS decides when to wake it to look at the server: the notification may take a few minutes. What arrives while the app runs is announced at once. Harness and local chats run inside the app: when you switch away they keep going as long as iOS allows and notify when they finish."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Isla dinámica y bloqueo", "Dynamic Island and Lock Screen")) {
                            Text(model.t(
                                "Mientras el agente trabaja, la isla dinámica y la pantalla de bloqueo dicen qué está haciendo, cuánto lleva y cuántos ficheros ha tocado. Al tocarlas, la app vuelve a ese chat.",
                                "While the agent works, the Dynamic Island and the Lock Screen say what it is doing, how long it has been and how many files it has touched. Tap them and the app comes back to that chat."
                            ))
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                            if !TurnLiveActivity.shared.isAvailable {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(model.t(
                                        "iOS tiene las actividades en vivo desactivadas para QuackCode, así que no se verá nada ahí. Se activan en los ajustes del iPhone, en QuackCode.",
                                        "iOS has Live Activities turned off for QuackCode, so nothing will show there. Turn them on in the iPhone's settings, under QuackCode."
                                    ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.amber)
                                    .fixedSize(horizontal: false, vertical: true)

                                    Button(model.t("Abrir los ajustes de iOS", "Open iOS settings")) {
                                        PermissionNotifier.shared.openSystemSettings()
                                    }
                                    .buttonStyle(OCSecondaryButtonStyle())
                                }
                            }

                            Text(model.t(
                                "Se enciende al empezar un turno con la app abierta, porque iOS no deja que una app suspendida lo empiece.",
                                "It starts when a turn begins with the app open: iOS does not let a suspended app start one."
                            ))
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Configuración de OpenCode", "OpenCode configuration")) {
                            if let address = model.serverWebUIAddress {
                                Text(address)
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textSecondary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            } else {
                                Text(model.t(
                                    "Añade un servidor para abrir su configuración.",
                                    "Add a server to open its configuration."
                                ))
                                    .font(OCTheme.mono(10))
                                    .foregroundStyle(OCTheme.textMuted)
                            }

                            Button(model.t("Abrir la web del servidor", "Open the server's web UI")) {
                                model.openServerWebUI()
                                dismiss()
                            }
                            .buttonStyle(OCSecondaryButtonStyle())
                            .disabled(model.activeServerID == nil)

                            Text(model.t(
                                "Abre en una pestaña de navegador la web de OpenCode, donde están sus ajustes y modelos. Si usas tailscale serve, se abre por su dirección HTTPS.",
                                "Opens OpenCode's web UI in a browser tab, where its settings and models are. If you use tailscale serve, it opens over its HTTPS address."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        OCFormSection(title: model.t("Atajos", "Shortcuts")) {
                            shortcutRow(model.t("Nueva sesión", "New session"), "⌘T")
                            shortcutRow(model.t("Nueva terminal", "New terminal"), "⌘⇧T")
                            shortcutRow(model.t("Nuevo navegador", "New browser"), "⌘⇧B")
                            shortcutRow(model.t("Cerrar pestaña", "Close tab"), "⌘W")
                            shortcutRow(model.t("Cambiar de pestaña", "Switch tab"), "⌃⇥ / ⌃⇧⇥")
                            shortcutRow(model.t("Cambiar de pestaña", "Switch tab"), "⌘⇧] / ⌘⇧[")
                            shortcutRow(model.t("Ir a la pestaña n", "Go to tab n"), "⌘1…⌘9")
                            shortcutRow(model.t("Terminal: interrumpir", "Terminal: interrupt"), "⌃C")
                        }

                        OCFormSection(title: model.t("Acerca de QuackCode", "About QuackCode")) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.t("ID de versión", "Version ID"))
                                        .font(OCTheme.mono(11, weight: .medium))
                                        .foregroundStyle(OCTheme.textPrimary)

                                    Text(model.t(
                                        "Versión \(appVersion.marketingVersion) · compilación \(appVersion.buildNumber)",
                                        "Version \(appVersion.marketingVersion) · build \(appVersion.buildNumber)"
                                    ))
                                        .font(OCTheme.mono(10))
                                        .foregroundStyle(OCTheme.textMuted)
                                }

                                Spacer(minLength: 8)

                                Text(appVersion.identifier)
                                    .font(OCTheme.mono(13, weight: .semibold))
                                    .foregroundStyle(OCTheme.textBright)
                                    .textSelection(.enabled)
                                    .accessibilityIdentifier("app.version.id")
                            }

                            Text(model.t(
                                "El ID de versión une la versión principal con el número de compilación: compilación 31 → versión 1.31.",
                                "The version ID joins the major version with the build number: build 31 → version 1.31."
                            ))
                                .font(OCTheme.mono(10))
                                .foregroundStyle(OCTheme.textMuted)
                                .fixedSize(horizontal: false, vertical: true)

                            Button(copiedVersionID
                                ? model.t("ID copiado", "ID copied")
                                : model.t("Copiar ID de versión", "Copy version ID")) {
                                UIPasteboard.general.string = appVersion.identifier
                                copiedVersionID = true
                                Haptics.success()
                            }
                            .buttonStyle(OCSecondaryButtonStyle())
                            .accessibilityIdentifier("app.version.copy")
                        }

                        OCFormSection(title: model.t("Comprobaciones internas", "Internal checks")) {
                            let passed = checks.filter(\.passed).count
                            Text(model.t(
                                "\(passed)/\(checks.count) correctas",
                                "\(passed)/\(checks.count) passed"
                            ))
                                .font(OCTheme.mono(11, weight: .medium))
                                .foregroundStyle(OCTheme.textPrimary)

                            ForEach(checks) { check in
                                HStack(spacing: 6) {
                                    Image(systemName: check.passed ? "checkmark" : "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(check.passed ? OCTheme.green : OCTheme.red)

                                    Text(check.name)
                                        .font(OCTheme.mono(10))
                                        .foregroundStyle(OCTheme.textSecondary)

                                    Spacer()

                                    Text(check.passed ? "ok" : check.detail)
                                        .font(OCTheme.mono(9))
                                        .foregroundStyle(OCTheme.textFaint)
                                }
                            }

                            Button(model.t("Ejecutar de nuevo", "Run again")) {
                                checks = SelfCheck.run()
                            }
                            .buttonStyle(OCGhostButtonStyle())
                        }

                        HStack(spacing: 8) {
                            if !embedded {
                                Button(model.t("Cerrar", "Close")) { dismiss() }
                                    .buttonStyle(OCGhostButtonStyle())
                            }

                            Spacer()

                            Button(model.t("Guardar y reconectar", "Save and reconnect")) {
                                save()
                            }
                            .buttonStyle(OCPrimaryButtonStyle())
                            .disabled(!canSave)
                        }

                        Spacer(minLength: 24)
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(model.t("Ajustes", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(embedded ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        save()
                    } label: {
                        Label(model.t("Guardar", "Save"), systemImage: "checkmark")
                    }
                    .disabled(!canSave)
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
            .onAppear {
                syncDraft()
                checks = SelfCheck.run()
                refreshNotificationStatus()
            }
            .onChange(of: model.activeServerID) { _, _ in
                syncDraft()
            }
            .sheet(isPresented: $showPair) {
                PairServerSheet()
            }
            .sheet(isPresented: $showQR) {
                ServerQRSheet()
            }
            .sheet(isPresented: $showHelp) {
                HelpSheet()
            }
            .sheet(isPresented: $showLocalServers) {
                LocalServersSheet()
            }
            .sheet(isPresented: $showLocalActivity) {
                LocalActivitySheet()
            }
            .sheet(isPresented: $showGitHosts) {
                GitHostSheet()
            }
            .sheet(isPresented: $showHarnessConnections) {
                HarnessConnectionsSheet()
            }
            .sheet(item: $detailConnection) { connection in
                HarnessConnectionDetailSheet(connectionID: connection.id)
            }
            .alert(model.t("Ajustes", "Settings"), isPresented: $showSaveAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveMessage ?? "")
            }
        }
    }

    private func syncDraft() {
        if model.activeServerID == nil {
            draft = ConnectionSettings(baseURL: "")
            password = ""
        } else {
            draft = model.settings
            password = model.password
        }
        testOutcome = nil
    }

    /// Reads what iOS says about this app's notifications, each time the
    /// section is shown: it changes in the system settings, away from here.
    private func refreshNotificationStatus() {
        Task {
            notificationStatus = await PermissionNotifier.shared.authorizationStatus()
        }
    }

    /// What iOS thinks of the notifications. Without it, the switch being on
    /// and nothing ever arriving had no explanation.
    @ViewBuilder
    private var notificationNotice: some View {
        switch notificationStatus {
        case .denied:
            VStack(alignment: .leading, spacing: 8) {
                Text(model.t(
                    "iOS tiene las notificaciones de QuackCode bloqueadas: mientras siga así no puede llegar ninguna. Se activan en los ajustes del iPhone, en Notificaciones.",
                    "iOS has QuackCode's notifications blocked: while it does, none can arrive. Turn them on in the iPhone's settings, under Notifications."
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.amber)
                .fixedSize(horizontal: false, vertical: true)

                Button(model.t("Abrir los ajustes de iOS", "Open iOS settings")) {
                    PermissionNotifier.shared.openSystemSettings()
                }
                .buttonStyle(OCSecondaryButtonStyle())
            }

        case .notDetermined:
            Text(model.t(
                "iOS todavía no ha preguntado si puede mostrarlas: la pregunta aparece al abrir la app o al activar este aviso.",
                "iOS has not asked yet whether it may show them: the question comes when the app opens or when this notice is turned on."
            ))
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)

        default:
            EmptyView()
        }
    }

    private var canSave: Bool {
        !draft.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        guard canSave else { return }
        let settings = draft
        let secret = password
        Task {
            await model.apply(settings: settings, password: secret)

            let ok: Bool
            if case .connected = model.connection {
                ok = true
            } else {
                ok = false
            }

            saveMessage = ok
                ? model.t(
                    "Configuración guardada y aplicada.",
                    "Settings saved and applied."
                )
                : model.t(
                    "Configuración guardada, pero no se pudo conectar: \(model.connection.summary)",
                    "Settings saved, but could not connect: \(model.connection.summary)"
                )
            showSaveAlert = true
        }
        if !embedded {
            dismiss()
        }
    }

    /// Applies only the tree's root, without reconnecting the session.
    private func applyFilesRoot() {
        model.setFilesRoot(draft.filesDirectory)
        saveMessage = model.t(
            "Raíz del árbol de archivos actualizada.",
            "File tree root updated."
        )
        showSaveAlert = true
    }

    private func serverRow(_ server: ServerBookmark) -> some View {
        let active = server.id == model.activeServerID

        return Button {
            guard !active else { return }
            Haptics.selection()
            Task { await model.switchServer(to: server.id) }
        } label: {
            HStack(spacing: 10) {
                OCStatusDot(
                    color: active ? model.connection.tint : OCTheme.textFaint,
                    size: 5
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(server.displayName)
                        .font(OCTheme.mono(12, weight: active ? .medium : .regular))
                        .foregroundStyle(active ? OCTheme.textBright : OCTheme.textSecondary)
                        .lineLimit(1)

                    Text(server.baseURL)
                        .font(OCTheme.mono(9))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer()

                if active {
                    Text(model.t("activo", "active"))
                        .font(OCTheme.mono(9, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(1)
                        .foregroundStyle(OCTheme.textMuted)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.t("Olvidar servidor", "Forget server"), role: .destructive) {
                Task { await model.removeServer(server.id) }
            }
        }
    }

    private func localEndpointRow(_ endpoint: LocalEndpoint) -> some View {
        Button {
            Haptics.selection()
            showLocalServers = true
        } label: {
            HStack(spacing: 10) {
                OCStatusDot(color: localEndpointTint(endpoint), size: 5)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(endpoint.displayName)
                        .font(OCTheme.mono(12, weight: .medium))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)

                    Text("\(endpoint.kind.displayName) · \(LocalEndpointURL.displayHost(endpoint.baseURL))")
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)

                    Text(localEndpointStatusText(endpoint))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if endpoint.isDemo {
                        Text(model.t("Demo local", "Local demo"))
                            .font(OCTheme.mono(10, weight: .semibold))
                            .foregroundStyle(OCTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(OCTheme.textFaint)
            }
            .frame(minHeight: OCTheme.tapTarget)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(localEndpointAccessibilityLabel(endpoint))
        }
        .buttonStyle(.plain)
    }

    private func localEndpointAccessibilityLabel(_ endpoint: LocalEndpoint) -> String {
        var parts = [endpoint.displayName, endpoint.kind.displayName, localEndpointStatusText(endpoint)]
        if endpoint.isDemo {
            parts.append(model.t("Demo local", "Local demo"))
        }
        return parts.joined(separator: ", ")
    }

    private func localEndpointTint(_ endpoint: LocalEndpoint) -> Color {
        if model.localEndpointErrors[endpoint.id] != nil { return OCTheme.red }
        if model.localCatalogs[endpoint.id] != nil { return OCTheme.green }
        return OCTheme.textFaint
    }

    private func localEndpointStatusText(_ endpoint: LocalEndpoint) -> String {
        if let error = model.localEndpointErrors[endpoint.id] {
            return model.t(
                "error: \(error.errorDescription ?? "")",
                "error: \(error.errorDescription ?? "")"
            )
        }
        if let outcome = model.localCatalogs[endpoint.id] {
            let count = localModelCount(outcome.models.count)
            return model.t("conectado, \(count)", "reachable, \(count)")
        }
        return model.t("sin comprobar", "not checked")
    }

    private func localModelCount(_ count: Int) -> String {
        count == 1
            ? model.t("1 modelo", "1 model")
            : model.t("\(count) modelos", "\(count) models")
    }

    private func gitServerRow(_ host: GitHost) -> some View {
        HStack(spacing: 10) {
            Button {
                onOpenGitCLI?(host.id)
            } label: {
                HStack(spacing: 10) {
                    OCStatusDot(color: gitHostTint(host), size: 5)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(host.displayName)
                                .font(OCTheme.mono(12, weight: .medium))
                                .foregroundStyle(OCTheme.textBright)
                                .lineLimit(1)

                            if host.isDemo {
                                Text(model.t("Demo", "Demo"))
                                    .font(OCTheme.mono(10, weight: .semibold))
                                    .foregroundStyle(OCTheme.textMuted)
                                    .accessibilityIdentifier("git.server.demoBadge")
                            }
                        }

                        Text("\(host.provider.displayName) · \(GitHostURL.displayHost(host.baseURL))")
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .lineLimit(1)

                        Text(gitHostStatusText(host))
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(gitHostAccessibilityLabel(host))

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: OCTheme.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("git.server.open")

            if !host.isDemo {
                Button {
                    refreshGitHost(host.id)
                } label: {
                    Text(model.t("Comprobar", "Check"))
                        .contentShape(Rectangle())
                }
                .buttonStyle(OCGhostButtonStyle())
                .disabled(refreshingGitHosts.contains(host.id))

                if refreshingGitHosts.contains(host.id) {
                    ProgressView()
                }
            }
        }
        .frame(minHeight: OCTheme.tapTarget)
        .contentShape(Rectangle())
        .contextMenu {
            Button(model.t("Olvidar servidor Git", "Forget Git server"), role: .destructive) {
                model.removeGitHost(id: host.id)
            }
        }
    }

    private func gitHostTint(_ host: GitHost) -> Color {
        if host.isDemo { return OCTheme.accent }
        if model.gitHostErrors[host.id] != nil { return OCTheme.red }
        if let account = host.account, !account.isEmpty { return OCTheme.green }
        return OCTheme.textFaint
    }

    private func gitHostStatusText(_ host: GitHost) -> String {
        if host.isDemo {
            return model.t("servidor de ejemplo · sin token", "sample server · no token")
        }
        if let error = model.gitHostErrors[host.id] {
            return model.t(
                "error: \(error.errorDescription ?? "")",
                "error: \(error.errorDescription ?? "")"
            )
        }
        if let account = host.account, !account.isEmpty {
            return "@\(account)"
        }
        return model.t("sin comprobar", "not checked")
    }

    private func gitHostAccessibilityLabel(_ host: GitHost) -> String {
        [
            host.displayName,
            host.provider.displayName,
            GitHostURL.displayHost(host.baseURL),
            gitHostStatusText(host)
        ].joined(separator: ", ")
    }

    private func refreshGitHost(_ id: UUID) {
        refreshingGitHosts.insert(id)
        Task {
            await model.refreshGitHost(id: id)
            refreshingGitHosts.remove(id)
        }
    }

    private func sshServerRow(_ profile: SSHProfile) -> some View {
        Button {
            Haptics.selection()
            model.openSSHTerminal(profile)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "network")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(OCTheme.accent)
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayName)
                        .font(OCTheme.mono(12))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)

                    Text(model.t(
                        "\(profile.host) · puerto \(profile.port)",
                        "\(profile.host) · port \(profile.port)"
                    ))
                        .font(OCTheme.mono(9))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(OCTheme.textFaint)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.t("Abrir terminal", "Open terminal")) {
                model.openSSHTerminal(profile)
            }
            Button(model.t("Olvidar servidor SSH", "Forget SSH server"), role: .destructive) {
                model.removeSSHServer(profile)
            }
        }
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
            Spacer()
            Text(keys)
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                        .fill(OCTheme.chip)
                )
        }
    }

    private func testConnection() async {
        testing = true
        testOutcome = nil

        guard let client = OpenCodeClient(settings: draft, password: password) else {
            testOutcome = .invalidURL
            testing = false
            return
        }

        do {
            let info = try await client.serverInfo()
            let version = info["version"]?.stringValue ?? "?"
            testOutcome = .ok(version)
            Haptics.success()
        } catch {
            testOutcome = .failure(error)
            Haptics.error()
        }

        testing = false
    }
}
