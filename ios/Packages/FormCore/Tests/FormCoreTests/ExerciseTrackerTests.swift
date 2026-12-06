import Foundation
import Testing
@testable import FormCore

private let cal: Calendar = {
    var c = Calendar.gregorianUTC
    c.firstWeekday = 2
    return c
}()

/// 2026-12-07 is a Monday.
private func at(_ day: Int, _ hour: Int = 9) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
}

private func entry(_ day: Int, _ minutes: Double, _ activity: ExerciseActivity = .run) -> ExerciseEntry {
    ExerciseEntry(id: "\(day)-\(minutes)-\(activity)", title: activity.title, activity: activity, start: at(day), minutes: minutes)
}

@Suite("Exercise tracker")
struct ExerciseTrackerTests {
    @Test func kcalEstimateNeedsWeight() {
        #expect(ExerciseTracker.estimatedKcal(.run, .moderate, minutes: 30, weightKg: nil) == nil)
        // 9.8 MET × 70 kg × 0.5 h = 343
        #expect(ExerciseTracker.estimatedKcal(.run, .moderate, minutes: 30, weightKg: 70) == 343)
    }

    @Test func dailyBucketsEndToday() {
        let buckets = ExerciseTracker.buckets([entry(9, 30), entry(9, 15), entry(3, 20)], by: .day, count: 7,
                                              now: at(9, 18), calendar: cal)
        #expect(buckets.count == 7)
        #expect(buckets.last?.minutes == 45)
        #expect(buckets.last?.sessions == 2)
        #expect(buckets.first?.start == cal.startOfDay(for: at(3)))
        #expect(buckets.first?.minutes == 20)
    }

    @Test func weeklyBuckets() {
        let buckets = ExerciseTracker.buckets([entry(8, 30), entry(1, 40)], by: .weekOfYear, count: 2, now: at(9), calendar: cal)
        #expect(buckets.map(\.minutes) == [40, 30])
    }

    @Test func streakSurvivesAnEmptyMorning() {
        let entries = [entry(6, 20), entry(7, 20), entry(8, 20)]
        #expect(ExerciseTracker.streakDays(entries, now: at(9, 7), calendar: cal) == 3)
        #expect(ExerciseTracker.streakDays(entries, now: at(10, 7), calendar: cal) == 0)
    }

    @Test func noDataNoInsights() {
        #expect(ExerciseTracker.insights([], now: at(9), calendar: cal).isEmpty)
    }

    @Test func insightsAreCappedAndHonest() {
        // Last week by Wednesday: 30 min. This week by Wednesday: 3 runs, 90 min.
        let entries = [entry(1, 30), entry(7, 30), entry(8, 30), entry(9, 30)]
        let insights = ExerciseTracker.insights(entries, now: at(9, 20), calendar: cal)
        #expect(insights.count == 3)
        #expect(insights.map(\.kind) == [.goal, .trend, .favourite])
        #expect(insights[0].text.hasPrefix("60 min"))
        #expect(insights[1].text.hasPrefix("60 min ahead"))
    }

    @Test func restNudgeAfterThreeDaysOff() {
        let insights = ExerciseTracker.insights([entry(2, 30)], now: at(9), calendar: cal)
        #expect(insights.first?.kind == .rest)
        #expect(insights.first?.text.hasPrefix("7 days off") == true)
    }
}

@Suite("Sleep insights")
struct SleepInsightsTests {
    private func week(nights: Int, average: Double?, spread: Double?, change: Double?) -> SleepWeekSummary {
        SleepWeekSummary(nights: nights, averageAsleepSeconds: average, averageInBedSeconds: nil, bedtimeSpreadMinutes: spread,
                         consistency: nil, priorWeekAverageAsleepSeconds: nil, changeVsPriorWeekSeconds: change, series: [])
    }

    @Test func shortSleepSaysByHowMuch() {
        let insights = SleepInsights.make(week(nights: 5, average: 6 * 3600, spread: 75, change: -30 * 60))
        #expect(insights.map(\.kind) == [.duration, .routine, .trend])
        #expect(insights[0].text == "Averaging 6 h. About 1 h short of 7 h.")
        #expect(insights[2].text.hasPrefix("30 min less"))
    }

    @Test func tooFewNightsSaysNothing() {
        #expect(SleepInsights.make(week(nights: 2, average: 8 * 3600, spread: nil, change: nil)).isEmpty)
    }

    @Test func barsAverageNightsAndLeaveGapsEmpty() {
        let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        let tuesday = cal.date(byAdding: .day, value: 1, to: monday)!
        let nights = [SleepNight(night: monday, source: .manual, asleepSeconds: 6 * 3600),
                      SleepNight(night: tuesday, source: .manual, asleepSeconds: 8 * 3600)]
        let daily = SleepInsights.bars(nights, by: .day, count: 3, now: at(8), calendar: cal)
        #expect(daily.map(\.hours) == [nil, 6, 8])
        let weekly = SleepInsights.bars(nights, by: .weekOfYear, count: 1, now: at(8), calendar: cal)
        #expect(weekly.first?.hours == 7)
    }

    @Test func shortfallUsesTheGoalForYourAge() {
        let insights = SleepInsights.make(week(nights: 5, average: 7 * 3600, spread: nil, change: nil),
                                          target: 8 * 3600, upper: 10 * 3600)
        #expect(insights.first?.text == "Averaging 7 h. About 1 h short of 8 h.")
    }

    @Test func longSleepAboveTheRangeSaysSoKindly() {
        let long = SleepInsights.make(week(nights: 5, average: 10 * 3600, spread: nil, change: nil),
                                      target: 7 * 3600, upper: 9 * 3600)
        #expect(long.first?.text.hasPrefix("Averaging 10 h, more than the 9 h") == true)
        let justAbove = SleepInsights.make(week(nights: 5, average: 9.25 * 3600, spread: nil, change: nil),
                                           target: 7 * 3600, upper: 9 * 3600)
        #expect(justAbove.first?.text.hasSuffix("Well rested looks good on you.") == true)
    }

    @Test func middlingSpreadIsSkipped() {
        let insights = SleepInsights.make(week(nights: 4, average: 7.5 * 3600, spread: 45, change: 5 * 60))
        #expect(insights.map(\.kind) == [.duration])
    }
}
