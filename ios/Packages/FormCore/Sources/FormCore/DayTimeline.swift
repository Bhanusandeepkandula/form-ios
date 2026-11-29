import Foundation

// Today's shape as time slots: meals at their usual times, the workout if there is one, where
// "now" sits in the day, the next slot, the greeting and today's one goal. Pure, so the Today
// screen only draws what comes out of here. Times are minutes since local midnight.

/// One block on today's timeline: a meal slot or the workout.
public struct DaySlot: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable, Hashable {
        case meal(MealSlot)
        case workout
    }

    public enum State: String, Sendable, Equatable {
        /// Eaten, or the workout is finished.
        case done
        /// On the plan, not done yet.
        case planned
        /// Nothing planned or logged (a day with no plan shows its usual meal times).
        case open
        case skipped
    }

    public var kind: Kind
    public var title: String
    public var startMinutes: Int
    public var endMinutes: Int
    public var state: State

    public init(kind: Kind, title: String, startMinutes: Int, endMinutes: Int, state: State) {
        self.kind = kind; self.title = title
        self.startMinutes = startMinutes; self.endMinutes = max(endMinutes, startMinutes)
        self.state = state
    }

    public var id: String {
        switch kind {
        case .meal(let slot): "meal.\(slot.rawValue)"
        case .workout: "workout"
        }
    }

    public var meal: MealSlot? {
        if case .meal(let slot) = kind { return slot }
        return nil
    }

    public var isWorkout: Bool { kind == .workout }
    /// Planned or open: still ahead of the person today.
    public var isUpcoming: Bool { state == .planned || state == .open }
}

/// What Today knows about one meal slot.
public struct DayMealInput: Sendable, Equatable {
    public var slot: MealSlot
    public var title: String
    public var state: DaySlot.State

    public init(slot: MealSlot, title: String, state: DaySlot.State) {
        self.slot = slot; self.title = title; self.state = state
    }
}

/// Today's planned session, if it is a training day.
public struct DayWorkoutInput: Sendable, Equatable {
    public var title: String
    public var minutes: Int
    public var isDone: Bool
    /// Usual workout time. nil uses the reminder default (8 h after waking).
    public var startMinutes: Int?

    public init(title: String, minutes: Int, isDone: Bool, startMinutes: Int? = nil) {
        self.title = title; self.minutes = minutes; self.isDone = isDone; self.startMinutes = startMinutes
    }
}

/// The one goal Today puts in its goal card.
public struct DayGoal: Sendable, Equatable {
    public enum Topic: String, Sendable { case protein, energy, logging }
    public var topic: Topic
    public var symbol: String
    /// Six words or fewer.
    public var headline: String
    public var detail: String
    public var isDone: Bool
}

public enum DayTimeline {
    /// Minutes a meal block covers on the timeline.
    public static func windowMinutes(for slot: MealSlot) -> Int { slot == .snack ? 30 : 60 }

    /// Usual meal start times. Three meal reminder times (first, second, third) win when the
    /// person set them; otherwise times follow waking: +1 h, +5 h, +7.5 h (snack), +10 h.
    /// Snack sits halfway between lunch and dinner when reminders set the meals.
    public static func mealStarts(wakeMinutes: Int, mealReminders: [ReminderTime] = []) -> [MealSlot: Int] {
        let reminders = mealReminders.map(\.minutesSinceMidnight).sorted()
        var starts: [MealSlot: Int]
        if reminders.count >= 3 {
            let lunch = reminders[1], dinner = reminders[2]
            starts = [.breakfast: reminders[0], .lunch: lunch, .snack: lunch + (dinner - lunch) / 2, .dinner: dinner]
        } else {
            let wake = ((wakeMinutes % 1440) + 1440) % 1440
            starts = [.breakfast: wake + 60, .lunch: wake + 300, .snack: wake + 450, .dinner: wake + 600]
        }
        // Keep every block inside today, in slot order, without overlaps: each slot starts no
        // later than the time that still leaves room for the slots after it.
        var latest: [MealSlot: Int] = [:]
        var end = 1440
        for slot in MealSlot.allCases.reversed() {
            end -= windowMinutes(for: slot)
            latest[slot] = end
        }
        var earliest = 0
        for slot in MealSlot.allCases {
            let value = min(max(starts[slot] ?? 0, earliest), latest[slot] ?? 0)
            starts[slot] = value
            earliest = value + windowMinutes(for: slot)
        }
        return starts
    }

