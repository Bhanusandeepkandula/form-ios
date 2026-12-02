import Foundation

/// Today's calorie range and the one line that says why. Pure: nothing here reads a clock or storage.
///
/// The plan's range already holds everyday movement through the activity level. The two lower
/// levels ("Mostly sitting", "On my feet sometimes") leave training out, so today's workouts add
/// half of the energy they burned: watches overestimate it, and eating back about half is the
/// usual coaching advice. Higher levels already count training, so adding it would count the same
/// exercise twice; the range stays and the reason says so.
public struct DailyEnergyTarget: Sendable, Equatable {
    /// The range to eat in today.
    public var calories: ValueRange
    /// kcal added for today's workouts, 0 when none.
    public var workoutAllowance: Double
    /// One plain sentence: what the range is and why it moved, or why it didn't.
    public var reason: String

    /// The share of a workout's energy that is added back.
    public static let workoutShare = 0.5

    public static func make(plan: ValueRange, activity: ActivityLevel?, workouts: [ExerciseEntry]) -> Self {
        let burned = workouts.compactMap(\.energyKcal).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
        let counted = workouts.filter { ($0.energyKcal ?? 0) > 0 }
        let minutesTotal: Double = counted.map(\.minutes).reduce(0, +)
        let minutes = Int(minutesTotal.rounded())
        let leavesTrainingOut = activity == .sedentary || activity == .light
        let allowance = leavesTrainingOut ? Units.round(burned * workoutShare, toNearest: 10) : 0

        let reason: String
        if allowance > 0 {
            let named = workouts.count == 1 ? "your \(minutes) min \(workouts[0].title.lowercased())" : "your \(minutes) min of exercise"
            reason = "+\(Int(allowance)) kcal today for \(named), half of what it burned."
        } else if burned > 0 {
            reason = "Your activity level already counts your training, so today's range stays the same."
        } else if leavesTrainingOut {
            reason = "Your daily range from your plan. A workout today adds half of what it burns."
        } else {
            reason = "Your daily range from your plan."
        }
        return Self(calories: ValueRange(plan.lower + allowance, plan.upper + allowance),
                    workoutAllowance: allowance, reason: reason)
    }
}
