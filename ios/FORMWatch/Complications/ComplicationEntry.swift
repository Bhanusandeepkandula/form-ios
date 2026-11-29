import WidgetKit
import FormCore

struct ComplicationEntry: TimelineEntry, Sendable {
    let date: Date
    /// Already rolled over to the entry's day, so yesterday's totals never show.
    let snapshot: WatchSnapshot?
}
