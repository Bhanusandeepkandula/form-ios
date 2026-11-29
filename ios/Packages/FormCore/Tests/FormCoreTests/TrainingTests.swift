import Foundation
import Testing
@testable import FormCore

private func gymInput(_ clearance: ClearanceStatus = .cleared, week: Int = 0, experience: TrainingExperience = .new,
                      minutes: Int = 30, days: Set<TrainingWeekday> = Set(TrainingWeekday.allCases),
                      injuries: Set<InjuryArea> = [], environment: TrainingEnvironment = .gym, weight: Double? = 150) -> TrainingInput {
    TrainingInput(experience: experience, clearance: clearance, environment: environment, availableDays: days,
                  minutesPerSession: minutes, injuries: injuries, weekIndex: week, bodyWeightKg: weight)
}

private func set(_ reps: Int?, _ kg: Double?, rpe: Double? = 7, pain: Bool = false, status: WorkoutSetStatus = .done,
                 low: Int? = 10, high: Int? = 12) -> WorkoutSetResult {
    WorkoutSetResult(targetRepsLow: low, targetRepsHigh: high, reps: reps, loadKg: kg, rpe: rpe, pain: pain, status: status)
}

private func performance(_ id: String, day: Int, _ sets: [WorkoutSetResult]) -> ExercisePerformance {
    ExercisePerformance(exerciseID: id, date: Date(timeIntervalSince1970: Double(day) * 86_400), prescribedSets: sets.count, sets: sets)
}

@Suite("Exercise library")
struct ExerciseLibraryTests {
    @Test func hasAboutThirtyFiveUniqueExercises() {
        #expect(ExerciseLibrary.all.count >= 35)
        #expect(Set(ExerciseLibrary.all.map(\.id)).count == ExerciseLibrary.all.count)
    }

    @Test func everyReferenceResolves() {
        for e in ExerciseLibrary.all {
            for id in e.alternativeIDs + [e.progressionID, e.regressionID].compactMap({ $0 }) {
                #expect(ExerciseLibrary.exercise(id) != nil, "\(e.id) points to missing \(id)")
                #expect(id != e.id)
            }
        }
    }

    @Test func everyExerciseHasCuesSafetyAndJointNotes() {
        for e in ExerciseLibrary.all {
            #expect(!e.cues.isEmpty, "\(e.id) has no cues")
            #expect(!e.safety.isEmpty, "\(e.id) has no safety note")
            #expect(!e.jointNotes.isEmpty, "\(e.id) has no joint note")
            #expect(!e.primaryMuscles.isEmpty)
            #expect(e.prescription.sets >= 1)
        }
    }

    @Test func noRunningOrJumping() {
        for e in ExerciseLibrary.all {
            let words = Set((e.id + " " + e.name).lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
            #expect(words.isDisjoint(with: ["run", "running", "jog", "jogging", "jump", "jumping", "burpee", "sprint"]), "\(e.id)")
        }
    }

    @Test func externalLoadHasAnIncrementAndMachinesFlagWeightLimits() {
        for e in ExerciseLibrary.all where e.loadType == .external {
            #expect((e.loadIncrementKg ?? 0) > 0, "\(e.id) needs a load step")
        }
        for e in ExerciseLibrary.all where e.equipment.contains(.machine) || e.equipment.contains(.treadmill) || e.equipment.contains(.bike) {
            #expect(e.checkWeightLimit, "\(e.id) should flag the equipment weight rating")
        }
    }

    @Test func copyFollowsTheRules() {
        for e in ExerciseLibrary.all {
            for line in e.cues + e.safety + [e.jointNotes, e.name] {
                #expect(!line.contains("—"), "em dash in \(e.id)")
                #expect(line.first?.isUppercase == true || line.first?.isNumber == true, "sentence case in \(e.id)")
            }
        }
    }
}

@Suite("Program generator")
struct ProgramGeneratorTests {
    @Test func notClearedIsWalkingAndGentleMobilityOnly() throws {
        let week = ProgramGenerator.week(gymInput(.notYet, weight: 150))
        #expect(week.strengthSessionCount == 0)
        #expect(week.notes.contains(.notCleared))
        for e in week.sessions.flatMap(\.exercises) {
            let ex = try #require(e.exercise)
            #expect(ex.kind == .cardio || ex.kind == .mobility)
            #expect(ex.difficulty == .gentle)
        }
        // Week one walks match the onboarding preview: 15 minutes each.
        let walks = week.sessions.filter { $0.focus == .walk }
        #expect(walks.count == 4)
        #expect(walks.allSatisfy { $0.activeMinutes == 15 })
        #expect(week.session(on: .sunday)?.focus == .rest)
    }

