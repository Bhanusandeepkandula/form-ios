import Foundation
import WatchConnectivity
import FormCore

/// Stateless WatchConnectivity delegate for the watch. WC calls these on its own queue, so each
/// method takes only the `Data` payload (Sendable) out of the dictionary before hopping to the
/// main actor. No stored properties, so the `Sendable` conformance is checked, not `@unchecked`.
final class WatchConnectivityReceiver: NSObject, WCSessionDelegate, Sendable {
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        guard activationState == .activated else { return }
        Task { @MainActor in WatchModel.shared.sessionDidActivate() }
    }

    /// Latest state from `updateApplicationContext`.
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext[WatchPayload.snapshotKey] as? Data)
    }

    /// Complication pushes from `transferCurrentComplicationUserInfo` carry the same snapshot.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        deliver(userInfo[WatchPayload.snapshotKey] as? Data)
    }

    private func deliver(_ data: Data?) {
        guard let data else { return }
        Task { @MainActor in WatchModel.shared.receive(data) }
    }
}
