import Foundation
import SwiftData
import FormCore

/// One workout as it happened. Planned sessions are never counted as done: a record only
/// becomes `completed` when the person finishes it.
@Model
final class WorkoutSessionRecord {
    @Attribute(.unique) var id: UUID
    /// The plan's session id ("w3-2"), nil for an extra, unplanned workout.
    var plannedSessionID: String?
    var title: String
    var focusRaw: String
    var startedAt: Date
    var endedAt: Date?
    var pausedAt: Date?
    var pausedSeconds: Double
    var statusRaw: String
    /// `SessionProposalKind` the person chose before starting (as planned or lighter).
    var proposalRaw: String
    var notes: String
    var isDemo: Bool
    var createdAt: Date
    /// Set for a workout logged by hand (`ExerciseActivity` raw value); nil for live sessions.
    var activityRaw: String?
    /// Estimated energy for a logged workout, kcal. Always an estimate.
    var energyKcal: Double?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSetRecord.session)
    var sets: [WorkoutSetRecord] = []

    enum Status: String { case inProgress, completed, abandoned }

    init(id: UUID = UUID(), plannedSessionID: String?, title: String, focus: SessionFocus, startedAt: Date = .now,
         proposal: SessionProposalKind = .asPlanned, isDemo: Bool = false) {
        self.id = id; self.plannedSessionID = plannedSessionID; self.title = title; self.focusRaw = focus.rawValue
        self.startedAt = startedAt; self.endedAt = nil; self.pausedAt = nil; self.pausedSeconds = 0
        self.statusRaw = Status.inProgress.rawValue; self.proposalRaw = proposal.rawValue; self.notes = ""
        self.isDemo = isDemo; self.createdAt = .now
    }

    var status: Status {
        get { Status(rawValue: statusRaw) ?? .inProgress }
        set { statusRaw = newValue.rawValue }
    }

    var focus: SessionFocus { SessionFocus(rawValue: focusRaw) ?? .fullBody }
    var proposal: SessionProposalKind { SessionProposalKind(rawValue: proposalRaw) ?? .asPlanned }
    var isPaused: Bool { pausedAt != nil }
    var hadPain: Bool { sets.contains { $0.painFlag } }

    var orderedSets: [WorkoutSetRecord] {
        sets.sorted { ($0.exerciseOrder, $0.setIndex) < ($1.exerciseOrder, $1.setIndex) }
    }

    /// Exercise orders in session order, one per exercise.
    var exerciseOrders: [Int] { Array(Set(sets.map(\.exerciseOrder))).sorted() }

    func setRecords(forOrder order: Int) -> [WorkoutSetRecord] {
        orderedSets.filter { $0.exerciseOrder == order }
    }

    func elapsed(at now: Date = .now) -> TimeInterval {
        let end = status == .inProgress ? now : (endedAt ?? now)
        return WorkoutClock.elapsed(startedAt: startedAt, now: end, pausedSeconds: pausedSeconds, pausedAt: pausedAt)
    }
}

/// One set. Prescribed values are written when the session starts and only change if the person
/// swaps the exercise (then `substitutedFromID` keeps the original). What was actually done is
/// stored separately and never overwritten by the plan.
@Model
final class WorkoutSetRecord {
    @Attribute(.unique) var id: UUID
    var exerciseID: String
    var exerciseOrder: Int
    var setIndex: Int

    // Prescribed
    var prescribedRepsLow: Int?
    var prescribedRepsHigh: Int?
    var prescribedLoadKg: Double?
    var prescribedDurationSeconds: Int?
    var restSeconds: Int

    // Actual
    var actualReps: Int?
    var actualLoadKg: Double?
    var actualDurationSeconds: Int?
    var rpe: Double?
    var painFlag: Bool
    var painKindRaw: String?
    var notes: String
    var statusRaw: String
    var completedAt: Date?
    /// The exercise this replaced, when the person substituted it.
    var substitutedFromID: String?
    var isDemo: Bool
    var session: WorkoutSessionRecord?

    init(id: UUID = UUID(), exerciseID: String, exerciseOrder: Int, setIndex: Int, prescribedRepsLow: Int?, prescribedRepsHigh: Int?,
         prescribedLoadKg: Double?, prescribedDurationSeconds: Int?, restSeconds: Int, isDemo: Bool = false) {
        self.id = id; self.exerciseID = exerciseID; self.exerciseOrder = exerciseOrder; self.setIndex = setIndex
        self.prescribedRepsLow = prescribedRepsLow; self.prescribedRepsHigh = prescribedRepsHigh
        self.prescribedLoadKg = prescribedLoadKg; self.prescribedDurationSeconds = prescribedDurationSeconds
        self.restSeconds = restSeconds; self.actualReps = nil; self.actualLoadKg = nil; self.actualDurationSeconds = nil
        self.rpe = nil; self.painFlag = false; self.painKindRaw = nil; self.notes = ""
        self.statusRaw = WorkoutSetStatus.pending.rawValue; self.completedAt = nil; self.substitutedFromID = nil
        self.isDemo = isDemo
    }

