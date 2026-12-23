import Foundation
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

/// One-shot SSH command runner for harness checks and discovery. It mirrors
/// `SSHConnection` (password auth, host key accepted on presentation) but opens
/// a session channel without a PTY and frames the output with a random sentinel.
struct SSHCommandRunner: HarnessCommandTransport, HarnessProcessTransport {
    func run(request: HarnessCommandRequest) -> AsyncThrowingStream<HarnessCommandEvent, Error> {
        AsyncThrowingStream { continuation in
            let box = HarnessSessionBox()
            let task = Task { @MainActor in
                let session = HarnessRunnerSession(request: request, continuation: continuation)
                box.session = session
                await session.start()
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { @MainActor in
                    box.session?.cancel()
                }
            }
        }
    }

    func start(_ request: HarnessProcessRequest, onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) -> HarnessProcessHandle {
        let handle = SSHInteractiveHandle()
        let startTask = Task { @MainActor in
            let session = SSHInteractiveSession(
                request: request,
                onEvent: onEvent
            )
            guard handle.attach(session) else { return }
            await session.start()
        }
        handle.setStartTask(startTask)
        return handle
    }
}

private final class HarnessSessionBox: @unchecked Sendable {
    @MainActor var session: HarnessRunnerSession?
}

@MainActor
private final class HarnessRunnerSession {
    private let request: HarnessCommandRequest
    private let continuation: AsyncThrowingStream<HarnessCommandEvent, Error>.Continuation
    private var framer: CommandOutputFramer
    private var channel: Channel?
    private var shellChannel: Channel?
    private var timeoutTask: Scheduled<Void>?
    private var isFinished = false

    init(
        request: HarnessCommandRequest,
        continuation: AsyncThrowingStream<HarnessCommandEvent, Error>.Continuation
    ) {
        self.request = request
        self.continuation = continuation
        self.framer = CommandOutputFramer(nonce: request.nonce, streaming: request.streaming)
    }

    func start() async {
        let profile = request.profile
        let group = MultiThreadedEventLoopGroup.singleton
        let eventLoop = group.next()
        let timeoutSeconds = request.timeout ?? 20
        let timeAmount = TimeAmount.milliseconds(Int64(timeoutSeconds * 1000))
        let waiter = HarnessSSHAuthWaiter(eventLoop: eventLoop, timeout: timeAmount)
        let configuration = SSHClientConfiguration(
            userAuthDelegate: HarnessSSHPasswordDelegate(
                username: profile.username,
                password: request.password
            ),
            serverAuthDelegate: HarnessSSHHostKeyDelegate()
        )
        let sshHandler = HarnessSSHHandlerReference(handler: NIOSSHHandler(
            role: .client(configuration),
            allocator: ByteBufferAllocator(),
            inboundChildChannelInitializer: nil
        ))

        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                do {
                    try channel.pipeline.syncOperations.addHandler(sshHandler.handler)
                    try channel.pipeline.syncOperations.addHandler(waiter)
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
            .connectTimeout(timeAmount)

        if request.timeout != nil {
            timeoutTask = eventLoop.scheduleTask(in: timeAmount) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.fail(.timedOut)
                }
            }
        }

