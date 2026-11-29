import Foundation

// The trends sheet behind every tracker's round trends button: totals and daily averages for
// today, this week, this month and this year, plus a year view (12 months, this year against
// the same stretch of last year, best month and best day). Days without data stay missing and
// are never counted as zero.

public enum TrendPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month, year

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}

public enum TrendsReport {
    /// How a metric's samples combine within a day and across a period: steps add up, walking
    /// speed and sleep duration average.
    public enum Kind: Sendable { case sum, mean }

    /// A metric over one period. `value` is the total (sum metrics) or the mean of the days with
    /// data (mean metrics); `dailyAverage` is the mean of those days. Both are nil without data.
    public struct Figure: Equatable, Sendable {
        public var value: Double?
        public var dailyAverage: Double?
        public var low: Double?
        public var high: Double?
        public var days: Int
    }

    /// This year's stretch against the same stretch of last year, compared by daily average.
    public enum Change: Equatable, Sendable {
        case up(percent: Int), down(percent: Int), same
    }

    public struct Year: Equatable, Sendable {
        /// Daily average for each month, January first. nil for months without data or still ahead.
        public var months: [Double?]
        public var currentMonth: Int
        public var thisYearAverage: Double?
        public var lastYearAverage: Double?
        /// nil until both stretches have a week of data.
        public var change: Change?
        public var bestMonth: Int?
        public var bestDay: DatedValue?
    }

    /// Minimum days of data in each year before the two are compared.
    public static let minimumDaysToCompare = 7

    /// One value per local day: the day's sum or mean. Sorted by day.
    public static func daily(_ samples: [DatedValue], kind: Kind, calendar: Calendar) -> [DatedValue] {
        Dictionary(grouping: samples) { calendar.startOfDay(for: $0.date) }
            .map { day, values in
                let total = values.map(\.value).reduce(0, +)
                return DatedValue(date: day, value: kind == .sum ? total : total / Double(values.count))
            }
            .sorted { $0.date < $1.date }
    }

    /// From the start of today, this week, this month or this year to the start of tomorrow.
    public static func interval(_ period: TrendPeriod, now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let component: Calendar.Component = switch period {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        let start = calendar.dateInterval(of: component, for: now)?.start ?? today
        return DateInterval(start: start, end: end)
    }

    /// What a period's figure is set against on the right: for a single day the seven days before
    /// it, otherwise the period itself (its daily average).
    public static func baselineInterval(_ period: TrendPeriod, now: Date, calendar: Calendar) -> DateInterval {
        guard period == .day else { return interval(period, now: now, calendar: calendar) }
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        return DateInterval(start: start, end: today)
    }

    /// `daily` must already hold one value per day (see `daily(_:kind:calendar:)`).
    public static func figure(_ daily: [DatedValue], kind: Kind, in interval: DateInterval) -> Figure {
        let values = inside(daily, interval).map(\.value)
        guard !values.isEmpty else { return Figure(value: nil, dailyAverage: nil, low: nil, high: nil, days: 0) }
        let total = values.reduce(0, +)
        let mean = total / Double(values.count)
        return Figure(value: kind == .sum ? total : mean, dailyAverage: mean,
                      low: values.min(), high: values.max(), days: values.count)
    }

    /// Days with data inside the interval, and how many of them pass `test` (days at goal, days in range).
    public static func daysMeeting(_ daily: [DatedValue], in interval: DateInterval,
                                   _ test: (Double) -> Bool) -> (met: Int, days: Int) {
        let values = inside(daily, interval).map(\.value)
        return (values.filter(test).count, values.count)
    }

    /// The year view for one metric from daily values (one per day) covering this year and last.
    public static func year(_ daily: [DatedValue], now: Date, calendar: Calendar) -> Year {
        let thisYear = interval(.year, now: now, calendar: calendar)
        let currentMonth = max(0, calendar.component(.month, from: now) - 1)
        var months: [Double?] = Array(repeating: nil, count: 12)
        let byMonth = Dictionary(grouping: inside(daily, thisYear)) { calendar.component(.month, from: $0.date) - 1 }
        for (month, values) in byMonth where months.indices.contains(month) {
            months[month] = values.map(\.value).reduce(0, +) / Double(values.count)
        }

        // Last year up to the same day, so a part year is never set against a whole one.
        let lastStart = calendar.date(byAdding: .year, value: -1, to: thisYear.start) ?? thisYear.start
        let lastEnd = calendar.date(byAdding: .year, value: -1, to: thisYear.end) ?? thisYear.start
        let this = figure(daily, kind: .mean, in: thisYear)
        let last = figure(daily, kind: .mean, in: DateInterval(start: lastStart, end: max(lastStart, lastEnd)))
        var change: Change?
        if this.days >= minimumDaysToCompare, last.days >= minimumDaysToCompare,
           let a = this.dailyAverage, let b = last.dailyAverage, b > 0 {
            let percent = Int(((a - b) / b * 100).rounded())
            change = percent > 0 ? .up(percent: percent) : (percent < 0 ? .down(percent: -percent) : .same)
        }

        let bestMonth = months.indices.filter { months[$0] != nil }.max { (months[$0] ?? 0) < (months[$1] ?? 0) }
        let bestDay = inside(daily, thisYear).max { $0.value < $1.value }
        return Year(months: months, currentMonth: currentMonth, thisYearAverage: this.dailyAverage,
                    lastYearAverage: last.dailyAverage, change: change, bestMonth: bestMonth, bestDay: bestDay)
    }

    /// Average bedtime as minutes after midnight (a night's bedtime is measured from the noon
    /// before, so 11 pm and 1 am average to midnight), and how steady it was. Nights are keyed
    /// by the day they ended. Consistency needs three nights, as on the Sleep page.
    public static func bedtime(_ nights: [SleepNight], in interval: DateInterval)
        -> (averageMinutes: Double?, spreadMinutes: Double?, consistency: SleepConsistency?) {
        let minutes = nights.filter { $0.night >= interval.start && $0.night < interval.end }.compactMap { n -> Double? in
            n.bedtime.map { $0.timeIntervalSince(n.night.addingTimeInterval(-12 * 3600)) / 60 }
        }
        guard !minutes.isEmpty else { return (nil, nil, nil) }
        let mean = minutes.reduce(0, +) / Double(minutes.count)
        let clock = (mean + 12 * 60).truncatingRemainder(dividingBy: 24 * 60)
        guard minutes.count >= 3 else { return (clock, nil, nil) }
        let spread = (minutes.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(minutes.count)).squareRoot()
        return (clock, spread, spread <= 30 ? .steady : (spread <= 60 ? .variable : .irregular))
    }

    private static func inside(_ daily: [DatedValue], _ interval: DateInterval) -> [DatedValue] {
        daily.filter { $0.date >= interval.start && $0.date < interval.end }
    }
}
