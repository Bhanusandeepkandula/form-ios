import Foundation

// Progression and adaptive rules (brief §6 and §11).
// - Load goes up only after 2 sessions in a row with every prescribed rep at RPE 8 or less and no pain.
// - Pain or poor recovery means a deload. Pain also stops progression for that exercise.
// - A missed session is moved or dropped, never doubled up. Weekly volume is rebalanced within limits.
// - Poor sleep proposes a lighter session and never touches food.

public enum WorkoutSetStatus: String, Codable, Sendable {
    case pending, done, skipped
}

/// One set as prescribed and as actually done. Prescribed and actual stay separate.
public struct WorkoutSetResult: Codable, Sendable, Hashable {
    public var targetRepsLow: Int?
    public var targetRepsHigh: Int?
    public var targetLoadKg: Double?
    public var targetDurationSeconds: Int?
    public var reps: Int?
    public var loadKg: Double?
    public var durationSeconds: Int?
    /// Rate of perceived exertion, 1–10.
    public var rpe: Double?
    public var pain: Bool
    public var status: WorkoutSetStatus

    public init(targetRepsLow: Int? = nil, targetRepsHigh: Int? = nil, targetLoadKg: Double? = nil, targetDurationSeconds: Int? = nil,
                reps: Int? = nil, loadKg: Double? = nil, durationSeconds: Int? = nil, rpe: Double? = nil,
                pain: Bool = false, status: WorkoutSetStatus = .done) {
        self.targetRepsLow = targetRepsLow; self.targetRepsHigh = targetRepsHigh; self.targetLoadKg = targetLoadKg
        self.targetDurationSeconds = targetDurationSeconds; self.reps = reps; self.loadKg = loadKg
        self.durationSeconds = durationSeconds; self.rpe = rpe; self.pain = pain; self.status = status
    }

    /// The rep goal: the top of the range ("all prescribed reps").
    public var targetReps: Int? { targetRepsHigh ?? targetRepsLow }
}

/// Everything done for one exercise in one session.
public struct ExercisePerformance: Codable, Sendable, Hashable {
    public var exerciseID: String
    public var date: Date
    public var prescribedSets: Int
    public var sets: [WorkoutSetResult]

    public init(exerciseID: String, date: Date, prescribedSets: Int, sets: [WorkoutSetResult]) {
        self.exerciseID = exerciseID; self.date = date; self.prescribedSets = prescribedSets; self.sets = sets
    }

    public var doneSets: [WorkoutSetResult] { sets.filter { $0.status == .done } }
    public var hadPain: Bool { sets.contains(where: \.pain) }

    /// Working load: the lightest load used on a done set, so one heavy set doesn't set the pace.
    public var workingLoadKg: Double? { doneSets.compactMap(\.loadKg).filter { $0 > 0 }.min() }
}

public enum ProgressionAction: Codable, Sendable, Hashable {
    case increaseLoad(fromKg: Double, toKg: Double)
    /// Bodyweight and band work move to the next exercise instead of adding kilograms.
    case advance(toExerciseID: String)
    case hold
    case deload(toKg: Double?, sets: Int)
}

public enum ProgressionReason: String, Codable, Sendable {
    case notCleared, clinicianLimits, painReported, painInRecentSession, poorRecovery
    case targetsHitTwice, needsSecondSession, repsMissed, effortTooHigh, effortNotRecorded, noHistory, noNextStep

    public var message: String {
        switch self {
        case .notCleared: "Strength work waits for clearance."
        case .clinicianLimits: "Staying within your clinician's limits."
        case .painReported: "Pain last time, so this is lighter."
        case .painInRecentSession: "Pain recently, so the load stays the same."
        case .poorRecovery: "Recovery is low today, so this is lighter."
        case .targetsHitTwice: "Every rep hit twice at a comfortable effort."
        case .needsSecondSession: "One more session like that, then the load goes up."
        case .repsMissed: "Same load until every rep is there."
        case .effortTooHigh: "Effort was high, so the load stays the same."
        case .effortNotRecorded: "Log effort to unlock load increases."
        case .noHistory: "Start light and find a comfortable load."
        case .noNextStep: "Keep this version and add reps when it feels easy."
        }
    }
}

