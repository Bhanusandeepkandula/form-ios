import Foundation
import Testing
@testable import FormCore

private let cal = Calendar.gregorianUTC
private let bed = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 23))!

/// `count` minutes from `from`, each with the same readings.
private func minutes(_ from: Int, _ count: Int, movement: Double? = 0, level: Double? = -60,
                     talking: Int = 0, snoring: Int = 0) -> [NightMinute] {
    (from..<(from + count)).map { NightMinute(index: $0, level: level, peak: level, movement: movement,
                                              snoring: snoring, talking: talking) }
}

/// A night with motion data: some movement early on so motion counts as available.
/// Dates are doubles, so sums of intervals carry rounding noise.
private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }

private func session(_ parts: [[NightMinute]], window: WakeWindow? = nil) -> NightSession {
    var s = NightSession(start: bed, wakeWindow: window)
    s.minutes = parts.flatMap { $0 }
    return s
}

@Suite("Night estimate")
struct NightEstimateTests {
    @Test func fallingAsleepIsTheFirstTenStillMinutes() {
        // 15 restless minutes getting settled, then 2 hours still.
        let s = session([minutes(0, 15, movement: 0.05), minutes(15, 120)])
        let summary = NightEstimator.summary(s)
        #expect(summary.motionAvailable)
        #expect(near(summary.latencySeconds, 15 * 60))
        #expect(summary.fellAsleep == bed.addingTimeInterval(15 * 60))
        #expect(near(summary.asleepSeconds, 120 * 60))
        #expect(near(summary.awakeSeconds, 0))
    }

    @Test func longStillnessReadsAsDeepOnlyWithMotionData() {
        let still = session([minutes(0, 5, movement: 0.05), minutes(5, 60)])
        let stages = NightEstimator.epochs(still).map(\.stage)
        // 5 minutes settling, 10 still minutes before deep, deep in the first half of cycle 1.
        #expect(Array(stages.prefix(5)) == Array(repeating: .awake, count: 5))
        #expect(stages[5...14].allSatisfy { $0 == .light })
        #expect(stages[15...49].allSatisfy { $0 == .deep })
        #expect(stages[50...].allSatisfy { $0 == .light })

        // On a nightstand (no movement at all) deep can't be told apart.
        let nightstand = session([minutes(0, 65, movement: 0)])
        #expect(!NightEstimator.summary(nightstand).motionAvailable)
        #expect(!NightEstimator.epochs(nightstand).contains { $0.stage == .deep || $0.stage == .rem })
    }

    @Test func movementAfterFallingAsleepIsLightOrAwake() {
        let s = session([minutes(0, 30), minutes(30, 5, movement: 0.05), minutes(35, 5, movement: 0.3), minutes(40, 20)])
        let stages = NightEstimator.epochs(s).map(\.stage)
        #expect(stages[30...32].allSatisfy { $0 == .light })
        // The weighted window looks 2 minutes ahead and 4 back, so waking reads 33 to 42.
        #expect(stages[33...42].allSatisfy { $0 == .awake })
        let summary = NightEstimator.summary(s)
        #expect(near(summary.awakeSeconds, 10 * 60))
        #expect(near(summary.asleepSeconds, 50 * 60))
    }

    @Test func soundOnlyNightUsesLoudnessAndTalking() {
        var parts = [minutes(0, 30, movement: nil)]
        parts.append(minutes(30, 5, movement: nil, talking: 2))
        parts.append(minutes(35, 3, movement: nil, level: -40))
        parts.append(minutes(38, 22, movement: nil))
        let stages = NightEstimator.epochs(session(parts)).map(\.stage)
        #expect(stages[32] == .light)  // sleep talk
        #expect(stages[35...37].allSatisfy { $0 == .awake })  // loud minutes
        #expect(!stages.contains(.deep))
    }

    @Test func snoringAloneDoesNotWakeYou() {
        let s = session([minutes(0, 40, snoring: 20)])
        #expect(NightEstimator.summary(s).snoringMinutes == 40)
        #expect(NightEstimator.epochs(s).last?.stage != .awake)
    }

    @Test func aGapRestartsStillness() {
        let s = session([minutes(0, 5, movement: 0.05), minutes(5, 20), minutes(40, 20)])
        let epochs = NightEstimator.epochs(s)
        // After the gap the still count starts over, so it is light again before deep.
        let afterGap = epochs.filter { $0.start >= bed.addingTimeInterval(40 * 60) }.map(\.stage)
        #expect(afterGap.first == .light)
        #expect(NightEstimator.timeline(s).count >= 2)
    }

    @Test func timelineMergesNeighbours() {
        let s = session([minutes(0, 10, movement: 0.3), minutes(10, 60)])
        let timeline = NightEstimator.timeline(s)
        #expect(timeline.map(\.stage) == [.awake, .light, .deep, .light])
        #expect(timeline.first?.end == timeline.dropFirst().first?.start)
    }

    @Test func sleepLogTakesOnlyRealNights() {
        let short = session([minutes(0, 20)])
        #expect(NightEstimator.sleepNight(short, calendar: cal) == nil)

        var full = session([minutes(0, 10, movement: 0.05), minutes(10, 420)])
        full.end = bed.addingTimeInterval(430 * 60)
        let night = NightEstimator.sleepNight(full, calendar: cal)
        #expect(night?.source == NightEstimator.source)
        #expect(near(night?.asleepSeconds, 420 * 60))
        #expect(night?.night == cal.date(from: DateComponents(year: 2026, month: 12, day: 7)))
        #expect(NightEstimator.asleepIntervals(full).count == 1)
    }
}

