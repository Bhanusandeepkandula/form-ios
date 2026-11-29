import Foundation

// Data-driven decisions for the Training landing. Pure rules over completed workouts, this
// week's plan and readiness. Each insight says what to do (headline) and the number behind it
// (evidence). Not enough data means no insight, or an honest "log more" card. Never invented.

/// One finished workout, reduced to what the insight rules need.
public struct CompletedWorkout: Sendable, Hashable {
    public var date: Date
    /// Σ reps × kg over done sets with load. nil when nothing load-tracked was logged.
    public var loadVolumeKg: Double?
    public var activeMinutes: Int
    /// Primary muscles of the strength exercises with at least one done set.
    public var muscles: Set<MuscleGroup>
    public var isStrength: Bool

    public init(date: Date, loadVolumeKg: Double?, activeMinutes: Int, muscles: Set<MuscleGroup>, isStrength: Bool) {
        self.date = date; self.loadVolumeKg = loadVolumeKg; self.activeMinutes = activeMinutes
        self.muscles = muscles; self.isStrength = isStrength
    }
}

/// Totals for one Monday-first week.
public struct TrainingWeekTotal: Sendable, Hashable, Identifiable {
    public var id: Date { weekStart }
    public var weekStart: Date
    public var sessions: Int
    public var loadVolumeKg: Double
    public var activeMinutes: Int

    public init(weekStart: Date, sessions: Int, loadVolumeKg: Double, activeMinutes: Int) {
        self.weekStart = weekStart; self.sessions = sessions; self.loadVolumeKg = loadVolumeKg; self.activeMinutes = activeMinutes
    }
}

public struct TrainingInsight: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable { case good, watch, info }

    public enum Rule: String, Sendable, Hashable {
        case readinessLow, behindPlan, weekDone, onTrack, volumeUp, volumeDown, volumeSteady
        case readyToProgress, muscleGap, needMoreData
    }

    /// What the card's button does. The app maps it to a screen.
    public enum Action: Sendable, Hashable {
        case lighterSession
        case reviewMissed(sessionID: String)
        case openHistory
        case openExercise(id: String)
        case openLibrary(MuscleGroup)
    }

    public var rule: Rule
    public var kind: Kind
    /// SF Symbol name.
    public var symbol: String
    /// What to do. Six words or fewer.
    public var headline: String
    /// The number behind it.
    public var evidence: String
    /// Oldest first, for a sparkline. Empty when there's no series.
    public var series: [Double]
    public var action: Action?
    /// Higher shows first.
    public var priority: Int

    public var id: Rule { rule }

    public init(rule: Rule, kind: Kind, symbol: String, headline: String, evidence: String, series: [Double] = [],
                action: Action? = nil, priority: Int) {
        self.rule = rule; self.kind = kind; self.symbol = symbol; self.headline = headline; self.evidence = evidence
        self.series = series; self.action = action; self.priority = priority
    }
}

public struct TrainingInsightInput: Sendable {
    public var workouts: [CompletedWorkout]
    public var week: WeekPlan
    public var today: TrainingWeekday
    /// Planned session ids finished this week.
    public var completedPlannedIDs: Set<String>
    public var readiness: ReadinessAssessment?
    /// Earlier performances per exercise id, any order.
    public var performances: [String: [ExercisePerformance]]
    public var clearance: ClearanceStatus
    public var now: Date

    public init(workouts: [CompletedWorkout], week: WeekPlan, today: TrainingWeekday, completedPlannedIDs: Set<String>,
                readiness: ReadinessAssessment?, performances: [String: [ExercisePerformance]], clearance: ClearanceStatus,
                now: Date) {
        self.workouts = workouts; self.week = week; self.today = today; self.completedPlannedIDs = completedPlannedIDs
        self.readiness = readiness; self.performances = performances; self.clearance = clearance; self.now = now
    }
}

public enum TrainingInsights {
    /// Week-over-week change needed before volume is called up or down.
    public static let volumeUpThreshold = 0.10
    public static let volumeDownThreshold = -0.15
    /// Days without training a muscle group before it is flagged.
    public static let muscleGapDays = 7
    /// Workouts needed before trends are shown.
    public static let minimumWorkouts = 2
    /// Performances older than this don't drive a "ready to progress" card.
    public static let progressFreshDays = 21
    static let seriesWeeks = 6

