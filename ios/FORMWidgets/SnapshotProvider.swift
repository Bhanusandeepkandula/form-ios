import WidgetKit
import Foundation
import FormCore

struct SnapshotEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: WidgetSnapshot?

    /// Today's snapshot only. Energy and protein totals from an earlier day are never shown.
    var today: WidgetSnapshot? {
        guard let snapshot, snapshot.isCurrent(at: date, calendar: .current) else { return nil }
        return snapshot
    }

    /// Weight averages stay meaningful for a few days, so the trend widget shows them with
    /// their date even when today's totals are not in yet.
    var recent: WidgetSnapshot? {
        guard let snapshot, date.timeIntervalSince(snapshot.generatedAt) < 4 * 86_400 else { return nil }
        return snapshot
    }
}

/// Reads only the App Group snapshot. No health records, no network.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: SnapshotBuilder.sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let stored = SnapshotStore.shared.read()
        let snapshot = (context.isPreview && stored == nil) ? SnapshotBuilder.sample() : stored
        completion(SnapshotEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let snapshot = SnapshotStore.shared.read()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        // A second entry at midnight flips the widget to "new day" instead of showing yesterday's totals.
        let entries = [SnapshotEntry(date: now, snapshot: snapshot), SnapshotEntry(date: tomorrow, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(tomorrow.addingTimeInterval(3600))))
    }
}
