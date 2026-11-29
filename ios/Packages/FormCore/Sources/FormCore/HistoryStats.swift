import Foundation

// History: daily values bucketed into week / month / year series, averages, best day,
// streaks and per-day goal completion for the calendar heat grid. Missing days stay missing,
// never zero: averages only count days that have data.

/// The window a history chart covers.
public enum HistoryRange: String, CaseIterable, Sendable, Codable, Identifiable {
    case week, month, year, all

    public var id: String { rawValue }

    /// One-letter picker title.
    public var shortTitle: String {
        switch self {
        case .week: "W"
        case .month: "M"
        case .year: "Y"
        case .all: "All"
        }
    }

    /// Daily bars for week and month, monthly bars for year and all.
    public var bucketUnit: Calendar.Component { self == .week || self == .month ? .day : .month }
}

/// One bar of a history chart. `value` is the day's value (day buckets) or the mean of the
/// days with data in that month (month buckets). nil when nothing was logged.
public struct HistoryBucket: Sendable, Equatable, Identifiable {
    public var id: Date { start }
    public var start: Date
    public var value: Double?
    /// Days with data inside the bucket.
    public var days: Int
    /// The bucket that contains `now`.
    public var isCurrent: Bool

    public init(start: Date, value: Double?, days: Int, isCurrent: Bool) {
        self.start = start; self.value = value; self.days = days; self.isCurrent = isCurrent
    }
}

/// Everything the history hero, chart and tiles need for one metric and one range.
public struct HistorySeries: Sendable, Equatable {
    public var range: HistoryRange
    public var interval: DateInterval
    public var buckets: [HistoryBucket]
    /// Mean of the days with data in the range. nil when none.
    public var average: Double?
    /// Sum of every day in the range.
    public var total: Double
    public var daysWithData: Int
    /// Mean and total of the same-length window right before. nil for `.all` or no data.
    public var previousAverage: Double?
    public var previousTotal: Double?
    /// Highest day (or lowest when lower is better).
    public var best: DatedValue?

    public var averageChange: Double? {
        guard let average, let previousAverage else { return nil }
        return average - previousAverage
    }

    public var totalChange: Double? {
        guard let previousTotal, daysWithData > 0 else { return nil }
        return total - previousTotal
    }
}

/// Current and longest run of consecutive periods meeting a goal.
public struct HistoryStreak: Sendable, Equatable {
    public var current: Int
    public var longest: Int
    public init(current: Int, longest: Int) { self.current = current; self.longest = longest }
}

/// Daily goals the calendar grid checks.
public enum HistoryGoal: String, CaseIterable, Sendable, Codable {
    case energy, protein, steps, water, workout
}

/// Targets for one day. A nil target is not counted.
public struct HistoryGoals: Sendable, Equatable {
    public static let defaultWaterMl = 2500.0
    public static let defaultSleepHours = 7.0

    public var energy: ValueRange?
    /// Protein counts as hit at or above this many grams.
    public var proteinMinG: Double?
    public var steps: Double?
    public var waterMl: Double?

    public init(energy: ValueRange?, proteinMinG: Double?, steps: Double? = DailyInsights.defaultStepGoal,
                waterMl: Double? = HistoryGoals.defaultWaterMl) {
        self.energy = energy; self.proteinMinG = proteinMinG; self.steps = steps; self.waterMl = waterMl
    }
}

/// What happened on one day. nil means nothing logged, never zero.
public struct HistoryDayRecord: Sendable, Equatable {
    public var date: Date
    public var kcal: Double?
    public var proteinG: Double?
    public var steps: Double?
    public var waterMl: Double?
    public var workouts: Int

    public init(date: Date, kcal: Double? = nil, proteinG: Double? = nil, steps: Double? = nil, waterMl: Double? = nil,
                workouts: Int = 0) {
        self.date = date; self.kcal = kcal; self.proteinG = proteinG; self.steps = steps; self.waterMl = waterMl
        self.workouts = workouts
    }

    public var hasData: Bool { kcal != nil || proteinG != nil || steps != nil || waterMl != nil || workouts > 0 }
}

/// Goals met on one day. A workout only counts when done, so rest days can still be complete.
public struct HistoryDayCompletion: Sendable, Equatable {
    public var date: Date
    public var met: Set<HistoryGoal>
    public var possible: Set<HistoryGoal>
    public var hasData: Bool

    public var fraction: Double { possible.isEmpty ? 0 : Double(met.count) / Double(possible.count) }
    public var isComplete: Bool { hasData && !possible.isEmpty && met.count == possible.count }
}

