import Foundation
import Testing
@testable import FormCore

private let cal = Calendar.gregorianUTC
private let bed = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 23))!

/// A synthetic 8 hour night on the mattress: 15 minutes settling, then 90 minute cycles that are
/// still early in each cycle and stir near the end, a 6 minute wake-up at 3 h.
private func night(snoreFrom: Int? = nil) -> NightSession {
    var s = NightSession(start: bed)
    s.minutes = (0..<480).map { i in
        var m = NightMinute(index: i, level: -58, peak: -55, movement: 0.004)
        if i < 15 { m.movement = 0.08 }
        let t = i - 15
        if t >= 0, t % 90 >= 60, i % 4 == 0 { m.movement = 0.03 }
        if (180..<186).contains(i) { m.movement = 0.4; m.level = -45 }
        if let snoreFrom, (snoreFrom..<(snoreFrom + 30)).contains(i) { m.snoring = 12; m.level = -52 }
        return m
    }
    s.end = s.date(ofMinute: 480)
    return s
}

@Suite("Night stages")
struct NightStagingTests {
    @Test func aNormalNightHasEveryStage() {
        let s = NightEstimator.summary(night())
        #expect(near(s.latencySeconds, 15 * 60))
        #expect(s.deepSeconds > 0 && s.lightSeconds > 0 && s.remSeconds > 0)
        #expect(s.awakeSeconds >= 6 * 60)
        #expect(s.asleepSeconds == s.lightSeconds + s.deepSeconds + s.remSeconds)
    }

    @Test func deepIsFrontLoadedAndRemBackLoaded() {
        let session = night()
        let stages = NightStager.stages(session)
        func count(_ stage: NightStage, _ range: Range<Int>) -> Int {
            stages.filter { range.contains($0.index) && $0.stage == stage }.count
        }
        #expect(count(.deep, 0..<240) > count(.deep, 240..<480))
        #expect(count(.rem, 240..<480) > count(.rem, 0..<240))
        // Never REM in the first hour after falling asleep.
        #expect(count(.rem, 0..<75) == 0)
    }

    @Test func phoneUseIsAwakeAndCounted() {
        var session = night()
        let start = session.date(ofMinute: 300).addingTimeInterval(20)
        session.phoneUses = [NightPhoneUse(kind: .unlocked, start: start, end: start.addingTimeInterval(5 * 60))]
        let stages = NightStager.stages(session)
        #expect(stages.filter { (300...305).contains($0.index) }.allSatisfy { $0.stage == .awake })
        let s = NightEstimator.summary(session)
        #expect(s.phoneUseCount == 1)
        #expect(near(s.phoneUseSeconds, 5 * 60))
    }

    @Test func snoringKeepsYouAsleepAndIsNeverRem() {
        let session = night(snoreFrom: 140)
        let stages = NightStager.stages(session).filter { (140..<170).contains($0.index) }
        #expect(stages.allSatisfy { $0.stage != .awake && $0.stage != .rem })
        #expect(NightEstimator.summary(session).snoringMinutes == 30)
    }

    @Test func noSleepFoundIsAllAwake() {
        var s = NightSession(start: bed)
        s.minutes = (0..<60).map { NightMinute(index: $0, level: -50, movement: 0.3) }
        #expect(NightStager.stages(s).allSatisfy { $0.stage == .awake })
        #expect(NightEstimator.summary(s).fellAsleep == nil)
    }

    @Test func aShortStretchBetweenWakeIsWake() {
        var s = NightSession(start: bed)
        s.minutes = (0..<60).map { i in
            NightMinute(index: i, movement: i < 20 ? 0.004 : ((40..<42).contains(i) ? 0.004 : 0.5))
        }
        let stages = NightStager.stages(s)
        #expect(stages.filter { (40..<42).contains($0.index) }.allSatisfy { $0.stage == .awake })
    }

    @Test func pickUpsMergeAndSkipUnlocks() {
        let m0 = bed, m1 = bed.addingTimeInterval(60), m2 = bed.addingTimeInterval(120)
        var uses = NightPhoneUse.addingPickUp([], minuteStart: m0, minuteEnd: m1)
        uses = NightPhoneUse.addingPickUp(uses, minuteStart: m1, minuteEnd: m2)
        #expect(uses.count == 1 && uses[0].end == m2)
        let unlocked = [NightPhoneUse(kind: .unlocked, start: m0.addingTimeInterval(10))]
        #expect(NightPhoneUse.addingPickUp(unlocked, minuteStart: m0, minuteEnd: m1).count == 1)
    }

    @Test func soundHitsNeedNotBeInARow() {
        let now = bed.addingTimeInterval(100)
        let hits = [now.addingTimeInterval(-12), now.addingTimeInterval(-6), now]
        #expect(NightSound.opensEvent(.snoring, hits: hits, now: now))
        #expect(!NightSound.opensEvent(.snoring, hits: [now.addingTimeInterval(-30), now.addingTimeInterval(-20), now], now: now))
        #expect(NightSound.opensEvent(.coughing, hits: [now], now: now))
    }

    @Test func olderNightsStillDecode() throws {
        let json = #"{"index":3,"level":-50,"movement":0.01,"snoring":0,"talking":0,"coughing":0}"#
        let m = try JSONDecoder().decode(NightMinute.self, from: Data(json.utf8))
        #expect(m.breathing == nil && m.tilt == nil)
    }
}

private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }
