import Foundation
import Testing
@testable import FormCore

private func meals(_ states: [(MealSlot, DaySlot.State)]) -> [DayMealInput] {
    states.map { DayMealInput(slot: $0.0, title: $0.0.title, state: $0.1) }
}

@Suite("Day timeline")
struct DayTimelineTests {
    @Test func mealTimesFollowWaking() {
        let starts = DayTimeline.mealStarts(wakeMinutes: 9 * 60)
        #expect(starts[.breakfast] == 10 * 60)
        #expect(starts[.lunch] == 14 * 60)
        #expect(starts[.snack] == 16 * 60 + 30)
        #expect(starts[.dinner] == 19 * 60)
    }

    @Test func mealRemindersWinAndSnackSitsBetween() {
        let starts = DayTimeline.mealStarts(wakeMinutes: 9 * 60, mealReminders: [
            ReminderTime(hour: 19), ReminderTime(hour: 8), ReminderTime(hour: 13),
        ])
        #expect(starts[.breakfast] == 8 * 60)
        #expect(starts[.lunch] == 13 * 60)
        #expect(starts[.snack] == 16 * 60)
        #expect(starts[.dinner] == 19 * 60)
    }

    @Test func lateWakeStaysInsideTheDayAndInOrder() {
        let starts = DayTimeline.mealStarts(wakeMinutes: 16 * 60)
        let ordered = MealSlot.allCases.compactMap { starts[$0] }
        #expect(ordered == ordered.sorted())
        #expect(Set(ordered).count == 4)
        #expect(ordered.allSatisfy { $0 + 60 <= 1440 })
    }

    @Test func slotsAreSortedAndIncludeTheWorkout() {
        let slots = DayTimeline.slots(meals: meals([(.dinner, .planned), (.breakfast, .done), (.lunch, .done)]),
                                      workout: DayWorkoutInput(title: "Full body", minutes: 40, isDone: false),
                                      wakeMinutes: 9 * 60)
        #expect(slots.map(\.id) == ["meal.breakfast", "meal.lunch", "workout", "meal.dinner"])
        let workout = slots.first(where: \.isWorkout)
        #expect(workout?.startMinutes == 17 * 60)
        #expect(workout?.endMinutes == 17 * 60 + 40)
        #expect(workout?.state == .planned)
    }

    @Test func emptyDayShowsUsualMealTimesAsOpen() {
        let slots = DayTimeline.slots(meals: [], workout: nil, wakeMinutes: 7 * 60)
        #expect(slots.count == 4)
        #expect(slots.allSatisfy { $0.state == .open })
    }

    @Test func unplannedDayKeepsLaterSlotsOpen() {
        let slots = DayTimeline.slots(meals: meals([(.breakfast, .done)]), workout: nil, wakeMinutes: 9 * 60,
                                      nowMinutes: 11 * 60)
        #expect(slots.map(\.id) == ["meal.breakfast", "meal.lunch", "meal.snack", "meal.dinner"])
        #expect(DayTimeline.next(in: slots, nowMinutes: 11 * 60)?.meal == .lunch)
        // A plan with meals still to eat is not padded with open slots.
        let planned = DayTimeline.slots(meals: meals([(.breakfast, .done), (.dinner, .planned)]), workout: nil,
                                        wakeMinutes: 9 * 60, nowMinutes: 11 * 60)
        #expect(planned.count == 2)
        // Late in the day, past slots stay out and the day reads as done.
        let late = DayTimeline.slots(meals: meals([(.breakfast, .done), (.lunch, .done), (.snack, .done), (.dinner, .done)]),
                                     workout: nil, wakeMinutes: 9 * 60, nowMinutes: 21 * 60)
        #expect(DayTimeline.next(in: late, nowMinutes: 21 * 60) == nil)
    }

    @Test func nextIsTheFirstUpcomingNotYetOver() {
        let slots = DayTimeline.slots(meals: meals([(.breakfast, .done), (.lunch, .planned), (.dinner, .planned)]),
                                      workout: nil, wakeMinutes: 9 * 60)
        #expect(DayTimeline.next(in: slots, nowMinutes: 12 * 60)?.meal == .lunch)
        #expect(DayTimeline.next(in: slots, nowMinutes: 16 * 60)?.meal == .dinner)
        // Everything has passed: the earliest one still waiting is next.
        #expect(DayTimeline.next(in: slots, nowMinutes: 23 * 60)?.meal == .lunch)
    }

    @Test func lateOnAnEmptyDayTheLastOpenSlotIsNext() {
        let slots = DayTimeline.slots(meals: [], workout: nil, wakeMinutes: 9 * 60)
        #expect(DayTimeline.next(in: slots, nowMinutes: 23 * 60)?.meal == .dinner)
        #expect(DayTimeline.next(in: slots, nowMinutes: 8 * 60)?.meal == .breakfast)
    }

    @Test func nothingLeftMeansNoNext() {
        let slots = DayTimeline.slots(meals: meals([(.breakfast, .done), (.dinner, .skipped)]), workout: nil, wakeMinutes: 9 * 60)
        #expect(DayTimeline.next(in: slots, nowMinutes: 12 * 60) == nil)
    }

