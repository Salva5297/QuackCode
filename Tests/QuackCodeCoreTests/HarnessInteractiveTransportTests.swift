import Foundation
import XCTest
@testable import QuackCodeCore

private final class StubProcessRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [HarnessProcessEvent] = []

    func append(_ event: HarnessProcessEvent) {
        lock.lock()
        storage.append(event)
        lock.unlock()
    }

    var events: [HarnessProcessEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class StubHarnessProcessHandle: HarnessProcessHandle, @unchecked Sendable {
    private let onEvent: @Sendable (HarnessProcessEvent) -> Void
    private let lock = NSLock()
    private var recordedWrites: [Data] = []
    private var closedCount = 0
    private var isClosed = false
    var writeError: HarnessRunError?

    init(writeError: HarnessRunError? = nil, onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) {
        self.writeError = writeError
        self.onEvent = onEvent
    }

    var writes: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return recordedWrites
    }

    var closeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return closedCount
    }

    private func recordWrite(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        if isClosed {
            throw HarnessRunError.connectionClosed
        }
        if let writeError {
            throw writeError
        }
        recordedWrites.append(data)
    }

    private func markClosed() {
        lock.lock()
        closedCount += 1
        isClosed = true
        lock.unlock()
    }

    func write(_ data: Data) async throws {
        try recordWrite(data)
    }

    func close() async {
        markClosed()
    }

    func emit(_ event: HarnessProcessEvent) {
        lock.lock()
        let closed = isClosed
        lock.unlock()
        if !closed {
            onEvent(event)
        }
    }
}

private final class StubHarnessProcessTransport: HarnessProcessTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedRequests: [HarnessProcessRequest] = []
    private var handles: [StubHarnessProcessHandle] = []
    private let writeError: HarnessRunError?

    init(writeError: HarnessRunError? = nil) {
        self.writeError = writeError
    }

    var requests: [HarnessProcessRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    var createdHandle: StubHarnessProcessHandle? {
        lock.lock()
        defer { lock.unlock() }
        return handles.first
    }

    func start(
        _ request: HarnessProcessRequest,
        onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void
    ) -> HarnessProcessHandle {
        let handle = StubHarnessProcessHandle(writeError: writeError, onEvent: onEvent)
        lock.lock()
        recordedRequests.append(request)
        handles.append(handle)
        lock.unlock()
        return handle
    }
}

final class HarnessInteractiveTransportTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func profile() -> SSHProfile {
        SSHProfile(id: UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")!, host: "mac.local", port: 22, username: "ana")
    }

    private func readSource(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(text.isEmpty, "\(relativePath) está vacío")
        return text
    }

    func testProcessRequestAndEventValues() {
        let profile = profile()
        let request = HarnessProcessRequest(profile: profile, script: "script", nonce: "nonce")
        XCTAssertEqual(request.profile, profile)
        XCTAssertEqual(request.script, "script")
        XCTAssertEqual(request.nonce, "nonce")
        XCTAssertEqual(request.password, "")
        XCTAssertEqual(request.timeout, 15)
        let populated = HarnessProcessRequest(
            profile: profile,
            script: "line1\nline2",
            nonce: "n",
            password: "secret",
            timeout: 30
        )
        XCTAssertEqual(populated.password, "secret")
        XCTAssertEqual(populated.timeout, 30)
        XCTAssertEqual(populated, HarnessProcessRequest(profile: profile, script: "line1\nline2", nonce: "n", password: "secret", timeout: 30))
        XCTAssertNotEqual(populated, request)

        let events: [HarnessProcessEvent] = [
            .output(Data("hola".utf8)),
            .exited(0),
            .missingSentinel,
            .failed(.connectionClosed)
        ]
        XCTAssertEqual(events[0], .output(Data("hola".utf8)))
        XCTAssertEqual(events[1], .exited(0))
        XCTAssertEqual(events[2], .missingSentinel)
        XCTAssertEqual(events[3], .failed(.connectionClosed))
    }

    func testStubStartReceivesScriptOnceAndWritesBytesUntouched() async throws {
        let recorder = StubProcessRecorder()
        let transport = StubHarnessProcessTransport()
        let request = HarnessProcessRequest(
            profile: profile(),
            script: "cd '/tmp' && echo \"hola\"\nprintf done",
            nonce: "nonce"
        )
        let handle = transport.start(request) { event in recorder.append(event) }
        let stub = try XCTUnwrap(transport.createdHandle)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests.first, request)

