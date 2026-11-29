import Foundation
import Network
import Observation

/// Watches the network path. "Online" means a usable path exists, not that the FORM backend
/// answers, so callers still handle `APIError.isConnectivity`.
@MainActor
@Observable
final class NetworkMonitor {
    private(set) var isOnline = true
    private(set) var isConstrained = false

    private let monitor = NWPathMonitor()
    @ObservationIgnored private var started = false
    /// Called on the main actor when the path goes from offline to online.
    @ObservationIgnored var onReconnect: (@MainActor () -> Void)?

    init() {}

    func start() {
        guard !started else { return }
        started = true
        // Explicitly @Sendable: the handler runs on the monitor's queue, so it must not inherit
        // main-actor isolation from this method (Swift 6 would trap at runtime).
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let online = path.status == .satisfied
            let constrained = path.isConstrained
            guard let self else { return }
            Task { @MainActor in self.apply(online: online, constrained: constrained) }
        }
        monitor.start(queue: DispatchQueue(label: "app.form.network-monitor", qos: .utility))
    }

    private func apply(online: Bool, constrained: Bool) {
        let cameBack = online && !isOnline
        isOnline = online
        isConstrained = constrained
        if cameBack { onReconnect?() }
    }
}
