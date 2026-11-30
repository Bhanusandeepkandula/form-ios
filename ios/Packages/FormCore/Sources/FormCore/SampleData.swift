import Foundation

// Sample mode's made-up activity and tracked nights. Deterministic: every value is seeded by how
// many days before today it falls, so the scenarios always sit at the same place relative to
// today and the data always looks current. Sample data only; the app labels it wherever it shows.

/// Daily steps, distance, active energy, floors and walking speed, plus hourly steps, for the
/// screens that read Apple Health. Scenarios, counted back from today (day 0): today partly done,
/// an 8-day goal streak (days 1 to 8), the day that broke the streak (9), a 14-day streak before
/// it (10 to 23) with one 25k day (17), lazy weekends, a sick day near zero (34) with two slow
/// days after it, a day without data (47), and a cheap pattern beyond that back through last
/// year, about a fifth lower last year so the year card has something to compare.
public enum SampleActivity {
    public struct Day: Sendable, Hashable {
        public let date: Date
        public let steps: Double
        public let distanceMeters: Double
        public let activeKcal: Double
        public let floors: Double
        /// Average walking speed, m/s. nil on days with too little walking to measure.
        public let walkingSpeed: Double?
    }

    static let currentStreak = 1...8
    static let brokenStreak = 9
    static let longestStreak = 10...23
    static let hugeDay = 17
    static let sickDay = 34
    static let noData = 47
    /// A whole day's steps for today; today shows the share walked so far.
    static let todayTarget = 7_400.0

    /// Every day from `start` through today, oldest first. Days without data are left out.
    public static func days(from start: Date, through now: Date, calendar: Calendar) -> [Day] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.startOfDay(for: min(start, now))
        let span = max(0, calendar.dateComponents([.day], from: first, to: today).day ?? 0)
        let year = calendar.component(.year, from: today)
        return (0...span).reversed().compactMap { d in
            guard let date = calendar.date(byAdding: .day, value: -d, to: today),
                  var steps = fullDaySteps(daysAgo: d, weekday: calendar.component(.weekday, from: date),
                                           lastYear: calendar.component(.year, from: date) < year)
            else { return nil }
            if d == 0 { steps = (steps * shareDone(at: now, profile: profile(0), calendar: calendar)).rounded() }
            guard steps > 0 else { return nil }
            return Day(date: date, steps: steps,
                       distanceMeters: (steps * (0.71 + 0.06 * unit(d, 2))).rounded(),
                       activeKcal: (steps * (0.045 + 0.01 * unit(d, 3))).rounded(),
                       floors: max(0, (steps / 1_500 + 4 * unit(d, 4) - 1).rounded()),
                       // A little quicker over the last two months.
                       walkingSpeed: steps < 2_000 ? nil
                           : 1.08 + 0.12 * unit(d, 5) + 0.10 * max(0, 1 - Double(d) / 60))
        }
    }

    /// Daily step totals from `start` through today, oldest first.
    public static func steps(from start: Date, through now: Date, calendar: Calendar) -> [DatedValue] {
        days(from: start, through: now, calendar: calendar).map { DatedValue(date: $0.date, value: $0.steps) }
    }

    /// Hourly steps from `start` through now (hours without steps left out). Each day's hours add
    /// up to its daily total; some days are morning walks, others evening walks.
    public static func hourlySteps(from start: Date, now: Date, calendar: Calendar) -> [DatedValue] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.startOfDay(for: min(start, now))
        let span = max(0, calendar.dateComponents([.day], from: first, to: today).day ?? 0)
        let year = calendar.component(.year, from: today)
        var out: [DatedValue] = []
        for d in (0...span).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -d, to: today),
                  let total = fullDaySteps(daysAgo: d, weekday: calendar.component(.weekday, from: day),
                                           lastYear: calendar.component(.year, from: day) < year)
            else { continue }
            let shares = profile(d)
            for hour in 0..<24 {
                let start = day.addingTimeInterval(Double(hour) * 3_600)
                guard start < now else { break }
                let done = min(1, now.timeIntervalSince(start) / 3_600)
                let value = (total * shares[hour] * done).rounded()
                if value >= 1 { out.append(DatedValue(date: start, value: value)) }
            }
        }
        return out
    }

    /// A whole day's steps `daysAgo` days before today, nil for a day without data.
    /// `weekday` is the calendar's (1 Sunday ... 7 Saturday).
    static func fullDaySteps(daysAgo d: Int, weekday: Int, lastYear: Bool) -> Double? {
        let n = unit(d, 1)
        switch d {
        case 0: return todayTarget
        case hugeDay: return 25_380
        case currentStreak, longestStreak: return (6_300 + 3_400 * n).rounded()
        case brokenStreak: return 4_120
        case 24: return 4_480
        case sickDay: return 380
        case sickDay + 1: return 1_240
        case sickDay + 2: return 3_050
        case noData: return nil
        default:
            if d > 60, d % 23 == 0 { return nil } // phone left at home
            let weekend = weekday == 1 || weekday == 7
            let steps = weekend ? 1_900 + 1_500 * n : 4_600 + 4_200 * n
            return (lastYear ? steps * 0.78 : steps).rounded()
        }
    }

    /// Share of the day's steps walked in each hour: a morning walker or an evening walker.
    static func profile(_ daysAgo: Int) -> [Double] {
        unit(daysAgo, 7) < 0.5 ? morning : evening
    }

    private static let morning = normalized([0, 0, 0, 0, 0, 0, 2, 10, 12, 6, 5, 5, 7, 6, 4, 4, 5, 6, 7, 5, 3, 2, 1, 0])
    private static let evening = normalized([0, 0, 0, 0, 0, 0, 1, 4, 6, 4, 4, 5, 7, 5, 4, 4, 5, 7, 12, 14, 8, 5, 3, 1])

    private static func normalized(_ weights: [Double]) -> [Double] {
        let sum = weights.reduce(0, +)
        return weights.map { $0 / sum }
    }

    /// The share of today's steps walked by `now`.
    static func shareDone(at now: Date, profile shares: [Double], calendar: Calendar) -> Double {
        let elapsed = now.timeIntervalSince(calendar.startOfDay(for: now)) / 3_600
        return (0..<24).reduce(0) { sum, hour in sum + shares[hour] * min(1, max(0, elapsed - Double(hour))) }
    }

    /// A deterministic number in 0..<1 for day `i` and a salt (SplitMix64).
    static func unit(_ i: Int, _ salt: UInt64) -> Double {
        var x = UInt64(bitPattern: Int64(i)) &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xD1B5_4A32_D192_ED03
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x >> 11) / Double(UInt64(1) << 53)
    }
}