public enum HistoryStats {
    // MARK: Daily values

    /// Sums values per calendar day (water entries, step samples). Sorted by day.
    public static func dailySums(_ points: [DatedValue], calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        Dictionary(grouping: points) { calendar.startOfDay(for: $0.date) }
            .map { DatedValue(date: $0.key, value: $0.value.map(\.value).reduce(0, +)) }
            .sorted { $0.date < $1.date }
    }

    /// Means per calendar day (weigh-ins). Sorted by day.
    public static func dailyMeans(_ points: [DatedValue], calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        Trends.dailyMeans(points, calendar: calendar)
    }

    // MARK: Ranges

    /// The window for a range, ending at the end of today. Week is the last 7 days, month the
    /// last 30, year the current month and the 11 before, all from the first month with data.
    public static func interval(for range: HistoryRange, now: Date, earliest: Date? = nil,
                                calendar: Calendar = .gregorianUTC) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let start: Date
        switch range {
        case .week: start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        case .month: start = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        case .year:
            let month = startOfMonth(today, calendar: calendar)
            start = calendar.date(byAdding: .month, value: -11, to: month) ?? month
        case .all:
            let first = earliest.map { min(calendar.startOfDay(for: $0), today) } ?? today
            let firstMonth = startOfMonth(first, calendar: calendar)
            // At least 12 bars so a short history still reads as a chart.
            let yearStart = calendar.date(byAdding: .month, value: -11, to: startOfMonth(today, calendar: calendar)) ?? firstMonth
            start = min(firstMonth, yearStart)
        }
        return DateInterval(start: start, end: max(end, start))
    }

    /// The same-length window right before `interval`. nil for `.all`.
    public static func previousInterval(for range: HistoryRange, now: Date, calendar: Calendar = .gregorianUTC) -> DateInterval? {
        let current = interval(for: range, now: now, calendar: calendar)
        let start: Date?
        switch range {
        case .week: start = calendar.date(byAdding: .day, value: -7, to: current.start)
        case .month: start = calendar.date(byAdding: .day, value: -30, to: current.start)
        case .year: start = calendar.date(byAdding: .month, value: -12, to: current.start)
        case .all: return nil
        }
        return start.map { DateInterval(start: $0, end: current.start) }
    }

    // MARK: Series

    /// Buckets one value per day (already aggregated) into a range series.
    /// - Parameters:
    ///   - higherIsBetter: picks the highest day as best, or the lowest (weight).
    ///   - bucketTotals: month bars show the month's total (workouts) instead of the daily mean.
    public static func series(_ daily: [DatedValue], range: HistoryRange, now: Date, higherIsBetter: Bool = true,
                              bucketTotals: Bool = false, calendar: Calendar = .gregorianUTC) -> HistorySeries {
        let byDay = Dictionary(daily.map { (calendar.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: +)
        let earliest = byDay.keys.min()
        let window = interval(for: range, now: now, earliest: earliest, calendar: calendar)
        let inWindow = byDay.filter { window.contains($0.key) && $0.key < window.end }
        let today = calendar.startOfDay(for: now)

        var buckets: [HistoryBucket] = []
        var cursor = window.start
        let unit = range.bucketUnit
        while cursor < window.end {
            guard let next = calendar.date(byAdding: unit, value: 1, to: cursor) else { break }
            let values = inWindow.filter { $0.key >= cursor && $0.key < next }.map(\.value)
            let sum = values.reduce(0, +)
            let mean = values.isEmpty ? nil : (bucketTotals ? sum : sum / Double(values.count))
            buckets.append(HistoryBucket(start: cursor, value: mean, days: values.count,
                                         isCurrent: today >= cursor && today < next))
            cursor = next
        }

        let values = Array(inWindow.values)
        let best = inWindow.map { DatedValue(date: $0.key, value: $0.value) }
            .sorted { $0.date < $1.date }
            .reduce(nil as DatedValue?) { best, point in
                guard let best else { return point }
                return (higherIsBetter ? point.value > best.value : point.value < best.value) ? point : best
            }

        var previousAverage: Double?
        var previousTotal: Double?
        if let prev = previousInterval(for: range, now: now, calendar: calendar) {
            let p = byDay.filter { $0.key >= prev.start && $0.key < prev.end }.map(\.value)
            if !p.isEmpty {
                previousAverage = p.reduce(0, +) / Double(p.count)
                previousTotal = p.reduce(0, +)
            }
        }

        return HistorySeries(range: range, interval: window, buckets: buckets,
                             average: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count),
                             total: values.reduce(0, +), daysWithData: values.count,
                             previousAverage: previousAverage, previousTotal: previousTotal, best: best)
    }

    // MARK: Streaks

    /// Consecutive days meeting the goal. The current streak ends today, or yesterday while
    /// today is still in progress.
    public static func dayStreak(_ days: Set<Date>, now: Date, calendar: Calendar = .gregorianUTC) -> HistoryStreak {
        streak(days.map { calendar.startOfDay(for: $0) }, now: calendar.startOfDay(for: now), component: .day, calendar: calendar)
    }

    /// Days in `daily` whose value passes `predicate`, as a day streak.
    public static func dayStreak(_ daily: [DatedValue], now: Date, calendar: Calendar = .gregorianUTC,
                                 where predicate: (Double) -> Bool) -> HistoryStreak {
        dayStreak(Set(daily.filter { predicate($0.value) }.map(\.date)), now: now, calendar: calendar)
    }

    /// Consecutive calendar weeks with at least one qualifying day (workouts).
    public static func weekStreak(_ days: Set<Date>, now: Date, calendar: Calendar = .gregorianUTC) -> HistoryStreak {
        let weeks = days.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start }
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        return streak(weeks, now: thisWeek, component: .weekOfYear, calendar: calendar)
    }

    private static func streak(_ periods: [Date], now: Date, component: Calendar.Component, calendar: Calendar) -> HistoryStreak {
        let set = Set(periods)
        guard !set.isEmpty else { return HistoryStreak(current: 0, longest: 0) }

        var longest = 0
        for start in set {
            // Only count from the first period of each run.
            if let previous = calendar.date(byAdding: component, value: -1, to: start), set.contains(previous) { continue }
            var length = 0
            var cursor = start
            while set.contains(cursor) {
                length += 1
                guard let next = calendar.date(byAdding: component, value: 1, to: cursor) else { break }
                cursor = next
            }
            longest = max(longest, length)
        }

        var cursor = now
        if !set.contains(cursor) {
            guard let previous = calendar.date(byAdding: component, value: -1, to: cursor), set.contains(previous) else {
                return HistoryStreak(current: 0, longest: longest)
            }
            cursor = previous
        }
        var current = 0
        while set.contains(cursor) {
            current += 1
            guard let previous = calendar.date(byAdding: component, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return HistoryStreak(current: current, longest: longest)
    }

    // MARK: Goals

    /// Which goals a day met. Missing data never meets a goal.
    public static func completion(_ record: HistoryDayRecord, goals: HistoryGoals) -> HistoryDayCompletion {
        var met: Set<HistoryGoal> = []
        var possible: Set<HistoryGoal> = []
        if let range = goals.energy {
            possible.insert(.energy)
            if let kcal = record.kcal, range.contains(kcal) { met.insert(.energy) }
        }
        if let minimum = goals.proteinMinG {
            possible.insert(.protein)
            if let protein = record.proteinG, protein >= minimum { met.insert(.protein) }
        }
        if let target = goals.steps {
            possible.insert(.steps)
            if let steps = record.steps, steps >= target { met.insert(.steps) }
        }
        if let target = goals.waterMl {
            possible.insert(.water)
            if let water = record.waterMl, water >= target { met.insert(.water) }
        }
        if record.workouts > 0 {
            possible.insert(.workout)
            met.insert(.workout)
        }
        return HistoryDayCompletion(date: record.date, met: met, possible: possible, hasData: record.hasData)
    }

    /// Days in the range on which `predicate` held, out of days with data.
    public static func hitCount(_ daily: [DatedValue], in interval: DateInterval,
                                where predicate: (Double) -> Bool) -> (hit: Int, of: Int) {
        let inside = daily.filter { $0.date >= interval.start && $0.date < interval.end }
        return (inside.filter { predicate($0.value) }.count, inside.count)
    }

    // MARK: Calendar grid

    public static func startOfMonth(_ date: Date, calendar: Calendar = .gregorianUTC) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// Cells for a month grid: leading nils up to the first weekday, then each day, then
    /// trailing nils so the count is a multiple of 7.
    public static func monthGrid(for month: Date, calendar: Calendar = .gregorianUTC) -> [Date?] {
        let first = startOfMonth(month, calendar: calendar)
        guard let days = calendar.range(of: .day, in: .month, for: first) else { return [] }
        let weekday = calendar.component(.weekday, from: first)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<days.count {
            cells.append(calendar.date(byAdding: .day, value: offset, to: first))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }
}
