import SwiftUI
import UIKit

/// Shows the active server's QR to add it on another device.
struct ServerQRSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var includePassword = true
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ZStack {
                OCTheme.canvas.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 16) {
                    OCEyebrow(text: model.t("Compartir servidor", "Share server"))

                    Text(model.activeBookmark?.displayName ?? model.t("Servidor", "Server"))
                        .font(OCTheme.mono(20))
                        .foregroundStyle(OCTheme.textBright)
                        .lineLimit(1)

                    if let pairing = currentPairing, let image = QRCode.image(for: pairing.encoded, scale: 10) {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding(18)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white)
                            )
                            .frame(maxWidth: 300)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(model.t("Código QR del servidor", "Server QR code"))
                    } else {
                        Text(model.t("Este servidor no tiene una dirección válida.", "This server does not have a valid address."))
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.amber)
                    }

                    Toggle(isOn: $includePassword) {
                        Text(model.t("Incluir contraseña", "Include password"))
                            .font(OCTheme.mono(12))
                            .foregroundStyle(OCTheme.textPrimary)
                    }
                    .tint(OCTheme.accent)

                    Text(includePassword
                         ? model.t("El código contiene la contraseña del servidor. Muéstralo solo a tus dispositivos.", "The code contains the server password. Show it only to your devices.")
                         : model.t("Quien escanee el código tendrá que escribir la contraseña a mano.", "Whoever scans the code will have to type the password by hand."))
                        .font(OCTheme.mono(10))
                        .foregroundStyle(OCTheme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button(copied ? model.t("Copiado", "Copied") : model.t("Copiar enlace", "Copy link")) {
                            copyLink()
                        }
                        .buttonStyle(OCSecondaryButtonStyle())
                        .disabled(currentPairing == nil)

                        Spacer()

                        Button(model.t("Cerrar", "Close")) { dismiss() }
                            .buttonStyle(OCGhostButtonStyle())
                    }

                    Spacer()
                }
                .padding(18)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var currentPairing: ServerPairing? {
        guard var pairing = model.activePairing else { return nil }
        if !includePassword {
            pairing.password = ""
        }
        return pairing
    }

    private func copyLink() {
        guard let pairing = currentPairing else { return }
        UIPasteboard.general.string = pairing.encoded
        Haptics.success()
        copied = true
    }
}
