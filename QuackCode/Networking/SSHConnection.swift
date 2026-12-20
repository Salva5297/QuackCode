import Foundation
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

/// Direct SSH connection from the phone to the device: password
/// authentication and an interactive shell in a PTY.
///
/// The host key is accepted when it is presented: this is an app's own
/// connection, without the `known_hosts` and the strict checking of the
/// server's OpenSSH. The connection lives in the app, not in the OpenCode
/// server.
@MainActor
final class SSHConnection {
    enum State {
        case connected
        case exited(Int?)
        case failed(Error)
    }

    let profile: SSHProfile
    let password: String

    var onOutput: ((Data) -> Void)?
    var onState: ((State) -> Void)?

    private var channel: Channel?
    private var shellChannel: Channel?
    private var lastSize: (cols: Int, rows: Int)?
    private var pendingInput = Data()
    private var isClosed = false
    private var isConnecting = false
    private var hasFinished = false
    private var exitCode: Int?

    init(profile: SSHProfile, password: String) {
        self.profile = profile
        self.password = password
    }

    /// Starts the TCP connection, the SSH handshake, the password
    /// authentication and the shell, in that order.
    func connect() {
        guard !isClosed, !isConnecting, channel == nil, shellChannel == nil else { return }
        isConnecting = true

        let profile = self.profile
        let password = self.password
        let group = MultiThreadedEventLoopGroup.singleton
        let eventLoop = group.next()
        let waiter = SSHAuthWaiter(eventLoop: eventLoop, timeout: .seconds(20))
        let configuration = SSHClientConfiguration(
            userAuthDelegate: SSHPasswordDelegate(
                username: profile.username,
                password: password
            ),
            serverAuthDelegate: SSHHostKeyDelegate()
        )
        let sshHandler = SSHHandlerReference(handler: NIOSSHHandler(
            role: .client(configuration),
            allocator: ByteBufferAllocator(),
            inboundChildChannelInitializer: nil
        ))

        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                // The initializer runs on the channel's event loop, where the
                // synchronous pipeline operations live.
                do {
                    try channel.pipeline.syncOperations.addHandler(sshHandler.handler)
                    try channel.pipeline.syncOperations.addHandler(waiter)
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
            .connectTimeout(.seconds(15))
            .channelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_REUSEADDR), value: 1)
            .channelOption(ChannelOptions.socket(SocketOptionLevel(IPPROTO_TCP), TCP_NODELAY), value: 1)

