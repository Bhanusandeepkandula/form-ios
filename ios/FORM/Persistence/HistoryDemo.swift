import Foundation
import SwiftData
import FormCore

/// Past-day sample data for the history screens: 35 days of meals and water before today, plus
/// a partial water day today. Deterministic (by day index) and labelled `isDemo`. Calling it
/// twice adds nothing for days that already have demo rows.
enum HistoryDemo {
    static let pastDays = 35

    private typealias Dish = (name: String, kcal: Double, protein: Double)

    private static let breakfasts: [Dish] = [
        ("Pesarattu and allam chutney", 430, 22),
        ("Idli, sambar and boiled eggs", 470, 26),
        ("Upma with peanuts and eggs", 500, 25),
        ("Egg dosa and tomato chutney", 520, 28),
        ("Ragi java and boiled eggs", 390, 21),
        ("Egg bhurji, oats and banana", 520, 32),
    ]
    private static let lunches: [Dish] = [
        ("Chicken curry, rice, dondakaya fry", 720, 48),
        ("Pappu, rice and egg fry", 650, 32),
        ("Gongura mutton and rice", 790, 45),
        ("Fish pulusu, rice, beans poriyal", 680, 46),
        ("Chicken biryani and raita", 830, 42),
        ("Tomato pappu, rice and curd", 610, 26),
        ("Chicken curry, rice, cabbage poriyal", 690, 46),
    ]
    private static let snacks: [Dish] = [
        ("Roasted chana and guava", 210, 11),
        ("Boiled peanuts", 240, 11),
        ("Buttermilk and sprouts", 180, 12),
        ("Whey shake and banana", 260, 27),
        ("Punugulu", 300, 7),
    ]
    private static let dinners: [Dish] = [
        ("Chapati and chicken fry", 610, 44),
        ("Pesarattu and palak dal", 620, 34),
        ("Egg curry and chapati", 560, 30),
        ("Paneer bhurji and chapati", 590, 30),
        ("Ragi sangati and natu kodi pulusu", 700, 45),
        ("Pulihora and egg curry", 680, 24),
    ]

    /// Daily portion scale, so totals wander around the plan instead of repeating.
    private static let scale: [Double] = [1.0, 0.94, 1.08, 0.97, 1.13, 0.9, 1.04, 1.0, 1.17, 0.93, 1.02]
    /// Past-day water totals in ml (0 = nothing logged).
    private static let waterTotals: [Double] = [4000, 3250, 4250, 4500, 3500, 0, 3750, 4100, 3000, 4600, 3900, 3600, 4350]

    @MainActor
    static func seed(in context: ModelContext, now: Date) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -pastDays, to: today) else { return }

        let mealDays = existingMealDays(from: start, to: today, in: context, calendar: calendar)
        let waterDays = existingWaterDays(from: start, to: today.addingTimeInterval(2 * 86_400), in: context, calendar: calendar)

        for offset in 1...pastDays {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if !mealDays.contains(day) { insertMeals(dayIndex: offset, day: day, in: context) }
            if !waterDays.contains(day) { insertWater(dayIndex: offset, day: day, in: context) }
        }
        if !waterDays.contains(today) { insertTodayWater(today: today, now: now, in: context) }
    }

    /// Demo step counts for the history chart (HealthKit has no samples in demo mode).
    /// The last 7 days match `DemoSeries.weekSteps` so Today and History agree.
    static func steps(endingAt now: Date, days: Int = 120, calendar: Calendar = .current) -> [DatedValue] {
        let week = DemoSeries.weekSteps(endingAt: now, calendar: calendar)
        let pattern: [Double] = [5420, 6810, 3980, 7240, 6130, 4470, 8020, 5560, 6650, 2890, 7010, 6240, 5180]
        let today = calendar.startOfDay(for: now)
        var out: [DatedValue] = []
        for offset in stride(from: days - 1, through: 7, by: -1) {
            if offset % 19 == 4 { continue } // phone left at home
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            out.append(DatedValue(date: date, value: pattern[offset % pattern.count]))
        }
        return out + week
    }

    // MARK: - Rows

    @MainActor
    private static func insertMeals(dayIndex i: Int, day: Date, in context: ModelContext) {
        if i % 17 == 11 { return } // a day with nothing logged stays missing
        let s = scale[i % scale.count]
        let picks: [(Int, Dish)] = [
            (0, breakfasts[(i * 5 + 1) % breakfasts.count]),
            (1, lunches[(i * 3) % lunches.count]),
            (2, snacks[(i * 7 + 2) % snacks.count]),
            (3, dinners[(i * 2 + 1) % dinners.count]),
        ]
        for (slot, dish) in picks {
            // Some days have no snack at all, others skip it.
            if slot == 2, i % 4 == 1 { continue }
            var status: MealEntry.Status = .eaten
            if slot == 2, i % 9 == 4 { status = .skipped }
            if slot == 3, i % 13 == 6 { status = .partial }
            if slot == 0, i % 15 == 8 { status = .skipped }
            let estimate = (slot == 1 && i % 6 == 2) || (slot == 3 && i % 10 == 7)
            let factor = status == .partial ? s * 0.6 : s
            context.insert(MealLog(day: day, slot: slot, name: dish.name, status: status,
                                   kcal: (dish.kcal * factor / 10).rounded() * 10,
                                   proteinG: (dish.protein * factor).rounded(),
                                   isEstimate: estimate, isDemo: true))
        }
    }

    @MainActor
    private static func insertWater(dayIndex i: Int, day: Date, in context: ModelContext) {
        let total = waterTotals[i % waterTotals.count]
        guard total > 0 else { return }
        var remaining = total
        var hour = 8.0 + Double(i % 3) * 0.5
        var k = 0
        while remaining > 0 {
            let ml = min(remaining, k % 3 == 1 ? 500 : 250)
            context.insert(WaterLog(date: day.addingTimeInterval(hour * 3600), ml: ml, isDemo: true))
            remaining -= ml
            hour += 13.0 / max(total / 300, 1)
            k += 1
        }
    }

    /// About 1.2 L spread from the morning up to now.
    @MainActor
    private static func insertTodayWater(today: Date, now: Date, in context: ModelContext) {
        let morning = today.addingTimeInterval(7 * 3600)
        let first = max(today.addingTimeInterval(600), min(morning, now.addingTimeInterval(-2 * 3600)))
        let last = max(first, now.addingTimeInterval(-300))
        let amounts: [Double] = [300, 250, 400, 250]
        for (k, ml) in amounts.enumerated() {
            let t = first.addingTimeInterval(last.timeIntervalSince(first) * Double(k) / Double(amounts.count - 1))
            context.insert(WaterLog(date: t, ml: ml, isDemo: true))
        }
    }

    // MARK: - Dedupe

    @MainActor
    private static func existingMealDays(from start: Date, to end: Date, in context: ModelContext,
                                         calendar: Calendar) -> Set<Date> {
        let d = FetchDescriptor<MealLog>(predicate: #Predicate { $0.isDemo == true && $0.day >= start && $0.day < end })
        return Set(((try? context.fetch(d)) ?? []).map { calendar.startOfDay(for: $0.day) })
    }

    @MainActor
    private static func existingWaterDays(from start: Date, to end: Date, in context: ModelContext,
                                          calendar: Calendar) -> Set<Date> {
        let d = FetchDescriptor<WaterLog>(predicate: #Predicate { $0.isDemo == true && $0.date >= start && $0.date < end })
        return Set(((try? context.fetch(d)) ?? []).map { calendar.startOfDay(for: $0.date) })
    }
}
