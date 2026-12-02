import Foundation
import Testing
@testable import FormCore

@Suite("Heart zones, cardio fitness, recovery")
struct HeartFitnessTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    func daysAgo(_ d: Int, _ v: Double) -> DatedValue { DatedValue(date: cal.date(byAdding: .day, value: -d, to: now)!, value: v) }

    @Test func karvonenZones() throws {
        let max = try #require(HeartFitness.maxHeartRate(age: 30))
        #expect(max == 187)
        let zones = HeartFitness.zones(max: max, resting: 60)
        #expect(zones.count == 5)
        #expect(zones[0].lower == 124) // 60 + 0.5 × 127 = 123.5
        #expect(zones[1].lower == 136)
        #expect(zones[4].upper == 187)
        #expect(zones[0].upper == zones[1].lower - 1)
        #expect(HeartFitness.zones(max: 200, resting: nil)[0].lower == 100)
        #expect(HeartFitness.maxHeartRate(age: 8) == nil)
    }

    @Test func restingNeedsThreeSaneDays() {
        #expect(HeartFitness.restingForZones([daysAgo(1, 58), daysAgo(2, 61)]) == nil)
        #expect(HeartFitness.restingForZones([daysAgo(1, 58), daysAgo(2, 61), daysAgo(3, 200), daysAgo(4, 60)]) == 60)
    }

    @Test func cardioFitnessNeedsSpreadReadings() throws {
        // Three readings in 5 days do not count.
        #expect(HeartFitness.cardioFitness([daysAgo(1, 40), daysAgo(3, 41), daysAgo(5, 42)], asOf: now, calendar: cal) == nil)
        let recent = [daysAgo(2, 42), daysAgo(10, 43), daysAgo(20, 41)]
        let earlier = [daysAgo(50, 39), daysAgo(60, 40), daysAgo(75, 40)]
        let f = try #require(HeartFitness.cardioFitness(recent + earlier, asOf: now, calendar: cal))
        #expect(f.value == 42)
        #expect(f.change == 2)
        #expect(f.readings == 3)
    }

    @Test func recoveryUsualAfterFive() throws {
        let r = try #require(HeartFitness.recovery((1...6).map { daysAgo(10 - $0, Double(20 + $0)) }))
        #expect(r.latest == 26)
        #expect(r.usual == 22...24)
        #expect(HeartFitness.recovery([daysAgo(1, 20), daysAgo(2, 22)])?.usual == nil)
    }
}
