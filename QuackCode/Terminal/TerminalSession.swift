import Foundation
import SwiftTerm
import UIKit

enum TerminalStatus: Equatable {
    case connecting
    case running
    case exited(Int?)
    case disconnected(String)

    var label: String {
        switch self {
        case .connecting:
            return L("Conectando", "Connecting")
        case .running:
            return L("En marcha", "Running")
        case .exited(let code):
            if let code {
                return L("Salió (\(code))", "Exited (\(code))")
            }
            return L("Salió", "Exited")
        case .disconnected(let message):
            return message.isEmpty ? L("Desconectada", "Disconnected") : message
        }
    }

    var isLive: Bool {
        switch self {
        case .connecting, .running:
            return true
        case .exited, .disconnected:
            return false
        }
    }
}

/// A server terminal: the PTY lives there and this class keeps the WebSocket,
/// the local buffer and the state shown in the tab.
///
/// OpenCode 2.2 has two implementations. The classic one (`POST /api/pty`) is
/// broken in 2.2 (it answers 500), so the app uses the persistent one
/// (`POST /api/experimental/session/{id}/terminal`), which lives inside a
/// server session. The identifier's prefix tells which one it is.
@MainActor
final class TerminalSession: ObservableObject {
    let ptyID: String
    let cwd: String
    let backend: TerminalBackend

    @Published var title: String
    @Published var status: TerminalStatus
    @Published var lastError: String?
    /// The failures behind the visible error and a disconnected status, kept
    /// so their text follows a change of language.
    private var lastFailure: Error?
    private var disconnectFailure: Error?

    /// Which keyboards the terminal shows (the system one and the app's own).
    @Published private(set) var keyboard = TerminalKeyboardState()

    /// The app's full keyboard in view. Showing it dismisses the system
    /// keyboard when it was in view; hiding it leaves the key bar.
    var showsKeyboard: Bool {
        get { keyboard.showsOwn }
        set { update { $0.setOwnKeyboard(newValue) } }
    }

    /// System keyboard in view (the terminal has the focus).
    var systemKeyboardVisible: Bool { keyboard.showsSystem }

    private(set) var cursor: Int?

    private var socket: PtySocket?
    private var client: OpenCodeClient?
    private var pendingData = Data()
    private var carriedBytes = Data()
    /// What arrived and waits for the next flush into SwiftTerm, and the flush
    /// already scheduled. A command like `yes` sends thousands of frames per
    /// second: they are gathered so the main thread is not kept inside the
    /// terminal, which left the whole app without answering.
    private var feedBuffer = Data()
    private var feedTask: Task<Void, Never>?
    /// The erase sequences (`clear`, Ctrl+L) of the text fed to the view.
    private var eraseScanner = TerminalEraseScanner()
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var isClosed = false
    private var isConnecting = false
    private var terminalView: KeyCommandTerminalView?
    private var lastSize: (cols: Int, rows: Int)?
    /// Direct SSH terminal: its profile, password and live connection, apart
    /// from the server's PTY.
    let sshProfile: SSHProfile?
    private let sshPassword: String
    private var sshConnection: SSHConnection?

    init(
        ptyID: String,
        cwd: String,
        title: String,
        info: PtyInfo?,
        backend: TerminalBackend? = nil
    ) {
        self.ptyID = ptyID
        self.cwd = cwd
        self.title = title
        self.backend = backend ?? TerminalBackend.detect(ptyID: ptyID)
        self.sshProfile = nil
        self.sshPassword = ""

        if let info, !info.isRunning {
            self.status = .exited(info.exitCode)
        } else {
            self.status = .connecting
        }
    }

    /// A terminal that connects directly from the phone to a device over
    /// SSH: the OpenCode server is not in the middle.
    init(profile: SSHProfile, password: String) {
        self.ptyID = "ssh-\(profile.id.uuidString)"
        self.cwd = ""
        self.title = profile.displayName
        self.backend = .classic
        self.sshProfile = profile
        self.sshPassword = password
        self.status = .connecting
    }

    var isSSH: Bool { sshProfile != nil }

    var isPersistent: Bool { backend == .persistent }

    /// `true` if any keyboard is visible in the terminal (the system one or the
    /// app's).
    var isKeyboardVisible: Bool {
        keyboard.isVisible
    }

