import Foundation
import Network

/// Watches the system network path and reports only a real change from an
/// unsatisfied path to a satisfied one. The initial path report only records
/// the baseline, so launching the app does not trigger a reconnect.
@MainActor
final class NetworkReachability {
    private let monitor = NWPathMonitor()
    private let onReachable: @MainActor () -> Void
    private var lastSatisfied: Bool?

    init(onReachable: @escaping @MainActor () -> Void) {
        self.onReachable = onReachable
    }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasSatisfied = self.lastSatisfied
                self.lastSatisfied = satisfied
                guard wasSatisfied == false, satisfied else { return }
                self.onReachable()
            }
        }
        monitor.start(queue: .main)
    }

    func stop() {
        monitor.cancel()
        lastSatisfied = nil
    }
}
