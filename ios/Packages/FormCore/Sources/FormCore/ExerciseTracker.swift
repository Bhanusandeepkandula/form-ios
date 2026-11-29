import Foundation

// The Exercise tracker page: workouts from FORM and Apple Health (Strava, Apple Workout, any app
// that writes there) folded into minutes per day, week or month, a streak and a few insights.

public enum ExerciseActivity: String, CaseIterable, Codable, Sendable, Identifiable {
    case walk, run, cycle, strength, hiit, yoga, swim, dance, sport, other
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .walk: "Walk"
        case .run: "Run"
        case .cycle: "Cycle"
        case .strength: "Strength"
        case .hiit: "HIIT"
        case .yoga: "Yoga"
        case .swim: "Swim"
        case .dance: "Dance"
        case .sport: "Sport"
        case .other: "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .walk: "figure.walk"
        case .run: "figure.run"
        case .cycle: "figure.outdoor.cycle"
        case .strength: "figure.strengthtraining.traditional"
        case .hiit: "figure.highintensity.intervaltraining"
        case .yoga: "figure.yoga"
        case .swim: "figure.pool.swim"
        case .dance: "figure.dance"
        case .sport: "figure.basketball"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Metabolic equivalents, rounded from the Compendium of Physical Activities (2011/2024).
    func met(_ intensity: ExerciseIntensity) -> Double {
        let (easy, moderate, hard): (Double, Double, Double) = switch self {
        case .walk: (3.0, 4.0, 5.0)
        case .run: (7.0, 9.8, 11.5)
        case .cycle: (4.0, 6.8, 10.0)
        case .strength: (3.5, 5.0, 6.0)
        case .hiit: (6.0, 8.0, 10.0)
        case .yoga: (2.5, 3.0, 4.0)
        case .swim: (5.8, 7.0, 9.8)
        case .dance: (4.5, 5.5, 7.3)
        case .sport: (5.0, 7.0, 8.0)
        case .other: (3.5, 5.0, 7.0)
        }
        switch intensity {
        case .easy: return easy
        case .moderate: return moderate
        case .hard: return hard
        }
    }
}

public enum ExerciseIntensity: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, moderate, hard
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .easy: "Easy"
        case .moderate: "Moderate"
        case .hard: "Hard"
        }
    }
}

/// One workout, wherever it came from. Planned sessions never become entries until done.
public struct ExerciseEntry: Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var activity: ExerciseActivity
    public var start: Date
    public var minutes: Double
    public var energyKcal: Double?
    public var energyIsEstimate: Bool
    /// The app that recorded it ("Strava", "Workout"); nil for FORM's own.
    public var sourceName: String?

    public init(id: String, title: String, activity: ExerciseActivity, start: Date, minutes: Double,
                energyKcal: Double? = nil, energyIsEstimate: Bool = false, sourceName: String? = nil) {
        self.id = id; self.title = title; self.activity = activity; self.start = start; self.minutes = minutes
        self.energyKcal = energyKcal; self.energyIsEstimate = energyIsEstimate; self.sourceName = sourceName
    }
}

public struct ExerciseBucket: Sendable, Hashable, Identifiable {
    public var id: Date { start }
    public var start: Date
    public var minutes: Double
    public var sessions: Int
}

public struct ExerciseInsight: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case rest, goal, trend, favourite }
    public var kind: Kind
    public var id: String { kind.rawValue }
    public var text: String
}

public enum ExerciseTracker {
    /// WHO adult guideline: at least 150 minutes of moderate activity a week.
    public static let weeklyGoalMinutes: Double = 150

    /// Gross energy for a session, MET × kg × hours. An estimate; nil without a body weight.
    public static func estimatedKcal(_ activity: ExerciseActivity, _ intensity: ExerciseIntensity,
                                     minutes: Double, weightKg: Double?) -> Double? {
        guard let weightKg, weightKg > 0, minutes > 0 else { return nil }
        return (activity.met(intensity) * weightKg * minutes / 60).rounded()
    }

    /// `count` buckets of `component` (.day, .weekOfYear or .month) ending with the one holding `now`, oldest first.
    public static func buckets(_ entries: [ExerciseEntry], by component: Calendar.Component, count: Int,
                               now: Date, calendar: Calendar) -> [ExerciseBucket] {
        guard count > 0, let current = calendar.dateInterval(of: component, for: now) else { return [] }
        return (0..<count).reversed().compactMap { back -> ExerciseBucket? in
            guard let start = calendar.date(byAdding: component, value: -back, to: current.start),
                  let interval = calendar.dateInterval(of: component, for: start) else { return nil }
            let inside = entries.filter { interval.contains($0.start) && $0.start < interval.end }
            return ExerciseBucket(start: interval.start, minutes: inside.map(\.minutes).reduce(0, +), sessions: inside.count)
        }
    }

    /// Days in a row with at least one workout; today without one yet keeps yesterday's streak.
    public static func streakDays(_ entries: [ExerciseEntry], now: Date, calendar: Calendar) -> Int {
        HistoryStats.dayStreak(Set(entries.map(\.start)), now: now, calendar: calendar).current
    }

    /// Up to three short insights, most useful first. Nothing to say means an empty list.
    public static func insights(_ entries: [ExerciseEntry], now: Date, calendar: Calendar,
                                weeklyGoal: Double = weeklyGoalMinutes) -> [ExerciseInsight] {
        let past = entries.filter { $0.start <= now }
        guard !past.isEmpty, let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        var result: [ExerciseInsight] = []

        if let last = past.map(\.start).max() {
            let off = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)).day ?? 0
            if off >= 3 { result.append(.init(kind: .rest, text: "\(off) days off. A 10 minute walk still counts.")) }
        }

        let thisWeek = past.filter { week.contains($0.start) }.map(\.minutes).reduce(0, +)
        if thisWeek >= weeklyGoal {
            result.append(.init(kind: .goal, text: "Weekly \(Int(weeklyGoal)) done. Everything else is a bonus."))
        } else if thisWeek > 0 {
            let left = Int((weeklyGoal - thisWeek).rounded(.up))
            result.append(.init(kind: .goal, text: "\(left) min to your weekly \(Int(weeklyGoal)). Very doable."))
        }

        // Same point in last week, so Tuesday isn't compared with a whole week.
        if let lastStart = calendar.date(byAdding: .weekOfYear, value: -1, to: week.start),
           let lastPoint = calendar.date(byAdding: .weekOfYear, value: -1, to: now) {
            let lastWeek = past.filter { $0.start >= lastStart && $0.start <= lastPoint }.map(\.minutes).reduce(0, +)
            let diff = Int((thisWeek - lastWeek).rounded())
            if lastWeek > 0, abs(diff) >= 15 {
                result.append(.init(kind: .trend, text: diff > 0
                    ? "\(diff) min ahead of last week at this point. Momentum suits you."
                    : "\(-diff) min behind last week so far. Plenty of week left."))
            }
        }

        if let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) {
            let recent = past.filter { $0.start >= monthAgo }
            let counts = Dictionary(grouping: recent, by: \.activity).mapValues(\.count)
            if recent.count >= 4, let top = counts.max(by: { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }),
               top.value * 2 >= recent.count {
                result.append(.init(kind: .favourite,
                                    text: "\(top.key.title) is your thing. \(top.value) of your last \(recent.count) sessions."))
            }
        }
        return Array(result.prefix(3))
    }
}
