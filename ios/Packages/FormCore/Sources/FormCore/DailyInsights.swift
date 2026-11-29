import Foundation

/// A data-driven decision for a tab landing page. The headline says what to do (six words or
/// fewer), the evidence is the number behind it, and the series (oldest first) feeds a sparkline.
/// `symbol` is an SF Symbol name; FormCore stays Foundation-only, the app draws it.
public struct DailyInsight: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable { case good, watch, info }

    public enum Topic: String, Sendable {
        case protein, energy, proteinHistory, steps
        case trend, logging, weighIns
    }

    public var id: Topic { topic }
    public var topic: Topic
    public var kind: Kind
    public var symbol: String
    public var headline: String
    public var evidence: String?
    public var series: [Double]
    /// Higher shows first.
    public var priority: Int

    public init(topic: Topic, kind: Kind, symbol: String, headline: String, evidence: String? = nil,
                series: [Double] = [], priority: Int) {
        self.topic = topic; self.kind = kind; self.symbol = symbol; self.headline = headline
        self.evidence = evidence; self.series = series; self.priority = priority
    }
}

/// One past day of food logging. nil totals mean nothing was logged, never zero.
public struct IntakeDay: Sendable, Equatable {
    public var date: Date
    public var kcal: Double?
    public var proteinG: Double?

    public init(date: Date, kcal: Double?, proteinG: Double?) {
        self.date = date; self.kcal = kcal; self.proteinG = proteinG
    }

    public var isLogged: Bool { kcal != nil }
}

public struct TodayInsightInput: Sendable {
    public var eatenKcal: Double
    public var plannedRemainingKcal: Double
    public var calorieTarget: ValueRange?
    public var eatenProteinG: Double
    public var plannedRemainingProteinG: Double
    public var proteinTarget: ValueRange?
    /// Local hour of day, 0–23.
    public var hour: Int
    /// Previous days (not today), any order.
    public var history: [IntakeDay]
    /// Daily steps, oldest first, the last value is today.
    public var steps: [DatedValue]
    public var locale: Locale

    public init(eatenKcal: Double, plannedRemainingKcal: Double, calorieTarget: ValueRange?,
                eatenProteinG: Double, plannedRemainingProteinG: Double, proteinTarget: ValueRange?,
                hour: Int, history: [IntakeDay] = [], steps: [DatedValue] = [], locale: Locale = .current) {
        self.eatenKcal = eatenKcal; self.plannedRemainingKcal = plannedRemainingKcal; self.calorieTarget = calorieTarget
        self.eatenProteinG = eatenProteinG; self.plannedRemainingProteinG = plannedRemainingProteinG
        self.proteinTarget = proteinTarget; self.hour = hour; self.history = history; self.steps = steps; self.locale = locale
    }
}

public struct JourneyInsightInput: Sendable {
    public var trend: WeightTrend
    public var expectedWeeklyLossKg: ValueRange?
    /// Every active weigh-in, any order.
    public var weights: [DatedValue]
    /// Days with food logs, any order (duplicates allowed).
    public var loggedDays: [Date]
    public var now: Date
    public var calendar: Calendar
    public var locale: Locale

    public init(trend: WeightTrend, expectedWeeklyLossKg: ValueRange?, weights: [DatedValue], loggedDays: [Date],
                now: Date, calendar: Calendar = .gregorianUTC, locale: Locale = .current) {
        self.trend = trend; self.expectedWeeklyLossKg = expectedWeeklyLossKg; self.weights = weights
        self.loggedDays = loggedDays; self.now = now; self.calendar = calendar; self.locale = locale
    }
}

public enum DailyInsights {
    /// Step goal used for the Today ring and columns until the plan carries its own.
    public static let defaultStepGoal = 6000.0
    public static let maxInsights = 3

    /// Ranks by priority and keeps the top `limit`. Stable for equal priorities.
    public static func ranked(_ insights: [DailyInsight], limit: Int = maxInsights) -> [DailyInsight] {
        Array(insights.enumerated()
            .sorted { $0.element.priority != $1.element.priority ? $0.element.priority > $1.element.priority : $0.offset < $1.offset }
            .map(\.element)
            .prefix(limit))
    }

    // MARK: Today

    public static func today(_ input: TodayInsightInput) -> [DailyInsight] {
        ranked([protein(input), energy(input), proteinHistory(input), steps(input)].compactMap { $0 })
    }

    /// Protein still needed after planned meals, rounded up to 5 g. Waits until late morning.
    static func protein(_ i: TodayInsightInput) -> DailyInsight? {
        guard let target = i.proteinTarget, target.lower > 0 else { return nil }
        let soFar = "\(n(i.eatenProteinG, i.locale)) of \(n(target.lower, i.locale)) g so far"
        let gap = target.lower - i.eatenProteinG
        if gap <= 0 {
            return DailyInsight(topic: .protein, kind: .good, symbol: "checkmark.seal.fill", headline: "Protein target reached",
                           evidence: "\(n(i.eatenProteinG, i.locale)) of \(n(target.lower, i.locale)) g", priority: 30)
        }
        guard i.hour >= 11 else { return nil }
        let needed = gap - i.plannedRemainingProteinG
        if needed <= 0 {
            return DailyInsight(topic: .protein, kind: .good, symbol: "fork.knife", headline: "Planned meals cover protein",
                           evidence: soFar, priority: 20)
        }
        let grams = (needed / 5).rounded(.up) * 5
        let when = i.hour < 18 ? "by dinner" : "tonight"
        return DailyInsight(topic: .protein, kind: .watch, symbol: "fork.knife", headline: "Add \(n(grams, i.locale)) g protein \(when)",
                       evidence: soFar, priority: 80)
    }