    /// Today's blocks in time order. With no meals at all, every slot shows as open so the
    /// timeline still has the day's shape. When nothing is planned any more and `nowMinutes` is
    /// given, slots with no log that have not ended yet show as open too (someone logging
    /// without a plan still has lunch ahead).
    public static func slots(meals: [DayMealInput], workout: DayWorkoutInput?, wakeMinutes: Int,
                             mealReminders: [ReminderTime] = [], nowMinutes: Int? = nil) -> [DaySlot] {
        let starts = mealStarts(wakeMinutes: wakeMinutes, mealReminders: mealReminders)
        var inputs = meals
        let logged = Set(meals.map(\.slot))
        let hasPlanned = meals.contains { $0.state == .planned }
        for slot in MealSlot.allCases where !logged.contains(slot) {
            let end = (starts[slot] ?? 0) + windowMinutes(for: slot)
            if meals.isEmpty || (!hasPlanned && nowMinutes.map { end > $0 } == true) {
                inputs.append(DayMealInput(slot: slot, title: slot.title, state: .open))
            }
        }
        var result: [DaySlot] = inputs.map { meal in
            let start = starts[meal.slot] ?? 0
            return DaySlot(kind: .meal(meal.slot), title: meal.title, startMinutes: start,
                           endMinutes: start + windowMinutes(for: meal.slot), state: meal.state)
        }
        if let workout {
            let wake = ((wakeMinutes % 1440) + 1440) % 1440
            let length = max(workout.minutes, 15)
            let start = min(max(workout.startMinutes ?? wake + 480, 0), 1440 - length)
            result.append(DaySlot(kind: .workout, title: workout.title, startMinutes: start, endMinutes: start + length,
                                  state: workout.isDone ? .done : .planned))
        }
        return result.sorted { ($0.startMinutes, $0.id) < ($1.startMinutes, $1.id) }
    }

    /// The first upcoming block that has not ended yet. If all of them have, the earliest
    /// planned one still waiting (a late lunch is still next), else the latest open slot (log
    /// dinner late). nil when nothing is left.
    public static func next(in slots: [DaySlot], nowMinutes: Int) -> DaySlot? {
        let upcoming = slots.filter(\.isUpcoming).sorted { $0.startMinutes < $1.startMinutes }
        if let current = upcoming.first(where: { $0.endMinutes > nowMinutes }) { return current }
        if let overdue = upcoming.first(where: { $0.state == .planned }) { return overdue }
        return upcoming.last
    }

    /// Where `nowMinutes` sits between two times, 0...1.
    public static func progress(nowMinutes: Int, from start: Int, to end: Int) -> Double {
        guard end > start else { return nowMinutes >= end ? 1 : 0 }
        return min(max(Double(nowMinutes - start) / Double(end - start), 0), 1)
    }

    /// The arc's ends: first meal start to last meal end, or wake to bedtime with no meals.
    public static func span(of slots: [DaySlot], wakeMinutes: Int, bedtimeMinutes: Int) -> (start: Int, end: Int) {
        let meals = slots.filter { $0.meal != nil }
        if let first = meals.map(\.startMinutes).min(), let last = meals.map(\.endMinutes).max(), last > first {
            return (first, last)
        }
        let wake = ((wakeMinutes % 1440) + 1440) % 1440
        var bed = ((bedtimeMinutes % 1440) + 1440) % 1440
        if bed <= wake { bed = 1440 }   // bedtime after midnight: the arc ends at midnight
        return (wake, bed)
    }

