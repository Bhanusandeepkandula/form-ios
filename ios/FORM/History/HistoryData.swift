import SwiftUI
import FormCore

/// A metric the history screen can chart.
enum HistoryMetric: String, CaseIterable, Identifiable, Sendable {
    case energy, protein, water, steps, weight, workouts, sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .energy: "Energy"
        case .protein: "Protein"
        case .water: "Water"
        case .steps: "Steps"
        case .weight: "Weight"
        case .workouts: "Workouts"
        case .sleep: "Sleep"
        }
    }

    var symbol: String {
        switch self {
        case .energy: "flame.fill"
        case .protein: "bolt.fill"
        case .water: "drop.fill"
        case .steps: "figure.walk"
        case .weight: "scalemass.fill"
        case .workouts: "dumbbell.fill"
        case .sleep: "moon.zzz.fill"
        }
    }

    var unit: String {
        switch self {
        case .energy: "kcal"
        case .protein: "g"
        case .water: "L"
        case .steps: "steps"
        case .weight: "kg"
        case .workouts: "sessions"
        case .sleep: "h"
        }
    }

    /// Weight is a line; everything else is capsule bars.
    var isLine: Bool { self == .weight }
    var higherIsBetter: Bool { self != .weight }
    /// Workouts read as a count for the range, not a daily average.
    var usesTotal: Bool { self == .workouts }

    /// Display string for a stored value (water is stored in ml, shown in litres).
    func format(_ value: Double) -> String {
        switch self {
        case .water: Format.number(value / 1000, decimals: 1)
        case .weight, .sleep: Format.number(value, decimals: 1)
        case .steps, .energy, .protein, .workouts: Format.number(value)
        }
    }

    func compact(_ value: Double) -> String {
        switch self {
        case .water: Format.number(value / 1000, decimals: 1)
        case .weight, .sleep: Format.number(value, decimals: 1)
        default: Format.compact(value)
        }
    }
}

/// Every log, collapsed to one value per local day per metric. Built from SwiftData rows on the
/// main actor; missing days are absent, never zero.
struct HistoryData {
    let calendar: Calendar
    private(set) var kcal: [Date: Double] = [:]
    private(set) var protein: [Date: Double] = [:]
    private(set) var water: [Date: Double] = [:]
    private(set) var steps: [Date: Double] = [:]
    private(set) var weight: [Date: Double] = [:]
    private(set) var workouts: [Date: Double] = [:]
    private(set) var sleepHours: [Date: Double] = [:]

