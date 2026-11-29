import AppIntents
import Foundation
import WidgetKit
import FormCore

// Compiled into both the app and FORMWidgets. The widget's "+250" button, Siri and the
// hydration notification all add water the same way: queue the drink in the App Group, bump the
// widget snapshot optimistically, and let the app write exactly one WaterLog per queued drink.
// Nothing here touches SwiftData, so the extension never writes health records directly.

/// Reads and writes `water.json`, today's water for widgets.
struct WaterSnapshotStore: Sendable {
    let url: URL

    static var shared: WaterSnapshotStore { WaterSnapshotStore(url: SharedFiles.directory.appending(path: "water.json")) }

    func read() -> WaterSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder.snapshot.decode(WaterSnapshot.self, from: data),
              snapshot.schemaVersion <= WaterSnapshot.currentSchema else { return nil }
        return snapshot
    }

    func write(_ snapshot: WaterSnapshot) throws {
        try SharedFiles.write(JSONEncoder.snapshot.encode(snapshot), to: url)
    }

    func delete() { try? FileManager.default.removeItem(at: url) }
}

/// Drinks added outside the app, waiting for the app to log them. Coordinated like
/// `PendingActionStore`, since the app and the extension can touch it at the same moment.
struct WaterQueueStore: Sendable {
    let url: URL

    static var shared: WaterQueueStore { WaterQueueStore(url: SharedFiles.directory.appending(path: "water-pending.json")) }

    func enqueue(_ add: WaterPendingAdd) {
        update { $0.enqueue(add) }
    }

    func peek() -> WaterAddQueue { Self.decode(at: url) }

    func update(_ change: (inout WaterAddQueue) -> Void) {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { target in
            var queue = Self.decode(at: target)
            change(&queue)
            if let data = try? JSONEncoder.snapshot.encode(queue) {
                try? SharedFiles.write(data, to: target)
            }
        }
    }

    func delete() { try? FileManager.default.removeItem(at: url) }

    private static func decode(at url: URL) -> WaterAddQueue {
        guard let data = try? Data(contentsOf: url),
              let queue = try? JSONDecoder.snapshot.decode(WaterAddQueue.self, from: data) else { return WaterAddQueue() }
        return queue
    }
}

enum WaterShared {
    /// Queues a drink and bumps the widget snapshot. Safe from the app, the widget extension
    /// and the notification delegate.
    static func add(ml: Double, origin: String, now: Date = .now) {
        let amount = min(max(ml, Hydration.entryRangeMl.lowerBound), Hydration.entryRangeMl.upperBound)
        WaterQueueStore.shared.enqueue(WaterPendingAdd(ml: amount, date: now, origin: origin))
        let calendar = Calendar.current
        let store = WaterSnapshotStore.shared
        let current = store.read()
            ?? WaterSnapshot(day: calendar.startOfDay(for: now), consumedMl: 0, goalMl: Hydration.defaultGoalMl, generatedAt: now)
        try? store.write(current.adding(amount, at: now, calendar: calendar))
    }
}

/// "+250 ml" from a widget button, Siri or Shortcuts.
struct AddWaterIntent: AppIntent {
    static var title: LocalizedStringResource { "Add water" }
    static var description: IntentDescription { IntentDescription("Adds a glass of water to today.") }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Millilitres", default: 250)
    var ml: Int

    init() {}

    init(ml: Int) {
        self.ml = ml
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        WaterShared.add(ml: Double(ml), origin: "intent")
        WidgetCenter.shared.reloadAllTimelines()
        PlatformActionBridge.notify()
        let total = WaterSnapshotStore.shared.read()
        let line = total.map { "\(Hydration.volume($0.consumedMl)) of \(Hydration.litres($0.goalMl)) today." } ?? ""
        return .result(dialog: "Added \(ml) ml. \(line)")
    }
}
