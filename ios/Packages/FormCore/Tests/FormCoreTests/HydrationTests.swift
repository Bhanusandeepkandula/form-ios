import Foundation
import Testing
@testable import FormCore

private let utc = Calendar.gregorianUTC
private let en = Locale(identifier: "en_US")

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
}

private func drinks(_ perDay: [Int: Double]) -> [DatedValue] {
    perDay.map { DatedValue(date: at($0.key, 12), value: $0.value) }
}

@Suite("Hydration goal")
struct HydrationGoalTests {
    @Test func thirtyFiveMlPerKgRoundedTo50() {
        #expect(Hydration.dailyGoal(weightKg: 80) == 2_800)
        #expect(Hydration.dailyGoal(weightKg: 71) == 2_500) // 2,485 → 2,500
    }

    @Test func clampedBetweenOneAndAHalfAndFourLitres() {
        #expect(Hydration.dailyGoal(weightKg: 30) == 1_500)
        #expect(Hydration.dailyGoal(weightKg: 154) == 4_000)
    }

    @Test func trainingDayAddsHalfALitre() {
        #expect(Hydration.dailyGoal(weightKg: 80, isTrainingDay: true) == 3_300)
        #expect(Hydration.dailyGoal(weightKg: 154, isTrainingDay: true) == 4_500)
    }

    @Test func unknownWeightUsesDefault() {
        #expect(Hydration.dailyGoal(weightKg: nil) == 2_500)
        #expect(Hydration.dailyGoal(weightKg: 0) == 2_500)
    }
}

@Suite("Hydration totals")
struct HydrationTotalTests {
    @Test func dayTotalIgnoresOtherDaysAndNegatives() {
        let entries = [DatedValue(date: at(29, 8), value: 250), DatedValue(date: at(29, 23, 30), value: 500),
                       DatedValue(date: at(28, 23, 59), value: 900), DatedValue(date: at(29, 10), value: -100)]
        #expect(Hydration.total(entries, on: at(29, 12), calendar: utc) == 750)
    }

    @Test func dailyTotalsAreOldestFirstWithZeros() {
        let totals = Hydration.dailyTotals(drinks([29: 1_000, 27: 2_000]), days: 3, endingAt: at(29, 18), calendar: utc)
        #expect(totals.map(\.value) == [2_000, 0, 1_000])
        #expect(totals.first?.date == at(27, 0))
    }

    @Test func seriesLengthFollowsPeriod() {
        #expect(Hydration.series([], period: .week, endingAt: at(29, 9), calendar: utc).count == 7)
        #expect(Hydration.series([], period: .month, endingAt: at(29, 9), calendar: utc).count == 30)
    }

    @Test func percentAndFraction() {
        #expect(Hydration.percent(consumed: 500, goal: 2_800) == 17)
        #expect(Hydration.percent(consumed: 3_000, goal: 2_800) == 107)
        #expect(Hydration.percent(consumed: 500, goal: 0) == 0)
        #expect(Hydration.fraction(consumed: 3_000, goal: 2_800) == 1)
        #expect(Hydration.fraction(consumed: 1_400, goal: 2_800) == 0.5)
    }
}

@Suite("Hydration streaks")
struct HydrationStreakTests {
    @Test func openTodayDoesNotBreakTheRun() {
        let entries = drinks([26: 2_800, 27: 3_000, 28: 2_900, 29: 400])
        let s = Hydration.streak(entries, goalMl: 2_800, asOf: at(29, 10), calendar: utc)
        #expect(s.current == 3)
        #expect(s.longest == 3)
    }

    @Test func todayMetExtendsTheRun() {
        let entries = drinks([28: 2_800, 29: 2_800])
        #expect(Hydration.streak(entries, goalMl: 2_800, asOf: at(29, 20), calendar: utc).current == 2)
    }

    @Test func missedYesterdayResetsCurrentButKeepsLongest() {
        let entries = drinks([20: 3_000, 21: 3_000, 22: 3_000, 23: 3_000, 27: 3_000, 28: 1_000])
        let s = Hydration.streak(entries, goalMl: 2_800, asOf: at(29, 10), calendar: utc)
        #expect(s.current == 0)
        #expect(s.longest == 4)
    }

    @Test func entriesSplitAcrossTheDayAddUp() {
        let entries = [DatedValue(date: at(28, 8), value: 1_500), DatedValue(date: at(28, 18), value: 1_500)]
        #expect(Hydration.streak(entries, goalMl: 2_800, asOf: at(29, 9), calendar: utc).current == 1)
    }
}

@Suite("Hydration pace")
struct HydrationPaceTests {
    // Wake 7:00, bed 23:00 → drinking window 7:00–22:00 (15 h).
    @Test func behindPaceAsksForTheNextHour() {
        let p = Hydration.pace(consumed: 500, goal: 3_000, now: at(29, 14, 10), wakeMinutes: 7 * 60, bedMinutes: 23 * 60,
                               calendar: utc)
        #expect(p.state == .behind)
        #expect(p.checkpointHour == 15)
        // Expected at 15:00 = 3,000 × 8/15 = 1,600, minus 500 → 1,100.
        #expect(p.catchUpMl == 1_100)
    }

    @Test func checkpointSkipsAnHourThatIsTooClose() {
        let p = Hydration.pace(consumed: 0, goal: 3_000, now: at(29, 14, 45), wakeMinutes: 7 * 60, bedMinutes: 23 * 60,
                               calendar: utc)
        #expect(p.checkpointHour == 16)
    }

