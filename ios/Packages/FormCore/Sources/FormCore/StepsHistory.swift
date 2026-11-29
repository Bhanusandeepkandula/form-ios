import Foundation

/// The Steps page's numbers: capsule bars for a period and up to three short insight lines,
/// all from daily step totals (days without data are absent, never zero).
public enum StepsHistory {
    public enum Period: String, Sendable, CaseIterable {
        /// Last 7 days, last 8 weeks, last 6 months.
        case day, week, month

        public var barCount: Int {
            switch self {
            case .day: 7
            case .week: 8
            case .month: 6
            }
        }

        var component: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            }
        }
    }

    public struct Bar: Sendable, Equatable, Identifiable {
        public var id: Date { start }
        public var start: Date
        /// Day: the total. Week and month: the daily average over days with data. Nil when no data.
        public var value: Double?
        public var isCurrent: Bool

        public init(start: Date, value: Double?, isCurrent: Bool) {
            self.start = start; self.value = value; self.isCurrent = isCurrent
        }
    }

    /// The first day any period needs: the start of the month five months back.
    public static func rangeStart(now: Date, calendar: Calendar) -> Date {
        let month = calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        return calendar.date(byAdding: .month, value: -(Period.month.barCount - 1), to: month) ?? month
    }

    /// Oldest bar first; the last bar is the current day, week or month.
    public static func bars(_ daily: [DatedValue], period: Period, now: Date, calendar: Calendar) -> [Bar] {
        guard let current = calendar.dateInterval(of: period.component, for: now) else { return [] }
        return (0..<period.barCount).reversed().compactMap { back -> Bar? in
            guard let start = calendar.date(byAdding: period.component, value: -back, to: current.start),
                  let interval = calendar.dateInterval(of: period.component, for: start) else { return nil }
            let values = daily.filter { $0.date >= interval.start && $0.date < interval.end }.map(\.value)
            let sum = values.reduce(0, +)
            let value: Double? = values.isEmpty ? nil : (period == .day ? sum : sum / Double(values.count))
            return Bar(start: interval.start, value: value, isCurrent: back == 0)
        }
    }

    /// The value on `day`, nil when there is no data.
    public static func value(_ daily: [DatedValue], on day: Date, calendar: Calendar) -> Double? {
        let values = daily.filter { calendar.isDate($0.date, inSameDayAs: day) }.map(\.value)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    // MARK: Insights

    public struct Insight: Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable { case good, watch, info }
        public var id: String
        public var kind: Kind
        public var symbol: String
        public var text: String
    }

    /// Up to three lines, numbers first, ranked: today against your usual, goal days this week,
    /// this month against last, best day. Empty until three of the last seven days have data.
    public static func insights(_ daily: [DatedValue], goal: Double, now: Date, calendar: Calendar,
                                locale: Locale = .current) -> [Insight] {
        let today = calendar.startOfDay(for: now)
        let lastWeek: [(day: Date, value: Double?)] = (0..<7).compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { ($0, value(daily, on: $0, calendar: calendar)) }
        }
        let prior = lastWeek.dropFirst().compactMap(\.value)
        guard prior.count >= 3 else { return [] }
        let n = { (v: Double) in v.formatted(.number.precision(.fractionLength(0)).locale(locale)) }
        var out: [Insight] = []

        let usual = prior.reduce(0, +) / Double(prior.count)
        if let now = lastWeek.first?.value {
            if now >= usual {
                out.append(Insight(id: "usual", kind: .good, symbol: "arrow.up.right",
                                   text: "\(n(now - usual)) more than your usual day. Legs are winning today."))
            } else {
                out.append(Insight(id: "usual", kind: .info, symbol: "figure.walk",
                                   text: "\(n(usual - now)) to go to match your usual \(n(usual))."))
            }
        }

        let goalDays = lastWeek.filter { ($0.value ?? 0) >= goal }.count
        switch goalDays {
        case 0:
            out.append(Insight(id: "goal", kind: .watch, symbol: "target",
                               text: "0 goal days this week. A 10 minute walk is roughly 1,000 steps."))
        case 5...:
            out.append(Insight(id: "goal", kind: .good, symbol: "flame.fill",
                               text: "\(goalDays) of 7 days over \(n(goal)). Consistency looks good on you."))
        default:
            out.append(Insight(id: "goal", kind: .info, symbol: "target",
                               text: "\(goalDays) of 7 days over \(n(goal)). One more starts a habit."))
        }

        if let month = monthChange(daily, now: now, calendar: calendar) {
            let percent = Int((abs(month.change) * 100).rounded())
            out.append(Insight(id: "month", kind: month.change >= 0 ? .good : .info,
                               symbol: month.change >= 0 ? "chart.line.uptrend.xyaxis" : "chart.line.downtrend.xyaxis",
                               text: "\(n(month.average)) a day this month, \(month.change >= 0 ? "up" : "down") \(percent)% on last month."))
        }

        let logged = lastWeek.compactMap { entry in entry.value.map { (day: entry.day, value: $0) } }
        if logged.count >= 2, let best = logged.max(by: { $0.value < $1.value }) {
            var style = Date.FormatStyle.dateTime.weekday(.wide)
            style.locale = locale
            style.calendar = calendar
            style.timeZone = calendar.timeZone
            let when = calendar.isDate(best.day, inSameDayAs: today) ? "today" : "on \(best.day.formatted(style))"
            out.append(Insight(id: "best", kind: .info, symbol: "trophy.fill",
                               text: "\(n(best.value)) \(when), your best this week."))
        }
        return Array(out.prefix(3))
    }

    /// Daily average this month against last month, when each has at least 5 days of data.
    static func monthChange(_ daily: [DatedValue], now: Date, calendar: Calendar) -> (average: Double, change: Double)? {
        let bars = bars(daily, period: .month, now: now, calendar: calendar)
        guard bars.count >= 2, let this = bars[bars.count - 1].value, let last = bars[bars.count - 2].value, last > 0
        else { return nil }
        let count = { (start: Date) in
            daily.filter { calendar.isDate($0.date, equalTo: start, toGranularity: .month) }.count
        }
        guard count(bars[bars.count - 1].start) >= 5, count(bars[bars.count - 2].start) >= 5 else { return nil }
        return (this, this / last - 1)
    }
}
