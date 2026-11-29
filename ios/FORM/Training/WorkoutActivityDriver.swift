import SwiftUI
import FormCore

/// What a Live Activity needs to show an active workout. Plain values, so the platform layer
/// can map it straight onto `ActivityAttributes.ContentState`.
struct WorkoutActivitySnapshot: Codable, Hashable, Sendable {
    var sessionID: UUID
    var title: String
    var exerciseName: String?
    /// "Set 2 of 3".
    var setLabel: String?
    var completedSets: Int
    var totalSets: Int
    /// When the clock started, shifted forward by time spent paused. Use with
    /// `Text(timerInterval: elapsedReference...)` or `Text(elapsedReference, style: .timer)`.
    var elapsedReference: Date
    var isPaused: Bool
    /// Elapsed seconds at the moment of pausing (show this while paused).
    var pausedElapsedSeconds: TimeInterval?
    /// End of the current rest, nil when not resting.
    var restEndsAt: Date?
    var isFinished: Bool
    /// SF Symbol for the current exercise.
    var exerciseSymbol: String? = nil
    /// 1-based set within the current exercise, and its set count.
    var setNumber: Int? = nil
    var setCount: Int? = nil
}

/// Drives the workout Live Activity. The platform agent provides the ActivityKit
/// implementation; the default does nothing. Calls are idempotent: `start` may be called again
/// when a workout is resumed, and should update an existing activity for the same session.
protocol WorkoutActivityDriver: Sendable {
    @MainActor func start(_ snapshot: WorkoutActivitySnapshot)
    @MainActor func update(_ snapshot: WorkoutActivitySnapshot)
    @MainActor func end(_ snapshot: WorkoutActivitySnapshot)
}

struct NoopWorkoutActivityDriver: WorkoutActivityDriver {
    func start(_ snapshot: WorkoutActivitySnapshot) {}
    func update(_ snapshot: WorkoutActivitySnapshot) {}
    func end(_ snapshot: WorkoutActivitySnapshot) {}
}

private struct WorkoutActivityDriverKey: EnvironmentKey {
    static var defaultValue: any WorkoutActivityDriver { NoopWorkoutActivityDriver() }
}

extension EnvironmentValues {
    /// Set once at the root: `.environment(\.workoutActivityDriver, LiveWorkoutActivityDriver())`.
    var workoutActivityDriver: any WorkoutActivityDriver {
        get { self[WorkoutActivityDriverKey.self] }
        set { self[WorkoutActivityDriverKey.self] = newValue }
    }
}

extension WorkoutSessionRecord {
    func activitySnapshot(restEndsAt: Date?, now: Date = .now) -> WorkoutActivitySnapshot {
        let ordered = orderedSets
        let current = ordered.first { $0.status == .pending }
        var setLabel: String?
        var setNumber: Int?
        var setCount: Int?
        if let current {
            let group = setRecords(forOrder: current.exerciseOrder)
            setNumber = current.setIndex + 1
            setCount = group.count
            setLabel = "Set \(current.setIndex + 1) of \(group.count)"
        }
        let paused = pausedAt.map { _ in elapsed(at: now) }
        return WorkoutActivitySnapshot(
            sessionID: id, title: title, exerciseName: current?.exercise?.name, setLabel: setLabel,
            completedSets: ordered.filter { $0.status == .done }.count, totalSets: ordered.count,
            elapsedReference: startedAt.addingTimeInterval(pausedSeconds), isPaused: isPaused,
            pausedElapsedSeconds: paused, restEndsAt: restEndsAt, isFinished: status != .inProgress,
            exerciseSymbol: current?.exercise?.symbol, setNumber: setNumber, setCount: setCount)
    }
}
