import SwiftUI

/// Saved servers on the device: one list of OpenCode servers and another
/// list of SSH servers, to switch server, open an SSH terminal, add a new one
/// or forget them. Each kind keeps its password in the Keychain.
struct ServersSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var showPair = false
    @State private var showSSH = false

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(model.t(
                            "Servidores guardados en este iPhone. Elige uno para cambiar de servidor de OpenCode o abrir una terminal SSH.",
                            "Servers saved on this iPhone. Choose one to switch OpenCode server or open an SSH terminal."
                        ))
                        .font(OCTheme.mono(12))
                        .foregroundStyle(OCTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                        opencodeSection
                        sshSection

                        Spacer(minLength: 24)
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(model.t("Servidores", "Servers"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(model.t("Cerrar los servidores", "Close the servers"))
                }
            }
            .toolbarBackground(OCTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(OCTheme.isDark ? .dark : .light, for: .navigationBar)
        }
        .presentationBackground(OCTheme.canvas)
        .sheet(isPresented: $showPair) {
            PairServerSheet()
        }
        .sheet(isPresented: $showSSH) {
            NewSSHSheet { profile, password, save in
                showSSH = false
                dismiss()
                model.newSSHTerminal(profile: profile, password: password, save: save)
            } onCancel: {
                showSSH = false
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(OCTheme.canvas)
        }
    }

    private var opencodeSection: some View {
        OCFormSection(title: model.t("Servidores de OpenCode", "OpenCode servers")) {
            if model.servers.isEmpty {
                Text(model.t(
                    "No hay servidores de OpenCode guardados. Añade uno con su QR o su enlace de conexión.",
                    "No saved OpenCode servers. Add one with its QR or its connect link."
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.servers) { server in
                    opencodeRow(server)
                }
            }

            HStack(spacing: 8) {
                Button(model.t("Añadir con QR", "Add with QR")) {
                    showPair = true
                }
                .buttonStyle(OCSecondaryButtonStyle())

                if model.activeServerID != nil {
                    Button(model.t("Ajustes del servidor", "Server settings")) {
                        dismiss()
                        model.activeSection = .settings
                    }
                    .buttonStyle(OCGhostButtonStyle())
                }
            }

            Text(model.t(
                "Pulsa un servidor para cambiar a él. Mantenlo pulsado para olvidarlo; su contraseña está en el Llavero.",
                "Tap a server to switch to it. Long-press it to forget it; its password is in the Keychain."
            ))
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var sshSection: some View {
        OCFormSection(title: model.t("Servidores SSH", "SSH servers")) {
            if model.sshServers.isEmpty {
                Text(model.t(
                    "No hay servidores SSH guardados. Añade la IP, el puerto, el usuario y la contraseña.",
                    "No saved SSH servers. Add the IP, port, user and password."
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.sshServers) { profile in
                    sshRow(profile)
                }
            }

            Button(model.t("Añadir servidor SSH", "Add SSH server")) {
                showSSH = true
            }
            .buttonStyle(OCSecondaryButtonStyle())

            Text(model.t(
                "Pulsa un servidor SSH para abrir su terminal. Mantenlo pulsado para olvidarlo; la contraseña está en el Llavero.",
                "Tap an SSH server to open its terminal. Long-press it to forget it; the password is in the Keychain."
            ))
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func opencodeRow(_ server: ServerBookmark) -> some View {
        let active = server.id == model.activeServerID

        return Button {
            guard !active else { return }
            Haptics.selection()
            Task { await model.switchServer(to: server.id) }
            dismiss()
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

    private func sshRow(_ profile: SSHProfile) -> some View {
        Button {
            Haptics.selection()
            dismiss()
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
                dismiss()
                model.openSSHTerminal(profile)
            }
            Button(model.t("Olvidar servidor SSH", "Forget SSH server"), role: .destructive) {
                model.removeSSHServer(profile)
            }
        }
    }
}