public struct ProgressionDecision: Codable, Sendable, Hashable {
    public var action: ProgressionAction
    public var reasons: [ProgressionReason]
    /// The load to prescribe next time, when there is one.
    public var suggestedLoadKg: Double?
    public var suggestedSets: Int?

    public var message: String { reasons.first?.message ?? "" }
    public var allowsIncrease: Bool {
        if case .increaseLoad = action { return true }
        if case .advance = action { return true }
        return false
    }
}

public enum TrainingProgression {
    public static let maxRPEForIncrease = 8.0
    public static let sessionsNeeded = 2
    public static let deloadFraction = 0.9

    /// Did this session meet every target? Missing RPE does not count as easy.
    public static func qualifies(_ p: ExercisePerformance) -> (ok: Bool, reason: ProgressionReason?) {
        if p.hadPain { return (false, .painInRecentSession) }
        let done = p.doneSets
        guard done.count >= max(1, p.prescribedSets) else { return (false, .repsMissed) }
        for set in done {
            if let target = set.targetReps {
                guard let reps = set.reps, reps >= target else { return (false, .repsMissed) }
            }
            if let targetDuration = set.targetDurationSeconds {
                guard let d = set.durationSeconds, d >= targetDuration else { return (false, .repsMissed) }
            }
            if let targetLoad = set.targetLoadKg, let load = set.loadKg, load < targetLoad { return (false, .repsMissed) }
            guard let rpe = set.rpe else { return (false, .effortNotRecorded) }
            if rpe > maxRPEForIncrease { return (false, .effortTooHigh) }
        }
        return (true, nil)
    }

    /// Next prescription for an exercise. `history` may be in any order.
    public static func decide(exercise: Exercise, history: [ExercisePerformance], readiness: ReadinessLevel?,
                              clearance: ClearanceStatus) -> ProgressionDecision {
        let sorted = history.filter { $0.exerciseID == exercise.id }.sorted { $0.date < $1.date }
        let lastLoad = sorted.last?.workingLoadKg
        let baseSets = sorted.last?.prescribedSets ?? exercise.prescription.sets

        if clearance == .notYet, exercise.kind == .strength {
            return ProgressionDecision(action: .hold, reasons: [.notCleared], suggestedLoadKg: nil, suggestedSets: nil)
        }
        // Safety first: pain in the latest session means lighter, whatever else is true.
        if let latest = sorted.last, latest.hadPain {
            return deload(exercise, lastLoad: lastLoad, sets: baseSets, reason: .painReported)
        }
        if readiness == .low {
            return deload(exercise, lastLoad: lastLoad, sets: baseSets, reason: .poorRecovery)
        }
        if clearance == .restricted {
            return ProgressionDecision(action: .hold, reasons: [.clinicianLimits], suggestedLoadKg: lastLoad, suggestedSets: nil)
        }
        guard let latest = sorted.last else {
            return ProgressionDecision(action: .hold, reasons: [.noHistory], suggestedLoadKg: nil, suggestedSets: nil)
        }
        let latestCheck = qualifies(latest)
        guard latestCheck.ok else {
            return ProgressionDecision(action: .hold, reasons: [latestCheck.reason ?? .repsMissed], suggestedLoadKg: lastLoad, suggestedSets: nil)
        }
        guard sorted.count >= sessionsNeeded else {
            return ProgressionDecision(action: .hold, reasons: [.needsSecondSession], suggestedLoadKg: lastLoad, suggestedSets: nil)
        }
        let previous = sorted[sorted.count - 2]
        let previousCheck = qualifies(previous)
        // Both sessions must be at the same (or higher) load for the second one to count.
        let sameLoad = (previous.workingLoadKg ?? 0) >= (latest.workingLoadKg ?? 0) - 0.001
        guard previousCheck.ok, sameLoad else {
            let reason: ProgressionReason = previousCheck.reason == .painInRecentSession ? .painInRecentSession : .needsSecondSession
            return ProgressionDecision(action: .hold, reasons: [reason], suggestedLoadKg: lastLoad, suggestedSets: nil)
        }

        if exercise.isLoadTracked, let load = lastLoad, let step = exercise.loadIncrementKg {
            let next = roundToHalf(load + step)
            return ProgressionDecision(action: .increaseLoad(fromKg: load, toKg: next), reasons: [.targetsHitTwice],
                                       suggestedLoadKg: next, suggestedSets: nil)
        }
        if let next = exercise.progressionID {
            return ProgressionDecision(action: .advance(toExerciseID: next), reasons: [.targetsHitTwice],
                                       suggestedLoadKg: nil, suggestedSets: nil)
        }
        return ProgressionDecision(action: .hold, reasons: [.noNextStep], suggestedLoadKg: lastLoad, suggestedSets: nil)
    }