        Task { [weak self] in
            do {
                let channel = try await bootstrap.connect(host: profile.host, port: profile.port).get()
                guard let self, !self.isClosed else {
                    channel.close(promise: nil)
                    // The waiter is let go here: it has to be answered, or
                    // SwiftNIO treats its pending promise as a fatal error.
                    waiter.fail(SSHError.connectionClosed)
                    return
                }

                self.channel = channel
                channel.closeFuture.whenComplete { [weak self] _ in
                    Task { @MainActor in self?.parentClosed() }
                }

                try await waiter.authenticated.get()
                guard !self.isClosed else {
                    channel.close(promise: nil)
                    return
                }

                let shell = try await self.openShell(sshHandler: sshHandler, parent: channel)
                guard !self.isClosed else {
                    shell.close(promise: nil)
                    channel.close(promise: nil)
                    return
                }

                self.shellChannel = shell
                self.isConnecting = false
                self.onState?(.connected)
                self.flushPendingInput()
            } catch {
                // The connection could not be made (the name did not resolve,
                // the port is closed or it timed out) or the handshake failed:
                // the waiter answers its promise here so it is not let go
                // pending. Without this, a saved SSH terminal to an
                // unreachable server (Tailscale off at launch, say) crashed
                // the app as soon as the workspace was restored.
                waiter.fail(error)

                guard let self, !self.isClosed else { return }
                let failure = Self.message(for: error, profile: profile)
                self.channel?.close(promise: nil)
                self.channel = nil
                self.shellChannel = nil
                self.finish(.failed(failure))
            }
        }
    }

    private func openShell(
        sshHandler: SSHHandlerReference,
        parent: Channel
    ) async throws -> Channel {
        let handler = SSHShellHandler(
            onData: { [weak self] data in
                Task { @MainActor [weak self] in self?.receive(data) }
            },
            onExit: { [weak self] code in
                Task { @MainActor [weak self] in self?.exitCode = code }
            },
            onFailure: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.finish(.failed(SSHError.invalidChannel))
                }
            },
            onClosed: { [weak self] in
                Task { @MainActor [weak self] in self?.shellClosed() }
            },
            onError: { [weak self] error in
                Task { @MainActor [weak self] in
                    guard let self, !self.isClosed, !self.hasFinished else { return }
                    self.finish(.failed(Self.message(for: error, profile: self.profile)))
                }
            }
        )

        let child = try await parent.eventLoop.flatSubmit {
            let promise = parent.eventLoop.makePromise(of: Channel.self)
            sshHandler.handler.createChannel(promise) { child, type in
                guard type == .session else {
                    return child.eventLoop.makeFailedFuture(SSHError.invalidChannel)
                }
                return child.pipeline.addHandler(handler)
            }
            return promise.futureResult
        }.get()

        let size = lastSize ?? (cols: 80, rows: 24)
        try await child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.PseudoTerminalRequest(
                wantReply: true,
                term: "xterm-256color",
                terminalCharacterWidth: size.cols,
                terminalRowHeight: size.rows,
                terminalPixelWidth: 0,
                terminalPixelHeight: 0,
                terminalModes: SSHTerminalModes([.ECHO: 1])
            )
        ).get()
        try await child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ShellRequest(wantReply: true)
        ).get()

        // The size may have changed while the channel was being created.
        if let current = lastSize, current.cols != size.cols || current.rows != size.rows {
            child.triggerUserOutboundEvent(
                SSHChannelRequestEvent.WindowChangeRequest(
                    terminalCharacterWidth: current.cols,
                    terminalRowHeight: current.rows,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0
                ),
                promise: nil
            )
        }

        return child
    }

    /// Types what the terminal receives: the bytes travel in channel data
    /// frames of the SSH session.
    func send(_ data: Data) {
        guard !data.isEmpty, !isClosed else { return }
        guard let shell = shellChannel else {
            pendingInput.append(data)
            return
        }
        write(data, to: shell)
    }

    private func write(_ data: Data, to channel: Channel) {
        var buffer = channel.allocator.buffer(capacity: data.count)
        buffer.writeBytes(data)
        channel.writeAndFlush(
            SSHChannelData(type: .channel, data: .byteBuffer(buffer)),
            promise: nil
        )
    }

    private func flushPendingInput() {
        guard !pendingInput.isEmpty, let shell = shellChannel else { return }
        let data = pendingInput
        pendingInput.removeAll(keepingCapacity: false)
        write(data, to: shell)
    }

    /// Tells the remote PTY its new size, so full-screen programs fill the
    /// phone's screen.
    func resize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0, !isClosed else { return }
        lastSize = (cols, rows)
        guard let shell = shellChannel else { return }
        shell.triggerUserOutboundEvent(
            SSHChannelRequestEvent.WindowChangeRequest(
                terminalCharacterWidth: cols,
                terminalRowHeight: rows,
                terminalPixelWidth: 0,
                terminalPixelHeight: 0
            ),
            promise: nil
        )
    }

    /// Closes the shell and the connection because the tab is gone or a new
    /// connection is about to be made.
    func close() {
        isClosed = true
        isConnecting = false
        let shell = shellChannel
        let parent = channel
        shellChannel = nil
        channel = nil
        shell?.close(promise: nil)
        parent?.close(promise: nil)
    }

    private func receive(_ data: Data) {
        guard !isClosed, !hasFinished else { return }
        onOutput?(data)
    }

    private func shellClosed() {
        guard !isClosed, !hasFinished else { return }
        if let exitCode {
            finish(.exited(exitCode))
        } else {
            finish(.failed(SSHError.connectionClosed))
        }
    }

    private func parentClosed() {
        guard !isClosed, !hasFinished else { return }
        if let exitCode {
            finish(.exited(exitCode))
        } else if isConnecting {
            finish(.failed(MessageError(
                spanish: "No se pudo conectar por SSH.",
                english: "Could not connect over SSH."
            )))
        } else {
            finish(.failed(SSHError.connectionClosed))
        }
    }

    private func finish(_ state: State) {
        guard !hasFinished else { return }
        hasFinished = true
        isConnecting = false
        let shell = shellChannel
        let parent = channel
        shellChannel = nil
        channel = nil
        onState?(state)
        shell?.close(promise: nil)
        parent?.close(promise: nil)
    }

    private static func message(for error: Error, profile: SSHProfile) -> Error {
        if let error = error as? SSHError {
            return error
        }

        let text = error.localizedDescription
        let lower = text.lowercased()

        if lower.contains("authentication")
            || lower.contains("auth failed") || lower.contains("permission denied")
        {
            return MessageError(
                spanish: "Usuario o contraseña incorrectos.",
                english: "Wrong username or password."
            )
        }
        if lower.contains("refused") {
            return MessageError(
                spanish: "No se pudo conectar con \(profile.host):\(profile.port).",
                english: "Could not connect to \(profile.host):\(profile.port)."
            )
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return MessageError(
                spanish: "La conexión con \(profile.host) tardó demasiado.",
                english: "The connection to \(profile.host) took too long."
            )
        }
        if lower.contains("unreachable") || lower.contains("no route") || lower.contains("network is down") {
            return MessageError(
                spanish: "No se pudo llegar a \(profile.host):\(profile.port).",
                english: "Could not reach \(profile.host):\(profile.port)."
            )
        }
        if lower.contains("key exchange") || lower.contains("kex") || lower.contains("host key") {
            return MessageError(
                spanish: "El servidor SSH no es compatible con este cliente.",
                english: "The SSH server is not compatible with this client."
            )
        }
        if lower.contains("closed") || lower.contains("eof") || lower.contains("shutdown") {
            return SSHError.connectionClosed
        }

        return MessageError(
            spanish: "No se pudo conectar por SSH: \(text)",
            english: "Could not connect over SSH: \(text)"
        )
    }
}

