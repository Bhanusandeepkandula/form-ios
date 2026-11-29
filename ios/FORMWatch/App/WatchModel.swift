import Foundation
import Observation
import WatchConnectivity
import WidgetKit
import FormCore

/// The watch's state: the latest snapshot from the iPhone plus optimistic changes from taps.
/// Taps show at once; the iPhone applies them through its own queues and echoes the new totals.
@MainActor
@Observable
final class WatchModel {
    static let shared = WatchModel()

    private(set) var snapshot: WatchSnapshot?
    /// Bumped when the app becomes active, so a snapshot from yesterday rolls over to today.
    private(set) var now = Date.now

    @ObservationIgnored private let receiver = WatchConnectivityReceiver()
    @ObservationIgnored private var isActivating = false
    /// Actions tapped before the session finished activating.
    @ObservationIgnored private var unsent: [Data] = []

    private init() {
        snapshot = WatchSnapshotCache.read()
    }

    func activate() {
        guard WCSession.isSupported(), !isActivating else { return }
        isActivating = true
        WCSession.default.delegate = receiver
        WCSession.default.activate()
    }

    func refresh() {
        now = .now
    }

    /// What the pages show. A snapshot from an earlier day reads as an empty today.
    func today(calendar: Calendar) -> WatchSnapshot? {
        snapshot?.rolledOver(to: now, calendar: calendar)
    }

    // MARK: Taps

    func addWater(_ ml: Double, calendar: Calendar) {
        let date = Date.now
        now = date
        let base = snapshot ?? WatchSnapshot(day: calendar.startOfDay(for: date), updatedAt: date)
        save(base.addingWater(ml, at: date, calendar: calendar))
        send(WatchAction(kind: .addWater(ml: Hydration.clampEntry(ml)), createdAt: date))
    }

    func markEaten(_ meal: SnapshotMeal) {
        guard let snapshot else { return }
        let date = Date.now
        save(snapshot.markingEaten(mealID: meal.id, at: date))
        send(WatchAction(kind: .markMealEaten(mealID: meal.id, slot: meal.slot), createdAt: date))
    }

    // MARK: From the iPhone

    func receive(_ data: Data) {
        guard let incoming = WatchPayload.snapshot(from: data) else { return }
        if let snapshot, !snapshot.isSuperseded(by: incoming) { return }
        save(incoming)
    }

    func sessionDidActivate() {
        if let data = WCSession.default.receivedApplicationContext[WatchPayload.snapshotKey] as? Data {
            receive(data)
        }
        let waiting = unsent
        unsent = []
        let immediate = WCSession.default.isReachable
        for data in waiting {
            WatchActionSender.send(data, immediately: immediate)
        }
    }

    /// Keeps a background launch alive until WatchConnectivity has delivered what it holds.
    func finishBackgroundDelivery() async {
        activate()
        for _ in 0..<20 where WCSession.default.hasContentPending {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    // MARK: Helpers

    private func save(_ snapshot: WatchSnapshot) {
        self.snapshot = snapshot
        WatchSnapshotCache.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func send(_ action: WatchAction) {
        guard let data = try? WatchPayload.encode(action) else { return }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            unsent.append(data)
            return
        }
        WatchActionSender.send(data, immediately: WCSession.default.isReachable)
    }
}
