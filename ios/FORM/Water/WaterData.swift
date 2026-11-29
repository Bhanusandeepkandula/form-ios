import Foundation
import SwiftData
import FormCore

/// The day's water goal: a goal the person set, or 35 ml per kg (Hydration), plus 500 ml when
/// there is a workout today. Shared by the water screen, the Today card and the widget snapshot.
enum WaterGoal {
    /// UserDefaults key for a goal set by hand, in ml. 0 means automatic.
    static let overrideKey = "form.water.goalMl"
    /// Choices offered when setting the goal by hand.
    static let manualChoices: [Int] = Array(stride(from: 1_500, through: 5_000, by: 100))

    static func storedOverride(_ defaults: UserDefaults = .standard) -> Double {
        defaults.double(forKey: overrideKey)
    }

    static func goal(weightKg: Double?, isTrainingDay: Bool, overrideMl: Double? = nil) -> Double {
        let manual = overrideMl ?? storedOverride()
        if manual > 0 { return manual + (isTrainingDay ? Hydration.trainingBonusMl : 0) }
        return Hydration.dailyGoal(weightKg: weightKg, isTrainingDay: isTrainingDay)
    }

    /// A workout started today (not abandoned), or one planned for today.
    static func isTrainingDay(sessionStatuses: [String], nextWorkoutDate: Date?, now: Date, calendar: Calendar) -> Bool {
        let abandoned = WorkoutSessionRecord.Status.abandoned.rawValue
        if sessionStatuses.contains(where: { $0 != abandoned }) { return true }
        return nextWorkoutDate.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    }
}

/// Writes and deletes drinks. Views call these; PlatformHost notices the change and refreshes
/// the widget snapshot.
@MainActor
enum WaterActions {
    @discardableResult
    static func add(_ ml: Double, context: ModelContext, isDemo: Bool, at date: Date = .now) -> WaterLog {
        let amount = min(max(ml, Hydration.entryRangeMl.lowerBound), Hydration.entryRangeMl.upperBound)
        let log = WaterLog(date: date, ml: amount, isDemo: isDemo)
        context.insert(log)
        try? context.save()
        return log
    }

    static func delete(_ log: WaterLog, context: ModelContext) {
        context.delete(log)
        try? context.save()
    }
}

/// Everything the water views show, computed once per render from query results.
struct WaterDay {
    let entries: [DatedValue]
    let today: [WaterLog]
    let consumed: Double
    let goal: Double
    let baseGoal: Double
    let isTrainingDay: Bool

    @MainActor
    init(logs: [WaterLog], isDemo: Bool, weightKg: Double?, sessions: [WorkoutSessionRecord], overrideMl: Double,
         now: Date = .now, calendar: Calendar = .current) {
        let mine = logs.filter { $0.isDemo == isDemo }
        entries = mine.map { DatedValue(date: $0.date, value: $0.ml) }
        today = mine.filter { calendar.isDate($0.date, inSameDayAs: now) }.sorted { $0.date > $1.date }
        consumed = today.reduce(0) { $0 + $1.ml }
        let todaysSessions = sessions.filter { $0.isDemo == isDemo && calendar.isDate($0.startedAt, inSameDayAs: now) }
        isTrainingDay = WaterGoal.isTrainingDay(sessionStatuses: todaysSessions.map(\.statusRaw),
                                                nextWorkoutDate: PlatformRouter.shared.nextWorkout?.date,
                                                now: now, calendar: calendar)
        goal = WaterGoal.goal(weightKg: weightKg, isTrainingDay: isTrainingDay, overrideMl: overrideMl)
        baseGoal = WaterGoal.goal(weightKg: weightKg, isTrainingDay: false, overrideMl: overrideMl)
    }

    var fraction: Double { Hydration.fraction(consumed: consumed, goal: goal) }
    var percent: Int { Hydration.percent(consumed: consumed, goal: goal) }
}

extension WaterLog {
    /// A symbol that reads as the drink's size.
    var symbol: String { WaterSymbol.forMl(ml) }
}

enum WaterSymbol {
    static func forMl(_ ml: Double) -> String {
        switch ml {
        case ..<200: "cup.and.saucer.fill"
        case ..<450: "drop.fill"
        default: "waterbottle.fill"
        }
    }
}