    /// Whole hours shown on the mini timeline: starts at the hour of `minutes`, `span` hours long,
    /// kept inside the day.
    public static func hourWindow(around minutes: Int, span: Int = 3) -> ClosedRange<Int> {
        let span = min(max(span, 1), 24)
        let start = min(max(minutes / 60, 0), 24 - span)
        return start...(start + span)
    }

    /// "Good morning" 5–11, "Good afternoon" 12–16, "Good evening" otherwise.
    public static func greeting(hour: Int) -> String {
        switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    /// Share of today's energy target eaten, toward the lower bound (can pass 1). Without a
    /// target, the share of today's eaten plus planned food. nil when there is nothing to measure.
    public static func energyProgress(eatenKcal: Double, plannedRemainingKcal: Double, target: ValueRange?) -> Double? {
        if let target, target.lower > 0 { return max(eatenKcal, 0) / target.lower }
        let total = eatenKcal + plannedRemainingKcal
        return total > 0 ? eatenKcal / total : nil
    }

    /// Each day's goal completion for the weekly bars: the mean of energy and protein progress
    /// toward their lower bounds, each capped at 1. Unlogged days stay nil, never zero. Without
    /// any target, a logged day counts as complete.
    public static func dayCompletion(_ day: IntakeDay, calorieTarget: ValueRange?, proteinTarget: ValueRange?) -> Double? {
        guard let kcal = day.kcal else { return nil }
        var parts: [Double] = []
        if let target = calorieTarget, target.lower > 0 { parts.append(min(max(kcal, 0) / target.lower, 1)) }
        if let target = proteinTarget, target.lower > 0 {
            parts.append(min(max(day.proteinG ?? 0, 0) / target.lower, 1))
        }
        guard !parts.isEmpty else { return 1 }
        return parts.reduce(0, +) / Double(parts.count)
    }

    /// The goal card: protein first (it is the number people miss most), then energy, then logging.
    public static func goal(eatenKcal: Double, eatenProteinG: Double, plannedRemainingProteinG: Double,
                            calorieTarget: ValueRange?, proteinTarget: ValueRange?, hasMeals: Bool) -> DayGoal {
        if let target = proteinTarget, target.lower > 0 {
            let lower = target.lower.rounded()
            let gap = lower - eatenProteinG
            let headline = "Hit \(NutritionFormat.number(lower)) g protein"
            if gap <= 0 {
                return DayGoal(topic: .protein, symbol: "bolt.fill", headline: headline,
                               detail: "\(NutritionFormat.number(eatenProteinG)) g eaten", isDone: true)
            }
            let detail = plannedRemainingProteinG >= gap
                ? "Planned meals cover it"
                : "\(NutritionFormat.number(gap.rounded(.up))) g to go"
            return DayGoal(topic: .protein, symbol: "bolt.fill", headline: headline, detail: detail, isDone: false)
        }
        if let target = calorieTarget {
            let headline = "Eat \(NutritionFormat.range(ValueRange(target.lower.rounded(), target.upper.rounded()))) kcal"
            let done = target.contains(eatenKcal)
            let detail = eatenKcal > target.upper
                ? "Back to plan tomorrow"
                : done ? "\(NutritionFormat.number(eatenKcal)) kcal eaten"
                : "\(NutritionFormat.number((target.lower - eatenKcal).rounded(.up))) kcal to go"
            return DayGoal(topic: .energy, symbol: "flame.fill", headline: headline, detail: detail, isDone: done)
        }
        return DayGoal(topic: .logging, symbol: "fork.knife", headline: "Log every meal today",
                       detail: hasMeals ? "Estimates are fine" : "Start with your next meal", isDone: false)
    }
}