@Suite("Smart alarm")
struct SmartAlarmTests {
    private let window = WakeWindow(start: bed.addingTimeInterval(7 * 3600), end: bed.addingTimeInterval(7.5 * 3600))

    @Test func waitsUntilTheWindow() {
        let s = session([minutes(0, 300, movement: 0.3)], window: window)
        #expect(NightEstimator.alarmMoment(s, now: bed.addingTimeInterval(300 * 60)) == nil)
    }

    @Test func wakesAtTheFirstLightMomentInTheWindow() {
        var s = session([minutes(0, 10, movement: 0.05), minutes(10, 410)], window: window)
        #expect(NightEstimator.alarmMoment(s, now: bed.addingTimeInterval(420 * 60)) == nil)
        s.minutes += minutes(420, 2, movement: 0.05)
        #expect(NightEstimator.alarmMoment(s, now: bed.addingTimeInterval(422 * 60)) == .smart)
    }

    @Test func wakesAtTheEndWhenNothingLightCameUp() {
        let s = session([minutes(0, 10, movement: 0.05), minutes(10, 440)], window: window)
        #expect(NightEstimator.alarmMoment(s, now: bed.addingTimeInterval(449 * 60)) == nil)
        #expect(NightEstimator.alarmMoment(s, now: window.end) == .windowEnd)
    }

    @Test func staleDataNeverTriggersASmartWake() {
        let s = session([minutes(0, 10, movement: 0.05), minutes(10, 412, movement: 0.05)], window: window)
        // The last minute ended 10 minutes ago (app paused): wait for fresh data or the end.
        #expect(NightEstimator.alarmMoment(s, now: bed.addingTimeInterval(432 * 60)) == nil)
    }

    @Test func noWindowNoAlarm() {
        let s = session([minutes(0, 500, movement: 0.3)])
        #expect(NightEstimator.alarmMoment(s, now: bed.addingTimeInterval(500 * 60)) == nil)
    }

    @Test func nextWindowIsTomorrowMorning() {
        let w = WakeWindow.next(wakeBy: 7 * 60, length: 30, after: bed, calendar: cal)
        #expect(w.end == cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 7)))
        #expect(w.start == cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 6, minute: 30)))
        // Less than an hour away counts as the next day.
        let late = WakeWindow.next(wakeBy: 23 * 60 + 30, length: 30, after: bed, calendar: cal)
        #expect(late.end == cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 23, minute: 30)))
    }
}

@Suite("Night score and comparison")
struct NightScoreTests {
    private func summary(asleep: Double, inBed: Double, latency: Double?, awake: Double = 0) -> NightSummary {
        NightSummary(asleepSeconds: asleep, awakeSeconds: awake, inBedSeconds: inBed, lightSeconds: asleep, deepSeconds: 0,
                     fellAsleep: nil, wokeUp: nil, latencySeconds: latency, snoringMinutes: 0, talkCount: 0, coughCount: 0,
                     motionAvailable: true)
    }

    @Test func aFullQuickSettledNightScores100() throws {
        let score = try #require(NightScore.make(summary(asleep: 7.5 * 3600, inBed: 7.8 * 3600, latency: 10 * 60)))
        #expect(score.value == 100)
        #expect(score.parts.map(\.maximum).reduce(0, +) == 100)
    }

    @Test func everyPartExplainsItsPoints() throws {
        let score = try #require(NightScore.make(summary(asleep: 3.5 * 3600, inBed: 5 * 3600, latency: 40 * 60, awake: 35 * 60)))
        let points = Dictionary(uniqueKeysWithValues: score.parts.map { ($0.title, $0.points) })
        #expect(points["Time asleep"] == 25)
        #expect(points["Fell asleep"] == 8)  // halfway between 20 and 60 minutes
        #expect(points["Settled"] == 10)     // halfway between 10 and 60 minutes
        #expect(points["Time in bed asleep"] == 0)  // 70 %
        #expect(score.value == score.parts.map(\.points).reduce(0, +))
    }

    @Test func tooShortToScore() {
        #expect(NightScore.make(summary(asleep: 1200, inBed: 1800, latency: 600)) == nil)
    }

    @Test func comparesWithTheWeekBefore() {
        func night(_ day: Int, bedHour: Int, asleepHours: Double) -> SleepNight {
            let key = cal.date(from: DateComponents(year: 2026, month: 12, day: day))!
            let bedtime = cal.date(from: DateComponents(year: 2026, month: 12, day: day - 1, hour: bedHour))!
            return SleepNight(night: key, source: .manual, asleepSeconds: asleepHours * 3600, bedtime: bedtime)
        }
        let week = [night(4, bedHour: 22, asleepHours: 7), night(5, bedHour: 22, asleepHours: 7), night(6, bedHour: 22, asleepHours: 7)]
        let tonight = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 23))!
        let c = NightComparison.make(bedtime: tonight, asleepSeconds: 6 * 3600, previous: week, calendar: cal)
        #expect(c.nights == 3)
        #expect(c.bedtimeShiftMinutes == 60)
        #expect(c.asleepChangeSeconds == -3600)
        #expect(c.lines == ["Asleep 1 h later than your usual.", "1 h less sleep than your 7-night average."])

        let few = NightComparison.make(bedtime: tonight, asleepSeconds: 6 * 3600, previous: Array(week.prefix(2)), calendar: cal)
        #expect(few.lines.isEmpty)
    }
}
