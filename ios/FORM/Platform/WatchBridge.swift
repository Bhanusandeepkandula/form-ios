import Foundation
import WatchConnectivity
import WidgetKit
import FormCore

// iPhone side of the FORM watch app. The watch shows a small `WatchSnapshot` built from the
// same App Group files the widgets read, and sends back two actions (add water, meal eaten).
// Those actions go through the same queues as the widget, Siri and notifications, so the app
// applies each one exactly once with `PlatformSync.applyPendingActions`.
//
// Concurrency: `WatchBridge` is MainActor-only. WatchConnectivity calls its delegate on a
// private background queue, so `WatchSessionDelegate` is a nonisolated, stateless object that
// only pulls `Data` (Sendable) out of the payload before hopping to the main actor. It never
// captures the session or the dictionaries in a task.

@MainActor
final class WatchBridge {
    static let shared = WatchBridge()

    private let delegate = WatchSessionDelegate()
    private var isActivating = false
    /// Last snapshot handed to `push`, sent once the session finishes activating.
    private var latest: WatchSnapshot?
    private var lastSent: WatchSnapshot?
    /// Today's steps from HealthKit, set by the app. Kept so pushes from other triggers include it.
    private var steps: Double?
    private var stepsDay: Date?
    private var lastComplicationTransfer: Date?

    /// Complication pushes wake the watch, with a budget of about 50 a day. One per 20 minutes
    /// at most keeps well inside it.
    private static let complicationInterval: TimeInterval = 20 * 60

    private init() {}

    /// Call once at launch (App init). Safe to call again.
    func activate() {
        guard WCSession.isSupported(), !isActivating else { return }
        isActivating = true
        let session = WCSession.default
        session.delegate = delegate
        session.activate()
    }

    /// Sends the snapshot as the watch's application context (latest state wins). Unchanged
    /// content is not resent. A no-op without a paired watch that has FORM installed.
    func push(_ snapshot: WatchSnapshot) {
        latest = snapshot
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        if let lastSent, lastSent.hasSameContent(as: snapshot) { return }
        guard let data = try? WatchPayload.encode(snapshot) else { return }
        do {
            try session.updateApplicationContext([WatchPayload.snapshotKey: data])
            lastSent = snapshot
        } catch {
            return
        }
        transferToComplicationIfDue(data, session: session, now: snapshot.updatedAt)
    }

    /// Rebuilds the watch snapshot from the widget and water snapshots in the App Group and
    /// pushes it. Call after `PlatformSync.writeSnapshot`.
    func pushFromSharedStores(now: Date = .now) {
        let calendar = Calendar.current
        let todaysSteps = stepsDay.map { calendar.isDate($0, inSameDayAs: now) } == true ? steps : nil
        let snapshot = WatchSnapshot.make(widget: SnapshotStore.shared.read(), water: WaterSnapshotStore.shared.read(),
                                          steps: todaysSteps, pendingEatenMealIDs: Self.pendingEatenMealIDs(),
                                          now: now, calendar: calendar)
        push(snapshot)
    }

    /// Today's step count from HealthKit (nil when unavailable). Pushes when it changed.
    func setSteps(_ value: Double?, now: Date = .now) {
        guard value != steps || stepsDay.map({ !Calendar.current.isDate($0, inSameDayAs: now) }) ?? true else { return }
        steps = value
        stepsDay = now
        pushFromSharedStores(now: now)
    }

    // MARK: Delegate hops

    fileprivate func sessionDidActivate() {
        if let latest {
            push(latest)
        } else {
            pushFromSharedStores()
        }
    }

    fileprivate func watchStateDidChange() {
        lastSent = nil
        pushFromSharedStores()
    }

    /// After a watch action was queued: refresh widgets, let a running app drain the queue, and
    /// echo the new totals back to the watch.
    fileprivate func didQueueAction() {
        WidgetCenter.shared.reloadAllTimelines()
        PlatformActionBridge.notify()
        pushFromSharedStores()
    }

    // MARK: Helpers

    private func transferToComplicationIfDue(_ data: Data, session: WCSession, now: Date) {
        guard session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 else { return }
        if let last = lastComplicationTransfer, now.timeIntervalSince(last) < Self.complicationInterval { return }
        lastComplicationTransfer = now
        _ = session.transferCurrentComplicationUserInfo([WatchPayload.snapshotKey: data])
    }

    /// Meals queued as eaten (from the watch or the widget) that the app hasn't applied yet.
    private static func pendingEatenMealIDs() -> [UUID] {
        PendingActionStore.shared.peek().pending.compactMap { action in
            if case .eatMealAsPlanned(let id) = action.kind { return id }
            return nil
        }
    }
}

/// Applies a watch action to the App Group queues. Nonisolated and synchronous, so it runs on
/// WatchConnectivity's queue and finishes before the delegate callback returns, even when iOS
/// woke the app in the background just for this message.
enum WatchActionApplier {
    static func apply(_ action: WatchAction, now: Date = .now, calendar: Calendar = .current) {
        switch action.kind {
        case .addWater(let ml):
            addWater(ml, action: action, now: now, calendar: calendar)
        case .markMealEaten(let mealID, _):
            // The queue ignores an id it has seen, so a message delivered twice counts once.
            PendingActionStore.shared.enqueue(SnapshotPendingAction(id: action.id, kind: .eatMealAsPlanned(mealID: mealID),
                                                                    createdAt: min(action.createdAt, now), origin: "watch"))
        }
    }

    /// Same effect as `WaterShared.add`, but keyed by the watch action's id so a replayed
    /// message never adds a second glass.
    private static func addWater(_ ml: Double, action: WatchAction, now: Date, calendar: Calendar) {
        let amount = Hydration.clampEntry(ml)
        let drunkAt = min(action.createdAt, now)
        var isNew = false
        WaterQueueStore.shared.update { queue in
            let before = queue.pending.count
            queue.enqueue(WaterPendingAdd(id: action.id, ml: amount, date: drunkAt, origin: "watch"))
            isNew = queue.pending.count > before
        }
        // A drink from an earlier day is logged on that day but never bumps today's widget.
        guard isNew, calendar.isDate(drunkAt, inSameDayAs: now) else { return }
        let store = WaterSnapshotStore.shared
        let current = store.read()
            ?? WaterSnapshot(day: calendar.startOfDay(for: now), consumedMl: 0, goalMl: Hydration.defaultGoalMl, generatedAt: now)
        try? store.write(current.adding(amount, at: now, calendar: calendar))
    }
}

/// Stateless WatchConnectivity delegate. Every method is nonisolated (called on WC's queue).
/// No stored properties, so it is checked `Sendable` (no `@unchecked`).
final class WatchSessionDelegate: NSObject, WCSessionDelegate, Sendable {
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        guard activationState == .activated else { return }
        Task { @MainActor in WatchBridge.shared.sessionDidActivate() }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The user switched to another watch. Reactivate so the new one gets the snapshot.
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchBridge.shared.watchStateDidChange() }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message[WatchPayload.actionKey] as? Data)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        handle(userInfo[WatchPayload.actionKey] as? Data)
    }

    private func handle(_ data: Data?) {
        guard let data, let action = WatchPayload.action(from: data) else { return }
        WatchActionApplier.apply(action)
        Task { @MainActor in WatchBridge.shared.didQueueAction() }
    }
}
