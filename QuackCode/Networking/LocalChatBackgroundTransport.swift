import Foundation

/// Streams a local chat completion through a background `URLSession`.
///
/// A shared foreground session stops receiving while iOS suspends the app, and
/// a local model can take longer than the time a background task grants. The
/// background session keeps the request running in the system's own daemon and
/// wakes the app when the answer ends, so the turn can close and post its
/// notification with the app away. While the app is in front, the delegate
/// receives every chunk as the model writes it and the chat streams live.
final class LocalChatBackgroundTransport: NSObject, LocalHTTPTransport, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = LocalChatBackgroundTransport()
    static let sessionIdentifier = "com.salva.QuackCode.localchat"

    private struct Waiting {
        let continuation: AsyncThrowingStream<Data, Error>.Continuation
        var status: Int?
        var responseError: LocalEndpointError?
        var errorBody = Data()
    }

    private let lock = NSLock()
    private var waiting: [Int: Waiting] = [:]
    private var launchCompletion: (() -> Void)?
    private var session: URLSession!

    private override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        let queue = OperationQueue()
        queue.name = "com.salva.QuackCode.localchat"
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    // MARK: - LocalHTTPTransport

    func send(_ request: URLRequest) async throws -> LocalHTTPResponse {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return LocalHTTPResponse(
            status: http.statusCode,
            contentType: http.value(forHTTPHeaderField: "Content-Type"),
            body: data
        )
    }

    func stream(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = session.dataTask(with: request)
            let id = task.taskIdentifier
            lock.lock()
            waiting[id] = Waiting(continuation: continuation)
            lock.unlock()
            continuation.onTermination = { [weak self] _ in
                task.cancel()
                self?.forget(id)
            }
            task.resume()
        }
    }

    private func forget(_ id: Int) {
        lock.lock()
        waiting[id] = nil
        lock.unlock()
    }

    // MARK: - Background hand-off

    /// Takes the completion handler iOS hands to the app delegate when it wakes
    /// the app for a background session, and calls it after the last answer has
    /// been processed.
    func handleLaunchEvents(identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == Self.sessionIdentifier else {
            completionHandler()
            return
        }
        lock.lock()
        let previous = launchCompletion
        launchCompletion = completionHandler
        lock.unlock()
        previous?()
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        if var state = waiting[dataTask.taskIdentifier] {
            if let http = response as? HTTPURLResponse {
                state.status = http.statusCode
            } else {
                state.responseError = .malformed
            }
            waiting[dataTask.taskIdentifier] = state
        }
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard var state = waiting[dataTask.taskIdentifier] else {
            lock.unlock()
            return
        }
        let failedStatus = state.status.map { !(200..<300).contains($0) } ?? false
        if state.responseError != nil || failedStatus {
            let room = 2048 - state.errorBody.count
            if room > 0 {
                state.errorBody.append(data.prefix(room))
            }
            waiting[dataTask.taskIdentifier] = state
            lock.unlock()
            return
        }
        let continuation = state.continuation
        lock.unlock()
        continuation.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let state = waiting.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let state else { return }

        if let error {
            state.continuation.finish(throwing: LocalEndpointError.streamMapped(error))
            return
        }
        if let responseError = state.responseError {
            state.continuation.finish(throwing: responseError)
            return
        }
        guard let status = state.status else {
            state.continuation.finish(throwing: LocalEndpointError.malformed)
            return
        }
        guard (200..<300).contains(status) else {
            let failure = LocalEndpointError.streamFailure(status: status, body: state.errorBody)
                ?? .http(status)
            state.continuation.finish(throwing: failure)
            return
        }
        state.continuation.finish()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.lock()
        let completion = launchCompletion
        launchCompletion = nil
        lock.unlock()
        guard let completion else { return }
        // The stream consumer closes the turn (and posts its notification) on
        // the main actor right after the last chunk: give it that turn before
        // letting iOS suspend the app again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            completion()
        }
    }
}
