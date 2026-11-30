import Foundation
import Testing
@testable import FormCore

@Suite struct NightInsightsTests {
    private let bed = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func statusRules() {
        #expect(NightStatus.asleep(6 * 3600) == .short)
        #expect(NightStatus.asleep(7.5 * 3600) == .good)
        #expect(NightStatus.asleep(10 * 3600) == .long)
        #expect(NightStatus.deep(share: 0.1) == .short)
        #expect(NightStatus.deep(share: 0.18) == .good)
        #expect(NightStatus.deep(share: 0.3) == .high)
        #expect(NightStatus.latency(seconds: 11 * 60) == .good)
        #expect(NightStatus.latency(seconds: 45 * 60) == .long)
    }

    @Test func qualityBarsStayInRange() {
        let night = SampleNight.make(bedtime: bed, asleepHours: 6, latencyMinutes: 15, seed: 3)
        let s = NightEstimator.summary(night)
        let q = NightQuality.make(s, comparison: NightComparison(nights: 4, bedtimeShiftMinutes: 60))
        #expect((0...1).contains(q.sufficiency))
        #expect(q.sufficiency < 1)
        #expect((0...1).contains(q.efficiency))
        #expect(q.consistency.map { (0...1).contains($0) } == true)
        #expect(NightQuality.make(s, comparison: NightComparison(nights: 1)).consistency == nil)
    }

    @Test func noiseFromLoudness() throws {
        let quiet = SampleNight.make(bedtime: bed, asleepHours: 7, latencyMinutes: 10, seed: 1)
        let noise = try #require(NightNoise.make(quiet))
        #expect(noise.verdict == .quiet)
        #expect(!noise.buckets.isEmpty)
        #expect(noise.buckets.allSatisfy { $0.aboveQuiet >= 0 })

        let busy = SampleNight.make(bedtime: bed, asleepHours: 7, latencyMinutes: 10, coughs: 3, talks: 3, seed: 2)
        let heard = try #require(NightNoise.make(busy))
        #expect(heard.loudMinutes >= 4)
        #expect(heard.noisiest != nil)

        var silent = quiet
        silent.minutes = silent.minutes.map { var m = $0; m.level = nil; m.peak = nil; return m }
        #expect(NightNoise.make(silent) == nil)
    }

    @Test func diaryRoundTrips() throws {
        var night = SampleNight.make(bedtime: bed, asleepHours: 7, latencyMinutes: 10, seed: 3)
        night.mood = .good
        night.tags = [.caffeine, .stress]
        let data = try JSONEncoder().encode(night)
        let back = try JSONDecoder().decode(NightSession.self, from: data)
        #expect(back.mood == .good)
        #expect(back.tags == [.caffeine, .stress])
        // Nights saved before the diary existed still load.
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["mood"] = nil
        json["tags"] = nil
        let old = try JSONDecoder().decode(NightSession.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.mood == nil && old.tags == nil)
    }
}

@Suite struct NightFocusTests {
    @Test func shortNightPointsAtSufficiency() {
        let night = SampleNight.make(bedtime: Date(timeIntervalSince1970: 1_800_000_000), asleepHours: 4, latencyMinutes: 10, seed: 5)
        let s = NightEstimator.summary(night)
        let focus = NightQuality.make(s, comparison: nil).focus(s)
        #expect(focus.title.hasPrefix("Sufficiency"))
        #expect(!focus.text.contains("—"))
    }
}