    /// Every insight that applies, highest priority first. Show the first three.
    public static func make(_ input: TrainingInsightInput, calendar: Calendar) -> [TrainingInsight] {
        var result: [TrainingInsight] = []
        let weeks = weeklyTotals(input.workouts, weeks: seriesWeeks, asOf: input.now, calendar: calendar)
        if let r = readinessInsight(input) { result.append(r) }
        if let p = planInsight(input, weeks: weeks) { result.append(p) }
        if let v = volumeInsight(input, weeks: weeks, calendar: calendar) { result.append(v) }
        if let g = progressInsight(input, calendar: calendar) { result.append(g) }
        if let m = muscleGapInsight(input, calendar: calendar) { result.append(m) }
        let trendRules: Set<TrainingInsight.Rule> = [.volumeUp, .volumeDown, .volumeSteady, .readyToProgress, .muscleGap]
        if input.workouts.count < minimumWorkouts, !result.contains(where: { trendRules.contains($0.rule) }) {
            let n = input.workouts.count
            result.append(TrainingInsight(rule: .needMoreData, kind: .info, symbol: "chart.bar.xaxis",
                                          headline: "Log \(minimumWorkouts) workouts to see trends",
                                          evidence: "\(n) of \(minimumWorkouts) logged", priority: 5))
        }
        return result.sorted { $0.priority > $1.priority }
    }

    // MARK: Rules

    /// Low readiness on a training day: go lighter (or walk). Training changes, food never does.
    static func readinessInsight(_ input: TrainingInsightInput) -> TrainingInsight? {
        guard let readiness = input.readiness, readiness.level == .low,
              let session = input.week.session(on: input.today), session.isTrainingDay,
              session.focus != .recovery, !input.completedPlannedIDs.contains(session.id) else { return nil }
        let reason = readiness.reasons.first { $0.effect == .strongNegative } ?? readiness.reasons.first { $0.effect == .negative }
        let walk = readiness.proposal == .restOrWalk
        return TrainingInsight(rule: .readinessLow, kind: .watch, symbol: "battery.25percent",
                               headline: walk ? "Swap today for an easy walk" : "Go lighter today",
                               evidence: reason?.text ?? "Readiness low", action: .lighterSession, priority: 100)
    }

    /// Sessions done against the plan so far. Missed sessions that are still unresolved come first.
    static func planInsight(_ input: TrainingInsightInput, weeks: [TrainingWeekTotal]) -> TrainingInsight? {
        let training = input.week.sessions.filter(\.isTrainingDay)
        guard !training.isEmpty else { return nil }
        let done = training.filter { input.completedPlannedIDs.contains($0.id) }.count
        let unresolved = training.filter { $0.weekday < input.today && !input.completedPlannedIDs.contains($0.id) }
        let series = weeks.map { Double($0.sessions) }
        let evidence = "\(done) of \(training.count) sessions done"
        if let first = unresolved.first {
            let n = unresolved.count
            return TrainingInsight(rule: .behindPlan, kind: .watch, symbol: "calendar.badge.exclamationmark",
                                   headline: n == 1 ? "Move or drop 1 missed session" : "Move or drop \(n) missed sessions",
                                   evidence: evidence, series: series, action: .reviewMissed(sessionID: first.id), priority: 80)
        }
        if done >= training.count {
            return TrainingInsight(rule: .weekDone, kind: .good, symbol: "checkmark.seal.fill", headline: "Week done, rest up",
                                   evidence: evidence, series: series, priority: 40)
        }
        guard done > 0 else { return nil }
        return TrainingInsight(rule: .onTrack, kind: .good, symbol: "calendar.badge.checkmark", headline: "On track this week",
                               evidence: evidence, series: series, priority: 30)
    }

    /// Last 7 days against the 7 before. Needs load volume in both windows.
    static func volumeInsight(_ input: TrainingInsightInput, weeks: [TrainingWeekTotal], calendar: Calendar) -> TrainingInsight? {
        guard input.workouts.count >= minimumWorkouts else { return nil }
        let recentStart = input.now.addingTimeInterval(-7 * 86_400)
        let priorStart = input.now.addingTimeInterval(-14 * 86_400)
        func volume(_ from: Date, _ to: Date) -> Double {
            input.workouts.filter { $0.date >= from && $0.date < to }.compactMap(\.loadVolumeKg).reduce(0, +)
        }
        let recent = volume(recentStart, input.now.addingTimeInterval(1))
        let prior = volume(priorStart, recentStart)
        guard recent > 0, prior > 0 else { return nil }
        let change = (recent - prior) / prior
        let percent = Int((abs(change) * 100).rounded())
        let evidence = "\(kg(recent)) vs \(kg(prior)) the week before"
        let series = weeks.map(\.loadVolumeKg)
        if change >= volumeUpThreshold {
            return TrainingInsight(rule: .volumeUp, kind: .good, symbol: "chart.line.uptrend.xyaxis",
                                   headline: "Volume up \(percent)%, hold this pace", evidence: evidence, series: series,
                                   action: .openHistory, priority: 50)
        }
        if change <= volumeDownThreshold {
            return TrainingInsight(rule: .volumeDown, kind: .info, symbol: "chart.line.downtrend.xyaxis",
                                   headline: "Volume down \(percent)% this week", evidence: evidence, series: series,
                                   action: .openHistory, priority: 55)
        }
        return TrainingInsight(rule: .volumeSteady, kind: .info, symbol: "chart.line.flattrend.xyaxis",
                               headline: "Volume steady week to week", evidence: evidence, series: series,
                               action: .openHistory, priority: 10)
    }

