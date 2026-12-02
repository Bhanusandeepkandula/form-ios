import Testing
import Foundation
@testable import FormCore

@Suite("Daily energy target")
struct DailyEnergyTargetTests {
    private let plan = ValueRange(2_000, 2_200)

    private func workout(_ title: String, minutes: Double, kcal: Double?) -> ExerciseEntry {
        ExerciseEntry(id: title, title: title, activity: .walk, start: .now, minutes: minutes, energyKcal: kcal)
    }

    @Test func aWorkoutAddsHalfItsEnergyWhenTheLevelLeavesTrainingOut() {
        let t = DailyEnergyTarget.make(plan: plan, activity: .sedentary, workouts: [workout("Run", minutes: 40, kcal: 364)])
        #expect(t.workoutAllowance == 180) // 182 rounded to 10
        #expect(t.calories == ValueRange(2_180, 2_380))
        #expect(t.reason == "+180 kcal today for your 40 min run, half of what it burned.")
    }

    @Test func severalWorkoutsAddUp() {
        let t = DailyEnergyTarget.make(plan: plan, activity: .light,
                                       workouts: [workout("Run", minutes: 30, kcal: 300), workout("Yoga", minutes: 20, kcal: 100)])
        #expect(t.workoutAllowance == 200)
        #expect(t.reason.contains("your 50 min of exercise"))
    }

    @Test func higherLevelsNeverCountTrainingTwice() {
        for level in [ActivityLevel.moderate, .active, .veryActive] {
            let t = DailyEnergyTarget.make(plan: plan, activity: level, workouts: [workout("Run", minutes: 40, kcal: 400)])
            #expect(t.calories == plan)
            #expect(t.workoutAllowance == 0)
            #expect(t.reason.contains("already counts your training"))
        }
    }

    @Test func noWorkoutOrNoEnergyLeavesThePlan() {
        let none = DailyEnergyTarget.make(plan: plan, activity: .sedentary, workouts: [])
        #expect(none.calories == plan)
        #expect(none.reason.contains("A workout today adds half"))
        let unknown = DailyEnergyTarget.make(plan: plan, activity: .sedentary, workouts: [workout("Walk", minutes: 30, kcal: nil)])
        #expect(unknown.calories == plan)
        let unset = DailyEnergyTarget.make(plan: plan, activity: nil, workouts: [])
        #expect(unset.reason == "Your daily range from your plan.")
    }
}
