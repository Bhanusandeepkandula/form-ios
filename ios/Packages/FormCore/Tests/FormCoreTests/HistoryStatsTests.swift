import Foundation
import Testing
@testable import FormCore

private let utc = Calendar.gregorianUTC
private let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15))!

private func day(_ offset: Int) -> Date {
    utc.date(byAdding: .day, value: offset, to: utc.startOfDay(for: now))!
}

private func series(_ values: [Int: Double]) -> [DatedValue] {
    values.map { DatedValue(date: day($0.key), value: $0.value) }.sorted { $0.date < $1.date }
}

@Suite("History stats")
struct HistoryStatsTests {
    @Test func weekHasSevenDailyBucketsEndingToday() {
        let s = HistoryStats.series(series([0: 100, -1: 200, -6: 300, -7: 999]), range: .week, now: now, calendar: utc)
        #expect(s.buckets.count == 7)
        #expect(s.buckets.first?.start == day(-6))
        #expect(s.buckets.last?.isCurrent == true)
        #expect(s.buckets.last?.value == 100)
        #expect(s.daysWithData == 3)
        #expect(s.average == 200)
        #expect(s.total == 600)
    }

    @Test func missingDaysStayMissingNotZero() {
        let s = HistoryStats.series(series([0: 2000, -2: 2400]), range: .week, now: now, calendar: utc)
        #expect(s.buckets.filter { $0.value == nil }.count == 5)
        #expect(s.average == 2200)
    }

    @Test func monthHasThirtyDays() {
        let s = HistoryStats.series(series([0: 1]), range: .month, now: now, calendar: utc)
        #expect(s.buckets.count == 30)
        #expect(s.buckets.first?.start == day(-29))
    }

    @Test func yearBucketsAreMonthlyMeans() {
        let s = HistoryStats.series(series([0: 10, -1: 20, -40: 50]), range: .year, now: now, calendar: utc)
        #expect(s.buckets.count == 12)
        #expect(s.buckets.last?.value == 15)
        #expect(s.buckets.last?.days == 2)
        #expect(s.buckets.last?.isCurrent == true)
        let october = s.buckets.first { utc.component(.month, from: $0.start) == 10 }
        #expect(october?.value == 50)
    }

    @Test func bucketTotalsSumMonths() {
        let s = HistoryStats.series(series([0: 1, -1: 1, -2: 2]), range: .year, now: now, bucketTotals: true, calendar: utc)
        #expect(s.buckets.last?.value == 4)
        #expect(s.average == 4.0 / 3.0)
    }

    @Test func allStartsAtFirstMonthWithAtLeastTwelveBars() {
        let short = HistoryStats.series(series([0: 1]), range: .all, now: now, calendar: utc)
        #expect(short.buckets.count == 12)
        let long = HistoryStats.series(series([0: 1, -800: 2]), range: .all, now: now, calendar: utc)
        #expect(long.buckets.count > 24)
        #expect(long.buckets.first?.value == 2)
        #expect(long.previousAverage == nil)
    }

    @Test func changeComparesWithPreviousWindow() {
        let s = HistoryStats.series(series([0: 2000, -1: 2200, -7: 1800, -13: 2000]), range: .week, now: now, calendar: utc)
        #expect(s.previousAverage == 1900)
        #expect(s.averageChange == 200)
        #expect(s.previousTotal == 3800)
        #expect(s.totalChange == 400)
    }

    @Test func bestDayRespectsDirection() {
        let data = series([0: 150, -1: 148.2, -2: 149])
        #expect(HistoryStats.series(data, range: .week, now: now, calendar: utc).best?.value == 150)
        #expect(HistoryStats.series(data, range: .week, now: now, higherIsBetter: false, calendar: utc).best?.value == 148.2)
    }

    @Test func dailySumsAddEntriesPerDay() {
        let entries = [DatedValue(date: day(0).addingTimeInterval(3600), value: 250),
                       DatedValue(date: day(0).addingTimeInterval(7200), value: 500),
                       DatedValue(date: day(-1).addingTimeInterval(100), value: 300)]
        let sums = HistoryStats.dailySums(entries, calendar: utc)
        #expect(sums.map(\.value) == [300, 750])
    }

    @Test func dayStreakCurrentAndLongest() {
        let days: Set<Date> = [day(0), day(-1), day(-2), day(-5), day(-6), day(-7), day(-8)]
        let s = HistoryStats.dayStreak(days, now: now, calendar: utc)
        #expect(s.current == 3)
        #expect(s.longest == 4)
    }

    @Test func currentStreakSurvivesTodayInProgress() {
        let s = HistoryStats.dayStreak([day(-1), day(-2)], now: now, calendar: utc)
        #expect(s.current == 2)
        let broken = HistoryStats.dayStreak([day(-2), day(-3)], now: now, calendar: utc)
        #expect(broken.current == 0)
        #expect(broken.longest == 2)
        #expect(HistoryStats.dayStreak(Set<Date>(), now: now, calendar: utc) == HistoryStreak(current: 0, longest: 0))
    }

    @Test func predicateStreak() {
        let s = HistoryStats.dayStreak(series([0: 9000, -1: 7000, -2: 3000, -3: 8000]), now: now, calendar: utc) { $0 >= 6000 }
        #expect(s.current == 2)
        #expect(s.longest == 2)
    }

    @Test func weekStreakCountsWeeksWithAWorkout() {
        let s = HistoryStats.weekStreak([day(0), day(-7), day(-14), day(-35)], now: now, calendar: utc)
        #expect(s.current == 3)
        #expect(s.longest == 3)
    }

    @Test func completionCountsOnlyTargetedGoals() {
        let goals = HistoryGoals(energy: ValueRange(2200, 2400), proteinMinG: 127, steps: 6000, waterMl: 2500)
        let rest = HistoryDayRecord(date: day(-1), kcal: 2300, proteinG: 130, steps: 6500, waterMl: 2600)
        let c = HistoryStats.completion(rest, goals: goals)
        #expect(c.possible.count == 4)
        #expect(c.isComplete)
        let train = HistoryStats.completion(HistoryDayRecord(date: day(0), kcal: 2600, proteinG: 90, workouts: 1), goals: goals)
        #expect(train.met == [.workout])
        #expect(train.possible.count == 5)
        #expect(train.fraction == 0.2)
        let empty = HistoryStats.completion(HistoryDayRecord(date: day(-3)), goals: goals)
        #expect(!empty.hasData)
        #expect(!empty.isComplete)
        let noPlan = HistoryStats.completion(rest, goals: HistoryGoals(energy: nil, proteinMinG: nil, steps: nil, waterMl: nil))
        #expect(noPlan.fraction == 0)
    }

    @Test func hitCountUsesDaysWithData() {
        let window = HistoryStats.interval(for: .week, now: now, calendar: utc)
        let hits = HistoryStats.hitCount(series([0: 130, -1: 100, -2: 140, -9: 200]), in: window) { $0 >= 127 }
        #expect(hits.hit == 2)
        #expect(hits.of == 3)
    }

    @Test func monthGridPadsToWholeWeeks() {
        let cells = HistoryStats.monthGrid(for: now, calendar: utc)
        #expect(cells.count % 7 == 0)
        #expect(cells.compactMap { $0 }.count == 30)
        // 1 Nov 2026 is a Sunday, the gregorian first weekday.
        #expect(cells.first! == utc.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        var monday = utc
        monday.firstWeekday = 2
        let mondayCells = HistoryStats.monthGrid(for: now, calendar: monday)
        #expect(mondayCells.prefix(6).allSatisfy { $0 == nil })
    }
}
