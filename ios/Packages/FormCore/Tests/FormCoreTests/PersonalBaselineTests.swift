import Foundation
import Testing
@testable import FormCore

@Suite("Personal baseline and overnight check")
struct PersonalBaselineTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    let today = Date(timeIntervalSince1970: 1_796_000_000)
    func series(_ values: [Double], ending day: Date) -> [DatedValue] {
        values.enumerated().map { i, v in
            DatedValue(date: cal.date(byAdding: .day, value: i - values.count + 1, to: cal.startOfDay(for: day))!, value: v)
        }
    }

    @Test func bandNeedsFourteenPriorDaysAndSkipsToday() throws {
        let steady = series(Array(repeating: 50, count: 13) + [200], ending: today)
        #expect(PersonalBaseline.band(steady, asOf: today, calendar: cal) == nil) // 13 prior days
        #expect(PersonalBaseline.daysCounted(steady, asOf: today, calendar: cal) == 13)
        let more = series((0..<20).map { 50 + Double($0 % 3) } + [200], ending: today)
        let band = try #require(PersonalBaseline.band(more, asOf: today, calendar: cal))
        #expect(band.contains(51))
        #expect(!band.contains(200))
    }

    @Test func twoFlaggedNightsInARow() {
        let base = (0..<20).map { 55 + Double($0 % 2) }
        let hrvBase = (0..<20).map { 60 + Double($0 % 3) }
        func readings(_ rhr: [Double], _ hrv: [Double], _ temp: [Double]) -> [OvernightCheck.Signal: [DatedValue]] {
            [.restingHeartRate: series(base + rhr, ending: today),
             .heartRateVariability: series(hrvBase + hrv, ending: today),
             .wristTemperature: series((0..<20).map { _ in 36.0 } + temp, ending: today)]
        }
        // Two nights high heart rate and low HRV.
        let sick = readings([64, 65], [40, 38], [36, 36])
        let heads = OvernightCheck.headsUp(sick, asOf: today, calendar: cal)
        #expect(heads?.map(\.signal) == [.restingHeartRate, .heartRateVariability])
        #expect(heads?.first?.isHigh == true)
        // Only last night: no message yet.
        #expect(OvernightCheck.headsUp(readings([56, 65], [61, 38], [36, 36]), asOf: today, calendar: cal) == nil)
        // Temperature plus one other is enough; temperature alone is not.
        #expect(!OvernightCheck.flagged(readings([56, 65], [61, 61], [36, 37]), day: today, calendar: cal).isEmpty)
        #expect(OvernightCheck.flagged(readings([56, 56], [61, 61], [36, 37]), day: today, calendar: cal).isEmpty)
    }
}
