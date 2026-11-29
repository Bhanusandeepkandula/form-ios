import Foundation
import Testing
@testable import FormCore

private let utc = Calendar.gregorianUTC

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
}

private let lunchID = UUID()
private let dinnerID = UUID()

private func widget(on day: Int, workoutDay: Int? = nil) -> WidgetSnapshot {
    WidgetSnapshot(generatedAt: at(day, 12), day: utc.startOfDay(for: at(day, 12)),
                   eatenKcal: 900, calorieTarget: ValueRange(2_200, 2_400), eatenProteinG: 60, proteinTarget: ValueRange(120, 140),
                   upcomingMeals: [SnapshotMeal(id: lunchID, name: "Dal and rice", slot: 2, plannedKcal: 650),
                                   SnapshotMeal(id: dinnerID, name: "Paneer wrap", slot: 3, plannedKcal: 500)],
                   nextWorkout: workoutDay.map { SnapshotWorkout(name: "Upper body", date: at($0, 18), durationMinutes: 45) })
}

private func water(on day: Int, ml: Double) -> WaterSnapshot {
    WaterSnapshot(day: utc.startOfDay(for: at(day, 12)), consumedMl: ml, goalMl: 2_800, generatedAt: at(day, 12))
}

@Suite("Watch snapshot")
struct WatchSnapshotTests {
    @Test func buildsFromWidgetAndWaterSnapshots() {
        let s = WatchSnapshot.make(widget: widget(on: 10, workoutDay: 10), water: water(on: 10, ml: 1_400),
                                   steps: 3_000, now: at(10, 13), calendar: utc)
        #expect(s.eatenKcal == 900)
        #expect(s.kcalTarget == 2_400)
        #expect(s.proteinTargetG == 120)
        #expect(s.waterMl == 1_400 && s.waterGoalMl == 2_800)
        #expect(s.waterPercent == 50)
        #expect(s.nextMeal?.id == lunchID)
        #expect(s.workout?.name == "Upper body")
        #expect(!s.isRestDay)
        #expect(s.stepsFraction == 0.5)
        #expect(s.updatedAt == at(10, 13))
    }

    @Test func yesterdaysTotalsNeverShowAsToday() {
        let s = WatchSnapshot.make(widget: widget(on: 9), water: water(on: 9, ml: 2_000), steps: nil,
                                   now: at(10, 7), calendar: utc)
        #expect(s.eatenKcal == 0 && s.eatenProteinG == 0)
        #expect(s.upcomingMeals.isEmpty)
        #expect(s.waterMl == 0)
        #expect(s.kcalTarget == 2_400) // targets carry over
        #expect(s.day == utc.startOfDay(for: at(10, 7)))
    }

    @Test func workoutOnAnotherDayIsRest() {
        let s = WatchSnapshot.make(widget: widget(on: 10, workoutDay: 11), water: nil, steps: nil,
                                   now: at(10, 13), calendar: utc)
        #expect(s.isRestDay)
    }

    @Test func queuedEatenMealCountsBeforeTheAppAppliesIt() {
        let s = WatchSnapshot.make(widget: widget(on: 10), water: nil, steps: nil, pendingEatenMealIDs: [lunchID],
                                   now: at(10, 13), calendar: utc)
        #expect(s.eatenKcal == 1_550)
        #expect(s.nextMeal?.id == dinnerID)
    }

    @Test func markingEatenIgnoresUnknownMeal() {
        let s = WatchSnapshot.make(widget: widget(on: 10), water: nil, steps: nil, now: at(10, 13), calendar: utc)
        #expect(s.markingEaten(mealID: UUID(), at: at(10, 14)) == s)
    }

    @Test func addingWaterClampsAndRollsOverTheDay() {
        let s = WatchSnapshot.make(widget: widget(on: 10), water: water(on: 10, ml: 1_000), steps: 8_000,
                                   now: at(10, 13), calendar: utc)
        #expect(s.addingWater(250, at: at(10, 14), calendar: utc).waterMl == 1_250)
        #expect(s.addingWater(10_000, at: at(10, 14), calendar: utc).waterMl == 3_000)
        let tomorrow = s.addingWater(250, at: at(11, 8), calendar: utc)
        #expect(tomorrow.waterMl == 250)
        #expect(tomorrow.eatenKcal == 0 && tomorrow.steps == nil && tomorrow.upcomingMeals.isEmpty)
        #expect(tomorrow.waterGoalMl == 2_800)
    }

    @Test func fractionsAreClampedAndSafeWithoutTargets() {
        var s = WatchSnapshot(day: at(10, 0), updatedAt: at(10, 9), eatenKcal: 3_000, kcalTarget: 2_400)
        #expect(s.energyFraction == 1)
        #expect(s.kcalLeft == 0)
        s.kcalTarget = nil
        #expect(s.energyFraction == 0)
        #expect(s.kcalLeft == nil)
        #expect(s.proteinFraction == 0)
    }

    @Test func newerSnapshotWins() {
        let old = WatchSnapshot(day: at(10, 0), updatedAt: at(10, 9))
        let newer = WatchSnapshot(day: at(10, 0), updatedAt: at(10, 10))
        let tomorrow = WatchSnapshot(day: at(11, 0), updatedAt: at(11, 1))
        #expect(old.isSuperseded(by: newer))
        #expect(!newer.isSuperseded(by: old))
        #expect(newer.isSuperseded(by: tomorrow))
    }

    @Test func sameContentIgnoresTimestamp() {
        let a = WatchSnapshot(day: at(10, 0), updatedAt: at(10, 9), waterMl: 500)
        var b = a
        b.updatedAt = at(10, 11)
        #expect(a.hasSameContent(as: b))
        b.waterMl = 750
        #expect(!a.hasSameContent(as: b))
    }

    @Test func payloadRoundTrips() throws {
        let s = WatchSnapshot.make(widget: widget(on: 10, workoutDay: 10), water: water(on: 10, ml: 500), steps: 1_234,
                                   now: at(10, 13), calendar: utc)
        #expect(WatchPayload.snapshot(from: try WatchPayload.encode(s)) == s)
        let action = WatchAction(kind: .markMealEaten(mealID: lunchID, slot: 2), createdAt: at(10, 13))
        #expect(WatchPayload.action(from: try WatchPayload.encode(action)) == action)
        let water = WatchAction(kind: .addWater(ml: 250), createdAt: at(10, 13))
        #expect(WatchPayload.action(from: try WatchPayload.encode(water)) == water)
    }

    @Test func newerSchemaIsIgnored() throws {
        var s = WatchSnapshot(day: at(10, 0), updatedAt: at(10, 9))
        s.schemaVersion = WatchSnapshot.currentSchema + 1
        #expect(WatchPayload.snapshot(from: try WatchPayload.encode(s)) == nil)
        #expect(WatchPayload.snapshot(from: Data("{}".utf8)) == nil)
    }

    @Test func crownPickerMapsToAmounts() {
        #expect(WatchWaterPicker.amount(for: Double(WatchWaterPicker.defaultIndex)) == 250)
        #expect(WatchWaterPicker.amount(for: -3) == 100)
        #expect(WatchWaterPicker.amount(for: 99) == 750)
        #expect(WatchWaterPicker.amount(for: 4.4) == 330)
    }
}