    @Test func clearedWeekOneFollowsTheBriefTemplate() {
        let week = ProgramGenerator.week(gymInput())
        let focus = week.sessions.map(\.focus)
        #expect(focus == [.upper, .easyCardio, .lower, .recovery, .easyCardio, .easyCardio, .rest])
        #expect(week.strengthSessionCount == 2)
        #expect(week.notes.contains(.startLight))
        // 1 light set per exercise to start.
        for s in week.sessions where s.focus.isStrength {
            #expect(s.exercises.count >= 2)
            #expect(s.exercises.allSatisfy { $0.sets == 1 })
        }
    }

    @Test func fridayBecomesFullBodyAfterTheFirstMonth() {
        let week = ProgramGenerator.week(gymInput(week: 4))
        #expect(week.session(on: .friday)?.focus == .fullBody)
        #expect(week.strengthSessionCount == 3)
        let lifts = week.sessions.filter(\.focus.isStrength).flatMap(\.exercises).filter { $0.exercise?.kind == .strength }
        #expect(lifts.allSatisfy { $0.sets == 2 })
        // Every strength session opens with a logged warm-up.
        #expect(week.sessions.filter(\.focus.isStrength).allSatisfy { $0.exercises.first?.exercise?.kind == .cardio })
    }

    @Test func activeMinutesBuildTo150ByMonthThree() {
        let totals = (0...12).map { ProgramGenerator.week(gymInput(week: $0, minutes: 60)).plannedActiveMinutes }
        #expect(totals.first! <= 60)
        #expect(zip(totals, totals.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(totals.last! >= 150)
        #expect(ProgramGenerator.targetActiveMinutes(week: 0) == 60)
        #expect(ProgramGenerator.targetActiveMinutes(week: 12) == 150)
        #expect(ProgramGenerator.targetActiveMinutes(week: 40) == 150)
    }

    @Test func strengthNeverLandsOnBackToBackDays() {
        for week in [0, 4, 12] {
            for days in [Set<TrainingWeekday>([.monday, .tuesday, .wednesday]), [.tuesday, .wednesday, .thursday, .friday], [.saturday, .sunday]] {
                let plan = ProgramGenerator.week(gymInput(week: week, days: days))
                let strengthDays = plan.sessions.filter(\.focus.isStrength).map(\.weekday.rawValue)
                #expect(zip(strengthDays, strengthDays.dropFirst()).allSatisfy { $1 - $0 >= 2 }, "\(strengthDays)")
                #expect(plan.sessions.filter { !days.contains($0.weekday) }.allSatisfy { $0.focus == .rest })
            }
        }
    }

    @Test func unavailableMondayMovesUpperBodyToSunday() {
        let all = Set(TrainingWeekday.allCases).subtracting([.monday])
        let week = ProgramGenerator.week(gymInput(days: all))
        #expect(week.session(on: .monday)?.focus == .rest)
        #expect(week.session(on: .sunday)?.focus == .upper)
        #expect(week.strengthSessionCount == 2)
    }

    @Test func fewerDaysDropsSessionsWithoutDoubling() {
        let week = ProgramGenerator.week(gymInput(week: 4, days: [.monday, .wednesday, .friday]))
        #expect(week.notes.contains(.fewerDaysAvailable))
        #expect(week.strengthSessionCount == 3)
        #expect(week.sessions.filter { $0.focus != .rest }.count == 3)
    }

