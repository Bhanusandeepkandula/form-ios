import Foundation
import Testing
@testable import FormCore

private let utc = Calendar.gregorianUTC

/// 2026-12-07 is a Monday.
private func day(_ d: Int, _ hour: Int = 18) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
}

private func workout(_ date: Date, kg: Double? = nil, minutes: Int = 0, muscles: Set<MuscleGroup> = [], strength: Bool = true) -> CompletedWorkout {
    CompletedWorkout(date: date, loadVolumeKg: kg, activeMinutes: minutes, muscles: muscles, isStrength: strength)
}

private func plan(week: Int = 0) -> WeekPlan {
    ProgramGenerator.week(TrainingInput(clearance: .cleared, weekIndex: week, bodyWeightKg: 90))
}

private func input(_ workouts: [CompletedWorkout] = [], week: WeekPlan = plan(), today: TrainingWeekday = .wednesday,
                   done: Set<String> = [], readiness: ReadinessAssessment? = nil,
                   performances: [String: [ExercisePerformance]] = [:], now: Date = day(9, 12)) -> TrainingInsightInput {
    TrainingInsightInput(workouts: workouts, week: week, today: today, completedPlannedIDs: done, readiness: readiness,
                         performances: performances, clearance: .cleared, now: now)
}

private func lowReadiness() -> ReadinessAssessment {
    Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 4 * 3600, fatigue: 4))
}

private func pressSession(_ d: Int, kg: Double, rpe: Double = 7) -> ExercisePerformance {
    let sets = (0..<2).map { _ in WorkoutSetResult(targetRepsLow: 10, targetRepsHigh: 12, targetLoadKg: kg, reps: 12, loadKg: kg, rpe: rpe) }
    return ExercisePerformance(exerciseID: "chest-press-machine", date: day(d), prescribedSets: 2, sets: sets)
}

@Suite("Training insights")
struct TrainingInsightsTests {
    @Test func weeklyTotalsHaveOneEntryPerWeekEndingThisWeek() {
        let totals = TrainingInsights.weeklyTotals([workout(day(1), kg: 1000, minutes: 10), workout(day(8), kg: 500),
                                                    workout(day(9), kg: 300, minutes: 20)],
                                                   weeks: 3, asOf: day(9), calendar: utc)
        #expect(totals.count == 3)
        #expect(totals.last?.weekStart == utc.date(from: DateComponents(year: 2026, month: 12, day: 7)))
        #expect(totals.map(\.sessions) == [0, 1, 2])
        #expect(totals.last?.loadVolumeKg == 800)
        #expect(totals.last?.activeMinutes == 20)
    }

    @Test func tooFewWorkoutsAsksForMoreData() {
        let result = TrainingInsights.make(input([workout(day(8), kg: 400)]), calendar: utc)
        let card = result.first { $0.rule == .needMoreData }
        #expect(card?.evidence == "1 of 2 logged")
        #expect(!result.contains { $0.rule == .volumeUp || $0.rule == .volumeDown })
    }

    @Test func volumeUpWeekOverWeek() {
        let w = [workout(day(1), kg: 1000), workout(day(8), kg: 1200)]
        let card = TrainingInsights.make(input(w), calendar: utc).first { $0.rule == .volumeUp }
        #expect(card?.headline == "Volume up 20%, hold this pace")
        #expect(card?.kind == .good)
        #expect(card?.action == .openHistory)
        #expect(card?.series.count == 6)
    }

    @Test func volumeDownAndSteady() {
        let down = TrainingInsights.make(input([workout(day(1), kg: 1000), workout(day(8), kg: 700)]), calendar: utc)
        #expect(down.first { $0.rule == .volumeDown }?.headline == "Volume down 30% this week")
        let steady = TrainingInsights.make(input([workout(day(1), kg: 1000), workout(day(8), kg: 1050)]), calendar: utc)
        #expect(steady.contains { $0.rule == .volumeSteady })
    }

    @Test func noVolumeCardWithoutLoadInBothWeeks() {
        let result = TrainingInsights.make(input([workout(day(8), kg: 1000), workout(day(9), kg: 900)]), calendar: utc)
        #expect(!result.contains { [.volumeUp, .volumeDown, .volumeSteady].contains($0.rule) })
    }

    @Test func liftReadyToProgressAfterTwoCleanSessions() {
        let perf = ["chest-press-machine": [pressSession(2, kg: 30), pressSession(7, kg: 30)]]
        let card = TrainingInsights.make(input(performances: perf), calendar: utc).first { $0.rule == .readyToProgress }
        #expect(card?.headline == "Seated chest press up to 32.5 kg")
        #expect(card?.series == [30, 30, 32.5])
        #expect(card?.action == .openExercise(id: "chest-press-machine"))
    }