/// Carries `NIOSSHHandler` through the closures that run on its event loop:
/// NIOSSH marks its `Sendable` conformance unavailable, and the handler is
/// only ever touched on that loop.
private struct SSHHandlerReference: @unchecked Sendable {
    let handler: NIOSSHHandler
}

/// Errors of the direct SSH connection.
enum SSHError: LocalizedError {
    case timeout
    case connectionClosed
    case passwordNotSupported
    case authenticationFailed
    case invalidChannel

    var errorDescription: String? { message }

    var message: String {
        switch self {
        case .timeout:
            return L("La conexión tardó demasiado.", "The connection took too long.")
        case .connectionClosed:
            return L("La conexión SSH se cerró.", "The SSH connection closed.")
        case .passwordNotSupported:
            return L(
                "El servidor no acepta autenticación por contraseña.",
                "The server does not accept password authentication."
            )
        case .authenticationFailed:
            return L("Usuario o contraseña incorrectos.", "Wrong username or password.")
        case .invalidChannel:
            return L(
                "El servidor rechazó la terminal SSH.",
                "The server rejected the SSH terminal."
            )
        }
    }
}

/// Offers the password once. A second challenge means the server rejected
/// it: failing the promise stops the connection instead of trying forever.
private final class SSHPasswordDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
    private let username: String
    private let password: String
    private let lock = NSLock()
    private var offered = false

    init(username: String, password: String) {
        self.username = username
        self.password = password
    }

    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        lock.lock()
        let first = !offered
        offered = true
        lock.unlock()

        guard first else {
            nextChallengePromise.fail(SSHError.authenticationFailed)
            return
        }
        guard availableMethods.contains(.password) else {
            nextChallengePromise.fail(SSHError.passwordNotSupported)
            return
        }

        nextChallengePromise.succeed(
            NIOSSHUserAuthenticationOffer(
                username: username,
                serviceName: "",
                offer: .password(.init(password: password))
            )
        )
    }
}

/// Accepts the host key presented by the server, so an unknown server (for
/// example one just added to Tailscale) connects without a `known_hosts`.
private final class SSHHostKeyDelegate: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        validationCompletePromise.succeed(())
    }
}

/// Waits for the SSH handshake and the password authentication to finish.
private final class SSHAuthWaiter: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = Any

    private let promise: EventLoopPromise<Void>
    private let lock = NSLock()
    private var completed = false
    private var timeoutTask: Scheduled<Void>?

    init(eventLoop: EventLoop, timeout: TimeAmount) {
        promise = eventLoop.makePromise(of: Void.self)
        timeoutTask = eventLoop.scheduleTask(in: timeout) { [weak self] in
            self?.fail(SSHError.timeout)
        }
    }

    /// SwiftNIO treats a promise that is let go before it is answered as a
    /// fatal error: whichever path leaves the waiter first answers it.
    deinit {
        answer { promise.fail(SSHError.connectionClosed) }
    }

    var authenticated: EventLoopFuture<Void> {
        promise.futureResult
    }

    /// Answers the promise once; any later call does nothing.
    private func answer(_ body: () -> Void) {
        lock.lock()
        guard !completed else {
            lock.unlock()
            return
        }
        completed = true
        let task = timeoutTask
        timeoutTask = nil
        lock.unlock()

        body()
        task?.cancel()
    }

    func succeed() {
        answer { promise.succeed(()) }
    }

    func fail(_ error: Error) {
        answer { promise.fail(error) }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent {
            succeed()
        } else {
            context.fireUserInboundEventTriggered(event)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        fail(error)
    }

    func channelInactive(context: ChannelHandlerContext) {
        fail(SSHError.connectionClosed)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        fail(SSHError.connectionClosed)
    }
}

/// Receives the PTY output and the notices of the SSH shell channel.
private final class SSHShellHandler: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = Never
    typealias OutboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData

    private let onData: @Sendable (Data) -> Void
    private let onExit: @Sendable (Int) -> Void
    private let onFailure: @Sendable () -> Void
    private let onClosed: @Sendable () -> Void
    private let onError: @Sendable (Error) -> Void

    init(
        onData: @escaping @Sendable (Data) -> Void,
        onExit: @escaping @Sendable (Int) -> Void,
        onFailure: @escaping @Sendable () -> Void,
        onClosed: @escaping @Sendable () -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        self.onData = onData
        self.onExit = onExit
        self.onFailure = onFailure
        self.onClosed = onClosed
        self.onError = onError
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let value = self.unwrapInboundIn(data)
        guard case .byteBuffer(let buffer) = value.data else { return }
        switch value.type {
        case .channel, .stdErr:
            onData(Data(buffer.readableBytesView))
        default:
            break
        }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        context.write(data, promise: promise)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let status = event as? SSHChannelRequestEvent.ExitStatus {
            onExit(status.exitStatus)
        } else if event is ChannelFailureEvent {
            onFailure()
        } else if event is ChannelSuccessEvent {
            // Reply of the PTY or shell request; the output follows.
        } else {
            context.fireUserInboundEventTriggered(event)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        onClosed()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        onError(error)
    }
}
