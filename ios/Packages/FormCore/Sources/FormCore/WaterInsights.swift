import Foundation

/// Short, numbers-first water lines for the Water page's pastel cards, after `Hydration.insight`.
public enum WaterInsights {
    public struct Line: Sendable, Equatable, Identifiable {
        public var id: String
        public var good: Bool
        public var symbol: String
        public var text: String
    }

    /// The last 7 days' average against the goal (needs 3 logged days), then the current streak
    /// (from 2 days). Today is left out of the average because it is still open. Litres in ml, ounces in oz.
    public static func lines(_ entries: [DatedValue], goalMl: Double, streak: Hydration.Streak, now: Date,
                             calendar: Calendar, locale: Locale = .current, unit: WaterUnit = .ml) -> [Line] {
        var out: [Line] = []
        let logged = Hydration.dailyTotals(entries, days: 8, endingAt: now, calendar: calendar).dropLast().filter { $0.value > 0 }
        if logged.count >= 3, goalMl > 0 {
            let average = logged.map(\.value).reduce(0, +) / Double(logged.count)
            let percent = Hydration.percent(consumed: average, goal: goalMl)
            out.append(Line(id: "week", good: percent >= 90, symbol: "chart.bar.fill",
                            text: "\(unit == .ml ? Hydration.litres(average, locale) : unit.total(average, locale)) a day this week, \(percent)% of your goal."))
        }
        if streak.current >= 2 {
            out.append(Line(id: "streak", good: true, symbol: "flame.fill",
                            text: "\(streak.current) days in a row at goal. Keep it flowing."))
        }
        return out
    }
}
