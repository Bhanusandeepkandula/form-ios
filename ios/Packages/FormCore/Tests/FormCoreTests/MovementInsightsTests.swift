import Foundation
import Testing
@testable import FormCore

private let cal = Calendar.gregorianUTC

private func at(_ d: Int, month: Int = 11, hour: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: hour))!
}

/// `perHour` steps in each of hours 0..<`hours` on day `d`.
private func hours(_ d: Int, month: Int = 11, perHour: Double, hours: Int = 24) -> [DatedValue] {
    (0..<hours).map { DatedValue(date: at(d, month: month, hour: $0), value: perHour) }
}

@Suite("Movement insights")
struct MovementInsightsTests {
    @Test func paceNeedsFivePriorDays() {
        let now = at(25, hour: 12)
        let few = (21...24).flatMap { hours($0, perHour: 100) } + hours(25, perHour: 100, hours: 13)
        #expect(MovementInsights.stepsPace(hourly: few, now: now, calendar: cal) == nil)
    }

    @Test func paceAheadBehindSame() throws {
        let now = at(25, hour: 11)
        let past = (18...24).flatMap { hours($0, perHour: 100) }
        let ahead = try #require(MovementInsights.stepsPace(hourly: past + hours(25, perHour: 300, hours: 12), now: now, calendar: cal))
        #expect(ahead.pace == .ahead)
        #expect(ahead.today.count == 12)
        #expect(ahead.usualByNow == 1_200)
        #expect(ahead.todayTotal == 3_600)
        #expect(ahead.daysCompared == 7)
        let behind = try #require(MovementInsights.stepsPace(hourly: past + hours(25, perHour: 20, hours: 12), now: now, calendar: cal))
        #expect(behind.pace == .behind)
        let same = try #require(MovementInsights.stepsPace(hourly: past + hours(25, perHour: 101, hours: 12), now: now, calendar: cal))
        #expect(same.pace == .same)
        #expect(same.pace.sentence.hasPrefix("You're taking about the same"))
    }

    @Test func paceIgnoresDaysBeyondLookback() {
        let now = at(25, hour: 12)
        let old = (1...10).flatMap { hours($0, perHour: 100) } // more than 7 days back
        let data = old + hours(24, perHour: 100) + hours(25, perHour: 100, hours: 13)
        #expect(MovementInsights.stepsPace(hourly: data, now: now, calendar: cal, lookbackDays: 7) == nil)
    }

    @Test func weekAveragesDaysWithData() throws {
        let now = at(25, hour: 9)
        let series = [DatedValue(date: at(19), value: 1_000), DatedValue(date: at(22, hour: 8), value: 2_000),
                      DatedValue(date: at(22, hour: 18), value: 1_000), DatedValue(date: at(25), value: 3_000),
                      DatedValue(date: at(18), value: 99_000)] // outside the 7 days
        let week = try #require(MovementInsights.week(series, now: now, calendar: cal))
        #expect(week.dates.count == 7)
        #expect(week.dates.first == at(19))
        #expect(week.values[3] == 3_000)
        #expect(week.values[1] == nil)
        #expect(week.daysWithData == 3)
        #expect(abs(week.average - 7_000.0 / 3) < 0.001)
    }

    @Test func weekNeedsThreeDays() {
        let series = [DatedValue(date: at(24), value: 1), DatedValue(date: at(25), value: 1)]
        #expect(MovementInsights.week(series, now: at(25), calendar: cal) == nil)
    }

    @Test func monthsCompareThroughYesterday() throws {
        let now = at(10, month: 12, hour: 15)
        let thisMonth = (1...10).map { DatedValue(date: at($0, month: 12), value: $0 == 10 ? 50_000 : 8_000) }
        let lastMonth = (1...30).map { DatedValue(date: at($0, month: 11), value: 6_000) }
        let months = try #require(MovementInsights.months(thisMonth + lastMonth, now: now, calendar: cal))
        #expect(months.thisAverage == 8_000) // today left out
        #expect(months.lastAverage == 6_000)
        #expect(months.sentence.contains("more steps"))
    }

    @Test func monthsNeedDataInBoth() {
        let now = at(10, month: 12)
        let thisMonth = (1...9).map { DatedValue(date: at($0, month: 12), value: 8_000) }
        #expect(MovementInsights.months(thisMonth, now: now, calendar: cal) == nil)
    }

    @Test func lastReadingsKeepsNewestSeven() {
        let series = (1...10).reversed().map { DatedValue(date: at($0), value: Double($0)) }
        let last = MovementInsights.lastReadings(series)
        #expect(last.map(\.value) == [4, 5, 6, 7, 8, 9, 10])
    }
}
