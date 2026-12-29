import SwiftUI

/// Server section: connection, saved servers and quick actions. It lives in the
/// native tab, so on the iPhone Duo the system places it in the side rail with
/// the others.
struct ServerPane: View {
    @EnvironmentObject private var model: AppModel

    var onPair: () -> Void
    var onSettings: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(model.t(
                            "Conexión, servidores guardados y accesos rápidos.",
                            "Connection, saved servers and quick actions."
                        ))
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        connectionSection
                        serversSection
                        actionsSection
                        TailscaleStatusRow()
                    }
                    .padding(18)
                }
            }
            .navigationTitle(model.t("Servidor", "Server"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onPair()
                    } label: {
                        Label(model.t("Añadir servidor", "Add server"), systemImage: "qrcode.viewfinder")
                    }
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
    }

    private var connectionSection: some View {
        OCFormSection(title: model.t("Conexión", "Connection")) {
            HStack(alignment: .center, spacing: OCTheme.spaceM) {
                OCIconBadge(symbol: connectionSymbol, size: 34, tint: model.connection.tint)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        OCStatusDot(color: model.connection.tint, size: 4)

                        Text(model.connection.summary)
                            .font(OCTheme.mono(11, weight: .medium))
                            .foregroundStyle(OCTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let version = model.serverVersion {
                        Text("v\(version)")
                            .font(OCTheme.mono(10))
                            .foregroundStyle(OCTheme.textMuted)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ocPanel(fill: OCTheme.surfaceRaised, border: OCTheme.borderSoft, radius: OCTheme.radiusControl)

            if let address = model.settings.normalizedBaseURL?.absoluteString {
                Text(address)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textSecondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            if model.settings.sendsPasswordUnencrypted(model.password) {
                Text(model.t(
                    "La contraseña viaja sin cifrar en esta conexión (http://).",
                    "The password travels unencrypted on this connection (http://)."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(model.t("Reconectar", "Reconnect")) {
                Task { await model.connect() }
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .disabled(model.activeServerID == nil)

            Button(model.t("Abrir la configuración de OpenCode", "Open OpenCode settings")) {
                model.openServerWebUI()
            }
            .buttonStyle(OCSecondaryButtonStyle())
            .disabled(model.activeServerID == nil)

            if model.isDemoServer {
                Text(model.t(
                    "Estás en la demo integrada: los datos son de ejemplo y viven en el iPhone.",
                    "You are in the built-in demo: the data is sample data and lives on the iPhone."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var connectionSymbol: String {
        let connection = model.connection
        switch connection {
        case .connected:
            return "checkmark.circle"
        case .connecting, .reconnecting:
            return "arrow.triangle.2.circlepath"
        case .failed:
            return "exclamationmark.triangle"
        case .unknown:
            return "network"
        }
    }

    private var serversSection: some View {
        OCFormSection(title: model.t("Servidores", "Servers")) {
            if model.servers.isEmpty {
                Text(model.t(
                    "Todavía no hay ningún servidor. Usa el enlace de conexión o el QR.",
                    "There is no server yet. Use the connect link or the QR."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.servers) { server in
                    serverRow(server)
                }
            }

            Button(model.t("Añadir servidor con QR", "Add server with QR")) {
                onPair()
            }
            .buttonStyle(OCSecondaryButtonStyle())

            Text(model.t(
                "Mantén pulsado un servidor para olvidarlo. Cada uno guarda su sesión y sus pestañas.",
                "Long-press a server to forget it. Each one keeps its session and its tabs."
            ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionsSection: some View {
        OCFormSection(title: model.t("Acciones", "Actions")) {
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

            Button(model.t("Ajustes de la app", "App settings")) {
                onSettings()
            }
            .buttonStyle(OCSecondaryButtonStyle())

            if let error = model.lastError {
                Text(error)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func serverRow(_ server: ServerBookmark) -> some View {
        let active = server.id == model.activeServerID

        return Button {
            guard !active else { return }
            Haptics.selection()
            Task { await model.switchServer(to: server.id) }
        } label: {
            HStack(spacing: 10) {
                OCIconBadge(
                    symbol: active ? "checkmark.circle" : "server.rack",
                    size: 30,
                    tint: active ? model.connection.tint : OCTheme.textMuted
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(server.displayName)
                        .font(OCTheme.mono(12, weight: active ? .medium : .regular))
                        .foregroundStyle(active ? OCTheme.textBright : OCTheme.textSecondary)
                        .lineLimit(1)

                    Text(server.baseURL)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer()

                if active {
                    Text(model.t("activo", "active"))
                        .font(OCTheme.mono(10, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(1)
                        .foregroundStyle(OCTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                                .fill(OCTheme.accent.opacity(0.12))
                        )
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .fill(active ? OCTheme.surfaceRaised : OCTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                    .stroke(active ? OCTheme.accent.opacity(0.45) : OCTheme.borderSoft, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(model.t("Olvidar servidor", "Forget server"), role: .destructive) {
                Task { await model.removeServer(server.id) }
            }
        }
    }
}
