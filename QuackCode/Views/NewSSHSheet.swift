import SwiftUI

/// New direct SSH terminal: the device's IP (or name), the port, the user and
/// the password. The connection goes from the phone to that device, not
/// through the OpenCode server's terminal. The server can be saved next to
/// the OpenCode ones, with its password in the Keychain.
struct NewSSHSheet: View {
    @EnvironmentObject private var model: AppModel

    let onOpen: (SSHProfile, String, Bool) -> Void
    let onCancel: () -> Void

    @State private var host = ""
    @State private var port = "22"
    @State private var username = ""
    @State private var password = ""
    @State private var saveServer = true
    @State private var selectedID: UUID?

    private var parsed: Result<SSHProfile, SSHProfileError> {
        SSHProfile.parse(host: host, port: port, username: username)
    }

    private var target: SSHProfile? {
        if case .success(let profile) = parsed { return profile }
        return nil
    }

    private var hasInput: Bool {
        !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !password.isEmpty
    }

    private var canOpen: Bool {
        target != nil && !password.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                OCEyebrow(text: model.t("Terminal SSH directa", "Direct SSH terminal"))

                if !model.sshServers.isEmpty {
                    savedServers
                }

                OCTextField(
                    placeholder: model.t("IP o nombre · 0.0.0.0", "IP or host · 0.0.0.0"),
                    text: $host,
                    keyboard: .URL
                )

                HStack(spacing: 8) {
                    OCTextField(
                        placeholder: model.t("Puerto · 22", "Port · 22"),
                        text: $port,
                        keyboard: .numberPad
                    )
                    .frame(width: 112)

                    OCTextField(
                        placeholder: model.t("Usuario · usuario", "User · user"),
                        text: $username
                    )
                }

                OCTextField(
                    placeholder: model.t("Contraseña", "Password"),
                    text: $password,
                    secure: true
                )

                if let target {
                    Text(target.displayName)
                        .font(OCTheme.mono(10, weight: .medium))
                        .foregroundStyle(OCTheme.textSecondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else if hasInput, case .failure(let error) = parsed {
                    Text(error.message)
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                } else if hasInput && password.isEmpty {
                    Text(model.t("Escribe la contraseña.", "Type the password."))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.amber)
                }

                Toggle(isOn: $saveServer) {
                    Text(model.t("Guardar servidor SSH", "Save SSH server"))
                        .font(OCTheme.mono(11))
                        .foregroundStyle(OCTheme.textPrimary)
                }
                .tint(OCTheme.accent)

                Text(model.t(
                    "Se conecta directamente desde el iPhone al equipo, sin pasar por la terminal del servidor. Acepta la clave del servidor SSH automáticamente y guarda la contraseña en el Llavero. Con «Guardar servidor SSH» queda en la lista para volver a usarlo.",
                    "Connects directly from the iPhone to the device, without going through the server's terminal. It accepts the SSH server's key automatically and keeps the password in the Keychain. With “Save SSH server” it stays in the list to use again."
                ))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 8) {
                Button(model.t("Cancelar", "Cancel"), action: onCancel)
                    .buttonStyle(OCGhostButtonStyle())

                Spacer()

                Button(model.t("Abrir", "Open")) {
                    open()
                }
                .buttonStyle(OCPrimaryButtonStyle())
                .disabled(!canOpen)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(OCTheme.canvas)
            .overlay(alignment: .top) { OCDivider() }
        }
        .background(OCTheme.canvas)
        .scrollDismissesKeyboard(.interactively)
    }

    private var savedServers: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                OCEyebrow(text: model.t("Servidores SSH guardados", "Saved SSH servers"))
                Spacer()
                Button(model.t("Nuevo", "New")) {
                    clear()
                }
                .buttonStyle(OCGhostButtonStyle())
            }

            ForEach(model.sshServers) { profile in
                HStack(spacing: 6) {
                    Button {
                        use(profile)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: selectedID == profile.id ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(
                                    selectedID == profile.id
                                        ? OCTheme.accent
                                        : OCTheme.textMuted
                                )

                            Text(profile.displayName)
                                .font(OCTheme.mono(
                                    11,
                                    weight: selectedID == profile.id ? .medium : .regular
                                ))
                                .foregroundStyle(
                                    selectedID == profile.id
                                        ? OCTheme.textBright
                                        : OCTheme.textSecondary
                                )
                                .lineLimit(1)

                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 7)
                        .padding(.horizontal, 9)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                                .fill(OCTheme.surfaceRaised)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.t(
                        "Usar \(profile.displayName)",
                        "Use \(profile.displayName)"
                    ))

                    Button {
                        model.removeSSHServer(profile)
                        if selectedID == profile.id { selectedID = nil }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(OCTheme.textMuted)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.t("Olvidar servidor SSH", "Forget SSH server"))
                }
            }
        }
    }

    private func use(_ profile: SSHProfile) {
        Haptics.selection()
        host = profile.host
        port = String(profile.port)
        username = profile.username
        password = Keychain.load(account: profile.keychainAccount)
        selectedID = profile.id
        saveServer = true
    }

    private func clear() {
        Haptics.selection()
        host = ""
        port = "22"
        username = ""
        password = ""
        selectedID = nil
        saveServer = true
    }

    private func open() {
        guard let target, !password.isEmpty else { return }
        let profile: SSHProfile
        if saveServer, let selectedID {
            profile = SSHProfile(
                id: selectedID,
                host: target.host,
                port: target.port,
                username: target.username
            )
        } else {
            profile = target
        }
        onOpen(profile, password, saveServer)
    }
}