    @Test func progressIsClamped() {
        #expect(DayTimeline.progress(nowMinutes: 600, from: 600, to: 1200) == 0)
        #expect(DayTimeline.progress(nowMinutes: 900, from: 600, to: 1200) == 0.5)
        #expect(DayTimeline.progress(nowMinutes: 1400, from: 600, to: 1200) == 1)
        #expect(DayTimeline.progress(nowMinutes: 100, from: 600, to: 600) == 0)
    }

    @Test func spanUsesMealsThenSleepWindow() {
        let slots = DayTimeline.slots(meals: meals([(.breakfast, .done), (.dinner, .planned)]), workout: nil, wakeMinutes: 9 * 60)
        let span = DayTimeline.span(of: slots, wakeMinutes: 9 * 60, bedtimeMinutes: 2 * 60)
        #expect(span.start == 10 * 60)
        #expect(span.end == 20 * 60)
        let sleepOnly = DayTimeline.span(of: [], wakeMinutes: 7 * 60, bedtimeMinutes: 2 * 60)
        #expect(sleepOnly.start == 7 * 60)
        #expect(sleepOnly.end == 1440)
        let evening = DayTimeline.span(of: [], wakeMinutes: 6 * 60, bedtimeMinutes: 22 * 60)
        #expect(evening.end == 22 * 60)
    }

    @Test func hourWindowStaysInsideTheDay() {
        #expect(DayTimeline.hourWindow(around: 13 * 60 + 20) == 13...16)
        #expect(DayTimeline.hourWindow(around: 23 * 60) == 21...24)
        #expect(DayTimeline.hourWindow(around: 0, span: 4) == 0...4)
    }

    @Test func greetingByHour() {
        #expect(DayTimeline.greeting(hour: 6) == "Good morning")
        #expect(DayTimeline.greeting(hour: 12) == "Good afternoon")
        #expect(DayTimeline.greeting(hour: 20) == "Good evening")
        #expect(DayTimeline.greeting(hour: 2) == "Good evening")
    }

    @Test func energyProgressUsesTheLowerBound() {
        #expect(DayTimeline.energyProgress(eatenKcal: 1100, plannedRemainingKcal: 0, target: ValueRange(2200, 2400)) == 0.5)
        #expect(DayTimeline.energyProgress(eatenKcal: 600, plannedRemainingKcal: 1800, target: nil) == 0.25)
        #expect(DayTimeline.energyProgress(eatenKcal: 0, plannedRemainingKcal: 0, target: nil) == nil)
    }

    @Test func dayCompletionAveragesEnergyAndProtein() {
        let day = IntakeDay(date: .now, kcal: 2200, proteinG: 63.5)
        #expect(DayTimeline.dayCompletion(day, calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(127, 160)) == 0.75)
        let over = IntakeDay(date: .now, kcal: 3000, proteinG: 200)
        #expect(DayTimeline.dayCompletion(over, calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(127, 160)) == 1)
        #expect(DayTimeline.dayCompletion(IntakeDay(date: .now, kcal: nil, proteinG: nil),
                                          calorieTarget: ValueRange(2200, 2400), proteinTarget: nil) == nil)
        #expect(DayTimeline.dayCompletion(day, calorieTarget: nil, proteinTarget: nil) == 1)
    }

    @Test func proteinGoal() {
        let open = DayTimeline.goal(eatenKcal: 1400, eatenProteinG: 89, plannedRemainingProteinG: 0,
                                    calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(127, 160), hasMeals: true)
        #expect(open.headline == "Hit 127 g protein")
        #expect(open.detail == "38 g to go")
        #expect(!open.isDone)
        let covered = DayTimeline.goal(eatenKcal: 1400, eatenProteinG: 89, plannedRemainingProteinG: 40,
                                       calorieTarget: nil, proteinTarget: ValueRange(127, 160), hasMeals: true)
        #expect(covered.detail == "Planned meals cover it")
        let done = DayTimeline.goal(eatenKcal: 2000, eatenProteinG: 130, plannedRemainingProteinG: 0,
                                    calorieTarget: nil, proteinTarget: ValueRange(127, 160), hasMeals: true)
        #expect(done.isDone)
        #expect(done.detail == "130 g eaten")
        #expect(done.headline.split(separator: " ").count <= 6)
    }

    @Test func energyAndLoggingGoals() {
        let energy = DayTimeline.goal(eatenKcal: 2300, eatenProteinG: 0, plannedRemainingProteinG: 0,
                                      calorieTarget: ValueRange(2200, 2400), proteinTarget: nil, hasMeals: true)
        #expect(energy.topic == .energy)
        #expect(energy.headline == "Eat 2,200–2,400 kcal")
        #expect(energy.isDone)
        let logging = DayTimeline.goal(eatenKcal: 0, eatenProteinG: 0, plannedRemainingProteinG: 0,
                                       calorieTarget: nil, proteinTarget: nil, hasMeals: false)
        #expect(logging.topic == .logging)
        #expect(!logging.isDone)
    }
}