    /// Shows or hides the terminal's keyboard from the top bar, as the button
    /// looked on screen when it was tapped: with a keyboard in view it hides
    /// it, and with none it shows the system keyboard with the key bar over
    /// it. The app's full keyboard opens only from the key bar.
    func toggleKeyboard(visible: Bool) {
        update { $0.toggleKeyboardButton(visible: visible) }
    }

    /// Closes the app's full keyboard and the system one, leaving the key bar.
    func hideKeyboard() {
        update { $0.hideAllKeyboards() }
    }

    /// Shows the system keyboard with the key bar over it: the app's full
    /// keyboard steps aside and the terminal takes the focus.
    func showSystemKeyboard() {
        update { $0.showSystemKeyboard() }
    }

    /// The system keyboard came up (the terminal took the focus): the app's own
    /// keyboard steps aside so the two are not stacked.
    func systemKeyboardDidShow() {
        update {
            $0.systemKeyboardShowed()
            return .none
        }
    }

    /// The system keyboard went away.
    func systemKeyboardDidHide() {
        update {
            $0.systemKeyboardHid()
            return .none
        }
    }

    /// Applies a change of the keyboard state and what it asks of the
    /// responder: give up the focus, take it, or nothing.
    private func update(_ change: (inout TerminalKeyboardState) -> TerminalKeyboardAction) {
        var next = keyboard
        let action = change(&next)
        if next != keyboard {
            keyboard = next
        }
        // While the app's full keyboard is open, the terminal does not take
        // the focus: a tap on it must not bring up the system keyboard.
        terminalView?.allowsSystemKeyboard = keyboard.allowsSystemKeyboard

        switch action {
        case .none:
            break
        case .dismissSystem:
            hideSystemKeyboard()
        case .focusTerminal:
            _ = terminalView?.becomeFirstResponder()
        }
    }

    /// Forces the terminal to give up the focus. `endEditing` finishes the job
    /// when `resignFirstResponder` is not enough.
    func hideSystemKeyboard() {
        _ = terminalView?.resignFirstResponder()
        terminalView?.window?.endEditing(true)
        dismissKeyboard()
    }

    /// The same view is reused when switching tab or layout, so the scrollback
    /// and the cursor survive.
    @discardableResult
    func makeTerminalView() -> KeyCommandTerminalView {
        if let terminalView { return terminalView }

        let view = KeyCommandTerminalView(frame: .zero)
        view.allowsSystemKeyboard = keyboard.allowsSystemKeyboard
        view.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        view.nativeBackgroundColor = UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
        view.nativeForegroundColor = UIColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1)
        view.caretColor = UIColor(red: 0.99, green: 0.46, blue: 0.35, alpha: 1)
        // SwiftTerm brings its own accessory keyboard (esc, tab, ctrl, arrows…)
        // above the system one. The app already has its own bar in this house
        // style, so it is removed to avoid stacking two different keyboards.
        view.inputAccessoryView = nil

        self.terminalView = view

        let replay = pendingData
        pendingData.removeAll()
        if !replay.isEmpty {
            feed(replay, into: view)
        }

