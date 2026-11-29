import Foundation

/// Pure rules behind the Coach tab's small surfaces: the three-number glance strip and the
/// chat transcript layout (day dividers, avatar runs). No UI here.
public enum CoachGlance {
    /// How much of a daily target is left.
    public enum Remaining: Equatable, Sendable {
        /// Still to go, in the target's unit.
        case left(Double)
        /// Past the limit by this much (energy only).
        case over(Double)
        /// The minimum is met (protein only).
        case reached
    }

    /// Energy room left before the top of today's range. Above the range reports `.over`,
    /// never a negative "left".
    public static func energyLeft(eaten: Double, range: ValueRange) -> Remaining {
        let eaten = max(0, eaten)
        if eaten > range.upper { return .over(eaten - range.upper) }
        return .left(range.upper - eaten)
    }

    /// Protein still needed to reach the bottom of today's range. Protein has no "over".
    public static func proteinLeft(eaten: Double, range: ValueRange) -> Remaining {
        let eaten = max(0, eaten)
        if eaten >= range.lower { return .reached }
        return .left(range.lower - eaten)
    }

    // MARK: - Transcript layout

    /// One message as the layout sees it.
    public struct TranscriptItem: Equatable, Sendable {
        public var isUser: Bool
        public var date: Date

        public init(isUser: Bool, date: Date) {
            self.isUser = isUser
            self.date = date
        }
    }

    /// What to draw around one message.
    public struct RowLayout: Equatable, Sendable {
        /// Draw a day divider above this message.
        public var showsDayDivider: Bool
        /// First message of a run from the same speaker (the coach's avatar goes here).
        public var startsRun: Bool

        public init(showsDayDivider: Bool, startsRun: Bool) {
            self.showsDayDivider = showsDayDivider
            self.startsRun = startsRun
        }
    }

    /// Dividers appear only when the day changes between two messages, plus above the first
    /// message when it isn't from today (so an old conversation says when it was).
    public static func layout(_ items: [TranscriptItem], now: Date, calendar: Calendar) -> [RowLayout] {
        var rows: [RowLayout] = []
        rows.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            guard index > 0 else {
                rows.append(RowLayout(showsDayDivider: !calendar.isDate(item.date, inSameDayAs: now), startsRun: true))
                continue
            }
            let previous = items[index - 1]
            let newDay = !calendar.isDate(item.date, inSameDayAs: previous.date)
            rows.append(RowLayout(showsDayDivider: newDay, startsRun: newDay || previous.isUser != item.isUser))
        }
        return rows
    }

    /// The divider's title.
    public enum DayTitle: Equatable, Sendable {
        case today, yesterday
        case date(Date)
    }

    public static func dayTitle(for date: Date, now: Date, calendar: Calendar) -> DayTitle {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        return .date(calendar.startOfDay(for: date))
    }
}
