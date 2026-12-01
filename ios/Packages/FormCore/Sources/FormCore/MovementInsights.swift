import Foundation

// Apple Health style movement summaries: today's steps against the usual pace, the last 7 days
// of one metric, and this month against last month. Pure and deterministic; nil when there is
// not enough data, never a made-up value.

public enum MovementInsights {
    /// Where today's steps stand against the usual by the same hour.
    public enum Pace: String, Sendable, Equatable {
        case ahead, behind, same

        public var sentence: String {
            switch self {
            case .ahead: "You're taking more steps than you usually do by now."
            case .behind: "You're taking fewer steps than you usually do by now."
            case .same: "You're taking about the same number of steps as you usually do by now."
            }
        }
    }

    /// Today's cumulative steps by hour against the average cumulative curve of prior days.
    public struct StepsPace: Sendable, Equatable {
        /// Cumulative steps at the end of each hour today, through the current hour.
        public var today: [Double]
        /// Average cumulative steps at the end of each hour (24 values) over `daysCompared` days.
        public var usual: [Double]
        public var hour: Int
        public var daysCompared: Int
        public var pace: Pace

        public var todayTotal: Double { today.last ?? 0 }
        public var usualByNow: Double { usual[min(max(hour, 0), 23)] }
    }

    public static let minimumPaceDays = 5

    /// Builds the pace from hourly step sums. Uses up to `lookbackDays` days before today; needs
    /// at least `minimumPaceDays` of them and some steps today.
    public static func stepsPace(hourly: [DatedValue], now: Date, calendar: Calendar,
                                 lookbackDays: Int = 28) -> StepsPace? {
        let today = calendar.startOfDay(for: now)
        let hour = calendar.component(.hour, from: now)
        let earliest = calendar.date(byAdding: .day, value: -lookbackDays, to: today) ?? today
        var perDay: [Date: [Double]] = [:]
        for v in hourly where v.value.isFinite && v.value >= 0 {
            let day = calendar.startOfDay(for: v.date)
            guard day >= earliest, day <= today else { continue }
            var hours = perDay[day] ?? Array(repeating: 0, count: 24)
            let h = calendar.component(.hour, from: v.date)
            if (0..<24).contains(h) { hours[h] += v.value }
            perDay[day] = hours
        }
        guard let todayHours = perDay[today] else { return nil }
        let past = perDay.filter { $0.key < today }.values.map(running)
        guard past.count >= minimumPaceDays else { return nil }
        let usual = (0..<24).map { h in past.reduce(0) { $0 + $1[h] } / Double(past.count) }
        let soFar = Array(running(todayHours).prefix(hour + 1))
        let now = soFar.last ?? 0
        let typical = usual[hour]
        let pace: Pace = abs(now - typical) < max(100, typical * 0.05) ? .same : (now > typical ? .ahead : .behind)
        return StepsPace(today: soFar, usual: usual, hour: hour, daysCompared: past.count, pace: pace)
    }

    static func running(_ values: [Double]) -> [Double] {
        var total = 0.0
        return values.map { total += $0; return total }
    }

    /// The last 7 days through today, oldest first. Days without data are nil.
    public struct Week: Sendable, Equatable {
        public var dates: [Date]
        public var values: [Double?]
        /// Mean of the days that have data.
        public var average: Double
        public var daysWithData: Int
    }

    public static let minimumWeekDays = 3

    public static func week(_ series: [DatedValue], now: Date, calendar: Calendar) -> Week? {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -6, to: today) else { return nil }
        var byDay: [Date: Double] = [:]
        for v in series where v.value.isFinite { byDay[calendar.startOfDay(for: v.date), default: 0] += v.value }
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let values = dates.map { byDay[$0] }
        let present = values.compactMap { $0 }
        guard present.count >= minimumWeekDays else { return nil }
        return Week(dates: dates, values: values, average: present.reduce(0, +) / Double(present.count),
                    daysWithData: present.count)
    }

    /// This month's daily step average (through yesterday) against last month's.
    public struct Months: Sendable, Equatable {
        public var thisMonth: Date
        public var lastMonth: Date
        public var thisAverage: Double
        public var lastAverage: Double

        public var sentence: String {
            let diff = thisAverage - lastAverage
            if abs(diff) < max(100, lastAverage * 0.05) {
                return "This month, you're averaging about the same number of steps a day as last month."
            }
            return diff > 0
                ? "This month, you're averaging more steps a day than last month."
                : "This month, you're averaging fewer steps a day than last month."
        }
    }

    public static let minimumMonthDays = 3

    public static func months(_ steps: [DatedValue], now: Date, calendar: Calendar) -> Months? {
        let today = calendar.startOfDay(for: now)
        guard let thisStart = calendar.dateInterval(of: .month, for: today)?.start,
              let lastStart = calendar.date(byAdding: .month, value: -1, to: thisStart) else { return nil }
        var byDay: [Date: Double] = [:]
        for v in steps where v.value.isFinite && v.value >= 0 { byDay[calendar.startOfDay(for: v.date), default: 0] += v.value }
        let now = byDay.filter { $0.key >= thisStart && $0.key < today }.map(\.value)
        let then = byDay.filter { $0.key >= lastStart && $0.key < thisStart }.map(\.value)
        guard now.count >= minimumMonthDays, then.count >= minimumMonthDays else { return nil }
        return Months(thisMonth: thisStart, lastMonth: lastStart,
                      thisAverage: now.reduce(0, +) / Double(now.count),
                      lastAverage: then.reduce(0, +) / Double(then.count))
    }

    /// The last `count` readings (days with data), oldest first, for a metric's mini chart.
    public static func lastReadings(_ series: [DatedValue], count: Int = 7) -> [DatedValue] {
        Array(series.filter { $0.value.isFinite }.sorted { $0.date < $1.date }.suffix(count))
    }
}
