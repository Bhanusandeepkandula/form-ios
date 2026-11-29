import Foundation
import Testing
@testable import FormCore

private let cal = Calendar.gregorianUTC

/// 2026-12-07 is a Monday.
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private let watch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch")
private let shutEye = SleepSource(id: "com.example.shuteye", name: "ShutEye")

private func sample(_ start: Date, _ end: Date, _ stage: SleepStage, _ source: SleepSource) -> SleepSample {
    SleepSample(start: start, end: end, stage: stage, source: source)
}

private func night(_ day: Int, asleepHours: Double, bedHour: Int, bedMinute: Int = 0, source: SleepSource = watch) -> SleepNight {
    let wakeDay = cal.date(from: DateComponents(year: 2026, month: 12, day: day))!
    // Bedtimes after noon belong to the previous calendar day.
    let bed = bedHour >= 12 ? at(day - 1, bedHour, bedMinute) : at(day, bedHour, bedMinute)
    return SleepNight(night: wakeDay, source: source, asleepSeconds: asleepHours * 3600, bedtime: bed,
                      wakeTime: bed.addingTimeInterval(asleepHours * 3600))
}

@Suite("Sleep nights")
struct SleepNightTests {
    @Test func lateEveningAndEarlyMorningBelongToTheSameNight() {
        let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        #expect(SleepAnalysis.nightKey(for: at(6, 23), calendar: cal) == monday)
        #expect(SleepAnalysis.nightKey(for: at(7, 2), calendar: cal) == monday)
        #expect(SleepAnalysis.nightKey(for: at(7, 11, 59), calendar: cal) == monday)
    }

    @Test func stagesAreSummedPerSourceAndOverlapIsNotDoubleCounted() throws {
        let samples = [
            sample(at(7, 1, 30), at(7, 9, 15), .inBed, watch),
            sample(at(7, 2), at(7, 4), .asleepCore, watch),
            sample(at(7, 4), at(7, 5), .asleepDeep, watch),
            sample(at(7, 5), at(7, 5, 20), .awake, watch),
            sample(at(7, 5, 20), at(7, 9), .asleepREM, watch),
            // Overlaps the core block from the same source: must not add time.
            sample(at(7, 2, 30), at(7, 3, 30), .asleepUnspecified, watch),
        ]
        let nights = SleepAnalysis.nights(from: samples, calendar: cal)
        #expect(nights.count == 1)
        let n = try #require(nights.first)
        #expect(n.asleepSeconds == 24_000) // 2:00–5:00 and 5:20–9:00
        #expect(n.inBedSeconds == 27_900)
        #expect(n.awakeSeconds == 1_200)
        #expect(n.deepSeconds == 3_600)
        #expect(n.hasStages)
        #expect(n.interruptions == 1)
        #expect(n.bedtime == at(7, 2))
        #expect(n.wakeTime == at(7, 9))
    }

    @Test func eachSourceKeepsItsOwnNight() {
        let samples = [
            sample(at(7, 2), at(7, 8), .asleepCore, watch),
            sample(at(7, 1, 45), at(7, 9), .asleepUnspecified, shutEye),
        ]
        let nights = SleepAnalysis.nights(from: samples, calendar: cal)
        #expect(nights.count == 2)
        #expect(Set(nights.map(\.source.id)) == [watch.id, shutEye.id])
    }

    @Test func inBedOnlyLeavesAsleepMissing() throws {
        let nights = SleepAnalysis.nights(from: [sample(at(7, 2), at(7, 9), .inBed, shutEye)], calendar: cal)
        let n = try #require(nights.first)
        #expect(n.asleepSeconds == nil)
        #expect(n.inBedSeconds == 25_200)
        #expect(n.interruptions == nil)
    }

    @Test func onePerNightPrefersManualThenChoiceThenStages() {
        let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        let watchNight = SleepNight(night: monday, source: watch, asleepSeconds: 6 * 3600, coreSeconds: 4 * 3600)
        let shutEyeNight = SleepNight(night: monday, source: shutEye, asleepSeconds: 7 * 3600)
        let manualNight = SleepNight(night: monday, source: .manual, asleepSeconds: 5 * 3600)

        #expect(SleepAnalysis.onePerNight([watchNight, shutEyeNight]).map(\.source) == [watch])
        #expect(SleepAnalysis.onePerNight([watchNight, shutEyeNight], preferredSourceID: shutEye.id).map(\.source) == [shutEye])
        #expect(SleepAnalysis.onePerNight([watchNight, shutEyeNight, manualNight], preferredSourceID: shutEye.id).map(\.source) == [.manual])

        // Without stages on either side, the source with more recorded sleep wins.
        let other = SleepNight(night: monday, source: watch, asleepSeconds: 6 * 3600)
        #expect(SleepAnalysis.onePerNight([other, shutEyeNight]).map(\.source) == [shutEye])
    }

    @Test func manualNightSubtractsAwakeTime() throws {
        let n = try #require(SleepAnalysis.manualNight(bedtime: at(7, 2), wakeTime: at(7, 9), awakeMinutes: 30, calendar: cal))
        #expect(n.asleepSeconds == 23_400)
        #expect(n.inBedSeconds == 25_200)
        #expect(n.source.isManual)
        #expect(SleepAnalysis.manualNight(bedtime: at(7, 9), wakeTime: at(7, 2), calendar: cal) == nil)
    }

    @Test func durationText() {
        #expect(SleepAnalysis.durationText(4 * 3600) == "4 h")
        #expect(SleepAnalysis.durationText(7 * 3600 + 20 * 60) == "7 h 20 min")
        #expect(SleepAnalysis.durationText(45 * 60) == "45 min")
        #expect(SleepAnalysis.durationText(nil) == "—")
    }
}