    @Test func injuriesSwapOutExercisesThatLoadThatArea() {
        let knees = ProgramGenerator.week(gymInput(week: 6, minutes: 60, injuries: [.knee]))
        #expect(knees.notes.contains(.injuryAdjusted))
        for e in knees.sessions.flatMap(\.exercises) {
            #expect(!(e.exercise?.avoidWith.contains(.knee) ?? false), "\(e.exerciseID)")
        }
        let shoulders = ProgramGenerator.week(gymInput(week: 6, minutes: 60, injuries: [.shoulder]))
        let ids = shoulders.sessions.flatMap(\.exercises).map(\.exerciseID)
        #expect(!ids.contains("shoulder-press-machine"))
        #expect(!ids.contains("lat-pulldown"))
    }

    @Test func homePlanUsesNoGymEquipment() throws {
        let gymOnly: Set<ExerciseEquipment> = [.machine, .cable, .treadmill, .bike, .elliptical, .pool]
        let week = ProgramGenerator.week(gymInput(week: 6, environment: .home))
        for e in week.sessions.flatMap(\.exercises) {
            let ex = try #require(e.exercise)
            #expect(ex.environments.contains(.home), "\(ex.id)")
            #expect(Set(ex.equipment).isDisjoint(with: gymOnly) || ex.equipment.count > 1, "\(ex.id)")
        }
    }

    @Test func noFloorWorkOrIntermediateExercisesEarly() throws {
        let week = ProgramGenerator.week(gymInput(week: 2, environment: .home))
        for e in week.sessions.flatMap(\.exercises) {
            let ex = try #require(e.exercise)
            #expect(!ex.needsFloor)
            #expect(ex.difficulty != .intermediate)
        }
    }

    @Test func equipmentWeightLimitIsFlaggedForLargerBodies() {
        let heavy = ProgramGenerator.week(gymInput(weight: 150))
        #expect(heavy.notes.contains(.checkEquipmentRatings))
        #expect(heavy.session(on: .monday)?.exercises.contains { $0.checkWeightLimit } == true)
        let light = ProgramGenerator.week(gymInput(weight: 70))
        #expect(!light.notes.contains(.checkEquipmentRatings))
        #expect(light.sessions.flatMap(\.exercises).allSatisfy { !$0.checkWeightLimit })
    }

    @Test func restrictedClearanceStaysGentleAndNeverProgresses() throws {
        let week = ProgramGenerator.week(gymInput(.restricted))
        #expect(week.notes.contains(.restricted))
        for s in week.sessions where s.focus.isStrength {
            #expect(!s.progressionAllowed)
            #expect(s.exercises.allSatisfy { $0.sets == 1 })
            for e in s.exercises {
                let ex = try #require(e.exercise)
                #expect(!ex.needsFloor && ex.difficulty <= .beginner)
            }
        }
    }

    @Test func shortSessionsKeepAtLeastThreeExercises() {
        let week = ProgramGenerator.week(gymInput(week: 8, minutes: 30))
        for s in week.sessions where s.focus.isStrength {
            let lifts = s.exercises.filter { $0.exercise?.kind == .strength }
            #expect(lifts.count >= 3, "\(s.weekday)")
            #expect(lifts.allSatisfy { $0.sets == 2 })
        }
        let long = ProgramGenerator.week(gymInput(week: 8, minutes: 60))
        #expect(long.sessions.filter(\.focus.isStrength).flatMap(\.exercises).contains { $0.sets == 3 })
    }

    @Test func sameInputSameWeek() {
        #expect(ProgramGenerator.week(gymInput(week: 5)) == ProgramGenerator.week(gymInput(week: 5)))
    }

    @Test func weekdayConversionIsMondayFirst() {
        #expect(TrainingWeekday(calendarWeekday: 1) == .sunday)
        #expect(TrainingWeekday(calendarWeekday: 2) == .monday)
        #expect(TrainingWeekday(calendarWeekday: 7) == .saturday)
    }
}

@Suite("Progression")
struct ProgressionTests {
    let legPress = ExerciseLibrary.exercise("leg-press")!