    static func deload(_ exercise: Exercise, lastLoad: Double?, sets: Int, reason: ProgressionReason) -> ProgressionDecision {
        var load: Double?
        if exercise.isLoadTracked, let last = lastLoad {
            let step = exercise.loadIncrementKg ?? 0.5
            load = max(0, (last * deloadFraction / step).rounded(.down) * step)
        }
        let fewer = max(1, sets - 1)
        return ProgressionDecision(action: .deload(toKg: load, sets: fewer), reasons: [reason], suggestedLoadKg: load, suggestedSets: fewer)
    }

    static func roundToHalf(_ v: Double) -> Double { (v * 2).rounded() / 2 }
}

// MARK: - Adjustments

public enum AdjustmentTrigger: String, Codable, Sendable {
    case missedWorkout, extraWorkout, poorSleep, lowReadiness, pain
}

/// A recorded change to the plan: what, why, before and after (brief §6).
public struct TrainingAdjustment: Codable, Sendable, Hashable {
    public var trigger: AdjustmentTrigger
    public var summary: String
    public var previous: String?
    public var proposed: String?
    /// Substantive plan changes need the person's approval; factual updates don't.
    public var requiresConfirmation: Bool
    /// Training adjustments never change food targets.
    public var changesFood: Bool { false }

    public init(trigger: AdjustmentTrigger, summary: String, previous: String? = nil, proposed: String? = nil, requiresConfirmation: Bool) {
        self.trigger = trigger; self.summary = summary; self.previous = previous; self.proposed = proposed
        self.requiresConfirmation = requiresConfirmation
    }
}

public enum MissedResolution: String, Codable, Sendable {
    case reschedule, drop
}

public struct RebalanceResult: Codable, Sendable, Hashable {
    public var week: WeekPlan
    public var adjustments: [TrainingAdjustment]

    public init(week: WeekPlan, adjustments: [TrainingAdjustment]) {
        self.week = week; self.adjustments = adjustments
    }
}

public enum WeekRebalancer {
    /// Extra sets added to one exercise after a dropped session.
    public static let maxExtraSetsPerExercise = 1
    /// Exercises that may take an extra set.
    public static let maxExercisesTopped = 2
    public static let maxSetsPerExercise = 3
    /// Extra cardio minutes one session can take on.
    public static let maxExtraCardioMinutes = 10

    /// The day a missed session could move to, if any: an open day after today that is free
    /// or easy, and for strength not next to another strength day.
    public static func rescheduleTarget(for sessionID: String, in week: WeekPlan, after today: TrainingWeekday,
                                        completedIDs: Set<String> = []) -> TrainingWeekday? {
        guard let missed = week.session(id: sessionID), missed.focus != .rest else { return nil }
        let open = week.sessions.filter { s in
            s.weekday > today && s.weekday != missed.weekday && s.isAvailableDay && !completedIDs.contains(s.id) && s.status == .planned
        }
        func strengthNeighbour(_ day: TrainingWeekday) -> Bool {
            week.sessions.contains { s in
                s.id != missed.id && s.focus.isStrength && s.status != .missed && abs(s.weekday.rawValue - day.rawValue) == 1
            }
        }
        if missed.focus.isStrength {
            let rest = open.first { $0.focus == .rest && !strengthNeighbour($0.weekday) }
            let easy = open.first { $0.focus.isCardio && !strengthNeighbour($0.weekday) }
            return (rest ?? easy)?.weekday
        }
        return open.first { $0.focus == .rest }?.weekday
    }