@Suite("Sleep week")
struct SleepWeekTests {
    @Test func steadyBedtimesAcrossMidnightAreConsistent() throws {
        // Alternating 11:50 pm and 12:10 am: 10 minutes apart, not 23 hours.
        let nights = (8...14).map { d in d % 2 == 0 ? night(d, asleepHours: 7, bedHour: 23, bedMinute: 50)
                                                     : night(d, asleepHours: 7, bedHour: 0, bedMinute: 10) }
        let s = SleepAnalysis.weekSummary(nights, asOf: at(14, 12), calendar: cal)
        #expect(s.nights == 7)
        #expect(s.averageAsleepSeconds == 25_200)
        let spread = try #require(s.bedtimeSpreadMinutes)
        #expect(spread < 11)
        #expect(s.consistency == .steady)
        #expect(s.series.count == 7)
    }

    @Test func irregularBedtimesAreFlagged() {
        let hours = [22, 3, 23, 2, 0, 4, 22]
        let nights = (8...14).enumerated().map { i, d in night(d, asleepHours: 6, bedHour: hours[i]) }
        let s = SleepAnalysis.weekSummary(nights, asOf: at(14, 12), calendar: cal)
        #expect(s.consistency == .irregular)
    }

    @Test func fewerThanThreeNightsGiveNoConsistency() {
        let s = SleepAnalysis.weekSummary([night(13, asleepHours: 7, bedHour: 1), night(14, asleepHours: 6, bedHour: 2)],
                                          asOf: at(14, 12), calendar: cal)
        #expect(s.consistency == nil)
        #expect(s.bedtimeSpreadMinutes == nil)
        #expect(s.nights == 2)
    }

    @Test func trendComparesWithThePriorWeek() throws {
        let prior = (1...7).map { night($0, asleepHours: 6, bedHour: 2) }
        let recent = (8...14).map { night($0, asleepHours: 7, bedHour: 2) }
        let s = SleepAnalysis.weekSummary(prior + recent, asOf: at(14, 12), calendar: cal)
        let change = try #require(s.changeVsPriorWeekSeconds)
        #expect(abs(change - 3600) < 0.001)
        #expect(s.priorWeekAverageAsleepSeconds == 21_600)
    }

    @Test func noNightsIsEmptyNotZero() {
        let s = SleepAnalysis.weekSummary([], asOf: at(14, 12), calendar: cal)
        #expect(s.nights == 0)
        #expect(s.averageAsleepSeconds == nil)
        #expect(s.changeVsPriorWeekSeconds == nil)
    }
}

@Suite("Readiness")
struct ReadinessTests {
    @Test func fourHoursOfSleepIsLowWithALighterSessionAndNoFoodChange() {
        let r = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 4 * 3600))
        #expect(r.level == .low)
        #expect(r.proposal == .lighter)
        #expect(r.reasons.map(\.factor) == [.sleepVeryShort])
        #expect(!r.changesFood)
        #expect(r.foodNote == "Food targets stay the same.")
    }

    @Test func noDataIsNeutral() {
        let r = Readiness.assess(RecoveryInput())
        #expect(r.level == .normal)
        #expect(r.proposal == .asPlanned)
        #expect(r.reasons.map(\.factor) == [.noData])
    }

    @Test func goodSleepAndFeelingFreshIsGood() {
        let r = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 7.5 * 3600, fatigue: 1, soreness: 2))
        #expect(r.level == .good)
        #expect(r.proposal == .asPlanned)
    }

    @Test func oneNegativeStaysNormal() {
        let r = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 5.5 * 3600))
        #expect(r.level == .normal)
        #expect(r.reasons.map(\.factor) == [.sleepShort])
    }

    @Test func twoNegativesMakeItLow() {
        let r = Readiness.assess(RecoveryInput(soreness: 4, restingHeartRate: 78, restingHeartRateBaseline: 70))
        #expect(r.level == .low)
        #expect(r.proposal == .lighter)
        #expect(Set(r.reasons.map(\.factor)) == [.sorenessHigh, .restingHeartRateUp])
        #expect(r.reasons.contains { $0.text == "Resting heart rate 8 bpm above your usual" })
    }

    @Test func veryShortSleepAndExhaustionSuggestRest() {
        let r = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 4 * 3600, fatigue: 5))
        #expect(r.level == .low)
        #expect(r.proposal == .restOrWalk)
        #expect(!r.changesFood)
    }

    @Test func hrvDropAndPainCount() {
        let r = Readiness.assess(RecoveryInput(hrvMs: 30, hrvBaselineMs: 45, painInLastSession: true))
        #expect(r.level == .low)
        #expect(r.reasons.contains { $0.factor == .hrvDown && $0.text.contains("33%") })
        #expect(r.reasons.contains { $0.factor == .painLastSession })
    }

    @Test func smallHeartChangesAreIgnored() {
        let r = Readiness.assess(RecoveryInput(lastNightAsleepSeconds: 6.5 * 3600, restingHeartRate: 74, restingHeartRateBaseline: 70,
                                               hrvMs: 40, hrvBaselineMs: 45))
        #expect(r.level == .normal)
        #expect(r.reasons.map(\.factor) == [.noData])
        #expect(r.reasons.first?.text == "Nothing stands out today")
    }

    @Test func baselineNeedsEnoughEarlierValues() {
        let six = (0..<7).map { DatedValue(date: Date(timeIntervalSince1970: Double($0) * 86_400), value: 60) }
        #expect(Readiness.baseline(six) == nil)
        let eight = (0..<8).map { DatedValue(date: Date(timeIntervalSince1970: Double($0) * 86_400), value: $0 == 7 ? 90 : 60) }
        #expect(Readiness.baseline(eight) == 60)
    }
}
