import Foundation
import Testing
@testable import FormCore

@Suite("Water unit")
struct WaterUnitTests {
    let en = Locale(identifier: "en_US")

    @Test func convertsBothWays() {
        #expect(WaterUnit.ml.fromMl(250) == 250)
        #expect(abs(WaterUnit.oz.fromMl(WaterUnit.oz.toMl(8)) - 8) < 1e-9)
        #expect(abs(WaterUnit.oz.toMl(1) - 29.5735) < 1e-9)
    }

    @Test func sliderStepsStayInsideTheEntryRange() {
        for unit in WaterUnit.allCases {
            let values = unit.sliderValues
            #expect(values.count == 20)
            #expect(values.first == unit.step)
            #expect(values.allSatisfy { Hydration.entryRangeMl.contains(unit.toMl($0)) })
            #expect(values.contains(unit.defaultAmount))
        }
        #expect(WaterUnit.ml.sliderValues.last == 1_000)
        #expect(WaterUnit.oz.sliderValues.last == 40)
    }

    @Test func formats() {
        #expect(WaterUnit.ml.volume(350, en) == "350 ml")
        #expect(WaterUnit.oz.volume(WaterUnit.oz.toMl(12), en) == "12 oz")
        #expect(WaterUnit.ml.total(2_500, en) == "2.5 L")
        #expect(WaterUnit.ml.total(350, en) == "350 ml")
        #expect(WaterUnit.oz.total(2_500, en) == "85 oz")
        #expect(WaterUnit.ml.spoken(250, en) == "250 millilitres")
        #expect(WaterUnit.oz.spoken(WaterUnit.oz.toMl(1), en) == "1 ounce")
    }

    @Test func nearestIndex() {
        #expect(WaterUnit.ml.nearestIndex(toMl: 250) == 4)
        #expect(WaterUnit.ml.nearestIndex(toMl: 5_000) == 19)
        #expect(WaterUnit.oz.nearestIndex(toMl: 240) == 3) // about 8 oz
    }

    @Test func insightsUseTheUnit() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15))!
        let entries = (1...3).map { DatedValue(date: utc.date(byAdding: .day, value: -$0, to: now)!, value: 2_000) }
        let lines = WaterInsights.lines(entries, goalMl: 2_500, streak: .init(current: 0, longest: 0), now: now,
                                        calendar: utc, locale: en, unit: .oz)
        #expect(lines.first?.text == "68 oz a day this week, 80% of your goal.")
    }
}