    /// Applies a missed session. Reschedule moves it unchanged (never doubled); drop marks it
    /// missed and spreads a little of its volume over the rest of the week within limits.
    public static func apply(missed sessionID: String, resolution: MissedResolution, to week: WeekPlan,
                             today: TrainingWeekday, completedIDs: Set<String> = []) -> RebalanceResult {
        var plan = week
        guard let index = plan.sessions.firstIndex(where: { $0.id == sessionID }), plan.sessions[index].focus != .rest else {
            return RebalanceResult(week: week, adjustments: [])
        }
        let missed = plan.sessions[index]
        var adjustments: [TrainingAdjustment] = []

        if resolution == .reschedule,
           let target = rescheduleTarget(for: sessionID, in: plan, after: today, completedIDs: completedIDs),
           let t = plan.sessions.firstIndex(where: { $0.weekday == target }) {
            let replaced = plan.sessions[t]
            var moved = missed
            moved.id = replaced.id
            moved.weekday = target
            moved.status = .moved
            moved.movedFrom = missed.weekday
            plan.sessions[t] = moved
            plan.sessions[index].status = .missed
            adjustments.append(TrainingAdjustment(
                trigger: .missedWorkout,
                summary: "\(missed.title) moved to \(target.title). Same sets, nothing doubled.",
                previous: "\(missed.title) on \(missed.weekday.title)",
                proposed: "\(missed.title) on \(target.title)" + (replaced.focus == .rest ? "" : " instead of \(replaced.title.lowercased())"),
                requiresConfirmation: true))
            return RebalanceResult(week: plan, adjustments: adjustments)
        }

        plan.sessions[index].status = .missed
        var note = "\(missed.title) dropped. No catch-up needed."
        if missed.focus.isStrength {
            let muscles = missed.primaryMuscles
            func overlaps(_ e: PlannedExercise) -> Bool {
                guard let ex = e.exercise, ex.kind == .strength else { return false }
                return !Set(ex.primaryMuscles).isDisjoint(with: muscles)
            }
            // The next strength session this week that trains the same muscles.
            let next = plan.sessions.indices.first { i in
                let s = plan.sessions[i]
                return s.weekday > today && s.focus.isStrength && s.status != .missed && !completedIDs.contains(s.id)
                    && s.exercises.contains(where: overlaps)
            }
            if let next {
                var topped = 0
                for e in plan.sessions[next].exercises.indices where topped < maxExercisesTopped {
                    let ex = plan.sessions[next].exercises[e]
                    guard overlaps(ex), ex.sets < maxSetsPerExercise else { continue }
                    plan.sessions[next].exercises[e].sets = min(maxSetsPerExercise, ex.sets + maxExtraSetsPerExercise)
                    topped += 1
                }
                if topped > 0 {
                    plan.sessions[next].minutes += topped * 2
                    note = "\(missed.title) dropped. \(plan.sessions[next].weekday.title) gets 1 extra set on \(topped) exercise\(topped == 1 ? "" : "s")."
                }
            }
        } else if missed.focus.isCardio {
            var left = missed.activeMinutes
            var added = 0
            for i in plan.sessions.indices where left > 0 {
                let s = plan.sessions[i]
                guard s.weekday > today, s.focus.isCardio, s.status != .missed, !completedIDs.contains(s.id) else { continue }
                let room = max(0, plan.maxSessionMinutes - s.minutes)
                let extra = min(left, maxExtraCardioMinutes, room)
                guard extra > 0 else { continue }
                plan.sessions[i].minutes += extra
                plan.sessions[i].activeMinutes += extra
                if let first = plan.sessions[i].exercises.indices.first, let d = plan.sessions[i].exercises[first].durationSeconds {
                    plan.sessions[i].exercises[first].durationSeconds = d + extra * 60
                }
                left -= extra
                added += extra
            }
            if added > 0 { note = "\(missed.title) dropped. \(added) minutes added to later cardio days." }
        }
        adjustments.append(TrainingAdjustment(trigger: .missedWorkout, summary: note,
                                              previous: "\(missed.title) on \(missed.weekday.title)", proposed: nil,
                                              requiresConfirmation: false))
        return RebalanceResult(week: plan, adjustments: adjustments)
    }
}

// MARK: - Readiness and session proposals

public struct SessionProposal: Codable, Sendable, Hashable {
    public var kind: SessionProposalKind
    public var session: PlannedSession
    public var reasons: [String]
    public var requiresConfirmation: Bool
    /// Never true. Sleep or recovery changes training, not food.
    public var changesFood: Bool { false }