    @Test func increasesOnlyAfterTwoGoodSessions() {
        let good = [set(12, 60), set(12, 60)]
        let one = TrainingProgression.decide(exercise: legPress, history: [performance("leg-press", day: 1, good)],
                                             readiness: .normal, clearance: .cleared)
        #expect(one.action == .hold)
        #expect(one.reasons == [.needsSecondSession])
        #expect(one.suggestedLoadKg == 60)

        let two = TrainingProgression.decide(exercise: legPress,
                                             history: [performance("leg-press", day: 1, good), performance("leg-press", day: 3, good)],
                                             readiness: .normal, clearance: .cleared)
        #expect(two.action == .increaseLoad(fromKg: 60, toKg: 65))
        #expect(two.suggestedLoadKg == 65)
    }

    @Test func missedRepsHighEffortOrMissingEffortHold() {
        let good = performance("leg-press", day: 1, [set(12, 60), set(12, 60)])
        let missed = performance("leg-press", day: 3, [set(12, 60), set(11, 60)])
        let hard = performance("leg-press", day: 3, [set(12, 60), set(12, 60, rpe: 9)])
        let unrated = performance("leg-press", day: 3, [set(12, 60, rpe: nil), set(12, 60)])
        let skipped = performance("leg-press", day: 3, [set(12, 60), set(nil, nil, status: .skipped)])
        func decide(_ p: ExercisePerformance) -> ProgressionDecision {
            TrainingProgression.decide(exercise: legPress, history: [good, p], readiness: .good, clearance: .cleared)
        }
        #expect(decide(missed).reasons == [.repsMissed])
        #expect(decide(hard).reasons == [.effortTooHigh])
        #expect(decide(unrated).reasons == [.effortNotRecorded])
        #expect(decide(skipped).reasons == [.repsMissed])
        for p in [missed, hard, unrated, skipped] { #expect(!decide(p).allowsIncrease) }
    }

    @Test func painDeloadsAndStopsProgression() {
        let good = performance("leg-press", day: 1, [set(12, 60), set(12, 60)])
        let pain = performance("leg-press", day: 3, [set(12, 60), set(12, 60, pain: true)])
        let d = TrainingProgression.decide(exercise: legPress, history: [good, pain], readiness: .good, clearance: .cleared)
        #expect(d.action == .deload(toKg: 50, sets: 1))
        #expect(d.reasons == [.painReported])

        // Pain in the session before also blocks an increase.
        let after = performance("leg-press", day: 5, [set(12, 50), set(12, 50)])
        let held = TrainingProgression.decide(exercise: legPress, history: [good, pain, after], readiness: .good, clearance: .cleared)
        #expect(held.action == .hold)
        #expect(held.reasons == [.painInRecentSession])
    }

    @Test func poorRecoveryDeloads() {
        let good = [set(12, 60), set(12, 60)]
        let d = TrainingProgression.decide(exercise: legPress,
                                           history: [performance("leg-press", day: 1, good), performance("leg-press", day: 3, good)],
                                           readiness: .low, clearance: .cleared)
        #expect(d.reasons == [.poorRecovery])
        #expect(d.suggestedSets == 1)
        #expect(!d.allowsIncrease)
    }

    @Test func clearanceGatesProgression() {
        let good = [set(12, 60), set(12, 60)]
        let history = [performance("leg-press", day: 1, good), performance("leg-press", day: 3, good)]
        #expect(TrainingProgression.decide(exercise: legPress, history: history, readiness: .good, clearance: .restricted).reasons == [.clinicianLimits])
        #expect(TrainingProgression.decide(exercise: legPress, history: history, readiness: .good, clearance: .notYet).reasons == [.notCleared])
    }

    @Test func bodyweightAdvancesToTheNextExercise() {
        let wall = ExerciseLibrary.exercise("wall-push-up")!
        let good = [set(12, nil, low: 8), set(12, nil, low: 8)]
        let d = TrainingProgression.decide(exercise: wall,
                                           history: [performance("wall-push-up", day: 1, good), performance("wall-push-up", day: 2, good)],
                                           readiness: .normal, clearance: .cleared)
        #expect(d.action == .advance(toExerciseID: "counter-push-up"))
    }

    @Test func noHistoryStartsLight() {
        let d = TrainingProgression.decide(exercise: legPress, history: [], readiness: nil, clearance: .cleared)
        #expect(d.reasons == [.noHistory])
        #expect(d.suggestedLoadKg == nil)
    }
}

@Suite("Adaptive events")
struct AdaptiveEventTests {
    @Test func missedWorkoutReschedulesWithoutDoubling() throws {
        let week = ProgramGenerator.week(gymInput())
        let upper = try #require(week.session(on: .monday))
        let target = WeekRebalancer.rescheduleTarget(for: upper.id, in: week, after: .monday)
        #expect(target == .sunday)

        let result = WeekRebalancer.apply(missed: upper.id, resolution: .reschedule, to: week, today: .monday)
        #expect(result.week.session(on: .monday)?.status == .missed)
        let sunday = try #require(result.week.session(on: .sunday))
        #expect(sunday.focus == .upper)
        #expect(sunday.status == .moved)
        #expect(sunday.movedFrom == .monday)
        #expect(sunday.totalSets == upper.totalSets)
        #expect(result.week.strengthSessionCount == week.strengthSessionCount)
        #expect(result.adjustments.first?.requiresConfirmation == true)
        #expect(result.adjustments.allSatisfy { !$0.changesFood })
    }

