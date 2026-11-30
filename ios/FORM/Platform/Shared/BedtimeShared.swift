import Foundation

// Compiled into both the app and FORMWidgets. The bedtime the person set, so the Sleep widget
// can count down to it. Written by the app whenever reminder settings are saved.

struct BedtimeSnapshot: Codable, Sendable, Equatable {
    var hour: Int
    var minute: Int

    /// The next bedtime after `now`. A bedtime passed less than three hours ago still counts,
    /// so the widget can say it is time for bed instead of jumping to tomorrow.
    func next(after now: Date, calendar: Calendar = .current) -> Date? {
        guard let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else { return nil }
        let earliest = now.addingTimeInterval(-3 * 3600)
        return [-1, 0, 1].lazy
            .compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .first { $0 > earliest }
    }
}

/// Reads and writes `bedtime.json` in the App Group.
struct BedtimeStore: Sendable {
    let url: URL

    static var shared: BedtimeStore { BedtimeStore(url: SharedFiles.directory.appending(path: "bedtime.json")) }

    func read() -> BedtimeSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BedtimeSnapshot.self, from: data)
    }

    func write(_ snapshot: BedtimeSnapshot) throws {
        try SharedFiles.write(JSONEncoder().encode(snapshot), to: url)
    }
}
