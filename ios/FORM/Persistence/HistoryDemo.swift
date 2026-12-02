import Foundation
import SwiftData
import FormCore

/// What the sample data is shaped around, so it fits the person's own profile: weights start at
/// their weight, meals wander around their calorie target, water around their water goal.
struct SampleBasis {
    var startKg: Double
    var targetKcal: Double
    var waterGoalMl: Double

    init(profile: Profile?) {
        startKg = profile?.weightKg ?? PlanInput.ownerFixture.weightKg ?? 150
        let calories = profile.flatMap { EnergyPlanner.make($0.planInput).calories }
        targetKcal = calories.map { ($0.lower + $0.upper) / 2 } ?? 2_300
        waterGoalMl = Hydration.dailyGoal(weightKg: startKg, isTrainingDay: false)
    }
}

/// Two months of sample meals and water before today, plus today's water so far. Deterministic
/// (by day index) and labelled `isDemo`. Scenarios: days under, on and over the calorie target,
/// days with nothing logged, skipped and half-eaten meals, eating out and AI-scanned estimates;
/// water goal days, short days, days with nothing logged, different bottles and a partial today.
/// Calling it twice adds nothing for days that already have sample rows.
enum HistoryDemo {
    static let pastDays = 60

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
    /// Eaten out: always estimates.
    private static let restaurant: [Dish] = [
        ("Restaurant chicken biryani (estimate)", 1_150, 48),
        ("Butter chicken and naan, eaten out (estimate)", 1_050, 46),
        ("Masala dosa and filter coffee, eaten out (estimate)", 620, 14),
    ]
    /// Photo scans: the midpoint of the AI's range, flagged as estimates.
    private static let scanned: [Dish] = [
        ("Scanned plate: rice, dal and chicken fry", 760, 40),
        ("Scanned plate: chapati and paneer curry", 640, 28),
    ]

    /// About what a plain day of the dishes above adds up to, before scaling to the target.
    private static let baseDayKcal = 2_040.0
    /// Days well under the target, well over it, and with nothing logged.
    private static let underDays: Set<Int> = [3, 10, 17, 26, 38, 45, 53]
    private static let overDays: Set<Int> = [5, 14, 22, 31, 41, 50, 58]
    private static let eatingOutDays: Set<Int> = [6, 13, 27, 34, 48]
    private static let unloggedMealDays: Set<Int> = [12, 29, 46]
    /// Portion scale for the remaining days, so totals wander around the target.
    private static let scale: [Double] = [1.0, 0.96, 1.04, 0.98, 1.06, 0.94, 1.02, 1.0, 1.05, 0.97, 1.01]

    /// Water, as a share of the goal (0 = nothing logged).
    private static let waterShare: [Double] = [1.05, 0.82, 1.12, 1.0, 0.68, 1.08, 0.91, 1.15, 1.02, 0.74, 1.0, 1.1, 0.88]
    private static let unloggedWaterDays: Set<Int> = [8, 23, 39]
    /// Glass, bottle and big bottle sizes, ml.
    private static let bottles: [Double] = [250, 330, 500, 750]