        do {
            let channel = try await bootstrap.connect(host: profile.host, port: profile.port).get()
            if Task.isCancelled {
                channel.close(promise: nil)
                waiter.fail(HarnessRunError.cancelled)
                cancel()
                return
            }
            self.channel = channel
            channel.closeFuture.whenComplete { [weak self] _ in
                Task { @MainActor [weak self] in self?.closed() }
            }

            try await waiter.authenticated.get()
            if Task.isCancelled {
                channel.close(promise: nil)
                cancel()
                return
            }

            let shell = try await openShell(sshHandler: sshHandler, parent: channel)
            if Task.isCancelled {
                shell.close(promise: nil)
                channel.close(promise: nil)
                cancel()
                return
            }
            self.shellChannel = shell

            var buffer = shell.allocator.buffer(capacity: request.script.utf8.count + 1)
            buffer.writeString(request.script + "\n")
            shell.writeAndFlush(
                SSHChannelData(type: .channel, data: .byteBuffer(buffer)),
                promise: nil
            )
        } catch {
            waiter.fail(error)
            fail(Self.mapped(error))
        }
    }

    func receive(_ data: Data) {
        guard !isFinished else { return }
        for event in framer.consume(data) {
            switch event {
            case .output(let output):
                continuation.yield(.output(output))
            case .exited(let code):
                continuation.yield(.exited(code))
                finish()
            }
        }
    }

    func closed() {
        guard !isFinished else { return }
        switch framer.finish() {
        case .some(.truncated):
            fail(.truncated)
        case .some(.missingSentinel):
            continuation.yield(.missingSentinel)
            finish()
        case .none:
            finish()
        }
    }

    func cancel() {
        guard !isFinished else { return }
        fail(.cancelled)
    }

    func fail(_ error: HarnessRunError) {
        guard !isFinished else { return }
        finish(throwing: error)
    }

    private func finish(throwing error: Error? = nil) {
        guard !isFinished else { return }
        isFinished = true
        timeoutTask?.cancel()
        timeoutTask = nil
        let shell = shellChannel
        let parent = channel
        shellChannel = nil
        channel = nil
        shell?.close(promise: nil)
        parent?.close(promise: nil)
        if let error {
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
    }

    private func openShell(
        sshHandler: HarnessSSHHandlerReference,
        parent: Channel
    ) async throws -> Channel {
        let handler = HarnessSSHOutputHandler(
            onData: { [weak self] data in
                Task { @MainActor [weak self] in self?.receive(data) }
            },
            onExit: { [weak self] _ in
                Task { @MainActor [weak self] in self?.closed() }
            },
            onFailure: { [weak self] in
                Task { @MainActor [weak self] in self?.fail(.invalidChannel) }
            },
            onClosed: { [weak self] in
                Task { @MainActor [weak self] in self?.closed() }
            },
            onError: { [weak self] _ in
                Task { @MainActor [weak self] in self?.fail(.connectionClosed) }
            }
        )

        let child = try await parent.eventLoop.flatSubmit {
            let promise = parent.eventLoop.makePromise(of: Channel.self)
            sshHandler.handler.createChannel(promise) { child, type in
                guard type == .session else {
                    return child.eventLoop.makeFailedFuture(HarnessRunError.invalidChannel)
                }
                return child.pipeline.addHandler(handler)
            }
            return promise.futureResult
        }.get()

        try await child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ShellRequest(wantReply: true)
        ).get()
        return child
    }

    private static func mapped(_ error: Error) -> HarnessRunError {
        if let error = error as? HarnessRunError {
            return error
        }
        let text = error.localizedDescription.lowercased()
        if text.contains("authentication") || text.contains("auth failed")
            || text.contains("permission denied")
        {
            return .authenticationFailed
        }
        if text.contains("timed out") || text.contains("timeout") {
            return .timedOut
        }
        if text.contains("refused") || text.contains("unreachable")
            || text.contains("no route") || text.contains("network is down")
        {
            return .unreachable
        }
        if text.contains("closed") || text.contains("eof") || text.contains("shutdown") {
            return .connectionClosed
        }
        if text.contains("key exchange") || text.contains("kex") || text.contains("host key") {
            return .invalidChannel
        }
        return .unreachable
    }
}

private struct HarnessSSHHandlerReference: @unchecked Sendable {
    let handler: NIOSSHHandler
}

private final class HarnessSSHPasswordDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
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
            nextChallengePromise.fail(HarnessRunError.authenticationFailed)
            return
        }
        guard availableMethods.contains(.password) else {
            nextChallengePromise.fail(HarnessRunError.passwordNotSupported)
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

private final class HarnessSSHHostKeyDelegate: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        validationCompletePromise.succeed(())
    }
}

private final class HarnessSSHAuthWaiter: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = Any

    private let promise: EventLoopPromise<Void>
    private let lock = NSLock()
    private var completed = false
    private var timeoutTask: Scheduled<Void>?

    init(eventLoop: EventLoop, timeout: TimeAmount) {
        promise = eventLoop.makePromise(of: Void.self)
        timeoutTask = eventLoop.scheduleTask(in: timeout) { [weak self] in
            self?.fail(HarnessRunError.timedOut)
        }
    }

    deinit {
        answer { promise.fail(HarnessRunError.connectionClosed) }
    }

    var authenticated: EventLoopFuture<Void> {
        promise.futureResult
    }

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
        fail(HarnessRunError.connectionClosed)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        fail(HarnessRunError.connectionClosed)
    }
}

private final class HarnessSSHOutputHandler: ChannelDuplexHandler, @unchecked Sendable {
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
            // Reply of the shell request; output follows.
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


private final class SSHInteractiveHandle: HarnessProcessHandle, @unchecked Sendable {
    @MainActor private var session: SSHInteractiveSession?
    @MainActor private var closed = false
    private let lock = NSLock()
    private var startTaskStorage: Task<Void, Never>?

    func setStartTask(_ task: Task<Void, Never>) {
        lock.lock()
        startTaskStorage = task
        lock.unlock()
    }

    @MainActor
    func attach(_ session: SSHInteractiveSession) -> Bool {
        guard !closed else {
            session.close()
            return false
        }
        self.session = session
        return true
    }

    func write(_ data: Data) async throws {
        try await writeOnMain(data)
    }

