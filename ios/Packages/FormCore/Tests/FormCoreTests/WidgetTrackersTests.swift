import Foundation
import Testing
@testable import FormCore

@Suite("Widget trackers")
struct WidgetTrackersTests {
    let cal = Calendar.gregorianUTC

    func at(_ day: Int, _ hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    @Test func weekHasSevenDaysEndingTodayAndKeepsGapsNil() {
        let week = SnapshotTrackers.week(endingAt: at(29, 20), calendar: cal,
                                         steps: [DatedValue(date: at(29, 0), value: 4000)],
                                         waterMl: [DatedValue(date: at(28, 9), value: 250), DatedValue(date: at(28, 15), value: 500),
                                                   DatedValue(date: at(20), value: 999)],
                                         sleepMinutes: [DatedValue(date: at(23, 7), value: 420)])
        #expect(week.count == 7)
        #expect(week.first?.date == cal.startOfDay(for: at(23)))
        #expect(week.last?.date == cal.startOfDay(for: at(29)))
        #expect(week[6].steps == 4000)
        #expect(week[5].waterMl == 750)
        #expect(week[0].sleepMinutes == 420)
        #expect(week[4].steps == nil && week[4].waterMl == nil && week[4].kcal == nil)
    }

    @Test func rebuildingTheWeekKeepsAnotherTrackersSeries() {
        var t = SnapshotTrackers()
        t.week = SnapshotTrackers.week(endingAt: at(29), calendar: cal, exerciseMinutes: [DatedValue(date: at(28), value: 30)])
        t.week = SnapshotTrackers.week(endingAt: at(29), calendar: cal, exerciseMinutes: t.series(\.exerciseMinutes),
                                       sleepMinutes: [DatedValue(date: at(29, 7), value: 420)])
        #expect(t.week[5].exerciseMinutes == 30)
        #expect(t.week[6].sleepMinutes == 420)
        #expect(t.series(\.steps).isEmpty)
    }

    @Test func oldSnapshotsWithoutTrackersStillDecode() throws {
        let old = WidgetSnapshot(generatedAt: at(29), day: cal.startOfDay(for: at(29)))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        json.removeValue(forKey: "trackers")
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.trackers == nil)
        let sample = SnapshotBuilder.sample(now: at(29), calendar: cal)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(sample)) == sample)
        #expect(sample.trackers?.week.count == 7)
    }

    @Test func kcalLeftNeedsAPlanAndGoesNegativeWhenOver() {
        var s = WidgetSnapshot(generatedAt: at(29), day: cal.startOfDay(for: at(29)), eatenKcal: 2500)
        #expect(s.kcalLeft == nil)
        s.calorieTarget = ValueRange(2200, 2400)
        #expect(s.kcalLeft == -100)
    }

    @Test func savedSettingsGainNewRulesSwitchedOff() {
        var old = ReminderSettings.defaults(wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60)
        old.rules.removeAll { $0.kind == .move || $0.kind == .streak }
        old.rules[0].isEnabled = true
        let migrated = old.addingMissingRules(wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60)
        #expect(migrated.rules.contains { $0.id == "move" && !$0.isEnabled })
        #expect(migrated.rules.contains { $0.id == "streak" && !$0.isEnabled })
        #expect(migrated.rules[0].isEnabled)
        #expect(migrated.addingMissingRules(wakeMinutes: 0, bedtimeMinutes: 0) == migrated)
    }

    @Test func watchSnapshotCarriesThemeAcrossMidnight() {
        let s = WatchSnapshot(day: cal.startOfDay(for: at(28)), updatedAt: at(28), theme: "ember")
        #expect(s.rolledOver(to: at(29), calendar: cal).theme == "ember")
        #expect(WatchSnapshot.make(widget: nil, water: nil, steps: nil, theme: "jade", now: at(29), calendar: cal).theme == "jade")
    }
}