    /// Where eaten plus planned lands against the range. Never asks anyone to eat less than the range.
    static func energy(_ i: TodayInsightInput) -> DailyInsight? {
        guard let target = i.calorieTarget, i.eatenKcal > 0 else { return nil }
        let range = "\(n(target.lower, i.locale))–\(n(target.upper, i.locale)) kcal"
        let landing = i.eatenKcal + i.plannedRemainingKcal
        if i.eatenKcal > target.upper {
            return DailyInsight(topic: .energy, kind: .info, symbol: "flame", headline: "Back to plan tomorrow",
                           evidence: "\(n(i.eatenKcal, i.locale)) of \(range)", priority: 60)
        }
        if i.hour >= 19, landing < target.lower - 200 {
            return DailyInsight(topic: .energy, kind: .watch, symbol: "flame", headline: "Eat up to your range",
                           evidence: "\(n(landing, i.locale)) of \(range)", priority: 70)
        }
        if target.contains(landing), i.plannedRemainingKcal > 0 {
            return DailyInsight(topic: .energy, kind: .good, symbol: "flame", headline: "Plan lands in range",
                           evidence: "\(n(i.eatenKcal, i.locale)) eaten, \(n(i.plannedRemainingKcal, i.locale)) planned", priority: 15)
        }
        return nil
    }

    /// Protein hit rate over logged past days. Needs three logged days.
    static func proteinHistory(_ i: TodayInsightInput) -> DailyInsight? {
        guard let target = i.proteinTarget else { return nil }
        let logged = i.history.filter(\.isLogged).sorted { $0.date < $1.date }
        let values = logged.compactMap(\.proteinG)
        guard values.count >= 3 else { return nil }
        let hits = values.filter { $0 >= target.lower }.count
        if hits * 2 < values.count {
            return DailyInsight(topic: .proteinHistory, kind: .watch, symbol: "chart.line.downtrend.xyaxis",
                           headline: "Protein short most days", evidence: "Reached on \(hits) of \(values.count) days",
                           series: values, priority: 50)
        }
        if hits == values.count {
            return DailyInsight(topic: .proteinHistory, kind: .good, symbol: "chart.line.uptrend.xyaxis",
                           headline: "Protein reached every day", evidence: "\(hits) of \(values.count) days",
                           series: values, priority: 25)
        }
        return nil
    }

    /// Today's steps against the average of the previous days, paced by the hour.
    static func steps(_ i: TodayInsightInput) -> DailyInsight? {
        guard i.steps.count >= 4, let today = i.steps.last?.value else { return nil }
        let prior = i.steps.dropLast().map(\.value)
        let average = prior.reduce(0, +) / Double(prior.count)
        guard average > 0 else { return nil }
        let series = i.steps.map(\.value)
        let evidence = "\(n(today, i.locale)) vs \(n(average.rounded(), i.locale)) avg"
        if today >= average * 1.1 {
            return DailyInsight(topic: .steps, kind: .good, symbol: "figure.walk", headline: "Above your step average",
                           evidence: evidence, series: series, priority: 10)
        }
        guard i.hour >= 12 else { return nil }
        let pace = min(1, max(0, Double(i.hour - 7) / 14))
        guard today < average * pace * 0.7 else { return nil }
        // About 100 steps a minute; suggest 10–30 minutes in steps of 5.
        let minutes = min(30, max(10, ((average - today) / 100 / 5).rounded(.up) * 5))
        return DailyInsight(topic: .steps, kind: .watch, symbol: "figure.walk", headline: "Walk \(n(minutes, i.locale)) minutes today",
                       evidence: evidence, series: series, priority: 55)
    }

    // MARK: Journey

    public static func journey(_ input: JourneyInsightInput) -> [DailyInsight] {
        ranked([trend(input), logging(input), weighIns(input)].compactMap { $0 })
    }