    @Test func noProgressWhenEffortHighOrReadinessLowOrStale() {
        let hard = ["chest-press-machine": [pressSession(2, kg: 30, rpe: 9), pressSession(7, kg: 30, rpe: 9)]]
        #expect(!TrainingInsights.make(input(performances: hard), calendar: utc).contains { $0.rule == .readyToProgress })
        let clean = ["chest-press-machine": [pressSession(2, kg: 30), pressSession(7, kg: 30)]]
        #expect(!TrainingInsights.make(input(readiness: lowReadiness(), performances: clean), calendar: utc)
            .contains { $0.rule == .readyToProgress })
        let later = utc.date(byAdding: .day, value: 30, to: day(9))!
        #expect(!TrainingInsights.make(input(performances: clean, now: later), calendar: utc).contains { $0.rule == .readyToProgress })
    }

    @Test func muscleNotTrainedForSevenDaysIsFlagged() {
        let w = [workout(day(1), kg: 500, muscles: [.quads, .glutes]), workout(day(8), kg: 500, muscles: [.chest, .back])]
        let card = TrainingInsights.make(input(w), calendar: utc).first { $0.rule == .muscleGap }
        #expect(card?.evidence == "Last trained 8 days ago")
        // Glutes and quads tie at 8 days; the stable pick is the first by name.
        #expect(card?.headline == "Train glutes next")
        #expect(card?.action == .openLibrary(.glutes))
    }

    @Test func noMuscleGapWhenEverythingIsRecent() {
        let w = [workout(day(5), kg: 500, muscles: [.quads]), workout(day(8), kg: 500, muscles: [.chest])]
        #expect(!TrainingInsights.make(input(w), calendar: utc).contains { $0.rule == .muscleGap })
    }

    @Test func lowReadinessOnATrainingDayLeadsWithLighter() {
        let result = TrainingInsights.make(input(today: .monday, readiness: lowReadiness(), now: day(7, 9)), calendar: utc)
        #expect(result.first?.rule == .readinessLow)
        #expect(result.first?.action == .lighterSession)
        #expect(result.first?.evidence.hasPrefix("Slept 4 h") == true)
    }

    @Test func lowReadinessOnARestDayIsQuiet() {
        let result = TrainingInsights.make(input(today: .sunday, readiness: lowReadiness(), now: day(13, 9)), calendar: utc)
        #expect(!result.contains { $0.rule == .readinessLow })
    }

    @Test func unresolvedMissedSessionComesBeforeOnTrack() {
        let week = plan()
        let monday = week.session(on: .monday)!
        let tuesday = week.session(on: .tuesday)!
        let behind = TrainingInsights.make(input(week: week, today: .wednesday, done: [tuesday.id]), calendar: utc)
        let card = behind.first { $0.rule == .behindPlan }
        #expect(card?.headline == "Move or drop 1 missed session")
        #expect(card?.action == .reviewMissed(sessionID: monday.id))
        let onTrack = TrainingInsights.make(input(week: week, today: .wednesday, done: [monday.id, tuesday.id]), calendar: utc)
        #expect(onTrack.contains { $0.rule == .onTrack })
        #expect(!onTrack.contains { $0.rule == .behindPlan })
    }

    @Test func wholeWeekDone() {
        let week = plan()
        let all = Set(week.sessions.filter(\.isTrainingDay).map(\.id))
        let card = TrainingInsights.make(input(week: week, today: .sunday, done: all, now: day(13)), calendar: utc)
            .first { $0.rule == .weekDone }
        #expect(card?.evidence == "\(all.count) of \(all.count) sessions done")
    }

    @Test func sortedByPriorityAndHeadlinesStayShort() {
        let w = [workout(day(1), kg: 1000, muscles: [.quads]), workout(day(8), kg: 1300, muscles: [.chest])]
        let perf = ["chest-press-machine": [pressSession(2, kg: 30), pressSession(7, kg: 30)]]
        let result = TrainingInsights.make(input(w, today: .wednesday, readiness: lowReadiness(), performances: perf), calendar: utc)
        #expect(result.map(\.priority) == result.map(\.priority).sorted(by: >))
        for card in result {
            #expect(card.headline.split(separator: " ").count <= 6, "\(card.headline)")
            #expect(!card.headline.contains(":"))
            #expect(!card.headline.contains("!"))
        }
    }
}
