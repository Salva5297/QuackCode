import SwiftUI
import SwiftTerm
import UIKit

/// Terminal tab: the SwiftTerm view, the app's own key bar and, when asked
/// for, the app's full keyboard.
struct TerminalPane: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var session: TerminalSession

    /// Armed modifiers: they apply to the next key.
    @State private var armed: Set<TerminalKeyboardModifier> = []

    /// What the top bar's keyboard button showed on screen. The button acts
    /// on that and not on the state at the moment of the tap, because the
    /// tap outside the terminal dismisses the system keyboard before the
    /// button's action runs: the tap would then think there was no keyboard
    /// and open the app's full one instead of hiding.
    @State private var keyboardButtonShowsHide = false

    /// The app's own keyboard lives in the session, so the bar button can show
    /// and hide it even when the view is drawn again.
    private var showKeyboard: Binding<Bool> {
        Binding(
            get: { session.showsKeyboard },
            set: { session.showsKeyboard = $0 }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            TerminalViewRepresentable(session: session)
                // Restarting the shell in the same tab replaces the session:
                // without a new identity the coordinator and its SwiftTerm
                // view would keep the old PTY and the new output would go
                // nowhere.
                .id(session.ptyID)
                .background(Color(red: 0.05, green: 0.06, blue: 0.08))

            if let error = session.lastError, session.status.isLive {
                Text(error)
                    .font(OCTheme.mono(10))
                    .foregroundStyle(OCTheme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(OCTheme.canvas)
            }

            if !session.status.isLive {
                finishedBar
            }

            if showKeyboard.wrappedValue {
                TerminalKeyboardPanel(
                    session: session,
                    armed: $armed,
                    showKeyboard: showKeyboard
                )
                .transition(.move(edge: .bottom))
            } else {
                // With the app's own keyboard open these keys are superfluous:
                // they are already in the panel, in the same black style as in
                // the chat.
                TerminalKeyBar(
                    session: session,
                    armed: $armed,
                    showKeyboard: showKeyboard
                )
                .transition(.opacity)
            }
        }
        // Keyboard button in the bar (on the iPhone Duo, the right rail):
        // it hides the open keyboard and shows it again.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    session.toggleKeyboard(visible: keyboardButtonShowsHide)
                } label: {
                    Label(
                        session.isKeyboardVisible
                            ? app.t("Ocultar teclado", "Hide keyboard")
                            : app.t("Mostrar teclado", "Show keyboard"),
                        systemImage: session.isKeyboardVisible
                            ? "keyboard.chevron.compact.down"
                            : "keyboard"
                    )
                }
            }
        }
        // The app root installs the tap-outside gesture; here it only listens
        // for the notice to dismiss the app's own keyboard too.
        .onReceive(NotificationCenter.default.publisher(for: .dismissTerminalKeyboard)) { _ in
            session.showsKeyboard = false
        }
        .onChange(of: session.isKeyboardVisible, initial: true) { _, visible in
            keyboardButtonShowsHide = visible
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            // The system keyboard came up (the terminal took the focus): the
            // app's own steps aside so two keyboards are not stacked.
            session.systemKeyboardDidShow()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            session.systemKeyboardDidHide()
        }
    }

    /// When the PTY ends or the connection drops, the tab offers to restart
    /// the shell in the same tab, to reconnect, or to open another terminal in
    /// the same folder. On a narrow screen the buttons move to a second row
    /// instead of squeezing the status out.
    private var finishedBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                statusText
                Spacer(minLength: 8)
                finishedButtons
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    statusText
                    Spacer(minLength: 8)
                    reconnectAction
                }

                if !session.isSSH {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        restartButton
                        newTerminalButton
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(OCTheme.canvas)
        .overlay(alignment: .top) { OCDivider() }
    }

    private var statusText: some View {
        Text(session.status.label)
            .font(OCTheme.mono(10))
            .foregroundStyle(OCTheme.textMuted)
            .lineLimit(1)
    }

    @ViewBuilder
    private var reconnectAction: some View {
        if session.isSSH {
            Button(app.t("Reconectar", "Reconnect")) {
                session.reconnectSSH()
            }
            .buttonStyle(OCSecondaryButtonStyle())
        } else if case .disconnected = session.status, let client = app.client {
            reconnectButton(client)
        }
    }

    @ViewBuilder
    private var finishedButtons: some View {
        reconnectAction
        if !session.isSSH {
            restartButton
            newTerminalButton
        }
    }

    private func reconnectButton(_ client: OpenCodeClient) -> some View {
        Button(app.t("Reconectar", "Reconnect")) {
            session.reconnect(client: client)
        }
        .buttonStyle(OCSecondaryButtonStyle())
    }

    private var restartButton: some View {
        Button(app.t("Reiniciar shell", "Restart shell")) {
            Task { await app.restartTerminal(session.ptyID) }
        }
        .buttonStyle(OCSecondaryButtonStyle())
    }

    private var newTerminalButton: some View {
        Button(app.t("Nueva terminal", "New terminal")) {
            Task { await app.newTerminal(cwd: session.cwd) }
        }
        .buttonStyle(OCGhostButtonStyle())
    }
}

