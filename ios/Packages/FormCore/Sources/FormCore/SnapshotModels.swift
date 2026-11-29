import Foundation

// The compact, display-ready summary the app writes to the App Group for widgets, Live
// Activities and intents. No raw health records: totals, ranges, names and averages only.

public struct SnapshotMeal: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var slot: Int
    public var plannedKcal: Double?

    public init(id: UUID, name: String, slot: Int, plannedKcal: Double? = nil) {
        self.id = id; self.name = name; self.slot = slot; self.plannedKcal = plannedKcal
    }
}

public struct SnapshotWorkout: Codable, Sendable, Equatable {
    public var id: String?
    public var name: String
    public var date: Date?
    public var durationMinutes: Int?

    public init(id: String? = nil, name: String, date: Date? = nil, durationMinutes: Int? = nil) {
        self.id = id; self.name = name; self.date = date; self.durationMinutes = durationMinutes
    }
}

public struct SnapshotMilestone: Codable, Sendable, Equatable {
    public var percent: Double
    public var targetKg: Double
    public var startKg: Double?
    /// 0…1, from the 7-day average. nil until there is an average.
    public var progress: Double?

    public init(percent: Double, targetKg: Double, startKg: Double?, progress: Double?) {
        self.percent = percent; self.targetKg = targetKg; self.startKg = startKg; self.progress = progress
    }
}

public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var generatedAt: Date
    /// Start of the local day the energy and protein totals belong to.
    public var day: Date

    public var eatenKcal: Double
    public var estimatedKcal: Double
    public var plannedRemainingKcal: Double
    public var calorieTarget: ValueRange?
    public var eatenProteinG: Double
    public var proteinTarget: ValueRange?

    /// Today's planned meals still ahead, in order. The first is "next meal".
    public var upcomingMeals: [SnapshotMeal]
    public var nextWorkout: SnapshotWorkout?

    /// Latest 7-day average weight in kg, and the recent averages for a sparkline (≤ 30 points).
    public var weightAverageKg: Double?
    public var weightAverages: [DatedValue]
    public var weeklyChangeKg: Double?
    public var trendConfidence: WeightTrend.Confidence
    public var milestone: SnapshotMilestone?

    public var prefersMetric: Bool
    /// Off by default: lock-screen widgets redact numbers while the iPhone is locked.
    public var showsDetailOnLockScreen: Bool
    public var isDemo: Bool

    public init(schemaVersion: Int = WidgetSnapshot.currentSchema, generatedAt: Date, day: Date,
                eatenKcal: Double = 0, estimatedKcal: Double = 0, plannedRemainingKcal: Double = 0,
                calorieTarget: ValueRange? = nil, eatenProteinG: Double = 0, proteinTarget: ValueRange? = nil,
                upcomingMeals: [SnapshotMeal] = [], nextWorkout: SnapshotWorkout? = nil,
                weightAverageKg: Double? = nil, weightAverages: [DatedValue] = [], weeklyChangeKg: Double? = nil,
                trendConfidence: WeightTrend.Confidence = .insufficient, milestone: SnapshotMilestone? = nil,
                prefersMetric: Bool = true, showsDetailOnLockScreen: Bool = false, isDemo: Bool = false) {
        self.schemaVersion = schemaVersion; self.generatedAt = generatedAt; self.day = day
        self.eatenKcal = eatenKcal; self.estimatedKcal = estimatedKcal; self.plannedRemainingKcal = plannedRemainingKcal
        self.calorieTarget = calorieTarget; self.eatenProteinG = eatenProteinG; self.proteinTarget = proteinTarget
        self.upcomingMeals = upcomingMeals; self.nextWorkout = nextWorkout
        self.weightAverageKg = weightAverageKg; self.weightAverages = weightAverages; self.weeklyChangeKg = weeklyChangeKg
        self.trendConfidence = trendConfidence; self.milestone = milestone
        self.prefersMetric = prefersMetric; self.showsDetailOnLockScreen = showsDetailOnLockScreen; self.isDemo = isDemo
    }

    public var nextMeal: SnapshotMeal? { upcomingMeals.first }

    /// Energy and protein totals are per day. Yesterday's totals must never be shown as today's.
    public func isCurrent(at date: Date, calendar: Calendar) -> Bool {
        calendar.isDate(day, inSameDayAs: date)
    }

    /// Optimistic update after a widget or Siri skip, before the app has applied it. A skipped
    /// meal adds nothing, so only the plan side changes.
    public func applyingSkip(mealID: UUID, at now: Date) -> WidgetSnapshot {
        guard let meal = upcomingMeals.first(where: { $0.id == mealID }) else { return self }
        var copy = self
        copy.upcomingMeals.removeAll { $0.id == mealID }
        copy.plannedRemainingKcal = max(0, plannedRemainingKcal - (meal.plannedKcal ?? 0))
        copy.generatedAt = now
        return copy
    }
}

