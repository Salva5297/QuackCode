import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// Adds an OpenCode server: pointing the camera at its QR, pasting the link,
/// reading a photo or typing the details. Before saving, it shows what it has
/// understood so the user can confirm it.
struct PairServerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @StateObject private var scanner = QRScanner()

    @State private var mode: PairMode = .scan
    @State private var pairing: ServerPairing?
    @State private var message: String?
    @State private var cameraDenied = false
    @State private var connecting = false
    @State private var photoItem: PhotosPickerItem?

    @State private var manualURL = ""
    @State private var manualUser = "opencode"
    @State private var manualPassword = ""
    @State private var manualDirectory = ""

    private enum PairMode: String, CaseIterable, Identifiable {
        case scan
        case manual

        var id: String { rawValue }

        var label: String {
            switch self {
            case .scan:
                return L("Escanear", "Scan")
            case .manual:
                return L("Manual", "Manual")
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        OCEyebrow(text: model.t("Añadir servidor", "Add server"))

                        Text(model.t("Conecta con tu QuackCode", "Connect your QuackCode"))
                            .font(OCTheme.mono(20))
                            .foregroundStyle(OCTheme.textBright)

                        Text(model.t("Escanea el código QR de tu ordenador, pega su enlace o escribe los datos del servidor.", "Scan your computer's QR code, paste its link or type the server details."))
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let pairing {
                            confirmation(pairing)
                        } else {
                            modePicker

                            if mode == .scan {
                                scannerArea
                            } else {
                                manualForm
                            }
                        }

                        if let message {
                            Text(message)
                                .font(OCTheme.mono(11))
                                .foregroundStyle(OCTheme.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if pairing == nil {
                            Button(model.t("Probar la demo sin servidor", "Try the demo with no server")) {
                                dismiss()
                                Task { await model.startDemo() }
                            }
                            .buttonStyle(OCSecondaryButtonStyle())
                        }

                        HStack {
                            Button(model.t("Cerrar", "Close")) { dismiss() }
                                .buttonStyle(OCGhostButtonStyle())
                            Spacer()
                        }

                        Spacer(minLength: 24)
                    }
                    .padding(18)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .task(id: mode) {
                if mode == .scan, pairing == nil {
                    await startCamera()
                } else {
                    scanner.stop()
                }
            }
            .onAppear {
                scanner.onCode = { code in
                    handle(code)
                }
            }
            .onChange(of: photoItem) { _, newItem in
                if let newItem {
                    Task { await readPhoto(newItem) }
                }
            }
            .onDisappear {
                scanner.stop()
            }
        }
    }

    // MARK: - Parts of the sheet

    private var modePicker: some View {
        Picker(model.t("Modo", "Mode"), selection: $mode) {
            ForEach(PairMode.allCases) { option in
                Text(option.label).tag(option)
            }
        }
        .pickerStyle(.segmented)
    }

    private var scannerArea: some View {
        VStack(spacing: 12) {
            ZStack {
                if scanner.isRunning {
                    QRCameraPreview(session: scanner.session)
                } else {
                    OCTheme.surface
                }

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(OCTheme.textBright.opacity(0.7), lineWidth: 1.5)
                    .frame(width: 220, height: 220)

                if cameraDenied {
                    notice(model.t("Permite el acceso a la cámara en Ajustes del iPhone para escanear el QR. También puedes pegar el enlace o usar una foto.", "Allow camera access in the iPhone's Settings to scan the QR. You can also paste the link or use a photo."))
                } else if let failure = scanner.failure {
                    notice(failure)
                }
            }
            .frame(height: 330)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                    .stroke(OCTheme.border, lineWidth: 1)
            )

            let fromPhotoTitle = model.t("Desde foto", "From photo")

            HStack(spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text(fromPhotoTitle)
                        .font(OCTheme.mono(12, weight: .medium))
                        .foregroundStyle(OCTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                                .fill(OCTheme.surfaceButton)
                        )
                }
                .buttonStyle(.plain)

                Button(model.t("Pegar enlace", "Paste link")) {
                    pasteFromClipboard()
                }
                .buttonStyle(OCSecondaryButtonStyle())

                if scanner.torchAvailable {
                    Button {
                        scanner.toggleTorch()
                    } label: {
                        Image(systemName: scanner.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    }
                    .buttonStyle(OCGhostButtonStyle())
                }
            }

            Text(model.t("Vale el enlace de conexión https://…/auth/connect/… con su código: dura cinco minutos y es de un solo uso, así que pégalo aquí sin abrirlo antes en el navegador. También el enlace opencode://pair… del ordenador o el QR de una captura.", "The connect link https://…/auth/connect/… with its code works: it lasts five minutes and is single-use, so paste it here without opening it in the browser first. The computer's opencode://pair… link or the QR from a screenshot also works."))
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var manualForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            OCFormSection(title: model.t("Servidor", "Server")) {
                OCTextField(
                    placeholder: model.t(
                        "https://…/auth/connect/… o http://0.0.0.0:4096",
                        "https://…/auth/connect/… or http://0.0.0.0:4096"
                    ),
                    text: $manualURL,
                    keyboard: .URL
                )

                OCTextField(placeholder: model.t("Usuario", "User"), text: $manualUser)

                OCTextField(
                    placeholder: model.t("Contraseña (opcional)", "Password (optional)"),
                    text: $manualPassword,
                    secure: true
                )

                if ConnectionSettings(baseURL: manualURL, username: manualUser)
                    .sendsPasswordUnencrypted(manualPassword) {
                    Text(model.t(
                        "La contraseña viaja sin cifrar en esta conexión (http://).",
                        "The password travels unencrypted on this connection (http://)."
                    ))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                OCTextField(placeholder: model.t("Carpeta por defecto (opcional)", "Default folder (optional)"), text: $manualDirectory)

                Text(model.t("También puedes pegar aquí el enlace de conexión completo, con su código, sin abrirlo antes en el navegador.", "You can also paste the full connect link here, with its code, without opening it in the browser first."))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(model.t("Revisar servidor", "Review server")) {
                reviewManual()
            }
            .buttonStyle(OCPrimaryButtonStyle(fullWidth: true))
        }
    }

    private func confirmation(_ server: ServerPairing) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            OCEyebrow(text: model.t("Servidor encontrado", "Server found"))

            Text(server.displayName)
                .font(OCTheme.mono(16, weight: .medium))
                .foregroundStyle(OCTheme.textBright)

            Text(server.baseURL)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textSecondary)
                .textSelection(.enabled)

            OCDivider()

            detailRow(model.t("Usuario", "User"), server.username)
            detailRow(model.t("Contraseña", "Password"), server.hasPassword ? model.t("Incluida", "Included") : model.t("No necesaria", "Not needed"))
            detailRow(model.t("Código", "Code"), server.hasConnectCode ? model.t("Incluido (5 min)", "Included (5 min)") : model.t("No", "No"))
            detailRow(model.t("Carpeta", "Folder"), server.directory.isEmpty ? model.t("La del servidor", "The server's") : server.directory)

            if server.connectionSettings.sendsPasswordUnencrypted(server.password) {
                Text(model.t(
                    "La contraseña viaja sin cifrar en esta conexión (http://).",
                    "The password travels unencrypted on this connection (http://)."
                ))
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button(model.t("Cambiar", "Change")) {
                    reset()
                }
                .buttonStyle(OCGhostButtonStyle())
                .disabled(connecting)

                Spacer()

                Button(connecting ? model.t("Conectando…", "Connecting…") : model.t("Añadir y conectar", "Add and connect")) {
                    Task { await connect(server) }
                }
                .buttonStyle(OCPrimaryButtonStyle())
                .disabled(connecting)
            }
            .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .fill(OCTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusPanel, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(OCTheme.mono(10))
                .foregroundStyle(OCTheme.textMuted)
            Spacer()
            Text(value)
                .font(OCTheme.mono(11))
                .foregroundStyle(OCTheme.textPrimary)
                .lineLimit(1)
        }
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(OCTheme.mono(11))
            .foregroundStyle(OCTheme.amber)
            .multilineTextAlignment(.center)
            .padding(18)
    }

    // MARK: - Actions

    private func startCamera() async {
        var allowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized

        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            allowed = await AVCaptureDevice.requestAccess(for: .video)
        }

        cameraDenied = !allowed
        if allowed {
            scanner.start()
        }
    }

    private func handle(_ code: String) {
        guard pairing == nil else { return }

        guard let found = ServerPairing.parse(code) else {
            Haptics.warning()
            message = model.t("Ese enlace no sirve para conectar. Copia el enlace entero, con el código que va después de /auth/connect/, o genera otro con make v2-pair.", "That link cannot connect. Copy the whole link, with the code after /auth/connect/, or generate another with make v2-pair.")
            return
        }

        Haptics.success()
        scanner.stop()
        message = nil
        pairing = found
    }

    private func readPhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }

        guard let data = try? await item.loadTransferable(type: Data.self) else {
            message = model.t("No se pudo leer la foto.", "Could not read the photo.")
            return
        }

        guard let code = QRPhotoDecoder.decode(data) else {
            Haptics.warning()
            message = model.t("No he encontrado ningún QR en esa foto.", "No QR code was found in that photo.")
            return
        }

        handle(code)
    }

    private func pasteFromClipboard() {
        let text = UIPasteboard.general.string ?? ""

        guard let found = ServerPairing.parse(text) else {
            Haptics.warning()
            message = model.t("El portapapeles no tiene un enlace de OpenCode.", "The clipboard has no OpenCode link.")
            return
        }

        Haptics.success()
        scanner.stop()
        message = nil
        pairing = found
    }

    private func reviewManual() {
        guard let found = ServerPairing.manual(
            url: manualURL,
            username: manualUser,
            password: manualPassword,
            directory: manualDirectory
        ) else {
            message = model.t("La dirección no es válida. Escribe algo como http://0.0.0.0:4096.", "The address is not valid. Type something like http://0.0.0.0:4096.")
            return
        }

        message = nil
        pairing = found
    }

    private func reset() {
        pairing = nil
        message = nil

        if mode == .scan {
            Task { await startCamera() }
        }
    }

    private func connect(_ server: ServerPairing) async {
        connecting = true
        message = nil

        await model.addServer(server)

        connecting = false

        if case .connected = model.connection {
            Haptics.success()
            dismiss()
        } else {
            Haptics.warning()
            message = model.t("El servidor quedó guardado, pero no responde: \(model.connection.summary)", "The server was saved, but it does not answer: \(model.connection.summary)")
        }
    }
}
