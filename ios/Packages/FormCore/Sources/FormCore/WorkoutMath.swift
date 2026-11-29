import Foundation

// Volume is exercise-specific (brief §11). External load: reps × kg per done set.
// Bodyweight and band work: reps only, load volume stays nil rather than an invented number.
// Timed work: seconds.

public struct ExerciseVolume: Codable, Sendable, Hashable {
    public var exerciseID: String
    public var loadType: ExerciseLoadType
    public var prescribedSets: Int
    public var doneSets: Int
    public var skippedSets: Int
    public var totalReps: Int
    /// Σ reps × kg over done sets with both logged. nil for bodyweight, band and timed work,
    /// or when no load was logged.
    public var loadVolumeKg: Double?
    public var totalSeconds: Int
    public var topLoadKg: Double?
    public var hadPain: Bool

    /// "Bodyweight" or "Band": why there's no kilogram volume.
    public var volumeNote: String? {
        switch loadType {
        case .external: loadVolumeKg == nil && doneSets > 0 ? "No load logged" : nil
        case .bodyweight: "Bodyweight, counted in reps"
        case .band: "Band, counted in reps"
        case .timed: nil
        }
    }
}

public enum PersonalBestKind: String, Codable, Sendable {
    case heaviestLoad, mostReps, bestSetVolume, longestHold

    public var title: String {
        switch self {
        case .heaviestLoad: "Heaviest load"
        case .mostReps: "Most reps in a set"
        case .bestSetVolume: "Best set"
        case .longestHold: "Longest"
        }
    }
}

public struct PersonalBest: Codable, Sendable, Hashable {
    public var exerciseID: String
    public var kind: PersonalBestKind
    public var value: Double
    public var previous: Double
}

public struct WorkoutSummary: Codable, Sendable, Hashable {
    public var exercises: [ExerciseVolume]
    public var totalLoadVolumeKg: Double?
    public var totalReps: Int
    public var doneSets: Int
    public var prescribedSets: Int
    public var skippedSets: Int
    public var activeSeconds: Int
    public var durationSeconds: TimeInterval?
    public var personalBests: [PersonalBest]
    public var hadPain: Bool
}

public enum WorkoutMath {
    public static func volume(exerciseID: String, loadType: ExerciseLoadType, prescribedSets: Int,
                              sets: [WorkoutSetResult]) -> ExerciseVolume {
        let done = sets.filter { $0.status == .done }
        let reps = done.compactMap(\.reps).reduce(0, +)
        var loadVolume: Double?
        if loadType == .external {
            let pairs = done.compactMap { s -> Double? in
                guard let r = s.reps, let kg = s.loadKg, kg > 0 else { return nil }
                return Double(r) * kg
            }
            loadVolume = pairs.isEmpty ? nil : pairs.reduce(0, +)
        }
        return ExerciseVolume(exerciseID: exerciseID, loadType: loadType, prescribedSets: prescribedSets,
                              doneSets: done.count, skippedSets: sets.filter { $0.status == .skipped }.count,
                              totalReps: loadType == .timed ? 0 : reps, loadVolumeKg: loadVolume,
                              totalSeconds: done.compactMap(\.durationSeconds).reduce(0, +),
                              topLoadKg: loadType == .external ? done.compactMap(\.loadKg).filter { $0 > 0 }.max() : nil,
                              hadPain: sets.contains(where: \.pain))
    }

    /// One entry per exercise, in session order.
    public struct ExerciseLog: Sendable {
        public var exerciseID: String
        public var loadType: ExerciseLoadType
        public var prescribedSets: Int
        public var sets: [WorkoutSetResult]

        public init(exerciseID: String, loadType: ExerciseLoadType, prescribedSets: Int, sets: [WorkoutSetResult]) {
            self.exerciseID = exerciseID; self.loadType = loadType; self.prescribedSets = prescribedSets; self.sets = sets
        }
    }

    /// Session totals plus personal bests against `history` (earlier sessions' sets per exercise).
    public static func summary(_ logs: [ExerciseLog], durationSeconds: TimeInterval?,
                               history: [String: [[WorkoutSetResult]]] = [:]) -> WorkoutSummary {
        let volumes = logs.map { volume(exerciseID: $0.exerciseID, loadType: $0.loadType, prescribedSets: $0.prescribedSets, sets: $0.sets) }
        let loadVolumes = volumes.compactMap(\.loadVolumeKg)
        let bests = logs.flatMap { log in
            personalBests(exerciseID: log.exerciseID, loadType: log.loadType, current: log.sets, history: history[log.exerciseID] ?? [])
        }
        return WorkoutSummary(exercises: volumes,
                              totalLoadVolumeKg: loadVolumes.isEmpty ? nil : loadVolumes.reduce(0, +),
                              totalReps: volumes.map(\.totalReps).reduce(0, +),
                              doneSets: volumes.map(\.doneSets).reduce(0, +),
                              prescribedSets: volumes.map(\.prescribedSets).reduce(0, +),
                              skippedSets: volumes.map(\.skippedSets).reduce(0, +),
                              activeSeconds: volumes.map(\.totalSeconds).reduce(0, +),
                              durationSeconds: durationSeconds,
                              personalBests: bests,
                              hadPain: volumes.contains(where: \.hadPain))
    }

    /// A personal best needs an earlier session to beat. Sets with pain don't count.
    public static func personalBests(exerciseID: String, loadType: ExerciseLoadType, current: [WorkoutSetResult],
                                     history: [[WorkoutSetResult]]) -> [PersonalBest] {
        let valid: ([WorkoutSetResult]) -> [WorkoutSetResult] = { sets in sets.filter { $0.status == .done && !$0.pain } }
        let now = valid(current)
        let before = history.flatMap(valid)
        guard !now.isEmpty, !before.isEmpty else { return [] }

        var result: [PersonalBest] = []
        func check(_ kind: PersonalBestKind, _ metric: (WorkoutSetResult) -> Double?) {
            guard let best = now.compactMap(metric).max(), let previous = before.compactMap(metric).max(), best > previous else { return }
            result.append(PersonalBest(exerciseID: exerciseID, kind: kind, value: best, previous: previous))
        }
        switch loadType {
        case .external:
            check(.heaviestLoad) { s in (s.reps ?? 0) > 0 ? s.loadKg : nil }
            check(.bestSetVolume) { s in
                guard let r = s.reps, let kg = s.loadKg else { return nil }
                return Double(r) * kg
            }
        case .bodyweight, .band:
            check(.mostReps) { s in s.reps.map { Double($0) } }
        case .timed:
            check(.longestHold) { s in s.durationSeconds.map { Double($0) } }
        }
        return result
    }
}

/// Elapsed time that respects pauses. Pure so it can be tested and shared with a Live Activity.
public enum WorkoutClock {
    public static func elapsed(startedAt: Date, now: Date, pausedSeconds: TimeInterval, pausedAt: Date?) -> TimeInterval {
        let end = pausedAt ?? now
        return max(0, end.timeIntervalSince(startedAt) - pausedSeconds)
    }

    /// Accumulated pause after resuming.
    public static func resume(pausedSeconds: TimeInterval, pausedAt: Date, now: Date) -> TimeInterval {
        pausedSeconds + max(0, now.timeIntervalSince(pausedAt))
    }

    /// "12:05" or "1:02:05".
    public static func text(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