struct TerminalViewRepresentable: UIViewRepresentable {
    let session: TerminalSession

    func makeUIView(context: Context) -> KeyCommandTerminalView {
        let view = session.makeTerminalView()
        view.terminalDelegate = context.coordinator
        view.hardwareKeyHandler = { [weak session] chord in
            session?.send(chord: chord)
        }
        return view
    }

    func updateUIView(_ uiView: KeyCommandTerminalView, context: Context) {
        uiView.terminalDelegate = context.coordinator
        uiView.hardwareKeyHandler = { [weak session] chord in
            session?.send(chord: chord)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let session: TerminalSession

        init(session: TerminalSession) {
            self.session = session
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            Task { @MainActor in
                session.resize(cols: newCols, rows: newRows)
            }
        }

        func setTerminalTitle(source: TerminalView, title: String) {
            Task { @MainActor in
                session.updateTitleFromTerminal(title)
            }
        }

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            Task { @MainActor in
                session.send(Data(data))
            }
        }

        func scrolled(source: TerminalView, position: Double) {}

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}

        func bell(source: TerminalView) {}

        func clipboardCopy(source: TerminalView, content: Data) {}

        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}

        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}

/// TerminalView with a keyboard bridge: it adds Ctrl+key and Cmd+K to the app's
/// own commands (Ctrl+C, Ctrl+D, Ctrl+Z, Ctrl+L, Ctrl+K...) for a hardware
/// keyboard. In chats and the browser nothing is registered, so Cmd+letter still
/// goes to the system.
///
/// The on-screen keyboard does not live here: `TerminalPane` draws it with
/// SwiftUI, so the ⌘, ⌃ and ⌥ keys are always in view.
final class KeyCommandTerminalView: TerminalView {
    var hardwareKeyHandler: ((TerminalKeyChord) -> Void)?

    /// `false` while the app's own keyboard is open: the terminal does not
    /// take the focus then, so a tap on it does not bring up the system
    /// keyboard over it (or in its place).
    var allowsSystemKeyboard = true

    private var chordCommands: [UIKeyCommand] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildCommands()
        buildDismissGesture()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildCommands()
        buildDismissGesture()
    }

    /// While the app's own keyboard is open a tap on the terminal leaves the
    /// focus out: otherwise SwiftTerm would focus the terminal to type and the
    /// system keyboard would come up over the app's own keyboard (or in its
    /// place).
    override func becomeFirstResponder() -> Bool {
        guard allowsSystemKeyboard else { return false }
        return super.becomeFirstResponder()
    }

    /// A double tap in the terminal dismisses the keyboard (the system one and
    /// the app's own). SwiftTerm uses the double tap to select a word and open
    /// its menu; since here it is reserved for dismissing the keyboard, that
    /// menu is hidden right afterwards.
    private func buildDismissGesture() {
        let tap = UITapGestureRecognizer(
            target: self,
            action: #selector(dismissKeyboardGesture(_:))
        )
        tap.numberOfTapsRequired = 2
        // It does not eat the touches: the rest of the terminal's gestures
        // (long press, triple-tap selection, scroll…) keep working.
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
    }

    @objc private func dismissKeyboardGesture(_ gesture: UITapGestureRecognizer) {
        window?.endEditing(true)
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
        NotificationCenter.default.post(name: .dismissTerminalKeyboard, object: nil)
    }

    private func buildCommands() {
        chordCommands = TerminalKeyTable.hardwareChords.map { chord in
            let command = UIKeyCommand(
                input: chord.key,
                modifierFlags: chord.modifierFlags,
                action: #selector(keyCommandFired(_:))
            )
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + chordCommands
    }

    @objc private func keyCommandFired(_ sender: UIKeyCommand) {
        guard let input = sender.input else { return }

        var chord = TerminalKeyChord(key: input)
        let flags = sender.modifierFlags
        chord.control = flags.contains(.control)
        chord.option = flags.contains(.alternate)
        chord.shift = flags.contains(.shift)
        chord.command = flags.contains(.command)

        hardwareKeyHandler?(chord)
    }
}

extension TerminalKeyChord {
    var modifierFlags: UIKeyModifierFlags {
        var flags: UIKeyModifierFlags = []
        if control { flags.insert(.control) }
        if option { flags.insert(.alternate) }
        if shift { flags.insert(.shift) }
        if command { flags.insert(.command) }
        return flags
    }
}
