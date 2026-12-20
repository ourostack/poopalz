import Foundation
import Network

/// Calls back when the network comes back, so the outbox can send what's waiting.
final class NetworkWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.poopalz.network")
    private var wasSatisfied: Bool?

    init(onReturn: @escaping @MainActor @Sendable () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let satisfied = path.status == .satisfied
            // Only a change from offline to online counts, not the first report.
            if satisfied, self.wasSatisfied == false { Task { @MainActor in onReturn() } }
            self.wasSatisfied = satisfied
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}
