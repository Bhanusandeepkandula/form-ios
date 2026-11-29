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

    /// Two months of sample workouts: strength sessions about three times a week with loads
    /// creeping up (personal bests along the way), easy walks with a timed set, runs and yoga
    /// logged by hand, a session given up halfway, and a quiet week around the sick day.
    @MainActor
    static func seed(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        func daysAgo(_ d: Int, hour: Int = 18) -> Date {
            let day = calendar.date(byAdding: .day, value: -d, to: calendar.startOfDay(for: now)) ?? now
            return day.addingTimeInterval(Double(hour) * 3600)
        }

        // Strength: (days ago, focus). Loads grow with time, so later sessions set new bests.
        let strength: [(Int, SessionFocus)] = [
            (2, .upper), (4, .lower), (7, .upper), (9, .lower), (11, .fullBody), (14, .upper), (16, .lower),
            (18, .upper), (21, .lower), (23, .fullBody), (25, .upper), (28, .lower), (30, .upper), (32, .lower),
            (39, .upper), (42, .lower), (44, .fullBody), (46, .upper), (49, .lower), (51, .upper), (53, .lower),
            (56, .upper), (58, .lower),
        ]
        for (d, focus) in strength {
            // 0 two months ago, 1 now; loads step up 2.5 kg at a time.
            let progress = Double(60 - d) / 60
            func load(_ start: Double, _ gain: Double) -> Double { start + (gain * progress / 2.5).rounded(.down) * 2.5 }
            let rpe = d % 3 == 0 ? 8.0 : 7.0
            let upper: [Lift] = [
                ("chest-press-machine", [(12, load(25, 15), rpe), (11, load(25, 15), rpe + 1)]),
                ("seated-row-machine", [(12, load(30, 12.5), rpe), (12, load(30, 12.5), rpe)]),
                ("lat-pulldown", [(10, load(25, 12.5), rpe + 1), (10, load(25, 12.5), rpe + 1)]),
            ]
            let lower: [Lift] = [
                ("leg-press", [(12, load(50, 30), rpe), (12, load(50, 30), rpe)]),
                ("seated-leg-curl", [(12, load(15, 10), rpe), (10, load(15, 10), rpe + 1)]),
                ("hip-abduction-machine", [(15, load(20, 10), 6), (15, load(20, 10), 6)]),
            ]
            let lifts: [Lift] = switch focus {
            case .upper: upper
            case .lower: lower
            default: [lower[0], upper[0], upper[1]]
            }
            insert(focus.title, focus, at: daysAgo(d, hour: d % 2 == 0 ? 18 : 7), warmUpMinutes: 5, lifts: lifts, in: context)
        }

        // A lower-body session given up after the warm-up (it shows as not finished).
        let gaveUp = WorkoutSessionRecord(plannedSessionID: nil, title: "Lower body", focus: .lower, startedAt: daysAgo(37), isDemo: true)
        context.insert(gaveUp)
        gaveUp.status = .abandoned
        gaveUp.endedAt = gaveUp.startedAt.addingTimeInterval(9 * 60)

        // Easy walks with one timed set, as a live session records them.
        for (d, minutes) in [(1, 32), (8, 25), (15, 40), (22, 28), (29, 35), (43, 22), (50, 30), (57, 20)] {
            let walk = WorkoutSessionRecord(plannedSessionID: nil, title: "Easy walk", focus: .walk,
                                            startedAt: daysAgo(d, hour: 8), isDemo: true)
            context.insert(walk)
            let set = WorkoutSetRecord(exerciseID: "easy-walk", exerciseOrder: 0, setIndex: 0, prescribedRepsLow: nil,
                                       prescribedRepsHigh: nil, prescribedLoadKg: nil, prescribedDurationSeconds: 20 * 60,
                                       restSeconds: 0, isDemo: true)
            context.insert(set)
            set.session = walk
            set.actualDurationSeconds = minutes * 60
            set.status = .done
            set.completedAt = walk.startedAt.addingTimeInterval(Double(minutes) * 60)
            walk.endedAt = set.completedAt
            walk.status = .completed
        }

        // Logged by hand: runs and yoga, energy estimated.
        let logged: [(Int, ExerciseActivity, Int, Double)] = [
            (5, .run, 24, 290), (12, .run, 20, 240), (19, .run, 26, 310), (26, .run, 18, 215), (40, .run, 15, 180),
            (47, .run, 16, 190), (54, .run, 14, 165),
            (3, .yoga, 30, 95), (10, .yoga, 40, 120), (24, .yoga, 30, 95), (38, .yoga, 20, 60), (52, .yoga, 30, 95),
        ]
        for (d, activity, minutes, kcal) in logged {
            context.insert(WorkoutSessionRecord.logged(activity, start: daysAgo(d, hour: 7), minutes: minutes,
                                                       energyKcal: kcal, isDemo: true))
        }

        RecoveryDemo.seed(in: context, now: now)
        try? context.save()
    }

    /// (exercise, sets as (reps, kg, rpe)).
    private typealias Lift = (id: String, sets: [(Int, Double?, Double)])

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
