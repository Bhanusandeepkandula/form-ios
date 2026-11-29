import Foundation
import Testing
@testable import FormCore

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.firstWeekday = 2
    return c
}()
private let en = Locale(identifier: "en_US")

private func day(_ month: Int, _ day: Int) -> Date {
    utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: 0))!
}

@Suite("Steps history")
struct StepsHistoryTests {
    let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15))! // Sunday

    @Test func dayBarsAreSevenDaysEndingToday() {
        let daily = [DatedValue(date: day(11, 29), value: 900), DatedValue(date: day(11, 23), value: 4_000)]
        let bars = StepsHistory.bars(daily, period: .day, now: now, calendar: utc)
        #expect(bars.count == 7)
        #expect(bars.first?.start == day(11, 23))
        #expect(bars.first?.value == 4_000)
        #expect(bars[3].value == nil) // no data stays missing
        #expect(bars.last?.value == 900)
        #expect(bars.last?.isCurrent == true)
        #expect(bars.filter(\.isCurrent).count == 1)
    }

    @Test func weekBarsAverageLoggedDays() {
        let daily = [DatedValue(date: day(11, 24), value: 4_000), DatedValue(date: day(11, 25), value: 6_000)]
        let bars = StepsHistory.bars(daily, period: .week, now: now, calendar: utc)
        #expect(bars.count == 8)
        #expect(bars.last?.start == day(11, 23)) // Monday
        #expect(bars.last?.value == 5_000)
        #expect(bars.dropLast().allSatisfy { $0.value == nil })
    }

    @Test func monthBarsAndRangeStart() {
        let daily = [DatedValue(date: day(6, 10), value: 3_000), DatedValue(date: day(11, 2), value: 7_000)]
        let bars = StepsHistory.bars(daily, period: .month, now: now, calendar: utc)
        #expect(bars.count == 6)
        #expect(bars.first?.start == day(6, 1))
        #expect(bars.first?.value == 3_000)
        #expect(StepsHistory.rangeStart(now: now, calendar: utc) == day(6, 1))
    }

    @Test func noInsightsUntilThreeDays() {
        let daily = [DatedValue(date: day(11, 28), value: 5_000), DatedValue(date: day(11, 27), value: 5_000)]
        #expect(StepsHistory.insights(daily, goal: 6_000, now: now, calendar: utc, locale: en).isEmpty)
    }

    @Test func insightsAreNumbersFirstAndCapped() {
        let daily = (23...29).map { DatedValue(date: day(11, $0), value: Double($0 == 26 ? 9_000 : 5_000)) }
        let lines = StepsHistory.insights(daily, goal: 6_000, now: now, calendar: utc, locale: en)
        #expect(lines.count <= 3)
        #expect(lines.first?.id == "usual")
        #expect(lines.first?.text == "667 to go to match your usual 5,667.")
        #expect(lines[1].text == "1 of 7 days over 6,000. One more starts a habit.")
        #expect(lines.allSatisfy { $0.text.first?.isNumber == true })
    }

    @Test func bestDayNamesTheWeekday() {
        let daily = (24...28).map { DatedValue(date: day(11, $0), value: Double($0 == 26 ? 9_000 : 5_000)) }
        let lines = StepsHistory.insights(daily, goal: 20_000, now: now, calendar: utc, locale: en)
        #expect(lines.contains { $0.text == "9,000 on Thursday, your best this week." })
    }
}

@Suite("Water insights")
struct WaterInsightsTests {
    let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15))!

    @Test func weekAverageNeedsThreeDays() {
        let two = [DatedValue(date: day(11, 28), value: 2_000), DatedValue(date: day(11, 27), value: 2_000)]
        #expect(WaterInsights.lines(two, goalMl: 2_500, streak: .init(current: 0, longest: 0), now: now, calendar: utc).isEmpty)
        let three = two + [DatedValue(date: day(11, 26), value: 2_000)]
        let lines = WaterInsights.lines(three, goalMl: 2_500, streak: .init(current: 3, longest: 3), now: now, calendar: utc, locale: en)
        #expect(lines.map(\.text) == ["2.0 L a day this week, 80% of your goal.", "3 days in a row at goal. Keep it flowing."])
    }
}