    @Test func droppedStrengthAddsAtMostOneSetToTwoExercises() throws {
        let week = ProgramGenerator.week(gymInput(week: 4))
        let upper = try #require(week.session(on: .monday))
        let friday = try #require(week.session(on: .friday))
        let result = WeekRebalancer.apply(missed: upper.id, resolution: .drop, to: week, today: .monday)
        let after = try #require(result.week.session(on: .friday))
        #expect(result.week.session(on: .monday)?.status == .missed)
        #expect(after.totalSets - friday.totalSets <= 2)
        #expect(after.totalSets < friday.totalSets + upper.totalSets)
        for (a, b) in zip(after.exercises, friday.exercises) {
            #expect(a.sets - b.sets <= 1)
            #expect(a.sets <= WeekRebalancer.maxSetsPerExercise)
        }
        // Wednesday (lower body) is untouched.
        #expect(result.week.session(on: .wednesday) == week.session(on: .wednesday))
    }

    @Test func droppedCardioMovesOnlyALittleTime() throws {
        let week = ProgramGenerator.week(gymInput(week: 4, minutes: 60))
        let tuesday = try #require(week.session(on: .tuesday))
        let saturday = try #require(week.session(on: .saturday))
        let result = WeekRebalancer.apply(missed: tuesday.id, resolution: .drop, to: week, today: .tuesday)
        let after = try #require(result.week.session(on: .saturday))
        #expect(after.activeMinutes - saturday.activeMinutes <= WeekRebalancer.maxExtraCardioMinutes)
        #expect(after.activeMinutes < saturday.activeMinutes * 2)
        #expect(result.week.plannedActiveMinutes <= week.plannedActiveMinutes)
    }

    @Test func rescheduleWithNoRoomFallsBackToDrop() throws {
        let week = ProgramGenerator.week(gymInput(week: 4, days: [.monday, .wednesday, .friday]))
        let friday = try #require(week.session(on: .friday))
        let result = WeekRebalancer.apply(missed: friday.id, resolution: .reschedule, to: week, today: .friday)
        #expect(result.week.session(on: .friday)?.status == .missed)
        #expect(result.week.strengthSessionCount == 2)
        #expect(result.adjustments.first?.summary.contains("dropped") == true)
    }

