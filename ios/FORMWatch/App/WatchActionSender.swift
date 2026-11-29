import Foundation
import WatchConnectivity
import FormCore

/// Sends one encoded `WatchAction` to the iPhone.
///
/// Nonisolated on purpose: the error handler below runs on WatchConnectivity's queue. A closure
/// written inside a main-actor method would be inferred main-actor isolated and trap when WC
/// calls it off the main thread. It captures only `Data`, which is Sendable.
enum WatchActionSender {
    /// `immediately` uses `sendMessage`, which also wakes the iPhone app in the background.
    /// If that fails, or the iPhone isn't reachable, `transferUserInfo` queues the action and
    /// delivers it when it can. The iPhone ignores an action id it has already applied.
    nonisolated static func send(_ data: Data, immediately: Bool) {
        let session = WCSession.default
        guard immediately else {
            _ = session.transferUserInfo([WatchPayload.actionKey: data])
            return
        }
        session.sendMessage([WatchPayload.actionKey: data], replyHandler: nil) { _ in
            _ = WCSession.default.transferUserInfo([WatchPayload.actionKey: data])
        }
    }
}