    /// A load-tracked lift whose last two sessions hit every rep at a comfortable effort.
    static func progressInsight(_ input: TrainingInsightInput, calendar: Calendar) -> TrainingInsight? {
        guard input.readiness?.level != .low else { return nil }
        let fresh = input.now.addingTimeInterval(-Double(progressFreshDays) * 86_400)
        var candidates: [(date: Date, id: String, insight: TrainingInsight)] = []
        for (id, history) in input.performances {
            guard let exercise = ExerciseLibrary.exercise(id), exercise.kind == .strength, exercise.isLoadTracked,
                  let latest = history.max(by: { $0.date < $1.date }), latest.date >= fresh else { continue }
            let decision = TrainingProgression.decide(exercise: exercise, history: history, readiness: input.readiness?.level,
                                                      clearance: input.clearance)
            guard case .increaseLoad(_, let to) = decision.action else { continue }
            let loads = history.sorted { $0.date < $1.date }.suffix(seriesWeeks).compactMap(\.workingLoadKg)
            candidates.append((latest.date, id, TrainingInsight(
                rule: .readyToProgress, kind: .good, symbol: "arrow.up.forward.circle.fill",
                headline: "\(exercise.name) up to \(kg(to))", evidence: "Every rep hit twice, effort 8 or less",
                series: loads + [to], action: .openExercise(id: id), priority: 70)))
        }
        // Most recently trained first; ties broken by id so the card is stable.
        return candidates.min { $0.date != $1.date ? $0.date > $1.date : $0.id < $1.id }?.insight
    }

    /// The muscle group trained longest ago, once it's been 7 days or more.
    static func muscleGapInsight(_ input: TrainingInsightInput, calendar: Calendar) -> TrainingInsight? {
        let strength = input.workouts.filter(\.isStrength)
        guard strength.count >= minimumWorkouts else { return nil }
        let ignored: Set<MuscleGroup> = [.heart, .fullBody]
        var last: [MuscleGroup: Date] = [:]
        for w in strength {
            for m in w.muscles where !ignored.contains(m) {
                if let d = last[m] { last[m] = max(d, w.date) } else { last[m] = w.date }
            }
        }
        let today = calendar.startOfDay(for: input.now)
        let gaps = last.compactMap { muscle, date -> (MuscleGroup, Int)? in
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
            return days >= muscleGapDays ? (muscle, days) : nil
        }
        // Longest gap first; ties broken by name so the card is stable.
        guard let (muscle, days) = gaps.max(by: { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.rawValue > $1.0.rawValue }) else { return nil }
        return TrainingInsight(rule: .muscleGap, kind: .watch, symbol: "figure.strengthtraining.functional",
                               headline: "Train \(muscle.title.lowercased()) next",
                               evidence: "Last trained \(days) days ago", action: .openLibrary(muscle), priority: 65)
    }

    // MARK: Series

    /// Totals per Monday-first week, oldest first, ending with the week that holds `now`.
    /// Weeks without workouts are zero, so the series has exactly `weeks` entries.
    public static func weeklyTotals(_ workouts: [CompletedWorkout], weeks: Int, asOf now: Date, calendar: Calendar) -> [TrainingWeekTotal] {
        guard weeks > 0 else { return [] }
        let thisMonday = monday(of: now, calendar: calendar)
        let starts = (0..<weeks).reversed().compactMap { calendar.date(byAdding: .day, value: -7 * $0, to: thisMonday) }
        let grouped = Dictionary(grouping: workouts) { monday(of: $0.date, calendar: calendar) }
        return starts.map { start in
            let items = grouped[start] ?? []
            return TrainingWeekTotal(weekStart: start, sessions: items.count,
                                     loadVolumeKg: items.compactMap(\.loadVolumeKg).reduce(0, +),
                                     activeMinutes: items.map(\.activeMinutes).reduce(0, +))
        }
    }

    public static func monday(of date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = TrainingWeekday(date: day, calendar: calendar).rawValue - 1
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    // MARK: Formatting

    /// "32.5 kg", "1,240 kg".
    static func kg(_ value: Double) -> String {
        let whole = value.truncatingRemainder(dividingBy: 1) == 0
        let number = value.formatted(.number.precision(.fractionLength(whole ? 0 : 1)).grouping(.automatic)
            .locale(Locale(identifier: "en_US")))
        return "\(number) kg"
    }
}
