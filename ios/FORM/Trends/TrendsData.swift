import Foundation
import SwiftData
import HealthKit
import FormCore

/// One tracker's trend inputs: daily series (one value per day, days without data left out) and
/// the few extras some rows need. Loaded once per sheet from Apple Health and FORM's own logs,
/// from 1 January last year so the year view can compare.
struct TrendsData {
    struct Metric: Identifiable {
        let id: String
        let label: String
        let symbol: String
        let kind: TrendsReport.Kind
        let daily: [DatedValue]
        /// What the right-hand average means ("Daily average", "Per workout day"...).
        let averageLabel: String
        let format: (Double) -> (value: String, unit: String?)
        /// Days whose value is an estimate (meals FORM estimated). Rows touching them say so.
        var estimatedDays: Set<Date> = []
        /// Year chart: unit for "a day" values and a short number format.
        var chartUnit: String = ""
        var chartFormat: @Sendable (Double) -> String = { Format.compact($0) }
        /// Label for the Day period when `label` describes an average ("Average sleep").
        var dayLabel: String? = nil
        /// Mean metrics only: show the lowest to highest day over the period, with the average beside it.
        var showsRange = false
    }

    /// Days at goal (water) or in range (food), counted on the metric with `metricID`.
    struct DayRule {
        let label: String
        let symbol: String
        let metricID: String
        /// nil when the rule cannot be judged yet (no calorie target): the row shows a dash and `note`.
        let test: ((Double) -> Bool)?
        let note: String
    }

    var metrics: [Metric]
    var rule: DayRule?
    /// Sleep only: one night per date for bedtime and consistency.
    var nights: [SleepNight]?
    /// "Best" for most trackers, "Highest" where more is not better (food).
    var bestWord = "Best"
    /// Where the numbers come from, shown under the rows.
    var source = ""

    /// The metric the year chart, comparison and bests follow.
    var primary: Metric? { metrics.first }
}

@MainActor
enum TrendsLoader {
    static func load(_ tracker: Tracker, model: AppModel, context: ModelContext,
                     now: Date = .now, calendar: Calendar = .current) async -> TrendsData {
        let thisYear = TrendsReport.interval(.year, now: now, calendar: calendar).start
        let start = calendar.date(byAdding: .year, value: -1, to: thisYear) ?? thisYear
        switch tracker {
        case .steps: return await steps(model: model, context: context, from: start, now: now, calendar: calendar)
        case .water: return water(model: model, context: context, from: start, calendar: calendar)
        case .food: return food(model: model, context: context, from: start, calendar: calendar)
        case .exercise: return await exercise(model: model, context: context, from: start, now: now, calendar: calendar)
        case .sleep: return sleep(model: model, context: context, from: start)
        }
    }

    // MARK: Steps (Apple Health)

    private static func steps(model: AppModel, context: ModelContext, from start: Date, now: Date,
                              calendar: Calendar) async -> TrendsData {
        let metric = model.profile?.prefersMetric ?? true
        let health = model.health
        var steps: [DatedValue] = [], metres: [DatedValue] = [], floors: [DatedValue] = []
        var kcal: [DatedValue] = [], speed: [DatedValue] = []
        if model.isDemo {
            let days = SampleActivity.days(from: start, through: now, calendar: calendar)
            steps = days.map { DatedValue(date: $0.date, value: $0.steps) }
            metres = days.map { DatedValue(date: $0.date, value: $0.distanceMeters) }
            floors = days.map { DatedValue(date: $0.date, value: $0.floors) }
            kcal = days.map { DatedValue(date: $0.date, value: $0.activeKcal) }
            speed = days.compactMap { d in d.walkingSpeed.map { DatedValue(date: d.date, value: $0) } }
        } else {
            steps = await health.dailySums(.stepCount, unit: .count(), from: start, through: now)
            metres = await health.dailySums(.distanceWalkingRunning, unit: .meter(), from: start, through: now)
            floors = await health.dailySums(.flightsClimbed, unit: .count(), from: start, through: now)
            kcal = await health.dailySums(.activeEnergyBurned, unit: .kilocalorie(), from: start, through: now)
            speed = await health.dailyAverages(.walkingSpeed, unit: .meter().unitDivided(by: .second()), from: start, through: now)
        }
        var metrics: [TrendsData.Metric] = [
            .init(id: "steps", label: "Total steps", symbol: "shoeprints.fill", kind: .sum, daily: steps,
                  averageLabel: "Daily average", format: { (Format.number($0), nil) },
                  chartUnit: "steps a day"),
            .init(id: "distance", label: "Total distance", symbol: "point.topleft.down.to.point.bottomright.curvepath.fill",
                  kind: .sum, daily: metres, averageLabel: "Daily average",
                  format: { (Format.number(metric ? $0 / 1_000 : $0 / 1_609.344, decimals: 2), metric ? "km" : "mi") }),
            .init(id: "floors", label: "Floors climbed", symbol: "figure.stairs", kind: .sum, daily: floors,
                  averageLabel: "Daily average", format: { (Format.number($0), nil) }),
            .init(id: "energy", label: "Active energy", symbol: "flame.fill", kind: .sum, daily: kcal,
                  averageLabel: "Daily average", format: { (Format.number($0), "kcal") }),
        ]
        // Walking speed needs an iPhone 8 or later carried while walking; leave the row out without it.
        if !speed.isEmpty {
            metrics.append(.init(id: "speed", label: "Walking speed", symbol: "figure.walk.motion", kind: .mean, daily: speed,
                                 averageLabel: "Average",
                                 format: { (Format.number(metric ? $0 * 3.6 : $0 * 2.236_94, decimals: 1), metric ? "km/h" : "mph") },
                                 showsRange: true))
        }
        // Water and sleep from FORM's logs join the list only when there is something logged.
        var extras: [String] = []
        if let logged = water(model: model, context: context, from: start, calendar: calendar).primary, !logged.daily.isEmpty {
            metrics.append(logged)
            extras.append("water")
        }
        if let nights = sleep(model: model, context: context, from: start).primary, !nights.daily.isEmpty {
            metrics.append(nights)
            extras.append("sleep")
        }
        let base = model.isDemo ? "Sample data." : "From Apple Health."
        let source = extras.isEmpty ? base : base + " " + (extras.count == 2 ? "Water and sleep" : extras[0].capitalized) + " from FORM."
        return TrendsData(metrics: metrics, source: source)
    }

