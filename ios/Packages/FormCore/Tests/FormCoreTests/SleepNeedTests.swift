import Foundation
import Testing
@testable import FormCore

@Suite("Sleep need, debt and regularity")
struct SleepNeedTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func day(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d))! }
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))! }
    func night(_ d: Int, hours: Double) -> SleepNight {
        SleepNight(night: day(d), source: SleepSource(id: "watch", name: "Watch"), asleepSeconds: hours * 3600)
    }

    @Test func debtSkipsMissingNightsAndSuggestsCatchUp() throws {
        let nights = [night(25, hours: 6), night(27, hours: 6), night(29, hours: 6)]
        let debt = try #require(SleepNeed.debt(nights, goalSeconds: 8 * 3600, asOf: at(29, 9), calendar: cal))
        #expect(debt.measuredNights == 3)
        #expect(debt.nights.count == 14)
        #expect(debt.nights.filter { $0.differenceSeconds == nil }.count == 11) // gaps, not zeros
        #expect(debt.netSeconds == -6 * 3600)
        #expect(debt.catchUpMinutesPerNight == 50) // 360 min / 7 = 51 → 50
        #expect(SleepNeed.debt(Array(nights.prefix(2)), goalSeconds: 8 * 3600, asOf: at(29, 9), calendar: cal) == nil)
    }

    @Test func evenWithinFifteenMinutes() throws {
        let nights = [night(27, hours: 8.1), night(28, hours: 7.9), night(29, hours: 8.1)]
        let debt = try #require(SleepNeed.debt(nights, goalSeconds: 8 * 3600, asOf: at(29, 9), calendar: cal))
        #expect(debt.isEven)
        #expect(debt.catchUpMinutesPerNight == nil)
    }

    @Test func needComesFromFreeNights() {
        // 29 Nov 2026 is a Sunday, 28 a Saturday.
        let nights = [night(24, hours: 6.5), night(25, hours: 6.5), night(28, hours: 8), night(29, hours: 9)]
        #expect(SleepNeed.need(nights, asOf: at(29, 9), calendar: cal) == 8.75 * 3600)
        #expect(SleepNeed.need([night(24, hours: 6), night(25, hours: 6), night(26, hours: 6)], asOf: at(29, 9), calendar: cal) == nil)
    }

    @Test func bedtimeRangeCrossesMidnight() throws {
        let beds = [at(20, 23, 0), at(21, 23, 30), at(22, 0, 30), at(23, 23, 15), at(24, 23, 45)]
        let r = try #require(SleepNeed.range(beds, asOf: at(29, 9), calendar: cal))
        #expect(ClockRange.clock(r.lower) == "23:15")
        #expect(ClockRange.clock(r.upper) == "23:45")
    }

    @Test func tonightBedtime() throws {
        let wakes = [at(27, 7), at(28, 7, 10), at(29, 6, 50)]
        let bed = try #require(SleepNeed.tonightBedtime(wakeTimes: wakes, goalSeconds: 8 * 3600, catchUpMinutes: 15, asOf: at(29, 9), calendar: cal))
        #expect(ClockRange.clock(bed) == "22:45")
    }

    @Test func regularityIndex() throws {
        let same: [Date: [DateInterval]] = Dictionary(uniqueKeysWithValues: (20...26).map { d in
            (day(d), [DateInterval(start: at(d - 1, 23), end: at(d, 7))])
        })
        #expect(try #require(SleepNeed.regularityIndex(same, calendar: cal)) == 100)
        var shifted = same
        shifted[day(26)] = [DateInterval(start: at(26, 2), end: at(26, 10))]
        let sri = try #require(SleepNeed.regularityIndex(shifted, calendar: cal))
        #expect(sri < 100 && sri > 80)
        #expect(SleepNeed.band(sri) == .veryRegular)
        #expect(SleepNeed.regularityIndex([day(20): []], calendar: cal) == nil)
    }

    @Test func wearableSources() {
        #expect(DeviceCapabilities.isWearable(productType: "Watch7,1", bundleID: "com.apple.health"))
        #expect(!DeviceCapabilities.isWearable(productType: "iPhone18,2", bundleID: "com.apple.health"))
        #expect(DeviceCapabilities.isWearable(productType: nil, bundleID: "com.ouraring.oura"))
        #expect(!DeviceCapabilities.phoneOnly.hasWearable)
    }
}

@Suite("Sleep stage shares")
struct StageShareTests {
    @Test func usualNeedsFiveNights() {
        let src = SleepSource(id: "watch", name: "Watch")
        func n(_ d: Int, deep: Double) -> SleepNight {
            SleepNight(night: Date(timeIntervalSince1970: Double(d) * 86_400), source: src, asleepSeconds: 28_800,
                       coreSeconds: 28_800 - deep - 7_200, deepSeconds: deep, remSeconds: 7_200)
        }
        let history = (1...6).map { n($0, deep: 3_600) }
        let last = n(7, deep: 1_800)
        let shares = SleepNeed.stageShares(lastNight: last, history: history + [last])
        #expect(shares.first?.stage == .deep)
        #expect(shares.first?.share == 0.0625)
        #expect(shares.first?.usual == 0.125...0.125)
        #expect(SleepNeed.stageShares(lastNight: last, history: Array(history.prefix(4))).first?.usual == nil)
    }
}
