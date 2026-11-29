import Foundation
import FormCore

/// The last snapshot from the iPhone, kept in the watch's App Group so the app opens with data
/// and the complications can read it. Compiled into the watch app and its widgets.
enum WatchSnapshotCache {
    static let appGroup = "group.app.form.coach"
    private static let key = "watchSnapshot"

    static func read() -> WatchSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return WatchPayload.snapshot(from: data)
    }

    static func write(_ snapshot: WatchSnapshot) {
        guard let data = try? WatchPayload.encode(snapshot) else { return }
        defaults.set(data, forKey: key)
        defaults.set(snapshot.theme, forKey: themeKey)
    }

    /// The iPhone's theme raw value, kept apart so the palette reads it without decoding.
    static var theme: String? { defaults.string(forKey: themeKey) }
    private static let themeKey = "watchTheme"

    /// Falls back to the app's own defaults when the group is missing (a dev build without the
    /// entitlement). The app keeps working; complications then show their empty state.
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }
}