    // MARK: Water (FORM's log)

    private static func water(model: AppModel, context: ModelContext, from start: Date, calendar: Calendar) -> TrendsData {
        let isDemo = model.isDemo
        let logs = (try? context.fetch(FetchDescriptor<WaterLog>(predicate: #Predicate { $0.date >= start && $0.isDemo == isDemo }))) ?? []
        let daily = TrendsReport.daily(logs.map { DatedValue(date: $0.date, value: $0.ml) }, kind: .sum, calendar: calendar)
        var latest = FetchDescriptor<WeightLog>(predicate: #Predicate { $0.supersededBy == nil },
                                                sortBy: [SortDescriptor(\.date, order: .reverse)])
        latest.fetchLimit = 1
        let weightKg = (try? context.fetch(latest))?.first?.kg ?? model.profile?.weightKg
        let goal = WaterGoal.goal(weightKg: weightKg, isTrainingDay: false)
        // Ounces when the Water page is set to ounces, so the sheet matches the page it opens from.
        let unit = WaterUnit(rawValue: UserDefaults.standard.string(forKey: WaterUnit.storageKey) ?? "") ?? .ml
        let total = unit == .oz
            ? TrendsData.Metric(
                id: "water", label: "Total water", symbol: "drop.fill", kind: .sum, daily: daily,
                averageLabel: "Per logged day",
                format: { ml -> (value: String, unit: String?) in (Format.number(ml / WaterUnit.mlPerOz), "oz") },
                chartUnit: "oz a day", chartFormat: { Format.compact($0 / WaterUnit.mlPerOz) })
            : TrendsData.Metric(
                id: "water", label: "Total water", symbol: "drop.fill", kind: .sum, daily: daily,
                averageLabel: "Per logged day",
                format: { ml -> (value: String, unit: String?) in ml >= 10_000 ? (Hydration.litresValue(ml), "L") : (Format.number(ml), "ml") },
                chartUnit: "ml a day")
        let rule = TrendsData.DayRule(label: "Days at goal", symbol: "flag.fill", metricID: "water",
                                      test: goal > 0 ? { (ml: Double) -> Bool in ml >= goal } : nil,
                                      note: "Against today's goal of \(unit.total(goal))")
        return TrendsData(metrics: [total], rule: rule, source: "From the drinks you log in FORM.")
    }

    // MARK: Food (FORM's meal log)

    private static func food(model: AppModel, context: ModelContext, from start: Date, calendar: Calendar) -> TrendsData {
        let isDemo = model.isDemo
        let meals = ((try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= start && $0.isDemo == isDemo }))) ?? [])
            .filter { [.eaten, .partial, .replaced].contains($0.status) }
        let kcal = TrendsReport.daily(meals.map { DatedValue(date: $0.day, value: $0.kcal) }, kind: .sum, calendar: calendar)
        let protein = TrendsReport.daily(meals.map { DatedValue(date: $0.day, value: $0.proteinG) }, kind: .sum, calendar: calendar)
        let estimated = Set(meals.filter(\.isEstimate).map { calendar.startOfDay(for: $0.day) })
        let range = model.plan?.calories
        let rule = TrendsData.DayRule(
            label: "Days in range", symbol: "target", metricID: "kcal",
            test: range.map { r -> (Double) -> Bool in { $0 >= r.lower && $0 <= r.upper } },
            note: range.map { "In range means \(Format.range($0.lower, $0.upper)) kcal" } ?? "Finish your profile to see a range")
        return TrendsData(metrics: [
            .init(id: "kcal", label: "Energy eaten", symbol: "fork.knife", kind: .sum, daily: kcal,
                  averageLabel: "Per logged day", format: { (Format.number($0), "kcal") },
                  estimatedDays: estimated, chartUnit: "kcal a day"),
            .init(id: "protein", label: "Protein", symbol: "bolt.fill", kind: .sum, daily: protein,
                  averageLabel: "Per logged day", format: { (Format.number($0), "g") }, estimatedDays: estimated),
        ], rule: rule, bestWord: "Highest", source: "From the meals you log in FORM. Estimated meals are marked.")
    }