    @Test func extraWorkoutIsCountedNotEatenBack() {
        let week = ProgramGenerator.week(gymInput(week: 4))
        let start = Date(timeIntervalSince1970: 1_000_000)
        let extra = ActivityRecord(id: "hk-1", start: start, end: start.addingTimeInterval(40 * 60), kind: .strength,
                                   sourceID: "com.apple.health", isFromFORM: false)
        let outcome = AdaptiveTraining.extraWorkout(extra, week: week, on: .tuesday)
        #expect(outcome.creditedMinutes == 40)
        #expect(!outcome.changesFood)
        #expect(outcome.adjustments.contains { $0.requiresConfirmation && $0.summary.contains("Wednesday") })

        let logged = ActivityRecord(id: "form-1", start: start.addingTimeInterval(60), end: start.addingTimeInterval(41 * 60),
                                    kind: .strength, sourceID: "app.form.coach", isFromFORM: true)
        let duplicate = AdaptiveTraining.extraWorkout(extra, week: week, on: .tuesday, alreadyLogged: [logged])
        #expect(duplicate.creditedMinutes == 0)
    }

    @Test func overlappingWorkoutsAreDeduplicatedPreferringFORM() {
        let start = Date(timeIntervalSince1970: 2_000_000)
        let hk = ActivityRecord(id: "hk", start: start, end: start.addingTimeInterval(3000), kind: .strength, sourceID: "watch", isFromFORM: false)
        let form = ActivityRecord(id: "form", start: start.addingTimeInterval(120), end: start.addingTimeInterval(2800), kind: .strength,
                                  sourceID: "app.form.coach", isFromFORM: true)
        let later = ActivityRecord(id: "walk", start: start.addingTimeInterval(7200), end: start.addingTimeInterval(9000), kind: .cardio,
                                   sourceID: "watch", isFromFORM: false)
        let kept = AdaptiveTraining.deduplicate([hk, form, later])
        #expect(kept.map(\.id) == ["form", "walk"])
    }

    @Test func fourHoursSleepProposesALighterSessionAndKeepsFood() throws {
        let readiness = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 4 * 3600))
        #expect(readiness.level == .low)
        #expect(readiness.proposal == .lighter)
        #expect(!readiness.changesFood)

        let week = ProgramGenerator.week(gymInput(week: 4))
        let upper = try #require(week.session(on: .monday))
        let proposal = SessionAdjuster.propose(for: upper, readiness: readiness)
        #expect(proposal.kind == .lighter)
        #expect(proposal.requiresConfirmation)
        #expect(!proposal.changesFood)
        #expect(!proposal.session.progressionAllowed)
        #expect(proposal.session.totalSets < upper.totalSets)
        #expect(proposal.session.exercises.allSatisfy { $0.sets >= 1 })
        #expect(proposal.reasons.contains { $0.contains("under 5 hours") })

        let tuesday = try #require(week.session(on: .tuesday))
        let lighterCardio = SessionAdjuster.propose(for: tuesday, readiness: readiness).session
        #expect(lighterCardio.minutes < tuesday.minutes)
        #expect(lighterCardio.minutes >= 10)
    }

    @Test func goodReadinessKeepsThePlan() throws {
        let week = ProgramGenerator.week(gymInput(week: 4))
        let upper = try #require(week.session(on: .monday))
        let readiness = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 8 * 3600, fatigue: 2))
        let proposal = SessionAdjuster.propose(for: upper, readiness: readiness)
        #expect(proposal.kind == .asPlanned)
        #expect(proposal.session == upper)
    }

    @Test func emergencySymptomsEndTheSessionWithTheUrgentCareLine() {
        for kind in [PainKind.chestPain, .faintness, .severeBreathlessness] {
            let r = TrainingSafety.response(to: kind)
            #expect(r.endSession && r.showUrgentCare && r.stopsProgression)
            #expect(r.message.contains(TrainingSafety.urgentCareLine))
        }
        let joint = TrainingSafety.response(to: .jointOrMuscle)
        #expect(joint.stopExercise && !joint.endSession && joint.stopsProgression)
    }
}

@Suite("Volume and summary")
struct WorkoutVolumeTests {
    @Test func externalLoadIsRepsTimesKilograms() {
        let v = WorkoutMath.volume(exerciseID: "leg-press", loadType: .external, prescribedSets: 3,
                                   sets: [set(12, 60), set(10, 60), set(nil, nil, status: .skipped)])
        #expect(v.loadVolumeKg == 1320)
        #expect(v.totalReps == 22)
        #expect(v.doneSets == 2)
        #expect(v.skippedSets == 1)
        #expect(v.topLoadKg == 60)
    }