    @Test func bedAfterMidnightAndSleepIsResting() {
        let p = Hydration.pace(consumed: 0, goal: 2_800, now: at(29, 4), wakeMinutes: 9 * 60, bedMinutes: 2 * 60,
                               calendar: utc)
        #expect(p.state == .resting)
        let late = Hydration.pace(consumed: 2_000, goal: 2_800, now: at(29, 23, 30), wakeMinutes: 9 * 60, bedMinutes: 2 * 60,
                                  calendar: utc)
        #expect(late.state != .resting)
    }

    @Test func goalMetIsDone() {
        let p = Hydration.pace(consumed: 3_000, goal: 2_800, now: at(29, 9), wakeMinutes: 7 * 60, bedMinutes: 23 * 60,
                               calendar: utc)
        #expect(p.state == .done)
    }

    @Test func aheadAndOnPace() {
        let ahead = Hydration.pace(consumed: 2_000, goal: 3_000, now: at(29, 10), wakeMinutes: 7 * 60, bedMinutes: 23 * 60,
                                   calendar: utc)
        #expect(ahead.state == .ahead)
        let even = Hydration.pace(consumed: 600, goal: 3_000, now: at(29, 10), wakeMinutes: 7 * 60, bedMinutes: 23 * 60,
                                  calendar: utc)
        #expect(even.state == .onPace)
    }
}

@Suite("Hydration insight")
struct HydrationInsightTests {
    private func input(_ consumed: Double, hour: Int, history: [Int: Double] = [:]) -> Hydration.InsightInput {
        var entries = drinks(history)
        if consumed > 0 { entries.append(DatedValue(date: at(29, max(hour - 1, 0)), value: consumed)) }
        return Hydration.InsightInput(consumedMl: consumed, goalMl: 2_800, now: at(29, hour), wakeMinutes: 7 * 60,
                                      bedMinutes: 23 * 60, entries: entries, calendar: utc, locale: en)
    }

    @Test func goalMetWins() {
        let i = Hydration.insight(input(2_900, hour: 20))
        #expect(i.kind == .good)
        #expect(i.headline == "Goal reached today")
        #expect(i.evidence == "2.9 L of 2.8 L")
    }

    @Test func behindPaceNamesAmountAndHour() {
        let i = Hydration.insight(input(300, hour: 14))
        #expect(i.kind == .watch)
        #expect(i.headline.hasPrefix("Drink "))
        #expect(i.headline.hasSuffix(" by 3 pm"))
        #expect(i.headline.split(separator: " ").count <= 6)
    }

    @Test func notEnoughHistoryIsHonest() {
        let i = Hydration.insight(input(0, hour: 7))
        #expect(i.headline == "Log your first glass")
        let j = Hydration.insight(input(250, hour: 7, history: [28: 2_000]))
        #expect(j.headline == "Log 3 days to see trends")
        #expect(j.evidence == "1 of 3 days")
    }

    @Test func weeklyGapRoundsUp() {
        let i = Hydration.insight(input(250, hour: 7, history: [26: 2_000, 27: 2_000, 28: 2_100]))
        #expect(i.kind == .watch)
        // Average 2,033 → gap 767 → 800 ml.
        #expect(i.headline == "Add 800 ml a day")
        #expect(i.series.count == 7)
    }

    @Test func weeklyWinShowsMetDays() {
        let i = Hydration.insight(input(250, hour: 7, history: [26: 2_900, 27: 3_000, 28: 2_600]))
        #expect(i.kind == .good)
        #expect(i.evidence == "Goal met 2 of 3 days")
    }
}

@Suite("Hydration formatting and sharing")
struct HydrationSharingTests {
    @Test func volumes() {
        #expect(Hydration.volume(350, en) == "350 ml")
        #expect(Hydration.volume(1_260, en) == "1.3 L")
        #expect(Hydration.litres(2_800, en) == "2.8 L")
        #expect(Hydration.hourText(0) == "12 am")
        #expect(Hydration.hourText(12) == "12 pm")
        #expect(Hydration.hourText(15) == "3 pm")
    }

    @Test func snapshotAddRollsToANewDay() {
        let s = WaterSnapshot(day: at(28, 0), consumedMl: 2_000, goalMl: 2_800)
        let next = s.adding(250, at: at(29, 8), calendar: utc)
        #expect(next.consumedMl == 250)
        #expect(next.isCurrent(at: at(29, 20), calendar: utc))
        let same = next.adding(250, at: at(29, 9), calendar: utc)
        #expect(same.consumedMl == 500)
        #expect(same.lastAddedAt == at(29, 9))
    }

    @Test func snapshotRoundTripsJSON() throws {
        let s = WaterSnapshot(day: at(29, 0), consumedMl: 500, goalMl: 2_800, currentStreak: 3, generatedAt: at(29, 9))
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(WaterSnapshot.self, from: data) == s)
        #expect(s.percent == 17)
    }

    @Test func queueAppliesEachAddOnce() {
        var q = WaterAddQueue()
        let add = WaterPendingAdd(ml: 250, date: at(29, 9), origin: "widget")
        q.enqueue(add)
        q.enqueue(add)
        q.enqueue(WaterPendingAdd(ml: 0, date: at(29, 9), origin: "widget"))
        #expect(q.pending.count == 1)
        #expect(q.pendingMl(on: at(29, 12), calendar: utc) == 250)
        var count = 0
        q.drain { _ in count += 1; return true }
        q.enqueue(add)
        q.drain { _ in count += 1; return true }
        #expect(count == 1)
        #expect(q.pending.isEmpty)
    }

    @Test func failedAddStaysQueued() {
        var q = WaterAddQueue()
        q.enqueue(WaterPendingAdd(ml: 250, date: at(29, 9), origin: "intent"))
        let applied = q.drain { _ in false }
        #expect(applied.isEmpty)
        #expect(q.pending.count == 1)
    }
}
