import BackgroundTasks
import Foundation

/// Background refresh that looks on the server for the permissions still
/// waiting while the app is closed or suspended, and posts a notification for
/// each new one.
///
/// iOS decides when to run it (it learns from how the app is used and from its
/// own budget), so it normally arrives within minutes, not instantly: that is why
/// the notifications are also posted live while the app runs and once more when
/// it goes to the background, before iOS suspends it.
///
/// The identifier has to be declared in Info.plist
/// (`BGTaskSchedulerPermittedIdentifiers`) and the `fetch` background mode.
enum BackgroundPermissionCheck {
    static let identifier = "com.salva.QuackCode.permissions"

    /// Registers the task. It has to be called before the app finishes
    /// launching: the launch itself does it.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }

            // The next check is always queued, also when this one fails.
            schedule()

            // The expiration handler and the refresh task run on different
            // threads: whichever arrives first completes the task once, so it
            // is never completed twice (nor with `true` after expiring).
            let completion = CompletionOnce()
            let work = Task { @MainActor in
                await BackgroundConnectionProbe.run()
                if Task.isCancelled {
                    completion.run { refresh.setTaskCompleted(success: false) }
                    return
                }
                await PermissionNotifier.shared.pollServer()
                if Task.isCancelled {
                    completion.run { refresh.setTaskCompleted(success: false) }
                } else {
                    completion.run { refresh.setTaskCompleted(success: true) }
                }
            }
            refresh.expirationHandler = {
                work.cancel()
                completion.run { refresh.setTaskCompleted(success: false) }
            }
        }
    }

    /// Queues the next check, no sooner than five minutes from now.
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 5 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Runs its closure at most once, whichever thread —the expiration handler or
/// the refresh task— gets there first.
private final class CompletionOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    func run(_ body: () -> Void) {
        lock.lock()
        if completed {
            lock.unlock()
            return
        }
        completed = true
        lock.unlock()
        body()
    }
}
