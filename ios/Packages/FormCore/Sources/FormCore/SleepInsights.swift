import Foundation

/// Short, data-backed lines for the Sleep tracker page. At most three, most useful first.
public struct SleepInsight: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case duration, routine, trend }
    public var kind: Kind
    public var id: String { kind.rawValue }
    public var text: String
}

public struct SleepBar: Sendable, Hashable, Identifiable {
    public var id: Date { start }
    public var start: Date
    /// Average hours asleep per night in the bucket; nil when no night has data.
    public var hours: Double?
}

public enum SleepInsights {
    /// `count` buckets of `component` (.day, .weekOfYear, .month) ending with the one holding `now`, oldest first.
    public static func bars(_ nights: [SleepNight], by component: Calendar.Component, count: Int,
                            now: Date, calendar: Calendar) -> [SleepBar] {
        guard count > 0, let current = calendar.dateInterval(of: component, for: now) else { return [] }
        return (0..<count).reversed().compactMap { back -> SleepBar? in
            guard let start = calendar.date(byAdding: component, value: -back, to: current.start),
                  let interval = calendar.dateInterval(of: component, for: start) else { return nil }
            let hours = nights.filter { $0.night >= interval.start && $0.night < interval.end }.compactMap(\.asleepHours)
            return SleepBar(start: interval.start, hours: hours.isEmpty ? nil : hours.reduce(0, +) / Double(hours.count))
        }
    }

    /// `target` is the least sleep a night (seconds) and `upper` the most the guide for the person's
    /// age suggests (`OverviewPlanner.sleepRange`). Averaging over half an hour above `upper` says so,
    /// kindly: now and then is fine, a steady pattern with tiredness is worth a check.
    public static func make(_ week: SleepWeekSummary, target: Double = Readiness.enoughSleepSeconds,
                            upper: Double? = nil) -> [SleepInsight] {
        var result: [SleepInsight] = []
        if week.nights >= 3, let average = week.averageAsleepSeconds {
            let gap = target - average
            let text: String
            if gap >= 10 * 60 {
                text = "Averaging \(SleepAnalysis.durationText(average)). About \(SleepAnalysis.durationText(gap)) short of \(SleepAnalysis.durationText(target))."
            } else if let upper, average - upper >= 30 * 60 {
                text = "Averaging \(SleepAnalysis.durationText(average)), more than the \(SleepAnalysis.durationText(upper)) most people your age need. Fine now and then. If you still wake tired, a GP can check why."
            } else {
                text = "Averaging \(SleepAnalysis.durationText(average)) a night. Well rested looks good on you."
            }
            result.append(.init(kind: .duration, text: text))
        }
        if let spread = week.bedtimeSpreadMinutes {
            let minutes = Int(spread.rounded())
            if spread <= 30 {
                result.append(.init(kind: .routine, text: "Bedtimes within \(minutes) min of each other. Your body clock approves."))
            } else if spread > 60 {
                result.append(.init(kind: .routine, text: "Bedtime swings by about \(minutes) min. A steadier one helps."))
            }
        }
        if let change = week.changeVsPriorWeekSeconds, abs(change) >= 15 * 60 {
            let amount = SleepAnalysis.durationText(abs(change))
            result.append(.init(kind: .trend, text: change > 0
                ? "\(amount) more a night than last week. Keep it up."
                : "\(amount) less a night than last week. Early night soon?"))
        }
        return Array(result.prefix(3))
    }
}