    var status: WorkoutSetStatus {
        get { WorkoutSetStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    var painKind: PainKind? {
        get { painKindRaw.flatMap(PainKind.init(rawValue:)) }
        set { painKindRaw = newValue?.rawValue }
    }

    var exercise: Exercise? { ExerciseLibrary.exercise(exerciseID) }

    var result: WorkoutSetResult {
        WorkoutSetResult(targetRepsLow: prescribedRepsLow, targetRepsHigh: prescribedRepsHigh, targetLoadKg: prescribedLoadKg,
                         targetDurationSeconds: prescribedDurationSeconds, reps: actualReps, loadKg: actualLoadKg,
                         durationSeconds: actualDurationSeconds, rpe: rpe, pain: painFlag, status: status)
    }

    /// "10–12 reps at 40 kg", "15 min".
    var prescribedText: String {
        var parts: [String] = []
        if let low = prescribedRepsLow, let high = prescribedRepsHigh {
            parts.append(low == high ? "\(low) reps" : "\(low)–\(high) reps")
        } else if let d = prescribedDurationSeconds {
            parts.append(TrainingFormat.duration(d))
        }
        if let kg = prescribedLoadKg { parts.append("at \(TrainingFormat.kg(kg))") }
        return parts.joined(separator: " ")
    }

    /// "12 reps at 40 kg", "Skipped".
    var actualText: String {
        switch status {
        case .pending: return "Not done yet"
        case .skipped: return "Skipped"
        case .done:
            var parts: [String] = []
            if let r = actualReps { parts.append("\(r) reps") }
            if let d = actualDurationSeconds { parts.append(TrainingFormat.duration(d)) }
            if let kg = actualLoadKg { parts.append("at \(TrainingFormat.kg(kg))") }
            if let effort = rpe { parts.append("effort \(Format.number(effort))") }
            return parts.isEmpty ? "Done" : parts.joined(separator: " ")
        }
    }
}

enum TrainingFormat {
    static func kg(_ value: Double) -> String { "\(kgNumber(value)) kg" }

    /// 40, 42.5.
    static func kgNumber(_ value: Double) -> String {
        Format.number(value, decimals: value.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1)
    }

    static func duration(_ seconds: Int) -> String {
        seconds >= 120 ? "\(seconds / 60) min" : "\(seconds) s"
    }
}

extension WorkoutSessionRecord {
    /// Per-exercise logs for FormCore's volume and summary math.
    var exerciseLogs: [WorkoutMath.ExerciseLog] {
        exerciseOrders.compactMap { order in
            let group = setRecords(forOrder: order)
            guard let first = group.first else { return nil }
            return WorkoutMath.ExerciseLog(exerciseID: first.exerciseID,
                                           loadType: first.exercise?.loadType ?? .bodyweight,
                                           prescribedSets: group.count, sets: group.map(\.result))
        }
    }

    var activeMinutes: Int {
        if activity != nil { return Int(elapsed() / 60) }
        let timed = sets.filter { $0.status == .done && $0.exercise?.kind == .cardio }
            .compactMap(\.actualDurationSeconds).reduce(0, +)
        return timed / 60
    }
}

extension WorkoutSessionRecord {
    var activity: ExerciseActivity? { activityRaw.flatMap(ExerciseActivity.init(rawValue:)) }
    var symbol: String { activity?.symbol ?? focus.symbol }

    /// A finished workout as the Exercise page counts it: the whole session time, not only cardio sets.
    var exerciseEntry: ExerciseEntry {
        let kind = activity ?? (focus.isStrength ? .strength : (focus == .walk ? .walk : .other))
        return ExerciseEntry(id: id.uuidString, title: title, activity: kind, start: startedAt, minutes: elapsed() / 60,
                             energyKcal: energyKcal, energyIsEstimate: energyKcal != nil)
    }

    /// A workout logged by hand: already finished, no sets.
    static func logged(_ activity: ExerciseActivity, start: Date, minutes: Int, energyKcal: Double?, isDemo: Bool) -> WorkoutSessionRecord {
        let record = WorkoutSessionRecord(plannedSessionID: nil, title: activity.title,
                                          focus: activity == .strength ? .fullBody : (activity == .walk ? .walk : .easyCardio),
                                          startedAt: start, isDemo: isDemo)
        record.activityRaw = activity.rawValue
        record.energyKcal = energyKcal
        record.endedAt = start.addingTimeInterval(Double(minutes) * 60)
        record.status = .completed
        return record
    }
}