        return view
    }

    func connect(client: OpenCodeClient) {
        guard sshProfile == nil else { return }
        guard !isClosed else { return }
        if case .exited = status { return }
        guard socket == nil, !isConnecting else { return }

        self.client = client
        isConnecting = true
        status = .connecting

        Task { [weak self] in
            guard let self else { return }

            if self.isPersistent {
                // The ticket is optional (the cookie is enough), but the server
                // issues it and accepts it: it is used when available.
                let ticket = await client.persistentPTYTicket(id: self.ptyID)
                guard !self.isClosed else {
                    self.isConnecting = false
                    return
                }
                self.openSocket(client: client, ticket: ticket)
            } else {
                // The classic WebSocket needs a single-use ticket. It is
                // requested first and, if the server is old and lacks the
                // route, the connection is made without it.
                let ticket = await client.ptyConnectTicket(id: self.ptyID, directory: self.cwd)
                guard !self.isClosed else {
                    self.isConnecting = false
                    return
                }
                self.openSocket(client: client, ticket: ticket)
            }
        }
    }

    private func openSocket(client: OpenCodeClient, ticket: String?) {
        isConnecting = false

        guard !isClosed else { return }
        if case .exited = status { return }
        guard socket == nil else { return }

        let request: URLRequest?
        if isPersistent {
            request = client.persistentPTYSocketRequest(
                id: ptyID,
                cursor: cursor,
                ticket: ticket
            )
        } else {
            request = client.ptySocketRequest(
                id: ptyID,
                directory: cwd,
                cursor: cursor,
                ticket: ticket
            )
        }

        guard let request else {
            setDisconnected(MessageError(
                spanish: "La URL de la terminal no es válida.",
                english: "The terminal URL is not valid."
            ))
            return
        }

        let socket = PtySocket(mode: isPersistent ? .persistent : .classic)
        self.socket = socket

        socket.onConnected = { [weak self] in
            guard let self else { return }
            self.reconnectAttempt = 0
            if !self.status.isLive {
                self.status = .running
            }
            self.clearLastError()
        }

        socket.onData = { [weak self] data in
            guard let self else { return }
            if self.isPersistent, let cursor = self.cursor {
                self.cursor = cursor + data.count
            }
            self.receive(data)
        }

        socket.onCursor = { [weak self] value in
            self?.cursor = value
        }

        socket.onAttached = { [weak self] info, endOffset in
            guard let self else { return }
            if let endOffset {
                self.cursor = endOffset
            }
            if let info {
                self.apply(info)
            }
        }

        socket.onExit = { [weak self] code in
            guard let self else { return }
            self.status = .exited(code)
        }

        socket.onClosed = { [weak self] error in
            self?.handleClosed(error)
        }

        socket.onError = { [weak self] error in
            self?.setLastError(error)
        }

        socket.connect(request: request)
    }

    private func apply(_ info: PtyInfo) {
        let value = info.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty, value != title {
            title = value
        }

        if info.isRunning {
            if !status.isLive {
                status = .running
            }
        } else {
            status = .exited(info.exitCode)
        }
    }

    private func receive(_ data: Data) {
        guard terminalView != nil else {
            pendingData.append(data)
            let limit = 400 * 1024
            if pendingData.count > limit {
                pendingData.removeFirst(pendingData.count - limit)
            }
            return
        }

        feedBuffer.append(data)
        let limit = 512 * 1024
        if feedBuffer.count > limit {
            feedBuffer.removeFirst(feedBuffer.count - limit)
        }
        scheduleFeed()
    }

    /// Feeds what has arrived on the next frame, not on every frame.
    private func scheduleFeed() {
        guard feedTask == nil else { return }

        feedTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard let self, !Task.isCancelled else { return }
            self.feedTask = nil
            self.flushFeed()
        }
    }

    private func flushFeed() {
        guard !feedBuffer.isEmpty, let view = terminalView else { return }

        let data = feedBuffer
        feedBuffer = Data()
        feed(data, into: view)
    }

    /// Feeds SwiftTerm with valid text and keeps the incomplete end of a UTF-8
    /// character for the next chunk.
    private func feed(_ data: Data, into view: KeyCommandTerminalView) {
        carriedBytes.append(data)
        drainIntoView()
    }

    private func drainIntoView() {
        guard let view = terminalView else {
            carriedBytes.removeAll(keepingCapacity: false)
            return
        }

        // A chunk that is not UTF-8 used to drop one byte and call this method
        // again: with a few kilobytes of binary output the tab ended in a stack
        // overflow. It is a loop now, and a chunk that is pure noise is let go
        // instead of being walked byte by byte.
        var dropped = 0

        while !carriedBytes.isEmpty {
            if let text = String(data: carriedBytes, encoding: .utf8) {
                carriedBytes.removeAll(keepingCapacity: true)
                deliver(text, into: view)
                return
            }

            // Drops up to 3 trailing bytes that form an incomplete character.
            var cut = min(3, carriedBytes.count)
            var fed = false
            while cut > 0 {
                let head = carriedBytes.prefix(carriedBytes.count - cut)
                if !head.isEmpty, let text = String(data: head, encoding: .utf8) {
                    carriedBytes = Data(carriedBytes.suffix(cut))
                    deliver(text, into: view)
                    fed = true
                    break
                }
                cut -= 1
            }
            if fed { return }

            // Invalid sequence: one byte is dropped and it is tried again.
            dropped += 1
            if dropped > 4_096 || carriedBytes.count <= 1 {
                carriedBytes.removeAll(keepingCapacity: false)
                return
            }
            carriedBytes = Data(carriedBytes.dropFirst())
        }
    }

    /// Gives the text to SwiftTerm and, when it clears the screen or the
    /// scrollback (the shell's `clear`: `ESC [ 3 J ESC [ H ESC [ 2 J`), takes
    /// the view to the first row of the screen: the erased text leaves the
    /// prompt at the top, but SwiftTerm keeps the view's old scroll offset and
    /// the prompt would wait at the top until scrolled there by hand.
    private func deliver(_ text: String, into view: KeyCommandTerminalView) {
        view.feed(text: text)

        let erase = eraseScanner.consume(text)
        guard erase.clearedScreen else { return }
        scrollToScreen(in: view, scrollbackCleared: erase.clearedScrollback)
    }

    private func scrollToScreen(in view: KeyCommandTerminalView, scrollbackCleared: Bool) {
        let terminal = view.getTerminal()
        let rows = max(1, terminal.rows)
        guard view.bounds.height > 0 else { return }
        let cellHeight = view.bounds.height / CGFloat(rows)

        // `clear` trims the scrollback: the lines left are the screen.
        if scrollbackCleared {
            let height = CGFloat(rows) * cellHeight
            if view.contentSize.height != height {
                view.contentSize = CGSize(width: view.contentSize.width, height: height)
            }
        }

        let top = CGPoint(x: view.contentOffset.x, y: CGFloat(terminal.buffer.yDisp) * cellHeight)
        if view.contentOffset != top {
            view.contentOffset = top
        }
    }

    private func setLastError(_ error: Error) {
        lastFailure = error
        lastError = ErrorText.localized(error)
    }

    private func clearLastError() {
        lastFailure = nil
        if lastError != nil { lastError = nil }
    }

    /// Shows the terminal as disconnected with a failure, keeping it so the
    /// text follows a change of language.
    private func setDisconnected(_ failure: Error) {
        disconnectFailure = failure
        status = .disconnected(ErrorText.localized(failure))
    }

    /// Rewrites the visible error and the disconnection in the app's new
    /// language.
    func relocalizeError() {
        if let lastFailure {
            let message = ErrorText.localized(lastFailure)
            if message != lastError { lastError = message }
        }
        if let disconnectFailure, case .disconnected(let message) = status {
            let text = ErrorText.localized(disconnectFailure)
            if text != message { status = .disconnected(text) }
        }
    }

    private func handleClosed(_ failure: Error?) {
        if let socket {
            socket.onData = nil
            socket.onCursor = nil
            socket.onAttached = nil
            socket.onExit = nil
            socket.onClosed = nil
            socket.onError = nil
        }
        self.socket = nil

        guard !isClosed else { return }
        if case .exited = status { return }

        // Before reconnecting, it asks the server whether the PTY is still
        // alive: if it ended, the tab shows its exit code instead of retrying.
        Task { [weak self] in
            guard let self, let client = self.client else { return }

            if self.isPersistent {
                do {
                    let info = try await client.persistentPTY(id: self.ptyID)
                    if info.isRunning {
                        self.scheduleReconnect()
                    } else {
                        self.status = .exited(info.exitCode)
                    }
                } catch let error as OpenCodeClientError {
                    // The server deletes the persistent PTY when it ends: a 404
                    // (or 400) means the process exited, not that the network
                    // is down.
                    if case .http(let code, _) = error,
                       self.backend.lookupFailureMeansExit(code) {
                        self.status = .exited(nil)
                    } else {
                        self.setDisconnected(failure ?? MessageError(
                            spanish: "La conexión se cerró.",
                            english: "The connection closed."
                        ))
                        self.scheduleReconnect()
                    }
                } catch {
                    self.setDisconnected(failure ?? MessageError(
                        spanish: "La conexión se cerró.",
                        english: "The connection closed."
                    ))
                    self.scheduleReconnect()
                }
                return
            }

            do {
                let info = try await client.pty(id: self.ptyID, directory: self.cwd)
                if info.isRunning {
                    self.scheduleReconnect()
                } else {
                    self.status = .exited(info.exitCode)
                }
            } catch let error as OpenCodeClientError {
                // The classic PTY answers 404 or 410 when its process is no
                // longer on the server: the tab shows that it ended instead
                // of retrying the lookup six times as a network error.
                if case .http(let code, _) = error,
                   self.backend.lookupFailureMeansExit(code) {
                    self.status = .exited(nil)
                } else {
                    self.setDisconnected(failure ?? MessageError(
                        spanish: "La conexión se cerró.",
                        english: "The connection closed."
                    ))
                    self.scheduleReconnect()
                }
            } catch {
                self.setDisconnected(failure ?? MessageError(
                    spanish: "La conexión se cerró.",
                    english: "The connection closed."
                ))
                self.scheduleReconnect()
            }
        }
    }

    /// Reconnects by hand, with a fresh retry budget.
    func reconnect(client: OpenCodeClient) {
        reconnectAttempt = 0
        clearLastError()
        disconnect()
        connect(client: client)
    }

    /// Resumes a terminal that was left disconnected while the app was in the
    /// background. Running, connecting, exited and closed terminals do nothing.
    func resumeAfterForeground() {
        guard !isClosed else { return }
        guard case .disconnected = status else { return }
        if sshProfile != nil {
            reconnectSSH()
            return
        }
        guard let client else { return }
        reconnectAttempt = 0
        clearLastError()
        connect(client: client)
    }

    private func scheduleReconnect() {
        guard !isClosed else { return }

        reconnectTask?.cancel()
        reconnectAttempt += 1

        // After several attempts it stops retrying and shows the reason: an
        // endless loop of connections fixes nothing and hides the error.
        guard reconnectAttempt <= 6 else {
            setDisconnected(lastFailure ?? MessageError(
                spanish: "No se pudo conectar con la terminal.",
                english: "Could not connect to the terminal."
            ))
            return
        }

        let delay = min(10.0, pow(2.0, Double(reconnectAttempt)))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !self.isClosed else { return }
            if let client = self.client {
                self.connect(client: client)
            }
        }
    }

    func send(_ data: Data) {
        if let sshConnection {
            sshConnection.send(data)
            return
        }
        socket?.send(data)
    }

    /// Connects the direct SSH terminal to its device with the profile's
    /// host, user and password.
    func connectSSH() {
        guard let profile = sshProfile, !isClosed else { return }
        if sshConnection != nil {
            switch status {
            case .connecting, .running:
                return
            default:
                break
            }
        }

        let connection = SSHConnection(profile: profile, password: sshPassword)
        if let lastSize {
            connection.resize(cols: lastSize.cols, rows: lastSize.rows)
        }
        connection.onOutput = { [weak self] data in
            self?.receive(data)
        }
        connection.onState = { [weak self] state in
            self?.handleSSHState(state)
        }
        sshConnection = connection
        status = .connecting
        clearLastError()
        connection.connect()
    }

    /// Reconnects the direct SSH terminal keeping its scrollback in the same
    /// tab.
    func reconnectSSH() {
        guard sshProfile != nil, !isClosed else { return }
        disconnect()
        status = .connecting
        clearLastError()
        connectSSH()
    }

    private func handleSSHState(_ state: SSHConnection.State) {
        switch state {
        case .connected:
            status = .running
            clearLastError()
        case .exited(let code):
            status = .exited(code)
            sshConnection = nil
        case .failed(let error):
            setDisconnected(error)
            sshConnection = nil
        }
    }

    func send(_ text: String) {
        guard let sequence = TerminalKeyTable.sequence(for: TerminalKeyChord(key: text)) else { return }
        send(Data(sequence.utf8))
    }

    func send(chord: TerminalKeyChord) {
        guard let sequence = TerminalKeyTable.sequence(for: chord) else { return }
        send(Data(sequence.utf8))
    }

    func resize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0 else { return }
        if let lastSize, lastSize.cols == cols, lastSize.rows == rows { return }
        lastSize = (cols, rows)

        if isSSH {
            sshConnection?.resize(cols: cols, rows: rows)
            return
        }

        guard let client else { return }
        Task {
            if isPersistent {
                try? await client.resizePersistentPTY(id: ptyID, cols: cols, rows: rows)
            } else {
                try? await client.resizePTY(id: ptyID, directory: cwd, cols: cols, rows: rows)
            }
        }
    }

    func updateTitleFromTerminal(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != title else { return }
        title = trimmed
    }

    func close(terminate: Bool, client: OpenCodeClient?) {
        isClosed = true
        disconnect()

        if terminate, let client, !isSSH {
            Task {
                if isPersistent {
                    try? await client.deletePersistentPTY(id: ptyID)
                } else {
                    try? await client.deletePTY(id: ptyID, directory: cwd)
                }
            }
        }
    }

    func disconnect() {
        reconnectTask?.cancel()
        reconnectTask = nil
        feedTask?.cancel()
        feedTask = nil
        sshConnection?.close()
        sshConnection = nil
        feedBuffer.removeAll(keepingCapacity: false)
        socket?.disconnect(report: false)
        socket = nil
    }
}
