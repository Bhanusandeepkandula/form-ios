import Foundation
import Testing
@testable import FormCore

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func at(_ day: Int, _ hour: Int) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
}

@Suite("Coach glance")
struct CoachGlanceTests {
    @Test func energyLeftCountsToTheTopOfTheRange() {
        #expect(CoachGlance.energyLeft(eaten: 1420, range: ValueRange(2200, 2400)) == .left(980))
        #expect(CoachGlance.energyLeft(eaten: 2400, range: ValueRange(2200, 2400)) == .left(0))
    }

    @Test func energyAboveTheRangeIsOverNeverNegative() {
        #expect(CoachGlance.energyLeft(eaten: 2550, range: ValueRange(2200, 2400)) == .over(150))
    }

    @Test func negativeIntakeIsTreatedAsZero() {
        #expect(CoachGlance.energyLeft(eaten: -50, range: ValueRange(2000, 2200)) == .left(2200))
        #expect(CoachGlance.proteinLeft(eaten: -5, range: ValueRange(120, 140)) == .left(120))
    }

    @Test func proteinCountsToTheBottomOfTheRange() {
        #expect(CoachGlance.proteinLeft(eaten: 89, range: ValueRange(120, 140)) == .left(31))
        #expect(CoachGlance.proteinLeft(eaten: 120, range: ValueRange(120, 140)) == .reached)
        #expect(CoachGlance.proteinLeft(eaten: 180, range: ValueRange(120, 140)) == .reached)
    }

    @Test func emptyTranscriptHasNoRows() {
        #expect(CoachGlance.layout([], now: at(29, 12), calendar: utc).isEmpty)
    }

    @Test func todaysConversationHasNoDividerAndAlternatingRuns() {
        let items = [
            CoachGlance.TranscriptItem(isUser: true, date: at(29, 9)),
            CoachGlance.TranscriptItem(isUser: false, date: at(29, 9)),
            CoachGlance.TranscriptItem(isUser: false, date: at(29, 10)),
            CoachGlance.TranscriptItem(isUser: true, date: at(29, 11)),
        ]
        let rows = CoachGlance.layout(items, now: at(29, 12), calendar: utc)
        #expect(rows.map(\.showsDayDivider) == [false, false, false, false])
        #expect(rows.map(\.startsRun) == [true, true, false, true])
    }

    @Test func dividerOnlyWhenTheDayChanges() {
        let items = [
            CoachGlance.TranscriptItem(isUser: true, date: at(27, 20)),
            CoachGlance.TranscriptItem(isUser: false, date: at(27, 20)),
            CoachGlance.TranscriptItem(isUser: false, date: at(29, 8)),
            CoachGlance.TranscriptItem(isUser: true, date: at(29, 9)),
        ]
        let rows = CoachGlance.layout(items, now: at(29, 12), calendar: utc)
        #expect(rows.map(\.showsDayDivider) == [true, false, true, false])
        // A new day starts a new run even from the same speaker.
        #expect(rows[2].startsRun)
    }

    @Test func dayTitles() {
        let now = at(29, 12)
        #expect(CoachGlance.dayTitle(for: at(29, 1), now: now, calendar: utc) == .today)
        #expect(CoachGlance.dayTitle(for: at(28, 23), now: now, calendar: utc) == .yesterday)
        #expect(CoachGlance.dayTitle(for: at(20, 15), now: now, calendar: utc) == .date(at(20, 0)))
    }
}
