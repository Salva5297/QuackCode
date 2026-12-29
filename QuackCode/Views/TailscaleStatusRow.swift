import SwiftUI

/// Says whether the iPhone is inside a Tailscale network and lets you check
/// again. With Tailscale on, the server is reachable without user or password:
/// the VPN already encrypts and authenticates the connection.
struct TailscaleStatusRow: View {
    /// Observed so a change of language redraws the status and the button.
    @EnvironmentObject private var model: AppModel
    @State private var report = TailscaleStatus.current()

    var body: some View {
        VStack(alignment: .leading, spacing: OCTheme.spaceM) {
            HStack(alignment: .center, spacing: OCTheme.spaceM) {
                OCIconBadge(
                    symbol: "network",
                    size: 32,
                    tint: report.connected ? OCTheme.green : OCTheme.textMuted
                )

                Text(statusText)
                    .font(OCTheme.mono(11))
                    .foregroundStyle(OCTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }

            Button(model.t("Comprobar Tailscale", "Check Tailscale")) {
                report = TailscaleStatus.current()
                if report.connected {
                    Haptics.success()
                } else {
                    Haptics.warning()
                }
            }
            .buttonStyle(OCSecondaryButtonStyle())
        }
        .padding(OCTheme.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocPanel(fill: OCTheme.surface, border: OCTheme.borderSoft, radius: OCTheme.radiusPanel)
        .onAppear {
            report = TailscaleStatus.current()
        }
    }

    private var statusText: String {
        if let address = report.address {
            return model.t(
                "Tailscale: conectado (\(address))",
                "Tailscale: connected (\(address))"
            )
        }
        return model.t(
            "Tailscale: sin conexión. Es opcional: activa la VPN de Tailscale solo si tu servidor está en esa red.",
            "Tailscale: not connected. It is optional: turn on the Tailscale VPN only if your server is on that network."
        )
    }
}