public enum SnapshotBuilder {
    /// Builds the snapshot from today's meal entries (any order, `slot` decides), the plan's ranges
    /// and the weigh-in history. Planned meals count as planned, never as eaten.
    public static func make(meals: [(entry: MealEntry, slot: Int)], calorieTarget: ValueRange?, proteinTarget: ValueRange?,
                            weights: [DatedValue], startWeightKg: Double?, milestone: Milestone?,
                            nextWorkout: SnapshotWorkout?, prefersMetric: Bool, showsDetailOnLockScreen: Bool,
                            isDemo: Bool, now: Date, calendar: Calendar) -> WidgetSnapshot {
        let ledger = DayLedger(entries: meals.map { $0.entry })
        let upcoming = meals.filter { $0.entry.status == .planned }
            .sorted { $0.slot < $1.slot }
            .prefix(4)
            .map { SnapshotMeal(id: $0.entry.id, name: $0.entry.name, slot: $0.slot, plannedKcal: $0.entry.kcal) }
        let trend = Trends.weightTrend(weights, asOf: now, calendar: calendar)
        let averages = Array(trend.movingAverage.suffix(30))
        let snapshotMilestone = milestone.map {
            SnapshotMilestone(percent: $0.percent, targetKg: $0.targetKg, startKg: startWeightKg,
                              progress: BodyMath.milestoneProgress(startKg: startWeightKg, currentKg: trend.latestAverageKg, targetKg: $0.targetKg))
        }
        return WidgetSnapshot(generatedAt: now, day: calendar.startOfDay(for: now),
                              eatenKcal: ledger.eatenKcal, estimatedKcal: ledger.estimatedKcal,
                              plannedRemainingKcal: ledger.plannedRemainingKcal, calorieTarget: calorieTarget,
                              eatenProteinG: ledger.eatenProteinG, proteinTarget: proteinTarget,
                              upcomingMeals: Array(upcoming), nextWorkout: nextWorkout,
                              weightAverageKg: trend.latestAverageKg, weightAverages: averages,
                              weeklyChangeKg: trend.weeklyChangeKg, trendConfidence: trend.confidence,
                              milestone: snapshotMilestone, prefersMetric: prefersMetric,
                              showsDetailOnLockScreen: showsDetailOnLockScreen, isDemo: isDemo)
    }

    /// Placeholder for widget galleries: clearly sample data.
    public static func sample(now: Date = .now, calendar: Calendar = .current) -> WidgetSnapshot {
        let averages = DemoSeries.weights(endingAt: now, days: 30, start: 152, weeklyChange: -0.6, calendar: calendar)
        let ma = Trends.movingAverage(averages, calendar: calendar)
        return WidgetSnapshot(generatedAt: now, day: calendar.startOfDay(for: now),
                              eatenKcal: 1420, estimatedKcal: 210, plannedRemainingKcal: 620,
                              calorieTarget: ValueRange(2200, 2400), eatenProteinG: 89, proteinTarget: ValueRange(120, 140),
                              upcomingMeals: [SnapshotMeal(id: UUID(), name: "Pesarattu and palak dal", slot: 3, plannedKcal: 620)],
                              nextWorkout: SnapshotWorkout(name: "Walk and mobility", durationMinutes: 30),
                              weightAverageKg: ma.last?.value, weightAverages: Array(ma.suffix(30)), weeklyChangeKg: -0.6,
                              trendConfidence: .moderate,
                              milestone: SnapshotMilestone(percent: 5, targetKg: 142.5, startKg: 152,
                                                           progress: BodyMath.milestoneProgress(startKg: 152, currentKg: ma.last?.value, targetKg: 142.5)),
                              prefersMetric: true, showsDetailOnLockScreen: true, isDemo: true)
    }
}

// MARK: Actions taken outside the app

/// Something a widget, Siri or a notification did while the app may not be running. Queued in
/// the App Group and applied by the app exactly once.
public struct SnapshotPendingAction: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: Codable, Sendable, Equatable {
        case skipMeal(mealID: UUID)
        case eatMealAsPlanned(mealID: UUID)
        case logWeight(kg: Double, date: Date)
        case completeReminder(ruleID: String)
    }

    public var id: UUID
    public var kind: Kind
    public var createdAt: Date
    public var origin: String

    public init(id: UUID = UUID(), kind: Kind, createdAt: Date, origin: String) {
        self.id = id; self.kind = kind; self.createdAt = createdAt; self.origin = origin
    }
}

/// Durable queue with idempotency: an action id is applied at most once, even if the app is
/// killed between saving its effect and clearing the queue.
public struct SnapshotActionQueue: Codable, Sendable, Equatable {
    public var pending: [SnapshotPendingAction]
    /// Most recent applied ids (bounded), used to ignore replays.
    public var appliedIDs: [UUID]
    public static let appliedMemory = 200

    public init(pending: [SnapshotPendingAction] = [], appliedIDs: [UUID] = []) {
        self.pending = pending; self.appliedIDs = appliedIDs
    }

    public mutating func enqueue(_ action: SnapshotPendingAction) {
        guard !appliedIDs.contains(action.id), !pending.contains(where: { $0.id == action.id }) else { return }
        pending.append(action)
    }

    /// Applies pending actions oldest first. `apply` returns true when the effect is saved;
    /// false keeps the action for the next attempt. Returns the ids applied in this pass.
    @discardableResult
    public mutating func drain(_ apply: (SnapshotPendingAction) -> Bool) -> [UUID] {
        var applied: [UUID] = []
        var remaining: [SnapshotPendingAction] = []
        for action in pending.sorted(by: { $0.createdAt < $1.createdAt }) {
            if appliedIDs.contains(action.id) || applied.contains(action.id) { continue }
            if apply(action) { applied.append(action.id) } else { remaining.append(action) }
        }
        pending = remaining
        appliedIDs = Array((appliedIDs + applied).suffix(Self.appliedMemory))
        return applied
    }
}
