import SwiftUI

/// Geometry tracked without redrawing the strip on every scroll frame: where
/// each tab sits and how wide the visible viewport is. It lets a tab change
/// move the strip only when the new tab is actually off screen.
private final class TabStripGeometry {
    var frames: [UUID: CGRect] = [:]
    var viewportWidth: CGFloat = 0

    func isVisible(_ id: UUID) -> Bool {
        guard viewportWidth > 0, let frame = frames[id] else { return false }
        return frame.minX >= 0 && frame.maxX <= viewportWidth
    }
}

struct TabStripView: View {
    @EnvironmentObject private var model: AppModel

    @State private var geometry = TabStripGeometry()

    var compact = false
    var onNewBrowser: (() -> Void)?
    var onNewSSH: (() -> Void)?
    var onServers: (() -> Void)?
    var onNewLocalChat: (() -> Void)?
    var onHarnessBoard: (() -> Void)?
    var onGitCLI: (() -> Void)?
    var onHarnesses: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(model.tabs) { item in
                            TabItemView(item: item, isActive: item.id == model.activeTabID, compact: compact)
                                .id(item.id)
                                .onGeometryChange(for: CGRect.self) { tab in
                                    tab.frame(in: .named("tabStrip"))
                                } action: { frame in
                                    geometry.frames[item.id] = frame
                                }
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .coordinateSpace(.named("tabStrip"))
                .onGeometryChange(for: CGFloat.self) { strip in
                    strip.size.width
                } action: { width in
                    geometry.viewportWidth = width
                }
                // Con muchas pestañas la activa puede quedar fuera del tramo
                // visible: al abrirla o cambiarla, la tira se desplaza hasta ella
                // solo si de verdad no se ve; si ya se ve, no se mueve.
                .onChange(of: model.activeTabID, initial: true) { _, id in
                    guard let id else { return }
                    if geometry.isVisible(id) { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }

            NewTabMenu(
                compact: compact,
                onNewBrowser: onNewBrowser,
                onNewSSH: onNewSSH,
                onServers: onServers,
                onNewLocalChat: onNewLocalChat,
                onHarnessBoard: onHarnessBoard,
                onGitCLI: onGitCLI,
                onHarnesses: onHarnesses
            )
                .padding(.horizontal, 8)
        }
        .frame(height: OCTheme.tapTarget)
        .background(OCTheme.canvas)
        .overlay(alignment: .bottom) {
            OCDivider()
        }
    }
}

private struct TabItemView: View {
    @EnvironmentObject private var model: AppModel

    let item: TabItem
    let isActive: Bool
    let compact: Bool

    /// Name being edited while the rename dialog is open.
    @State private var draftTitle = ""
    @State private var isRenaming = false