    @Test func bodyweightCountsRepsWithoutInventingLoad() {
        let v = WorkoutMath.volume(exerciseID: "sit-to-stand", loadType: .bodyweight, prescribedSets: 2,
                                   sets: [set(8, nil), set(7, nil)])
        #expect(v.loadVolumeKg == nil)
        #expect(v.totalReps == 15)
        #expect(v.volumeNote == "Bodyweight, counted in reps")
    }

    @Test func missingLoadIsNilNotZero() {
        let v = WorkoutMath.volume(exerciseID: "leg-press", loadType: .external, prescribedSets: 1, sets: [set(10, nil)])
        #expect(v.loadVolumeKg == nil)
        #expect(v.volumeNote == "No load logged")
    }

    @Test func timedWorkCountsSeconds() {
        let walk = WorkoutSetResult(targetDurationSeconds: 900, durationSeconds: 960, status: .done)
        let v = WorkoutMath.volume(exerciseID: "easy-walk", loadType: .timed, prescribedSets: 1, sets: [walk])
        #expect(v.totalSeconds == 960)
        #expect(v.loadVolumeKg == nil)
    }

    @Test func summaryAddsOnlyTrackedLoadAndFindsPersonalBests() {
        let logs = [
            WorkoutMath.ExerciseLog(exerciseID: "leg-press", loadType: .external, prescribedSets: 2, sets: [set(12, 65), set(12, 65)]),
            WorkoutMath.ExerciseLog(exerciseID: "sit-to-stand", loadType: .bodyweight, prescribedSets: 2, sets: [set(10, nil), set(9, nil)]),
        ]
        let history: [String: [[WorkoutSetResult]]] = [
            "leg-press": [[set(12, 60), set(12, 60)]],
            "sit-to-stand": [[set(8, nil), set(8, nil)]],
        ]
        let s = WorkoutMath.summary(logs, durationSeconds: 1800, history: history)
        #expect(s.totalLoadVolumeKg == 1560)
        #expect(s.doneSets == 4)
        #expect(s.prescribedSets == 4)
        #expect(s.personalBests.contains(PersonalBest(exerciseID: "leg-press", kind: .heaviestLoad, value: 65, previous: 60)))
        #expect(s.personalBests.contains { $0.exerciseID == "sit-to-stand" && $0.kind == .mostReps && $0.value == 10 })

        let bodyweightOnly = WorkoutMath.summary([logs[1]], durationSeconds: nil)
        #expect(bodyweightOnly.totalLoadVolumeKg == nil)
    }

    @Test func personalBestsNeedHistoryAndIgnorePainSets() {
        #expect(WorkoutMath.personalBests(exerciseID: "leg-press", loadType: .external, current: [set(12, 80)], history: []).isEmpty)
        let painOnly = WorkoutMath.personalBests(exerciseID: "leg-press", loadType: .external,
                                                 current: [set(12, 80, pain: true)], history: [[set(12, 60)]])
        #expect(painOnly.isEmpty)
    }

    @Test func clockSubtractsPauses() {
        let start = Date(timeIntervalSince1970: 0)
        let now = start.addingTimeInterval(1200)
        #expect(WorkoutClock.elapsed(startedAt: start, now: now, pausedSeconds: 300, pausedAt: nil) == 900)
        // While paused, the clock stands still at the pause moment.
        let pausedAt = start.addingTimeInterval(1000)
        #expect(WorkoutClock.elapsed(startedAt: start, now: now, pausedSeconds: 300, pausedAt: pausedAt) == 700)
        #expect(WorkoutClock.resume(pausedSeconds: 300, pausedAt: pausedAt, now: now) == 500)
        #expect(WorkoutClock.text(65) == "1:05")
        #expect(WorkoutClock.text(3725) == "1:02:05")
    }
}
