import WidgetKit
import Foundation
import FormCore

/// Reads the snapshot the watch app cached in the App Group. No network, no health records.
/// The watch app reloads timelines when a new snapshot arrives; a second entry at midnight
/// resets the day.
struct ComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: .now, snapshot: WatchSnapshot.sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        let now = Date.now
        let stored = WatchSnapshotCache.read()?.rolledOver(to: now, calendar: .current)
        let snapshot = (context.isPreview && stored == nil) ? WatchSnapshot.sample(now: now) : stored
        completion(ComplicationEntry(date: now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let stored = WatchSnapshotCache.read()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        let entries = [
            ComplicationEntry(date: now, snapshot: stored?.rolledOver(to: now, calendar: calendar)),
            ComplicationEntry(date: tomorrow, snapshot: stored?.rolledOver(to: tomorrow, calendar: calendar)),
        ]
        completion(Timeline(entries: entries, policy: .after(tomorrow.addingTimeInterval(3600))))
    }
}