/// A sample night tracked by FORM: minute readings shaped like a phone on the nightstand
/// (settling in, 90-minute cycles of still and restless stretches, short wake-ups, getting up)
/// with snoring, sleep talk and coughs where asked, so the estimate, score, report and 7-night
/// comparison run on it exactly as on a real night. No clips: FORM never fabricates audio.
public enum SampleNight {
    public static func make(bedtime: Date, asleepHours: Double, latencyMinutes: Int, wakeUps: Int = 0,
                            snoringMinutes: Int = 0, coughs: Int = 0, talks: Int = 0, seed: Int,
                            wakeWindowMinutes: Int? = 30) -> NightSession {
        let latency = max(10, latencyMinutes)
        let sleep = Int(asleepHours * 60)
        let total = latency + sleep + 10
        let base = -58.0
        let wakeAt = (0..<max(0, wakeUps)).map { latency + 150 + $0 * 130 }
        let snoreFrom = latency + 95
        let coughAt = (0..<max(0, coughs)).map { latency + 240 + $0 * 47 }
        let talkAt = (0..<max(0, talks)).map { latency + 320 + $0 * 61 }

        var session = NightSession(start: bedtime, soundDetection: true, keepClips: false, microphone: true)
        session.minutes = (0..<total).map { i in
            let wobble = SampleActivity.unit(seed * 1_000 + i, 11)
            var m = NightMinute(index: i, level: base + 1.5 * wobble, peak: base + 4 + 2 * wobble)
            if i < latency {
                m.movement = 0.06 // settling in
            } else if i >= total - 10 || wakeAt.contains(where: { (0..<6).contains(i - $0) }) {
                m.movement = 0.25 // awake: getting up or a short wake-up
                m.level = base + 4
            } else {
                let t = i - latency
                let cycle = t / 90
                let still = cycle < 2 ? 45 : (cycle < 4 ? 30 : 20)
                // Restless stretches: one stirring minute per five.
                m.movement = t % 90 < still ? 0.004 : (i % 5 == 2 ? 0.035 : 0.005)
            }
            if snoringMinutes > 0, (snoreFrom..<(snoreFrom + snoringMinutes)).contains(i) {
                m.snoring = 14
                m.level = base + 6
            }
            if coughAt.contains(i) { m.coughing = 1; m.level = base + 14; m.peak = base + 22 }
            if talkAt.contains(i) { m.talking = 2; m.level = base + 11; m.peak = base + 16 }
            return m
        }
        var events: [NightEvent] = []
        if snoringMinutes > 0 {
            events.append(NightEvent(kind: .snoring, start: session.date(ofMinute: snoreFrom),
                                     duration: Double(snoringMinutes) * 60, confidence: 0.78))
        }
        events += coughAt.map { NightEvent(kind: .coughing, start: session.date(ofMinute: $0), duration: 2, confidence: 0.84) }
        events += talkAt.map { NightEvent(kind: .talking, start: session.date(ofMinute: $0), duration: 4, confidence: 0.76) }
        session.events = events
        let end = session.date(ofMinute: total)
        session.end = end
        if let window = wakeWindowMinutes {
            session.wakeWindow = WakeWindow(start: end.addingTimeInterval(-Double(window) * 60), end: end.addingTimeInterval(5 * 60))
            session.wokeBy = .smart
            session.wokeAt = end.addingTimeInterval(-6 * 60)
        }
        // The sleep diary, answered on most mornings, so the report shows every section.
        if seed % 4 != 3 {
            session.mood = WakeMood(rawValue: 1 + abs(seed + Int(asleepHours)) % 5)
            let tags = BedtimeTag.allCases
            session.tags = [tags[abs(seed) % tags.count], tags[abs(seed * 3 + 1) % tags.count]]
                .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        }
        return session
    }
}