    @MainActor
    init(meals: [MealLog], water: [WaterLog], weights: [WeightLog], sessions: [WorkoutSessionRecord],
         sleep: [SleepEntry], steps: [DatedValue], preferredSleepSource: String? = nil, calendar: Calendar = .current) {
        self.calendar = calendar

        // Same rule as Today's DayLedger: only eaten, partial and replaced meals count.
        let mealsByDay = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.day) }
        for (day, rows) in mealsByDay {
            let consumed = rows.filter { [.eaten, .partial, .replaced].contains($0.status) }
            guard !consumed.isEmpty else { continue }
            let ledger = DayLedger(entries: consumed.map(\.entry))
            kcal[day] = ledger.eatenKcal
            protein[day] = ledger.eatenProteinG
        }

        for entry in water { self.water[calendar.startOfDay(for: entry.date), default: 0] += entry.ml }

        for point in HistoryStats.dailySums(steps, calendar: calendar) { self.steps[point.date] = point.value }

        let current = weights.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) }
        for point in HistoryStats.dailyMeans(current, calendar: calendar) { weight[point.date] = point.value }

        for session in sessions where session.status == .completed {
            workouts[calendar.startOfDay(for: session.startedAt), default: 0] += 1
        }

        for night in SleepAnalysis.onePerNight(sleep.map(\.sleepNight), preferredSourceID: preferredSleepSource) {
            guard let seconds = night.asleepSeconds ?? night.inBedSeconds, seconds > 0 else { continue }
            sleepHours[calendar.startOfDay(for: night.night)] = seconds / 3600
        }
    }

    func values(_ metric: HistoryMetric) -> [Date: Double] {
        switch metric {
        case .energy: kcal
        case .protein: protein
        case .water: water
        case .steps: steps
        case .weight: weight
        case .workouts: workouts
        case .sleep: sleepHours
        }
    }

    func daily(_ metric: HistoryMetric) -> [DatedValue] {
        values(metric).map { DatedValue(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }

    func series(_ metric: HistoryMetric, range: HistoryRange, now: Date = .now) -> HistorySeries {
        HistoryStats.series(daily(metric), range: range, now: now, higherIsBetter: metric.higherIsBetter,
                            bucketTotals: metric.usesTotal, calendar: calendar)
    }

    func record(for day: Date) -> HistoryDayRecord {
        let d = calendar.startOfDay(for: day)
        return HistoryDayRecord(date: d, kcal: kcal[d], proteinG: protein[d], steps: steps[d], waterMl: water[d],
                                workouts: Int(workouts[d] ?? 0))
    }

    /// First day with any log, for the "All" range and calendar paging.
    var earliest: Date? {
        [kcal, protein, water, steps, weight, workouts, sleepHours].compactMap { $0.keys.min() }.min()
    }
}

/// Goals for history, read from the plan. A missing plan leaves energy and protein uncounted.
struct HistoryTargets {
    var goals: HistoryGoals
    var sleepHours = HistoryGoals.defaultSleepHours

    /// - Parameter waterGoalMl: the base (non-training) goal from `WaterGoal`, so History and the
    ///   water screen agree.
    init(plan: EnergyPlan?, waterGoalMl: Double) {
        goals = HistoryGoals(energy: plan?.calories, proteinMinG: plan?.protein?.lower, steps: StepGoal.current, waterMl: waterGoalMl)
    }

    /// The water goal the water screen uses on a rest day: a goal set by hand, or by body weight.
    @MainActor
    static func waterGoal(weights: [WeightLog], profileWeightKg: Double?, overrideMl: Double) -> Double {
        let latest = weights.last { $0.supersededBy == nil }?.kg ?? profileWeightKg
        return WaterGoal.goal(weightKg: latest, isTrainingDay: false, overrideMl: overrideMl)
    }

    /// Lines drawn on the chart, in stored units.
    func lines(for metric: HistoryMetric) -> [Double] {
        switch metric {
        case .energy: goals.energy.map { [$0.lower, $0.upper] } ?? []
        case .protein: goals.proteinMinG.map { [$0] } ?? []
        case .water: goals.waterMl.map { [$0] } ?? []
        case .steps: goals.steps.map { [$0] } ?? []
        case .sleep: [sleepHours]
        case .weight, .workouts: []
        }
    }

    /// Whether a day's value meets the metric's goal. nil when the metric has no daily goal.
    func isMet(_ metric: HistoryMetric) -> ((Double) -> Bool)? {
        let hours = sleepHours
        switch metric {
        case .energy:
            guard let range = goals.energy else { return nil }
            return { range.contains($0) }
        case .protein:
            guard let minimum = goals.proteinMinG else { return nil }
            return { $0 >= minimum }
        case .water:
            guard let target = goals.waterMl else { return nil }
            return { $0 >= target }
        case .steps:
            guard let target = goals.steps else { return nil }
            return { $0 >= target }
        case .sleep:
            return { $0 >= hours }
        case .weight, .workouts:
            return nil
        }
    }

    /// Short target text for evidence lines ("2,200–2,400 kcal").
    func targetText(for metric: HistoryMetric) -> String? {
        switch metric {
        case .energy: goals.energy.map { "\(Format.range($0.lower, $0.upper)) kcal" }
        case .protein: goals.proteinMinG.map { "\(Format.number($0)) g or more" }
        case .water: goals.waterMl.map { "\(metric.format($0)) L" }
        case .steps: goals.steps.map { "\(Format.number($0)) steps" }
        case .sleep: "\(Format.number(sleepHours)) h"
        case .weight, .workouts: nil
        }
    }
}

/// A tapped calendar day, for `.sheet(item:)`.
struct HistoryDaySelection: Identifiable, Hashable {
    let date: Date
    var id: Date { date }
}