    @MainActor
    private func writeOnMain(_ data: Data) async throws {
        guard !closed, let session else {
            throw HarnessRunError.connectionClosed
        }
        try await session.write(data)
    }

    func close() async {
        await closeOnMain()
    }

    @MainActor
    private func closeOnMain() {
        guard !closed else { return }
        closed = true
        lock.lock()
        let startTask = startTaskStorage
        startTaskStorage = nil
        lock.unlock()
        startTask?.cancel()
        let current = session
        session = nil
        current?.close()
    }
}

@MainActor
private final class SSHInteractiveSession {
    private let request: HarnessProcessRequest
    private let onEvent: @Sendable (HarnessProcessEvent) -> Void
    private var framer: CommandOutputFramer
    private var channel: Channel?
    private var shellChannel: Channel?
    private var timeoutTask: Scheduled<Void>?
    private let lifecycle = HarnessProcessStartLifecycle()
    private var isFinished = false
    private var startCompleted = false
    private var readyError: HarnessRunError?
    private var readyWaiters: [CheckedContinuation<Channel, Error>] = []

    init(
        request: HarnessProcessRequest,
        onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void
    ) {
        self.request = request
        self.onEvent = onEvent
        self.framer = CommandOutputFramer(nonce: request.nonce, streaming: true)
    }