        let first = Data("{\"type\":\"user\",\"x\":\"'$(id)'\"}\n".utf8)
        let second = Data([0, 1, 2, 255])
        try await handle.write(first)
        try await handle.write(second)
        XCTAssertEqual(stub.writes, [first, second])

        stub.emit(.output(Data("line\n".utf8)))
        stub.emit(.exited(0))
        XCTAssertEqual(recorder.events, [.output(Data("line\n".utf8)), .exited(0)])
    }

    func testStubCloseAndWriteFailureMapsToLocalizedError() async throws {
        let failureTransport = StubHarnessProcessTransport(writeError: .invalidChannel)
        let failureRecorder = StubProcessRecorder()
        let failureHandle = failureTransport.start(
            HarnessProcessRequest(profile: profile(), script: "s", nonce: "n")
        ) { event in failureRecorder.append(event) }
        do {
            try await failureHandle.write(Data([1]))
            XCTFail("Expected scripted write failure")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .invalidChannel)
        }
        let failedStub = try XCTUnwrap(failureTransport.createdHandle)
        XCTAssertTrue(failedStub.writes.isEmpty)

        let recorder = StubProcessRecorder()
        let transport = StubHarnessProcessTransport()
        let handle = transport.start(
            HarnessProcessRequest(profile: profile(), script: "s", nonce: "n")
        ) { event in recorder.append(event) }
        let stub = try XCTUnwrap(transport.createdHandle)
        let binary = Data([0, 255, 128, 10])
        try await handle.write(binary)
        XCTAssertEqual(stub.writes, [binary])
        await handle.close()
        await handle.close()
        XCTAssertEqual(stub.closeCount, 2)
        do {
            try await handle.write(Data([2]))
            XCTFail("Expected closed write failure")
        } catch let error as HarnessRunError {
            XCTAssertEqual(error, .connectionClosed)
        }
        stub.emit(.output(Data("ignored".utf8)))
        XCTAssertTrue(recorder.events.isEmpty)

        withLanguage(.spanish) {
            XCTAssertEqual(HarnessRunError.connectionClosed.message, "La conexión SSH se cerró.")
            XCTAssertFalse(HarnessRunError.timedOut.message.isEmpty)
        }
        withLanguage(.english) {
            XCTAssertEqual(HarnessRunError.connectionClosed.message, "The SSH connection closed.")
            XCTAssertFalse(HarnessRunError.timedOut.message.isEmpty)
        }
    }

    func testFramerOutputWithSentinelMissingAndTruncated() {
        let nonce = "0123456789abcdef"
        var framer = CommandOutputFramer(nonce: nonce, streaming: true)
        let first = Data("{\"type\":\"user\"}\n{\"type\":\"assistant\"}\n__QC_DONE_\(nonce) 0\n".utf8)
        let events = framer.consume(first)
        XCTAssertEqual(events, [
            .output(Data("{\"type\":\"user\"}\n".utf8)),
            .output(Data("{\"type\":\"assistant\"}\n".utf8)),
            .exited(0)
        ])
        XCTAssertNil(framer.finish())

        var nonZero = CommandOutputFramer(nonce: nonce, streaming: true)
        XCTAssertEqual(nonZero.consume(Data("__QC_DONE_\(nonce) 2\n".utf8)), [.exited(2)])
        XCTAssertNil(nonZero.finish())

        var missing = CommandOutputFramer(nonce: nonce, streaming: true)
        XCTAssertEqual(missing.consume(Data("line\n".utf8)), [.output(Data("line\n".utf8))])
        XCTAssertEqual(missing.finish(), .missingSentinel)
        XCTAssertEqual(missing.finish(), .missingSentinel)

        var truncated = CommandOutputFramer(nonce: nonce, maxPayloadBytes: 4, streaming: true)
        XCTAssertTrue(truncated.consume(Data("too long line\n".utf8)).isEmpty)
        XCTAssertTrue(truncated.isTruncated)
        XCTAssertEqual(truncated.finish(), .truncated)

        let recorder = StubProcessRecorder()
        let transport = StubHarnessProcessTransport()
        _ = transport.start(
            HarnessProcessRequest(profile: profile(), script: "s", nonce: nonce)
        ) { event in recorder.append(event) }
        let stubHandle = try? XCTUnwrap(transport.createdHandle)
        stubHandle?.emit(.missingSentinel)
        stubHandle?.emit(.exited(3))
        XCTAssertEqual(recorder.events, [.missingSentinel, .exited(3)])
    }

    func testInteractiveRunnerSourceNIOSSHAndOneShotPreserved() throws {
        let source = try readSource("QuackCode/Networking/SSHCommandRunner.swift")
        for token in [
            "HarnessProcessTransport",
            "func start(_ request: HarnessProcessRequest, onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) -> HarnessProcessHandle",
            "NIOSSHHandler(",
            "createChannel",
            "type == .session",
            "SSHChannelRequestEvent.ShellRequest(wantReply: true)",
            "CommandOutputFramer(",
            "SSHChannelData(type: .channel",
            "writeAndFlush",
            "func write(_ data: Data) async throws",
            "func close() async",
            "HarnessProcessHandle",
            ".connectionClosed",
            "request.script + \"\\n\"",
            "timeout",
            "func run(request: HarnessCommandRequest)",
            "HarnessCommandTransport"
        ] {
            XCTAssertTrue(source.contains(token), "Missing SSH interactive token \(token)")
        }
        for token in ["PTYRequest", "requestPty", "print(", "NSLog(", "os_log(", "debugPrint("] {
            XCTAssertFalse(source.contains(token), "SSHCommandRunner contains \(token)")
        }
        XCTAssertGreaterThan(source.count, 1000)
    }

    func testStartLifecycleAbortsClosingDuringEveryStartupPhase() {
        var connecting = HarnessProcessStartLifecycle()
        XCTAssertTrue(connecting.begin())
        XCTAssertEqual(connecting.phase, .connecting)
        for target: HarnessProcessStartLifecycle.Phase in [.connecting, .authenticating, .openingChannel, .openingShell, .writingScript] {
            var lifecycle = HarnessProcessStartLifecycle()
            XCTAssertTrue(lifecycle.begin())
            if target != .connecting {
                XCTAssertTrue(lifecycle.advance(to: .authenticating))
            }
            if target == .openingChannel || target == .openingShell || target == .writingScript {
                XCTAssertTrue(lifecycle.advance(to: .openingChannel))
            }
            if target == .openingShell || target == .writingScript {
                XCTAssertTrue(lifecycle.advance(to: .openingShell))
            }
            if target == .writingScript {
                XCTAssertTrue(lifecycle.beginWritingScript())
            }
            XCTAssertEqual(lifecycle.phase, target)
            lifecycle.close()
            XCTAssertTrue(lifecycle.isClosed)
            XCTAssertEqual(lifecycle.phase, .closed)
            XCTAssertFalse(lifecycle.canWriteScript)
            XCTAssertFalse(lifecycle.advance(to: .ready))
            XCTAssertFalse(lifecycle.beginWritingScript())
            XCTAssertFalse(lifecycle.markReady())
            XCTAssertFalse(lifecycle.begin())
        }
        var ready = HarnessProcessStartLifecycle()
        XCTAssertTrue(ready.begin())
        XCTAssertTrue(ready.advance(to: .authenticating))
        XCTAssertTrue(ready.advance(to: .openingChannel))
        XCTAssertTrue(ready.advance(to: .openingShell))
        XCTAssertTrue(ready.beginWritingScript())
        XCTAssertTrue(ready.canWriteScript)
        XCTAssertTrue(ready.markReady())
        XCTAssertEqual(ready.phase, .ready)
        ready.close()
        XCTAssertTrue(ready.isClosed)
    }

    func testCoordinatorDedupesTerminalAndAtomicFallbackOnTransportFailure() async {
        let epoch = Date(timeIntervalSince1970: 0)
        var firstEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: UUID()))
        XCTAssertTrue(firstEngine.beginTurn(prompt: "hola", now: epoch))
        let firstSimulator = TerminalCoordinatorSimulator(engine: firstEngine)
        let request = HarnessProcessRequest(profile: profile(), script: "s", nonce: "n")
        let handle = FailingHarnessProcessTransport().start(request) { event in
            firstSimulator.receive(event)
        }
        do {
            try await handle.write(Data("initial".utf8))
            XCTFail("Expected scripted write failure")
        } catch let error as HarnessRunError {
            firstSimulator.handleWriteCatch(error)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        firstSimulator.receive(.failed(.connectionClosed))
        XCTAssertEqual(firstSimulator.fallbackCount, 1)
        XCTAssertEqual(firstSimulator.finalCount, 1)
        XCTAssertEqual(firstSimulator.coordinator.phase, .finished)
        XCTAssertFalse(firstSimulator.engine.isRunning)
        XCTAssertNil(firstSimulator.engine.failure)
        XCTAssertEqual(firstSimulator.engine.conversation.messages.filter { $0.text == "Fallback listo" }.count, 1)

        var secondEngine = HarnessChatEngine(conversation: HarnessConversation(connectionID: UUID()))
        XCTAssertTrue(secondEngine.beginTurn(prompt: "hola", now: epoch))
        let secondSimulator = TerminalCoordinatorSimulator(engine: secondEngine)
        secondSimulator.handleWriteCatch(.connectionClosed)
        secondSimulator.receive(.failed(.connectionClosed))
        XCTAssertEqual(secondSimulator.fallbackCount, 1)
        XCTAssertEqual(secondSimulator.finalCount, 1)
        XCTAssertEqual(secondSimulator.coordinator.phase, .finished)
        XCTAssertEqual(secondSimulator.engine.conversation.messages.filter { $0.text == "Fallback listo" }.count, 1)
    }
}

