import Foundation
import Testing
@testable import FormCore

private let cal = Calendar.gregorianUTC
private let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15, minute: 30))!
private let today = cal.startOfDay(for: now)
private func daysAgo(_ d: Int) -> Date { cal.date(byAdding: .day, value: -d, to: today)! }

@Suite("Sample activity")
struct SampleActivityTests {
    private let days = SampleActivity.days(from: daysAgo(60), through: now, calendar: cal)
    private func steps(_ d: Int) -> Double? { days.first { $0.date == daysAgo(d) }?.steps }

    @Test func isDeterministicAndEndsToday() {
        #expect(days == SampleActivity.days(from: daysAgo(60), through: now, calendar: cal))
        #expect(days.last?.date == today)
        #expect(days.first?.date == daysAgo(60))
        #expect(zip(days, days.dropFirst()).allSatisfy { $0.date < $1.date })
    }

    @Test func scenariosSitWhereTheyShould() {
        let goal = DailyInsights.defaultStepGoal
        #expect((1...8).allSatisfy { (steps($0) ?? 0) >= goal })
        #expect((steps(9) ?? .infinity) < goal)
        #expect((10...23).allSatisfy { (steps($0) ?? 0) >= goal })
        #expect(steps(17) == 25_380)
        #expect((steps(34) ?? .infinity) < 500)
        #expect(steps(47) == nil)
        // Today is partly done: less than the whole day, more than nothing by mid-afternoon.
        let partial = steps(0) ?? 0
        #expect(partial > 0 && partial < SampleActivity.todayTarget)
    }

    @Test func streaksReadAsStreaks() {
        let series = days.map { DatedValue(date: $0.date, value: $0.steps) }
        let streak = HistoryStats.dayStreak(series, now: daysAgo(1), calendar: cal) { $0 >= DailyInsights.defaultStepGoal }
        #expect(streak.current == 8)
        #expect(streak.longest == 14)
    }

    @Test func weekendsOutsideTheStreaksAreLazy() {
        let lazy = days.filter { day in
            let d = cal.dateComponents([.day], from: day.date, to: today).day ?? 0
            let weekday = cal.component(.weekday, from: day.date)
            return d > 36 && (weekday == 1 || weekday == 7)
        }
        #expect(!lazy.isEmpty)
        #expect(lazy.allSatisfy { $0.steps < 3_500 })
    }

    @Test func otherMetricsFollowSteps() {
        for day in days {
            #expect(day.distanceMeters > day.steps * 0.6 && day.distanceMeters < day.steps * 0.8)
            #expect(day.activeKcal > 0 && day.floors >= 0)
            if day.steps < 2_000 { #expect(day.walkingSpeed == nil) } else { #expect((1.0...1.4).contains(day.walkingSpeed ?? 0)) }
        }
    }

    @Test func hoursAddUpToTheDay() {
        let hourly = SampleActivity.hourlySteps(from: daysAgo(13), now: now, calendar: cal)
        #expect(hourly.allSatisfy { $0.date < now })
        for d in [0, 3, 12] {
            let day = daysAgo(d)
            let sum = hourly.filter { cal.isDate($0.date, inSameDayAs: day) }.map(\.value).reduce(0, +)
            #expect(abs(sum - (steps(d) ?? 0)) <= 24) // each hour rounds on its own
        }
    }

    @Test func lastYearIsLowerThanThisYear() {
        let start = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
        let year = SampleActivity.days(from: start, through: now, calendar: cal)
        func average(_ y: Int, months: ClosedRange<Int>) -> Double {
            let v = year.filter { cal.component(.year, from: $0.date) == y && months.contains(cal.component(.month, from: $0.date)) }
            return v.map(\.steps).reduce(0, +) / Double(max(1, v.count))
        }
        #expect(average(2025, months: 1...9) < average(2026, months: 1...9))
    }
}

@Suite("Sample night")
struct SampleNightTests {
    private let bed = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 23, minute: 10))!

    @Test func estimatesLikeARealNight() {
        let night = SampleNight.make(bedtime: bed, asleepHours: 7, latencyMinutes: 18, wakeUps: 1,
                                     snoringMinutes: 24, coughs: 1, seed: 1)
        let s = NightEstimator.summary(night)
        #expect(s.motionAvailable)
        #expect(s.asleepSeconds > 6 * 3600 && s.asleepSeconds < 7.5 * 3600)
        #expect(s.deepSeconds > 0 && s.lightSeconds > 0)
        #expect(s.snoringMinutes == 24)
        #expect(s.coughCount == 1)
        #expect(s.awakeSeconds > 0)
        #expect(NightScore.make(s) != nil)
        #expect(NightEstimator.sleepNight(night, calendar: cal)?.night == cal.startOfDay(for: bed.addingTimeInterval(12 * 3600)))
        #expect(night.events.allSatisfy { $0.clipFile == nil })
    }

    @Test func shortNightIsShort() {
        let s = NightEstimator.summary(SampleNight.make(bedtime: bed, asleepHours: 4.5, latencyMinutes: 40, seed: 2))
        #expect(s.asleepSeconds < 5 * 3600)
        #expect((s.latencySeconds ?? 0) >= 35 * 60)
    }
}
