import Foundation
import Testing
@testable import FormCore

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.firstWeekday = 2
    return c
}()

private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Suite("Trends report")
struct TrendsReportTests {
    let now = day(2026, 11, 29, hour: 15) // Sunday

    @Test func dailyCombinesSumsAndMeans() {
        let samples = [DatedValue(date: day(2026, 11, 28, hour: 8), value: 2),
                       DatedValue(date: day(2026, 11, 28, hour: 20), value: 4),
                       DatedValue(date: day(2026, 11, 29, hour: 9), value: 1)]
        #expect(TrendsReport.daily(samples, kind: .sum, calendar: utc).map(\.value) == [6, 1])
        #expect(TrendsReport.daily(samples, kind: .mean, calendar: utc).map(\.value) == [3, 1])
    }

    @Test func intervalsStartAtThePeriodAndEndTomorrow() {
        let tomorrow = day(2026, 11, 30)
        #expect(TrendsReport.interval(.day, now: now, calendar: utc) == DateInterval(start: day(2026, 11, 29), end: tomorrow))
        #expect(TrendsReport.interval(.week, now: now, calendar: utc).start == day(2026, 11, 23))
        #expect(TrendsReport.interval(.month, now: now, calendar: utc).start == day(2026, 11, 1))
        #expect(TrendsReport.interval(.year, now: now, calendar: utc) == DateInterval(start: day(2026, 1, 1), end: tomorrow))
        #expect(TrendsReport.baselineInterval(.day, now: now, calendar: utc) == DateInterval(start: day(2026, 11, 22), end: day(2026, 11, 29)))
        #expect(TrendsReport.baselineInterval(.week, now: now, calendar: utc) == TrendsReport.interval(.week, now: now, calendar: utc))
    }

    @Test func figureSkipsMissingDays() {
        let daily = [DatedValue(date: day(2026, 11, 23), value: 4_000), DatedValue(date: day(2026, 11, 25), value: 6_000),
                     DatedValue(date: day(2026, 11, 20), value: 99_999)] // last week, outside
        let week = TrendsReport.interval(.week, now: now, calendar: utc)
        let sum = TrendsReport.figure(daily, kind: .sum, in: week)
        #expect(sum.value == 10_000)
        #expect(sum.dailyAverage == 5_000) // two logged days, not seven
        #expect(sum.days == 2)
        #expect(sum.low == 4_000 && sum.high == 6_000)
        #expect(TrendsReport.figure(daily, kind: .mean, in: week).value == 5_000)
    }

    @Test func noDataIsMissingNotZero() {
        let f = TrendsReport.figure([], kind: .sum, in: TrendsReport.interval(.day, now: now, calendar: utc))
        #expect(f.value == nil)
        #expect(f.dailyAverage == nil)
        #expect(f.days == 0)
    }

    @Test func daysMeetingCountsOnlyDaysWithData() {
        let daily = [DatedValue(date: day(2026, 11, 23), value: 2_500), DatedValue(date: day(2026, 11, 24), value: 1_000)]
        let r = TrendsReport.daysMeeting(daily, in: TrendsReport.interval(.week, now: now, calendar: utc)) { $0 >= 2_000 }
        #expect(r.met == 1)
        #expect(r.days == 2)
    }

    @Test func yearMonthsBestAndChange() {
        var daily: [DatedValue] = []
        for d in 1...10 {
            daily.append(DatedValue(date: day(2026, 3, d), value: 1_000))
            daily.append(DatedValue(date: day(2026, 11, d), value: 3_000))
            daily.append(DatedValue(date: day(2025, 2, d), value: 1_000))
        }
        daily.append(DatedValue(date: day(2026, 11, 12), value: 9_000))
        daily.append(DatedValue(date: day(2025, 12, 5), value: 50_000)) // after this date last year: not compared
        let year = TrendsReport.year(daily, now: now, calendar: utc)
        #expect(year.months.count == 12)
        #expect(year.currentMonth == 10)
        #expect(year.months[2] == 1_000)
        #expect(year.months[0] == nil)
        #expect(year.months[11] == nil)
        #expect(year.bestMonth == 10)
        #expect(year.bestDay == DatedValue(date: day(2026, 11, 12), value: 9_000))
        #expect(year.lastYearAverage == 1_000)
        // (1000*10 + 3000*10 + 9000) / 21 = 2333.3 → +133 %
        #expect(year.change == .up(percent: 133))
    }

    @Test func yearChangeNeedsAWeekInBothYears() {
        let daily = (1...10).map { DatedValue(date: day(2026, 6, $0), value: 5_000) }
            + (1...3).map { DatedValue(date: day(2025, 6, $0), value: 4_000) }
        #expect(TrendsReport.year(daily, now: now, calendar: utc).change == nil)
    }

    @Test func bedtimeAveragesAcrossMidnight() {
        func night(_ d: Int, bedHour: Int, bedMinute: Int = 0) -> SleepNight {
            let wake = day(2026, 11, d)
            let bed = utc.date(byAdding: .minute, value: bedHour * 60 + bedMinute - 24 * 60, to: wake)!
            return SleepNight(night: wake, source: .manual, asleepSeconds: 7 * 3600, bedtime: bed)
        }
        let week = TrendsReport.interval(.week, now: now, calendar: utc)
        let r = TrendsReport.bedtime([night(24, bedHour: 23), night(25, bedHour: 25), night(26, bedHour: 24)], in: week)
        #expect(r.averageMinutes == 0) // midnight, not noon
        #expect(r.consistency == .variable) // spread ≈ 49 min
        let one = TrendsReport.bedtime([night(24, bedHour: 22, bedMinute: 30)], in: week)
        #expect(one.averageMinutes == Double(22 * 60 + 30))
        #expect(one.consistency == nil)
    }
}