private final class FailingHarnessProcessHandle: HarnessProcessHandle, @unchecked Sendable {
    private let onEvent: @Sendable (HarnessProcessEvent) -> Void

    init(onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void) {
        self.onEvent = onEvent
    }

    func write(_ data: Data) async throws {
        onEvent(.failed(.connectionClosed))
        throw HarnessRunError.connectionClosed
    }

    func close() async {}
}

private struct FailingHarnessProcessTransport: HarnessProcessTransport {
    func start(
        _ request: HarnessProcessRequest,
        onEvent: @escaping @Sendable (HarnessProcessEvent) -> Void
    ) -> HarnessProcessHandle {
        FailingHarnessProcessHandle(onEvent: onEvent)
    }
}

private final class TerminalCoordinatorSimulator: @unchecked Sendable {
    var engine: HarnessChatEngine
    var coordinator = HarnessInteractiveTurnCoordinator()
    let epoch = Date(timeIntervalSince1970: 0)
    var fallbackCount = 0
    var finalCount = 0
    var sawInit = false
    var askedQuestion = false
    var usedFallback = false

    init(engine: HarnessChatEngine) {
        self.engine = engine
        coordinator.beginInteractiveTurn()
    }

    func receive(_ event: HarnessProcessEvent) {
        let accepted = coordinator.receive(event)
        for acceptedEvent in accepted {
            handle(acceptedEvent)
        }
    }