    public init(kind: SessionProposalKind, session: PlannedSession, reasons: [String], requiresConfirmation: Bool) {
        self.kind = kind; self.session = session; self.reasons = reasons; self.requiresConfirmation = requiresConfirmation
    }
}

public enum SessionAdjuster {
    /// Lighter means one fewer set (never below 1), loads down about 10 %, no increases, and
    /// cardio cut to about 60 % (at least 10 minutes). Rest or walk swaps the day for a short walk.
    public static func propose(for session: PlannedSession, readiness: ReadinessAssessment) -> SessionProposal {
        let reasons = readiness.reasons.filter { $0.effect == .negative || $0.effect == .strongNegative }.map(\.text)
        // Rest and recovery days are already light.
        guard session.focus != .rest, session.focus != .recovery, session.status != .missed else {
            return SessionProposal(kind: .asPlanned, session: session, reasons: [], requiresConfirmation: false)
        }
        switch readiness.proposal {
        case .asPlanned:
            return SessionProposal(kind: .asPlanned, session: session, reasons: reasons, requiresConfirmation: false)
        case .lighter:
            return SessionProposal(kind: .lighter, session: lighter(session), reasons: reasons, requiresConfirmation: true)
        case .restOrWalk:
            return SessionProposal(kind: .restOrWalk, session: walk(replacing: session), reasons: reasons, requiresConfirmation: true)
        }
    }

    public static func lighter(_ session: PlannedSession) -> PlannedSession {
        var s = session
        s.progressionAllowed = false
        s.intensity = .gentle
        s.exercises = session.exercises.map { planned -> PlannedExercise in
            var e = planned
            if e.exercise?.kind == .cardio, let d = e.durationSeconds {
                // About 60 %, at least 10 minutes, never longer than planned.
                e.durationSeconds = min(d, max(10 * 60, Int(Units.round(Double(d) * 0.6 / 60, toNearest: 5)) * 60))
            } else {
                e.sets = max(1, e.sets - 1)
            }
            if let load = e.targetLoadKg {
                let step = e.exercise?.loadIncrementKg ?? 0.5
                e.targetLoadKg = (load * TrainingProgression.deloadFraction / step).rounded(.down) * step
            }
            return e
        }
        let cardioSeconds = s.exercises.filter { $0.exercise?.kind == .cardio }.compactMap(\.durationSeconds).reduce(0, +)
        s.activeMinutes = cardioSeconds / 60
        s.minutes = session.focus.isCardio ? s.activeMinutes : ProgramGenerator.estimatedMinutes(s.exercises)
        return s
    }

    public static func walk(replacing session: PlannedSession) -> PlannedSession {
        var s = session
        s.focus = session.focus == .rest ? .rest : .walk
        s.intensity = .gentle
        s.progressionAllowed = false
        s.exercises = [PlannedExercise(exerciseID: "easy-walk", order: 0, sets: 1, repsLow: nil, repsHigh: nil,
                                       durationSeconds: 10 * 60, restSeconds: 0),
                       PlannedExercise(exerciseID: "slow-breathing", order: 1, sets: 1, repsLow: nil, repsHigh: nil,
                                       durationSeconds: 120, restSeconds: 0)]
        s.minutes = 15
        s.activeMinutes = 10
        return s
    }
}

// MARK: - Extra workouts

/// Any workout from FORM or Apple Health, used to deduplicate and credit extra activity.
public struct ActivityRecord: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable { case strength, cardio, other }

    public var id: String
    public var start: Date
    public var end: Date
    public var kind: Kind
    public var sourceID: String
    /// Logged in FORM (preferred when the same workout also arrives from Apple Health).
    public var isFromFORM: Bool

    public init(id: String, start: Date, end: Date, kind: Kind, sourceID: String, isFromFORM: Bool) {
        self.id = id; self.start = start; self.end = end; self.kind = kind; self.sourceID = sourceID; self.isFromFORM = isFromFORM
    }

    public var minutes: Int { max(0, Int((end.timeIntervalSince(start) / 60).rounded())) }
}