    // MARK: Exercise (FORM's workouts, other apps' via Apple Health)

    private static func exercise(model: AppModel, context: ModelContext, from start: Date, now: Date,
                                 calendar: Calendar) async -> TrendsData {
        let isDemo = model.isDemo
        let done = WorkoutSessionRecord.Status.completed.rawValue
        let own = ((try? context.fetch(FetchDescriptor<WorkoutSessionRecord>(
            predicate: #Predicate { $0.startedAt >= start && $0.isDemo == isDemo && $0.statusRaw == done }))) ?? [])
            .map(\.exerciseEntry)
        var others: [ExerciseEntry] = [], kcal: [DatedValue] = []
        if isDemo {
            kcal = HistoryDemo.activity(from: start, through: now, calendar: calendar).activeKcal
        } else {
            others = await ExerciseHealth().workouts(since: start)
            kcal = await model.health.dailySums(.activeEnergyBurned, unit: .kilocalorie(), from: start, through: now)
        }
        let entries = own + others
        let minutes = TrendsReport.daily(entries.map { DatedValue(date: $0.start, value: $0.minutes) }, kind: .sum, calendar: calendar)
        let sessions = TrendsReport.daily(entries.map { DatedValue(date: $0.start, value: 1) }, kind: .sum, calendar: calendar)
        return TrendsData(metrics: [
            .init(id: "minutes", label: "Exercise minutes", symbol: "timer", kind: .sum, daily: minutes,
                  averageLabel: "Per workout day", format: { (Format.number($0), "min") },
                  chartUnit: "min a workout day", chartFormat: { Format.number($0) }),
            .init(id: "sessions", label: "Sessions", symbol: "figure.mixed.cardio", kind: .sum, daily: sessions,
                  averageLabel: "Per workout day", format: { (Format.number($0, decimals: $0 == $0.rounded() ? 0 : 1), nil) }),
            .init(id: "energy", label: "Active energy", symbol: "flame.fill", kind: .sum, daily: kcal,
                  averageLabel: "Daily average", format: { (Format.number($0), "kcal") }),
        ], source: "Workouts from FORM and Apple Health. Active energy from Apple Health.")
    }

    // MARK: Sleep (FORM's nights: Apple Health and logged by hand, one source per night)

    private static func sleep(model: AppModel, context: ModelContext, from start: Date) -> TrendsData {
        let isDemo = model.isDemo
        let entries = (try? context.fetch(FetchDescriptor<SleepEntry>(predicate: #Predicate { $0.night >= start && $0.isDemo == isDemo }))) ?? []
        let preferred = UserDefaults.standard.string(forKey: "recovery.preferredSleepSource") ?? ""
        let nights = SleepAnalysis.onePerNight(entries.map(\.sleepNight), preferredSourceID: preferred.isEmpty ? nil : preferred)
        let hours = nights.compactMap { n in n.asleepSeconds.map { DatedValue(date: n.night, value: $0 / 3600) } }
        return TrendsData(metrics: [
            .init(id: "sleep", label: "Average sleep", symbol: "moon.zzz.fill", kind: .mean, daily: hours,
                  averageLabel: "Per night", format: { (SleepAnalysis.durationText($0 * 3600), nil) },
                  chartUnit: "hours a night", chartFormat: { Format.number($0, decimals: 1) }, dayLabel: "Asleep"),
        ], nights: nights, source: "From your nights in FORM and Apple Health, one source a night.")
    }
}
