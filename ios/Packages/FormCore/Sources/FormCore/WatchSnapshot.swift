import Foundation

// What the iPhone sends to the FORM watch app, and what the watch sends back. Shared by both
// sides through FormCore. Totals and names only, never raw health records. Encoded as JSON
// `Data` so it travels inside a WatchConnectivity dictionary as one plist-safe value.

public struct WatchSnapshot: Codable, Sendable, Equatable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    /// Start of the local day the totals belong to.
    public var day: Date
    public var updatedAt: Date

    public var eatenKcal: Double
    /// Upper end of the plan's energy range. nil until there is a plan.
    public var kcalTarget: Double?
    public var eatenProteinG: Double
    /// Lower end of the plan's protein range, the amount to reach.
    public var proteinTargetG: Double?

    /// nil when steps aren't available (no Health access yet).
    public var steps: Double?
    public var stepGoal: Double

    public var waterMl: Double
    public var waterGoalMl: Double

    /// Today's planned meals still ahead, in order. The first is "next meal".
    public var upcomingMeals: [SnapshotMeal]
    /// Today's session. nil is a rest day.
    public var workout: SnapshotWorkout?

    public var isDemo: Bool
    /// The iPhone's theme (`ThemeID` raw value), so the watch palette follows it. Optional, so
    /// snapshots from older builds still decode.
    public var theme: String?

    public init(schemaVersion: Int = WatchSnapshot.currentSchema, day: Date, updatedAt: Date,
                eatenKcal: Double = 0, kcalTarget: Double? = nil, eatenProteinG: Double = 0, proteinTargetG: Double? = nil,
                steps: Double? = nil, stepGoal: Double = DailyInsights.defaultStepGoal,
                waterMl: Double = 0, waterGoalMl: Double = Hydration.defaultGoalMl,
                upcomingMeals: [SnapshotMeal] = [], workout: SnapshotWorkout? = nil, isDemo: Bool = false,
                theme: String? = nil) {
        self.schemaVersion = schemaVersion; self.day = day; self.updatedAt = updatedAt
        self.eatenKcal = eatenKcal; self.kcalTarget = kcalTarget
        self.eatenProteinG = eatenProteinG; self.proteinTargetG = proteinTargetG
        self.steps = steps; self.stepGoal = stepGoal
        self.waterMl = waterMl; self.waterGoalMl = waterGoalMl
        self.upcomingMeals = upcomingMeals; self.workout = workout; self.isDemo = isDemo
        self.theme = theme
    }

    public var nextMeal: SnapshotMeal? { upcomingMeals.first }
    public var isRestDay: Bool { workout == nil }

    public func isCurrent(at date: Date, calendar: Calendar) -> Bool { calendar.isDate(day, inSameDayAs: date) }

    // MARK: Ring fractions, 0…1

    public var energyFraction: Double { Self.fraction(eatenKcal, of: kcalTarget) }
    public var proteinFraction: Double { Self.fraction(eatenProteinG, of: proteinTargetG) }
    public var stepsFraction: Double { Self.fraction(steps ?? 0, of: stepGoal) }
    public var waterFraction: Double { Hydration.fraction(consumed: waterMl, goal: waterGoalMl) }
    public var waterPercent: Int { Hydration.percent(consumed: waterMl, goal: waterGoalMl) }
    public var kcalLeft: Double? { kcalTarget.map { max($0 - eatenKcal, 0) } }

    static func fraction(_ value: Double, of target: Double?) -> Double {
        guard let target, target > 0 else { return 0 }
        return min(max(value / target, 0), 1)
    }

    // MARK: Optimistic updates (the watch shows them before the iPhone confirms)

    /// A snapshot from an earlier day becomes an empty today first, so yesterday's totals never
    /// show as today's.
    public func rolledOver(to now: Date, calendar: Calendar) -> WatchSnapshot {
        guard !isCurrent(at: now, calendar: calendar) else { return self }
        return WatchSnapshot(day: calendar.startOfDay(for: now), updatedAt: now, kcalTarget: kcalTarget,
                             proteinTargetG: proteinTargetG, stepGoal: stepGoal, waterGoalMl: waterGoalMl, isDemo: isDemo,
                             theme: theme)
    }

    public func addingWater(_ ml: Double, at now: Date, calendar: Calendar) -> WatchSnapshot {
        var next = rolledOver(to: now, calendar: calendar)
        next.waterMl += Hydration.clampEntry(ml)
        next.updatedAt = now
        return next
    }

    /// The meal leaves "upcoming" and its planned energy counts as eaten.
    public func markingEaten(mealID: UUID, at now: Date) -> WatchSnapshot {
        guard let meal = upcomingMeals.first(where: { $0.id == mealID }) else { return self }
        var next = self
        next.upcomingMeals.removeAll { $0.id == mealID }
        next.eatenKcal += max(meal.plannedKcal ?? 0, 0)
        next.updatedAt = now
        return next
    }

    /// Whether `other` should replace this one on the watch. Newer wins; a new day always wins.
    public func isSuperseded(by other: WatchSnapshot) -> Bool {
        other.day > day || (other.day == day && other.updatedAt >= updatedAt)
    }

    /// Equal apart from `updatedAt`, so the iPhone doesn't resend a snapshot that only aged.
    public func hasSameContent(as other: WatchSnapshot) -> Bool {
        var copy = other
        copy.updatedAt = updatedAt
        return copy == self
    }

    // MARK: Building on the iPhone

    /// Builds the watch snapshot from what the app already writes for widgets: the widget
    /// snapshot (energy, protein, meals, workout) and the water snapshot (which already counts
    /// queued drinks). Meals queued as eaten but not yet applied count as eaten here too.
    public static func make(widget: WidgetSnapshot?, water: WaterSnapshot?, steps: Double?,
                            stepGoal: Double = DailyInsights.defaultStepGoal,
                            pendingEatenMealIDs: [UUID] = [], theme: String? = nil, now: Date, calendar: Calendar) -> WatchSnapshot {
        let today = calendar.startOfDay(for: now)
        var snapshot = WatchSnapshot(day: today, updatedAt: now, steps: steps.map { max($0, 0) }, stepGoal: stepGoal, theme: theme)
        if let widget {
            snapshot.kcalTarget = widget.calorieTarget?.upper
            snapshot.proteinTargetG = widget.proteinTarget?.lower
            snapshot.isDemo = widget.isDemo
            if widget.isCurrent(at: now, calendar: calendar) {
                snapshot.eatenKcal = widget.eatenKcal
                snapshot.eatenProteinG = widget.eatenProteinG
                snapshot.upcomingMeals = widget.upcomingMeals
            }
            if let workout = widget.nextWorkout, workout.date.map({ calendar.isDate($0, inSameDayAs: now) }) ?? false {
                snapshot.workout = workout
            }
        }
        if let water {
            snapshot.waterGoalMl = water.goalMl
            snapshot.waterMl = water.isCurrent(at: now, calendar: calendar) ? water.consumedMl : 0
            snapshot.isDemo = snapshot.isDemo || water.isDemo
        }
        for id in pendingEatenMealIDs {
            snapshot = snapshot.markingEaten(mealID: id, at: now)
        }
        snapshot.updatedAt = now
        return snapshot
    }

    public static func sample(now: Date = .now, calendar: Calendar = .current) -> WatchSnapshot {
        WatchSnapshot(day: calendar.startOfDay(for: now), updatedAt: now,
                      eatenKcal: 1420, kcalTarget: 2400, eatenProteinG: 89, proteinTargetG: 120,
                      steps: 4820, stepGoal: DailyInsights.defaultStepGoal, waterMl: 1250, waterGoalMl: 2500,
                      upcomingMeals: [SnapshotMeal(id: UUID(), name: "Pesarattu and palak dal", slot: 3, plannedKcal: 620)],
                      workout: SnapshotWorkout(name: "Upper body", date: now, durationMinutes: 45), isDemo: true)
    }
}

