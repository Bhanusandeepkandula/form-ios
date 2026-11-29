import Foundation
import SwiftData
import FormCore

/// Clearly flagged sample workouts (`isDemo`), removed with the rest of the sample data.
enum TrainingDemo {
    /// Seeds once: skipped when any sample workout already exists.
    @MainActor
    static func seedIfNeeded(in context: ModelContext, now: Date = .now) {
        let existing = (try? context.fetchCount(FetchDescriptor<WorkoutSessionRecord>(predicate: #Predicate { $0.isDemo == true }))) ?? 0
        guard existing == 0 else { return }
        seed(in: context, now: now)
    }

    @MainActor
    static func seed(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        func daysAgo(_ d: Int, hour: Int = 18) -> Date {
            let day = calendar.date(byAdding: .day, value: -d, to: calendar.startOfDay(for: now)) ?? now
            return day.addingTimeInterval(Double(hour) * 3600)
        }

        // (exercise, sets as (reps, kg, rpe)) per session.
        typealias Lift = (id: String, sets: [(Int, Double?, Double)])
        let upper: [Lift] = [
            ("chest-press-machine", [(12, 30, 7), (12, 30, 7)]),
            ("seated-row-machine", [(12, 35, 7), (11, 35, 8)]),
            ("lat-pulldown", [(10, 30, 8), (10, 30, 8)]),
        ]
        let upperAgain: [Lift] = [
            ("chest-press-machine", [(12, 30, 7), (12, 30, 7)]),
            ("seated-row-machine", [(12, 35, 7), (12, 35, 8)]),
            ("lat-pulldown", [(10, 30, 8), (11, 30, 8)]),
        ]
        let lower: [Lift] = [
            ("leg-press", [(12, 60, 7), (12, 60, 7)]),
            ("seated-leg-curl", [(12, 20, 7), (10, 20, 8)]),
            ("hip-abduction-machine", [(15, 25, 6), (15, 25, 6)]),
        ]
        insert("Upper body", .upper, at: daysAgo(9), warmUpMinutes: 5, lifts: upper, in: context)
        insert("Lower body", .lower, at: daysAgo(7), warmUpMinutes: 5, lifts: lower, in: context)
        insert("Upper body", .upper, at: daysAgo(2), warmUpMinutes: 5, lifts: upperAgain, in: context)

        // One easy walk, logged as timed work.
        let walk = WorkoutSessionRecord(plannedSessionID: nil, title: "Easy walk", focus: .walk, startedAt: daysAgo(5, hour: 8), isDemo: true)
        context.insert(walk)
        let set = WorkoutSetRecord(exerciseID: "easy-walk", exerciseOrder: 0, setIndex: 0, prescribedRepsLow: nil, prescribedRepsHigh: nil,
                                   prescribedLoadKg: nil, prescribedDurationSeconds: 15 * 60, restSeconds: 0, isDemo: true)
        context.insert(set)
        set.session = walk
        set.actualDurationSeconds = 18 * 60
        set.status = .done
        set.completedAt = walk.startedAt.addingTimeInterval(18 * 60)
        walk.endedAt = set.completedAt
        walk.status = .completed

        RecoveryDemo.seed(in: context, now: now)
        try? context.save()
    }

    @MainActor
    private static func insert(_ title: String, _ focus: SessionFocus, at start: Date, warmUpMinutes: Int,
                               lifts: [(id: String, sets: [(Int, Double?, Double)])], in context: ModelContext) {
        let session = WorkoutSessionRecord(plannedSessionID: nil, title: title, focus: focus, startedAt: start, isDemo: true)
        context.insert(session)
        var clock = start
        let warm = WorkoutSetRecord(exerciseID: "recumbent-bike", exerciseOrder: 0, setIndex: 0, prescribedRepsLow: nil,
                                    prescribedRepsHigh: nil, prescribedLoadKg: nil, prescribedDurationSeconds: warmUpMinutes * 60,
                                    restSeconds: 0, isDemo: true)
        context.insert(warm)
        warm.session = session
        warm.actualDurationSeconds = warmUpMinutes * 60
        warm.status = .done
        clock = clock.addingTimeInterval(Double(warmUpMinutes) * 60)
        warm.completedAt = clock

        for (order, lift) in lifts.enumerated() {
            let exercise = ExerciseLibrary.exercise(lift.id)
            for (index, s) in lift.sets.enumerated() {
                let record = WorkoutSetRecord(exerciseID: lift.id, exerciseOrder: order + 1, setIndex: index,
                                              prescribedRepsLow: exercise?.prescription.repsLow,
                                              prescribedRepsHigh: exercise?.prescription.repsHigh,
                                              prescribedLoadKg: s.1, prescribedDurationSeconds: nil,
                                              restSeconds: exercise?.prescription.restSeconds ?? 60, isDemo: true)
                context.insert(record)
                record.session = session
                record.actualReps = s.0
                record.actualLoadKg = s.1
                record.rpe = s.2
                record.status = .done
                clock = clock.addingTimeInterval(Double(45 + record.restSeconds))
                record.completedAt = clock
            }
        }
        session.endedAt = clock
        session.status = .completed
    }

    /// Removes every sample workout, night and check-in.
    @MainActor
    static func clear(in context: ModelContext) {
        try? context.delete(model: WorkoutSetRecord.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: WorkoutSessionRecord.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: SleepEntry.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: RecoveryCheckIn.self, where: #Predicate { $0.isDemo == true })
        try? context.save()
    }

    /// "Delete all my data": every workout, set, night and check-in, plus training preferences.
    @MainActor
    static func deleteAll(in context: ModelContext) {
        try? context.delete(model: WorkoutSetRecord.self)
        try? context.delete(model: WorkoutSessionRecord.self)
        try? context.delete(model: SleepEntry.self)
        try? context.delete(model: RecoveryCheckIn.self)
        try? context.save()
        TrainingSettingsStore.live.delete()
        UserDefaults.standard.removeObject(forKey: "recovery.sleepAnchor.v1")
        UserDefaults.standard.removeObject(forKey: "recovery.preferredSleepSource")
    }
}