    var body: some View {
        HStack(spacing: 6) {
            OCStatusDot(color: model.indicator(for: item).color, size: 4)
                .opacity(model.indicator(for: item) == .none ? 0 : 1)

            Image(systemName: item.tab.iconName)
                .font(.system(size: 10, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? OCTheme.accent : OCTheme.textFaint)

            Text(model.title(for: item))
                .font(OCTheme.mono(12, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? OCTheme.textBright : OCTheme.textMuted)
                .lineLimit(1)
                .frame(maxWidth: compact ? 110 : 160, alignment: .leading)

            if model.unread(for: item) > 0 {
                Text("\(min(model.unread(for: item), 99))")
                    .font(OCTheme.mono(9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                            .fill(OCTheme.accent)
                    )
            }

            // The close mark stays small, as on the site, and its tap target
            // grows to the strip's height so it is not a 13 pt bullseye.
            Button {
                model.closeTab(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(isActive ? OCTheme.textSecondary : OCTheme.textFaint)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.t("Cerrar \(model.title(for: item))", "Close \(model.title(for: item))"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        // The active tab stops at the strip: without this, the background
        // stretches through the bottom safe area to the edge of the screen.
        .background(isActive ? OCTheme.surfaceRaised : Color.clear, ignoresSafeAreaEdges: [])
        .overlay(alignment: .top) {
            Rectangle()
                .fill(isActive ? OCTheme.accent : Color.clear)
                .frame(height: 2)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectTab(item.id)
        }
        .animation(.easeOut(duration: 0.16), value: isActive)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(unreadValue)
        .contextMenu {
            Button {
                draftTitle = model.title(for: item)
                isRenaming = true
            } label: {
                Label(model.t("Renombrar…", "Rename…"), systemImage: "pencil")
            }

            if let ptyID = item.tab.terminalPtyID {
                Button {
                    Task { await model.restartTerminal(ptyID) }
                } label: {
                    Label(model.t("Reiniciar shell", "Restart shell"), systemImage: "arrow.clockwise")
                }
            }

            if let profile = item.tab.sshProfile {
                Button {
                    model.reconnectSSH(profile.id)
                } label: {
                    Label(model.t("Reconectar SSH", "Reconnect SSH"), systemImage: "arrow.clockwise")
                }
            }

            Divider()

            Button(model.t("Cerrar", "Close")) { model.closeTab(item.id) }
            if case .terminal = item.tab {
                Button(model.t("Cerrar y terminar", "Close and terminate"), role: .destructive) {
                    model.closeTab(item.id, terminate: true)
                }
            }
            Divider()
            Button(model.t("Mover a la izquierda", "Move left")) { model.moveTab(item.id, by: -1) }
            Button(model.t("Mover a la derecha", "Move right")) { model.moveTab(item.id, by: 1) }
            if item.id != model.activeTabID {
                Divider()
                Button(model.t("Abrir al lado", "Open beside")) { model.setSplit(item.id) }
            }
        }
        .alert(model.t("Renombrar pestaña", "Rename tab"), isPresented: $isRenaming) {
            TextField(model.t("Nombre", "Name"), text: $draftTitle)

            Button(model.t("Guardar", "Save")) {
                model.renameTab(item.id, to: draftTitle)
                Haptics.tap()
            }

            Button(model.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(model.t("El nombre vacío devuelve el título que da el servidor. En un chat se cambia también en el servidor.", "An empty name returns the title the server gives. In a chat it is also changed on the server."))
        }
    }

    /// What the tab says for VoiceOver: the unread count, if any.
    private var unreadValue: String {
        let count = model.unread(for: item)
        guard count > 0 else { return "" }
        return model.t("\(count) mensajes sin leer", "\(count) unread messages")
    }
}

struct NewTabMenu: View {
    @EnvironmentObject private var model: AppModel

    var compact = false
    var onNewBrowser: (() -> Void)?
    var onNewSSH: (() -> Void)?
    var onServers: (() -> Void)?
    var onNewLocalChat: (() -> Void)?
    var onHarnessBoard: (() -> Void)?
    var onGitCLI: (() -> Void)?
    var onHarnesses: (() -> Void)?

    var body: some View {
        Menu {
            Button {
                Task { await model.newChat() }
            } label: {
                Label(model.t("Nueva sesión", "New session"), systemImage: "bubble.left.and.text.bubble.right")
            }

            Button {
                onHarnessBoard?()
            } label: {
                Label(model.t("Tablero de arneses", "Harness board"), systemImage: "square.grid.2x2")
            }
            .disabled(onHarnessBoard == nil)

            Button {
                if let onNewLocalChat {
                    onNewLocalChat()
                } else {
                    _ = model.newLocalChat()
                }
            } label: {
                Label(model.t("Chat con modelo local", "Local model chat"), systemImage: "cpu")
            }

            Button {
                Task { await model.newTerminal() }
            } label: {
                Label(model.t("Nueva terminal", "New terminal"), systemImage: "terminal")
            }

            Button {
                onNewSSH?()
            } label: {
                Label(model.t("Terminal por SSH", "Terminal over SSH"), systemImage: "network")
            }
            .disabled(onNewSSH == nil)

            Button {
                if let onNewBrowser {
                    onNewBrowser()
                } else {
                    model.newBrowser(rawURL: "")
                }
            } label: {
                Label(model.t("Nuevo navegador", "New browser"), systemImage: "globe")
            }

            Button {
                onGitCLI?()
            } label: {
                Label(
                    model.t("GitLab / GitHub CLI", "GitLab / GitHub CLI"),
                    systemImage: "chevron.left.forwardslash.chevron.right"
                )
            }
            .disabled(onGitCLI == nil)

            Button {
                onHarnesses?()
            } label: {
                Label(
                    model.t("Arneses CLI", "CLI harnesses"),
                    systemImage: "hammer"
                )
            }
            .disabled(onHarnesses == nil)

            Divider()

            Button {
                onServers?()
            } label: {
                Label(model.t("Servidores", "Servers"), systemImage: "server.rack")
            }
            .disabled(onServers == nil)

            Button {
                Task { await model.reopenLiveTerminals() }
            } label: {
                Label(model.t("Reabrir terminales vivas", "Reopen live terminals"), systemImage: "arrow.clockwise")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(OCTheme.textSecondary)
                .frame(width: compact ? 28 : 30, height: compact ? 28 : 30)
                .background(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .fill(OCTheme.surfaceButton)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                        .stroke(OCTheme.border, lineWidth: 1)
                )
                // The box stays at 30 pt and the tap target grows to 44.
                .frame(width: OCTheme.tapTarget, height: OCTheme.tapTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(model.t("Nueva pestaña", "New tab"))
    }
}