// MARK: Watch to iPhone

public struct WatchAction: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: Codable, Sendable, Equatable {
        case addWater(ml: Double)
        case markMealEaten(mealID: UUID, slot: Int)
    }

    /// Doubles as the idempotency key on the iPhone, so a message that arrives twice (a direct
    /// message plus its queued fallback) is applied once.
    public var id: UUID
    public var kind: Kind
    public var createdAt: Date

    public init(id: UUID = UUID(), kind: Kind, createdAt: Date) {
        self.id = id; self.kind = kind; self.createdAt = createdAt
    }
}

/// Dictionary keys and JSON coding for WatchConnectivity payloads.
public enum WatchPayload {
    public static let snapshotKey = "formSnapshot"
    public static let actionKey = "formAction"

    public static func encode(_ snapshot: WatchSnapshot) throws -> Data { try encoder.encode(snapshot) }
    public static func encode(_ action: WatchAction) throws -> Data { try encoder.encode(action) }

    /// nil for unreadable data or a schema newer than this build understands.
    public static func snapshot(from data: Data) -> WatchSnapshot? {
        guard let snapshot = try? decoder.decode(WatchSnapshot.self, from: data),
              snapshot.schemaVersion <= WatchSnapshot.currentSchema else { return nil }
        return snapshot
    }

    public static func action(from data: Data) -> WatchAction? { try? decoder.decode(WatchAction.self, from: data) }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }
}

/// Amounts the watch's Digital Crown picker steps through.
public enum WatchWaterPicker {
    public static let amounts: [Double] = [100, 150, 200, 250, 330, 400, 500, 750]
    public static let defaultIndex = 3

    /// Crown value (any Double) to an index into `amounts`.
    public static func index(for crown: Double) -> Int {
        min(max(Int(crown.rounded()), 0), amounts.count - 1)
    }

    public static func amount(for crown: Double) -> Double { amounts[index(for: crown)] }
}

extension Hydration {
    /// Same bounds the widget and Siri apply to one drink.
    public static func clampEntry(_ ml: Double) -> Double {
        min(max(ml, entryRangeMl.lowerBound), entryRangeMl.upperBound)
    }
}
