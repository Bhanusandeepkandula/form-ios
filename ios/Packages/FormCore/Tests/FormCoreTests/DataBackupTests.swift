import Foundation
import Testing
@testable import FormCore

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func day(_ d: Int, _ hour: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))!
}

private struct TestFile: Codable, Equatable {
    var header: DataBackupHeader
    var settings: [String: DataBackupSetting]
    var nights: [NightSession]
    var moments: [Date]
}

@Suite("Data backup")
struct DataBackupTests {
    @Test func roundTripKeepsDatesAndSettings() throws {
        let moment = Date(timeIntervalSince1970: 1_790_000_000.123)
        let night = NightSession(start: day(3, 22))
        let file = TestFile(
            header: DataBackupHeader(exportedAt: moment, appVersion: "4.0 (12)", includesPhotos: false),
            settings: ["form.theme": .string("cobalt"), "form.steps.goal": .number(8_000), "photos.lockEnabled": .bool(true),
                       "form.smartNudges.disabledKinds": .strings(["water", "sleep"])],
            nights: [night], moments: [moment, day(4, 7)])
        let data = try DataBackup.encoder().encode(file)
        let back = try DataBackup.decoder().decode(TestFile.self, from: data)
        #expect(back.settings == file.settings)
        #expect(back.nights.map(\.id) == [night.id])
        #expect(abs(back.moments[0].timeIntervalSince(moment)) < 0.001)
        #expect(back.moments[1] == day(4, 7))
        #expect(back.header.format == "form.backup")
        #expect(DataBackup.check(data) == .ok)
    }

    @Test func versionCheck() {
        #expect(DataBackup.check(Data(#"{"format":"form.backup","schemaVersion":1}"#.utf8)) == .ok)
        #expect(DataBackup.check(Data(#"{"format":"form.backup","schemaVersion":7}"#.utf8)) == .newer(7))
        #expect(DataBackup.check(Data(#"{"format":"form.local-export","formatVersion":1}"#.utf8)) == .notBackup)
        #expect(DataBackup.check(Data(#"{"format":"form.backup"}"#.utf8)) == .notBackup)
        #expect(DataBackup.check(Data("not json".utf8)) == .notBackup)
    }

    @Test func mergeSkipsKnownIDsKeysAndRepeats() {
        struct Item { var id: UUID; var date: Date }
        let a = UUID(), b = UUID(), c = UUID()
        let incoming = [Item(id: a, date: day(1, 7)), Item(id: b, date: day(2, 7)), Item(id: b, date: day(2, 7)),
                        Item(id: c, date: day(3, 7)), Item(id: UUID(), date: day(3, 7))]
        let kept = DataBackup.newItems(incoming, existingIDs: [a], existingKeys: [DataBackup.momentKey(day(2, 7))],
                                       id: \.id, key: { DataBackup.momentKey($0.date) })
        #expect(kept.map(\.id) == [c])
        let byID = DataBackup.newItems(incoming, existingIDs: [], id: \.id)
        #expect(byID.count == 4)
    }

    @Test func fileNames() {
        #expect(DataBackup.fileName(.backup, on: day(9, 15), calendar: utc) == "FORM-backup-2026-11-09.json")
        #expect(DataBackup.fileName(.dailyCSV, on: day(9), calendar: utc) == "FORM-daily-2026-11-09.csv")
    }

    @Test func previewDropsEmptyTypes() {
        let p = DataBackupPreview(counts: [("Weigh-ins", 3), ("Water", 0)], dates: [day(5), day(1), day(9)])
        #expect(p.lines.map(\.title) == ["Weigh-ins"])
        #expect(p.first == day(1) && p.last == day(9) && p.total == 3)
    }

    @Test func csvLeavesMissingCellsEmpty() {
        let rows = DataBackupCSV.rows(steps: [DatedValue(date: day(2, 10), value: 8_123)],
                                      distanceMeters: [DatedValue(date: day(2, 10), value: 5_430)],
                                      weightKg: [DatedValue(date: day(1, 7), value: 92.35)], calendar: utc)
        let csv = DataBackupCSV.make(rows, calendar: utc)
        #expect(csv == DataBackupCSV.header + "\n2026-11-01,,,,,,,92.4,\n2026-11-02,8123,5.43,,,,,,\n"
                || csv == DataBackupCSV.header + "\n2026-11-01,,,,,,,92.3,\n2026-11-02,8123,5.43,,,,,,\n")
    }
}