    @MainActor
    static func seed(in context: ModelContext, now: Date, basis: SampleBasis) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -pastDays, to: today) else { return }

        let mealDays = existingMealDays(from: start, to: today, in: context, calendar: calendar)
        let waterDays = existingWaterDays(from: start, to: today.addingTimeInterval(2 * 86_400), in: context, calendar: calendar)

        for offset in 1...pastDays {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if !mealDays.contains(day) { insertMeals(dayIndex: offset, day: day, basis: basis, in: context) }
            if !waterDays.contains(day) { insertWater(dayIndex: offset, day: day, goal: basis.waterGoalMl, in: context) }
        }
        if !waterDays.contains(today) { insertTodayWater(today: today, now: now, in: context) }
    }

    /// Sample daily steps (Apple Health has nothing to say in sample mode), oldest first.
    static func steps(endingAt now: Date, days: Int = 120, calendar: Calendar = .current) -> [DatedValue] {
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
        return SampleActivity.steps(from: start, through: now, calendar: calendar)
    }

    /// Sample steps, distance, active energy, floors and exercise minutes, all from the same days.
    static func activity(from start: Date, through now: Date, calendar: Calendar = .current) -> ActivityHistory {
        let days = SampleActivity.days(from: start, through: now, calendar: calendar)
        return ActivityHistory(steps: days.map { DatedValue(date: $0.date, value: $0.steps) },
                               distanceMeters: days.map { DatedValue(date: $0.date, value: $0.distanceMeters) },
                               activeKcal: days.map { DatedValue(date: $0.date, value: $0.activeKcal) },
                               flights: days.map { DatedValue(date: $0.date, value: $0.floors) },
                               // About one brisk minute per 130 steps.
                               exerciseMinutes: days.map { DatedValue(date: $0.date, value: ($0.steps / 130).rounded()) })
    }

    // MARK: - Rows

    @MainActor
    private static func insertMeals(dayIndex i: Int, day: Date, basis: SampleBasis, in context: ModelContext) {
        if unloggedMealDays.contains(i) { return } // a day with nothing logged stays missing
        let dayFactor = underDays.contains(i) ? 0.74 : (overDays.contains(i) ? 1.24 : scale[i % scale.count])
        let s = basis.targetKcal / baseDayKcal * dayFactor
        var picks: [(slot: Int, dish: Dish, estimate: Bool)] = [
            (0, breakfasts[(i * 5 + 1) % breakfasts.count], false),
            (1, lunches[(i * 3) % lunches.count], i % 6 == 2),
            (2, snacks[(i * 7 + 2) % snacks.count], false),
            (3, dinners[(i * 2 + 1) % dinners.count], false),
        ]
        if eatingOutDays.contains(i) {
            picks[i % 2 == 0 ? 1 : 3] = (i % 2 == 0 ? 1 : 3, restaurant[i % restaurant.count], true)
        } else if i % 8 == 4 {
            picks[3] = (3, scanned[i % scanned.count], true)
        }
        for pick in picks {
            // Some days have no snack at all.
            if pick.slot == 2, i % 4 == 1 { continue }
            var status: MealEntry.Status = .eaten
            if pick.slot == 2, i % 9 == 4 { status = .skipped }
            if pick.slot == 3, i % 13 == 6 { status = .partial }
            if pick.slot == 0, i % 15 == 8 { status = .skipped }
            // Restaurant portions are what they are; the rest follow the day's scale.
            let factor = (pick.estimate && eatingOutDays.contains(i) ? 1 : s) * (status == .partial ? 0.6 : 1)
            context.insert(MealLog(day: day, slot: pick.slot, name: pick.dish.name, status: status,
                                   kcal: (pick.dish.kcal * factor / 10).rounded() * 10,
                                   proteinG: (pick.dish.protein * factor).rounded(),
                                   isEstimate: pick.estimate, isDemo: true))
        }
    }

    @MainActor
    private static func insertWater(dayIndex i: Int, day: Date, goal: Double, in context: ModelContext) {
        guard !unloggedWaterDays.contains(i), goal > 0 else { return }
        let total = (goal * waterShare[i % waterShare.count] / 50).rounded() * 50
        // Each day leans on one bottle, with a glass now and then.
        let bottle = bottles[(i * 3 + 1) % bottles.count]
        var remaining = total
        var hour = 7.5 + Double(i % 3) * 0.5
        var k = 0
        let step = 14.0 / max(total / bottle, 1)
        while remaining > 0 {
            let ml = min(remaining, k % 4 == 3 ? 250 : bottle)
            context.insert(WaterLog(date: day.addingTimeInterval(hour * 3600), ml: ml, isDemo: true))
            remaining -= ml
            hour = min(hour + step, 23)
            k += 1
        }
    }

    /// About 1.3 L spread from the morning up to now.
    @MainActor
    private static func insertTodayWater(today: Date, now: Date, in context: ModelContext) {
        let morning = today.addingTimeInterval(7 * 3600)
        let first = max(today.addingTimeInterval(600), min(morning, now.addingTimeInterval(-2 * 3600)))
        let last = max(first, now.addingTimeInterval(-300))
        let amounts: [Double] = [330, 250, 500, 250]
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