public struct ExtraWorkoutOutcome: Codable, Sendable, Hashable {
    public var creditedMinutes: Int
    public var adjustments: [TrainingAdjustment]
    /// Extra exercise doesn't add food back automatically (brief §6).
    public var changesFood: Bool { false }
}

public enum AdaptiveTraining {
    /// Removes duplicates: two records overlapping by more than half of the shorter one are the
    /// same workout. FORM's own log wins, then the longer record.
    public static func deduplicate(_ records: [ActivityRecord]) -> [ActivityRecord] {
        let ordered = records.sorted { a, b in
            if a.isFromFORM != b.isFromFORM { return a.isFromFORM }
            if a.minutes != b.minutes { return a.minutes > b.minutes }
            return a.id < b.id
        }
        var kept: [ActivityRecord] = []
        for r in ordered where !kept.contains(where: { overlapFraction($0, r) > 0.5 }) {
            kept.append(r)
        }
        return kept.sorted { $0.start < $1.start }
    }

    static func overlapFraction(_ a: ActivityRecord, _ b: ActivityRecord) -> Double {
        let start = max(a.start, b.start), end = min(a.end, b.end)
        let shorter = min(a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start))
        guard end > start, shorter > 0 else { return 0 }
        return end.timeIntervalSince(start) / shorter
    }

    /// An unplanned workout: credit its minutes toward the week, and if it was strength and
    /// tomorrow is strength too, propose making tomorrow lighter.
    public static func extraWorkout(_ record: ActivityRecord, week: WeekPlan, on day: TrainingWeekday,
                                    alreadyLogged: [ActivityRecord] = []) -> ExtraWorkoutOutcome {
        let isDuplicate = alreadyLogged.contains { overlapFraction($0, record) > 0.5 }
        guard !isDuplicate else { return ExtraWorkoutOutcome(creditedMinutes: 0, adjustments: []) }
        var adjustments = [TrainingAdjustment(trigger: .extraWorkout,
                                              summary: "\(record.minutes) extra minutes counted this week. Food targets stay the same.",
                                              requiresConfirmation: false)]
        if record.kind == .strength,
           let tomorrow = TrainingWeekday(rawValue: day.rawValue + 1),
           let next = week.session(on: tomorrow), next.focus.isStrength, next.status != .missed {
            let light = SessionAdjuster.lighter(next)
            adjustments.append(TrainingAdjustment(trigger: .extraWorkout,
                                                  summary: "Make \(tomorrow.title)'s \(next.title.lowercased()) lighter after today's extra session?",
                                                  previous: "\(next.totalSets) sets", proposed: "\(light.totalSets) sets",
                                                  requiresConfirmation: true))
        }
        return ExtraWorkoutOutcome(creditedMinutes: record.minutes, adjustments: adjustments)
    }
}

// MARK: - Pain and safety

public enum PainKind: String, Codable, Sendable, CaseIterable {
    /// Joint or muscle pain that isn't an emergency.
    case jointOrMuscle
    case chestPain
    case faintness
    case severeBreathlessness

    public var title: String {
        switch self {
        case .jointOrMuscle: "Joint or muscle pain"
        case .chestPain: "Chest pain"
        case .faintness: "Fainting or dizziness"
        case .severeBreathlessness: "Severe breathlessness"
        }
    }

    public var isEmergency: Bool { self != .jointOrMuscle }
}

public struct PainResponse: Codable, Sendable, Hashable {
    public var stopExercise: Bool
    public var endSession: Bool
    public var showUrgentCare: Bool
    public var stopsProgression: Bool
    public var message: String
}

public enum TrainingSafety {
    /// The standard urgent-care line shown wherever exercise happens.
    public static let urgentCareLine = "Stop and get urgent care if you have chest pain, fainting or severe breathlessness."

    public static func response(to pain: PainKind) -> PainResponse {
        if pain.isEmergency {
            return PainResponse(stopExercise: true, endSession: true, showUrgentCare: true, stopsProgression: true,
                                message: urgentCareLine + " Call 911 or your local emergency number if it's severe.")
        }
        return PainResponse(stopExercise: true, endSession: false, showUrgentCare: true, stopsProgression: true,
                            message: "Stop this exercise. Next time it's lighter, and loads won't go up until it's pain free.")
    }
}