    func start() async {
        guard !isFinished, lifecycle.begin() else { return }
        let profile = request.profile
        let group = MultiThreadedEventLoopGroup.singleton
        let eventLoop = group.next()
        let timeoutSeconds = request.timeout
        let timeAmount = TimeAmount.milliseconds(Int64(max(0.001, timeoutSeconds) * 1000))
        let waiter = HarnessSSHAuthWaiter(eventLoop: eventLoop, timeout: timeAmount)
        let configuration = SSHClientConfiguration(
            userAuthDelegate: HarnessSSHPasswordDelegate(
                username: profile.username,
                password: request.password
            ),
            serverAuthDelegate: HarnessSSHHostKeyDelegate()
        )
        let sshHandler = HarnessSSHHandlerReference(handler: NIOSSHHandler(
            role: .client(configuration),
            allocator: ByteBufferAllocator(),
            inboundChildChannelInitializer: nil
        ))
        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                do {
                    try channel.pipeline.syncOperations.addHandler(sshHandler.handler)
                    try channel.pipeline.syncOperations.addHandler(waiter)
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
            .connectTimeout(timeAmount)

        timeoutTask = eventLoop.scheduleTask(in: timeAmount) { [weak self] in
            Task { @MainActor [weak self] in
                self?.fail(.timedOut)
            }
        }

        do {
            let channel = try await bootstrap.connect(host: profile.host, port: profile.port).get()
            guard !Task.isCancelled, !isFinished, !lifecycle.isClosed,
                  lifecycle.advance(to: .authenticating)
            else {
                channel.close(promise: nil)
                close()
                return
            }
            self.channel = channel
            channel.closeFuture.whenComplete { [weak self] _ in
                Task { @MainActor [weak self] in self?.closed() }
            }

            try await waiter.authenticated.get()
            guard !Task.isCancelled, !isFinished, !lifecycle.isClosed,
                  lifecycle.advance(to: .openingChannel)
            else {
                channel.close(promise: nil)
                close()
                return
            }

            let shell = try await openShell(sshHandler: sshHandler, parent: channel)
            guard !Task.isCancelled, !isFinished, !lifecycle.isClosed,
                  lifecycle.advance(to: .openingShell)
            else {
                shell.close(promise: nil)
                channel.close(promise: nil)
                close()
                return
            }
            self.shellChannel = shell

            guard !Task.isCancelled, !isFinished, !lifecycle.isClosed,
                  lifecycle.beginWritingScript()
            else {
                shell.close(promise: nil)
                channel.close(promise: nil)
                close()
                return
            }
            var buffer = shell.allocator.buffer(capacity: request.script.utf8.count + 1)
            buffer.writeString(request.script + "\n")
            let startPromise = shell.eventLoop.makePromise(of: Void.self)
            shell.writeAndFlush(
                SSHChannelData(type: .channel, data: .byteBuffer(buffer)),
                promise: startPromise
            )
            try await startPromise.futureResult.get()
            guard !Task.isCancelled, !isFinished, !lifecycle.isClosed,
                  lifecycle.markReady()
            else {
                shell.close(promise: nil)
                channel.close(promise: nil)
                close()
                return
            }
            timeoutTask?.cancel()
            timeoutTask = nil
            startCompleted = true
            resolveReady(.success(shell))
        } catch {
            guard !isFinished, !Task.isCancelled, !lifecycle.isClosed else {
                return
            }
            waiter.fail(error)
            fail(Self.mapped(error))
        }
    }

    func write(_ data: Data) async throws {
        guard !isFinished else { throw HarnessRunError.connectionClosed }
        let shell = try await waitForShell()
        guard !isFinished else { throw HarnessRunError.connectionClosed }
        var buffer = shell.allocator.buffer(capacity: data.count)
        buffer.writeBytes(data)
        let promise = shell.eventLoop.makePromise(of: Void.self)
        shell.writeAndFlush(
            SSHChannelData(type: .channel, data: .byteBuffer(buffer)),
            promise: promise
        )
        do {
            try await promise.futureResult.get()
        } catch {
            throw Self.mapped(error)
        }
    }

    func close() {
        lifecycle.close()
        guard !isFinished else { return }
        isFinished = true
        resolveReady(.failure(.connectionClosed))
        cleanUp()
    }

    private func waitForShell() async throws -> Channel {
        if startCompleted, let shellChannel { return shellChannel }
        if let readyError { throw readyError }
        if isFinished || lifecycle.isClosed { throw HarnessRunError.connectionClosed }
        return try await withCheckedThrowingContinuation { continuation in
            readyWaiters.append(continuation)
        }
    }

    private func resolveReady(_ result: Result<Channel, HarnessRunError>) {
        if case .failure(let error) = result {
            readyError = error
        }
        let waiters = readyWaiters
        readyWaiters.removeAll()
        for waiter in waiters {
            switch result {
            case .success(let shell):
                waiter.resume(returning: shell)
            case .failure(let error):
                waiter.resume(throwing: error)
            }
        }
    }

    func receive(_ data: Data) {
        guard !isFinished else { return }
        for event in framer.consume(data) {
            switch event {
            case .output(let output):
                onEvent(.output(output))
            case .exited(let code):
                onEvent(.exited(code))
                finish()
                return
            }
        }
        if framer.isTruncated {
            fail(.truncated)
        }
    }

    func closed() {
        guard !isFinished else { return }
        switch framer.finish() {
        case .some(.truncated):
            fail(.truncated)
        case .some(.missingSentinel):
            fail(.connectionClosed)
        case .none:
            finish()
        }
    }

    func fail(_ error: HarnessRunError) {
        guard !isFinished else { return }
        isFinished = true
        resolveReady(.failure(error))
        cleanUp()
        onEvent(.failed(error))
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        resolveReady(.failure(.connectionClosed))
        cleanUp()
    }

    private func cleanUp() {
        lifecycle.close()
        timeoutTask?.cancel()
        timeoutTask = nil
        let shell = shellChannel
        let parent = channel
        shellChannel = nil
        channel = nil
        shell?.close(promise: nil)
        parent?.close(promise: nil)
    }

    private func openShell(
        sshHandler: HarnessSSHHandlerReference,
        parent: Channel
    ) async throws -> Channel {
        let handler = HarnessSSHOutputHandler(
            onData: { [weak self] data in
                Task { @MainActor [weak self] in self?.receive(data) }
            },
            onExit: { [weak self] _ in
                Task { @MainActor [weak self] in self?.closed() }
            },
            onFailure: { [weak self] in
                Task { @MainActor [weak self] in self?.fail(.invalidChannel) }
            },
            onClosed: { [weak self] in
                Task { @MainActor [weak self] in self?.closed() }
            },
            onError: { [weak self] _ in
                Task { @MainActor [weak self] in self?.fail(.connectionClosed) }
            }
        )

        let child = try await parent.eventLoop.flatSubmit {
            let promise = parent.eventLoop.makePromise(of: Channel.self)
            sshHandler.handler.createChannel(promise) { child, type in
                guard type == .session else {
                    return child.eventLoop.makeFailedFuture(HarnessRunError.invalidChannel)
                }
                return child.pipeline.addHandler(handler)
            }
            return promise.futureResult
        }.get()

        try await child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ShellRequest(wantReply: true)
        ).get()
        return child
    }

    private static func mapped(_ error: Error) -> HarnessRunError {
        if let error = error as? HarnessRunError {
            return error
        }
        let text = error.localizedDescription.lowercased()
        if text.contains("authentication") || text.contains("auth failed")
            || text.contains("permission denied")
        {
            return .authenticationFailed
        }
        if text.contains("timed out") || text.contains("timeout") {
            return .timedOut
        }
        if text.contains("refused") || text.contains("unreachable")
            || text.contains("no route") || text.contains("network is down")
        {
            return .unreachable
        }
        if text.contains("closed") || text.contains("eof") || text.contains("shutdown") {
            return .connectionClosed
        }
        if text.contains("key exchange") || text.contains("kex") || text.contains("host key") {
            return .invalidChannel
        }
        return .unreachable
    }
}