    /// True when the 7-day average moved less than 0.2 kg over the last 14 days.
    public static func isStalled(_ movingAverage: [DatedValue], days: Int = 14, calendar: Calendar = .gregorianUTC) -> Bool {
        guard let last = movingAverage.last,
              let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: last.date)),
              let first = movingAverage.first, first.date <= start,
              let base = movingAverage.last(where: { $0.date <= start }) else { return false }
        return abs(last.value - base.value) < 0.2
    }

    /// Trend against the plan: too fast, stalled, slow, gaining or on track.
    static func trend(_ i: JourneyInsightInput) -> DailyInsight? {
        let t = i.trend
        let series = Array(t.movingAverage.suffix(28).map(\.value))
        guard t.confidence != .insufficient, let w = t.weeklyChangeKg else {
            let recent = weighInCount(i, days: 14)
            return DailyInsight(topic: .trend, kind: .info, symbol: "scalemass", headline: "Weigh in 3 times a week",
                           evidence: recent == 1 ? "1 weigh-in in 14 days" : "\(recent) weigh-ins in 14 days", priority: 40)
        }
        let rate = "\(signed(w, i.locale)) kg a week"
        let plan = i.expectedWeeklyLossKg.map { ", plan \(n($0.lower, i.locale, 1))–\(n($0.upper, i.locale, 1))" } ?? ""
        if t.isRapidLoss {
            return DailyInsight(topic: .trend, kind: .watch, symbol: "exclamationmark.triangle", headline: "Add a snack most days",
                           evidence: "\(rate), over 1% a week", series: series, priority: 100)
        }
        if t.isPlateau || isStalled(t.movingAverage, calendar: i.calendar) {
            return DailyInsight(topic: .trend, kind: .info, symbol: "equal.circle", headline: "Hold the plan two more weeks",
                           evidence: "Flat for 14 days", series: series, priority: 70)
        }
        if w > 0.1 {
            return DailyInsight(topic: .trend, kind: .info, symbol: "arrow.up.right", headline: "Log meals to find the gap",
                           evidence: rate, series: series, priority: 60)
        }
        if let expected = i.expectedWeeklyLossKg, t.confidence == .moderate || t.confidence == .high, -w < expected.lower * 0.5 {
            return DailyInsight(topic: .trend, kind: .info, symbol: "calendar", headline: "Give the milestone more time",
                           evidence: rate + plan, series: series, priority: 60)
        }
        guard w < -0.05 else { return nil }
        return DailyInsight(topic: .trend, kind: .good, symbol: "checkmark.seal.fill", headline: "On track, keep going",
                       evidence: rate + plan, series: series, priority: 50)
    }

    /// Food logging over the last 7 days.
    static func logging(_ i: JourneyInsightInput) -> DailyInsight? {
        let days = LoggingStats.daysLogged(i.loggedDays, lastDays: 7, now: i.now, calendar: i.calendar)
        if days >= 6 {
            return DailyInsight(topic: .logging, kind: .good, symbol: "checklist", headline: "Logging is steady",
                           evidence: "\(days) of 7 days logged", priority: 20)
        }
        if days < 4 {
            return DailyInsight(topic: .logging, kind: .info, symbol: "square.and.pencil", headline: "Log one meal a day",
                           evidence: "\(days) of 7 days logged", priority: 45)
        }
        return nil
    }

    /// Fewer than two weigh-ins this week while a trend exists.
    static func weighIns(_ i: JourneyInsightInput) -> DailyInsight? {
        guard i.trend.confidence != .insufficient else { return nil }
        let count = weighInCount(i, days: 7)
        guard count < 2 else { return nil }
        return DailyInsight(topic: .weighIns, kind: .info, symbol: "scalemass", headline: "Weigh in twice this week",
                       evidence: count == 1 ? "1 weigh-in in 7 days" : "\(count) weigh-ins in 7 days", priority: 35)
    }

    static func weighInCount(_ i: JourneyInsightInput, days: Int) -> Int {
        LoggingStats.daysLogged(i.weights.map(\.date), lastDays: days, now: i.now, calendar: i.calendar)
    }

    // MARK: Formatting

    static func n(_ value: Double, _ locale: Locale, _ decimals: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic).locale(locale))
    }

    /// Signed with a true minus sign: "−0.62", "+0.30".
    static func signed(_ value: Double, _ locale: Locale, _ decimals: Int = 2) -> String {
        (value < 0 ? "−" : "+") + n(abs(value), locale, decimals)
    }
}

/// Counts for logging tiles. Days are calendar days in the given calendar.
public enum LoggingStats {
    /// Distinct days with a log in the `lastDays` days ending today (inclusive).
    public static func daysLogged(_ dates: [Date], lastDays: Int, now: Date, calendar: Calendar = .gregorianUTC) -> Int {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(lastDays - 1), to: today) else { return 0 }
        return Set(dates.map { calendar.startOfDay(for: $0) }.filter { $0 >= start && $0 <= today }).count
    }

    /// Consecutive logged days ending today, or ending yesterday when today has no log yet.
    public static func streak(_ dates: [Date], now: Date, calendar: Calendar = .gregorianUTC) -> Int {
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        var cursor = calendar.startOfDay(for: now)
        if !days.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor), days.contains(yesterday) else { return 0 }
            cursor = yesterday
        }
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    /// Mean of the logged values in the `lastDays` days ending today. nil when none are logged.
    public static func average(_ days: [IntakeDay], lastDays: Int, now: Date, calendar: Calendar = .gregorianUTC) -> Double? {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(lastDays - 1), to: today) else { return nil }
        let values = days.filter { $0.date >= start && calendar.startOfDay(for: $0.date) <= today }.compactMap(\.kcal)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
