import Foundation

/// One bar on the Food page: energy per logged day in a day, week or month.
public struct FoodBucket: Sendable, Equatable, Identifiable {
    public var start: Date
    /// Average per logged day. nil when nothing was logged, so the chart shows "no data", never zero.
    public var kcalPerDay: Double?
    public var proteinPerDay: Double?
    public var loggedDays: Int
    public var id: Date { start }
}

public enum FoodTracker {
    /// `count` buckets of `component` (.day, .weekOfYear or .month) ending with the one holding `now`.
    /// Planned and skipped meals never count (`NutritionMealRecord.counts`).
    public static func buckets(_ meals: [NutritionMealRecord], by component: Calendar.Component, count: Int,
                               now: Date, calendar: Calendar = .current) -> [FoodBucket] {
        guard count > 0, let current = calendar.dateInterval(of: component, for: now) else { return [] }
        let starts: [Date] = (0..<count).reversed().compactMap { calendar.date(byAdding: component, value: -$0, to: current.start) }
        guard let first = starts.first else { return [] }
        let span = (calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: now)).day ?? 0) + 1
        let days = NutritionInsights.dailyTotals(meals, days: span, endingOn: now, calendar: calendar).filter(\.isLogged)
        return starts.map { start in
            let end = calendar.date(byAdding: component, value: 1, to: start) ?? start
            let inside = days.filter { $0.date >= start && $0.date < end }
            let n = Double(inside.count)
            return FoodBucket(start: start,
                              kcalPerDay: inside.isEmpty ? nil : inside.map(\.kcal).reduce(0, +) / n,
                              proteinPerDay: inside.isEmpty ? nil : inside.map(\.proteinG).reduce(0, +) / n,
                              loggedDays: inside.count)
        }
    }
}