    func handleWriteCatch(_ error: HarnessRunError) {
        handleTerminal(exitCode: nil, error: error)
    }

    private func handle(_ event: HarnessProcessEvent) {
        switch event {
        case .failed(let error):
            handleTerminal(exitCode: nil, error: error)
        case .exited(let code):
            handleTerminal(exitCode: code, error: nil)
        case .missingSentinel:
            handleTerminal(exitCode: nil, error: nil)
        case .output:
            break
        }
    }

    private func handleTerminal(exitCode: Int?, error: HarnessRunError?) {
        let eligible = error != .cancelled
            && ClaudeInteractiveFallback.shouldUseOneShot(
                sawInit: sawInit,
                exitCode: exitCode,
                failed: error != nil,
                cancelled: false,
                askedQuestion: askedQuestion,
                alreadyFellBack: usedFallback
            )
        switch coordinator.claimInteractiveTerminal(fallbackEligible: eligible) {
        case .ignore:
            return
        case .fallback:
            usedFallback = true
            fallbackCount += 1
            engine.apply(.notice(HarnessQuestionCopy.questionsUnavailableEN), now: epoch)
            engine.apply(.assistantText("Fallback listo"), now: epoch)
            engine.apply(.result(text: "Fallback listo", sessionID: "s", isError: false), now: epoch)
            if engine.finish(exitCode: 0, now: epoch) {
                finalCount += 1
                coordinator.finishInteractiveTurn()
            }
        case .finalize:
            let failure = error.map { HarnessChatFailure.from($0) } ?? .connectionClosed
            if engine.fail(failure, now: epoch) {
                finalCount += 1
                coordinator.finishInteractiveTurn()
            }
        }
    }
}
