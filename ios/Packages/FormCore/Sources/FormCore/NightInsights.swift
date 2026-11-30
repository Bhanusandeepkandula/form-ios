import Foundation

// What the morning report adds on top of the estimate: the sleep diary (mood on waking and what
// happened before bed), four quality bars, a status for each night metric and the room's noise.
// Everything comes from what one iPhone heard and felt; nothing here is a medical measure.

/// How you felt on waking, five steps.
public enum WakeMood: Int, Codable, Sendable, CaseIterable, Identifiable {
    case rough = 1, tired, okay, good, great
    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .rough: "Rough"
        case .tired: "Tired"
        case .okay: "Okay"
        case .good: "Good"
        case .great: "Great"
        }
    }

    /// An energy level as a battery, from empty to full.
    public var symbol: String {
        switch self {
        case .rough: "battery.0percent"
        case .tired: "battery.25percent"
        case .okay: "battery.50percent"
        case .good: "battery.75percent"
        case .great: "battery.100percent"
        }
    }

    public var sentence: String {
        switch self {
        case .rough: "You woke up feeling rough."
        case .tired: "You woke up tired."
        case .okay: "You woke up feeling okay."
        case .good: "You woke up feeling good."
        case .great: "You woke up feeling great."
        }
    }
}

/// Things before bed that often change a night.
public enum BedtimeTag: String, Codable, Sendable, CaseIterable, Identifiable {
    case caffeine, alcohol, lateMeal, workout, stress, lateScreens, nap
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .caffeine: "Caffeine"
        case .alcohol: "Alcohol"
        case .lateMeal: "Late meal"
        case .workout: "Workout"
        case .stress: "Stress"
        case .lateScreens: "Late screens"
        case .nap: "Nap"
        }
    }

    public var symbol: String {
        switch self {
        case .caffeine: "cup.and.saucer.fill"
        case .alcohol: "wineglass.fill"
        case .lateMeal: "fork.knife"
        case .workout: "figure.run"
        case .stress: "brain.head.profile"
        case .lateScreens: "iphone"
        case .nap: "powersleep"
        }
    }
}

/// Four bars for the top of the report, each 0...1, or nil when the night can't tell.
/// - Sufficiency: time asleep against the goal.
/// - Efficiency: share of time in bed asleep.
/// - Recovery: deep sleep against a 20 % share (adults spend about 13 to 23 % in deep sleep).
///   nil without motion data, because deep sleep can't be told apart.
/// - Consistency: falling asleep near your usual time, full within 15 minutes, none at 2 hours.
///   nil below 3 earlier nights.
public struct NightQuality: Sendable, Hashable {
    public var sufficiency: Double
    public var efficiency: Double
    public var recovery: Double?
    public var consistency: Double?

    public static let deepTarget = 0.2

    public static func make(_ s: NightSummary, comparison: NightComparison?, goalSeconds: Double = 7 * 3600) -> NightQuality {
        let deepShare = s.asleepSeconds > 0 ? s.deepSeconds / s.asleepSeconds : 0
        let consistency = comparison?.bedtimeShiftMinutes.map { shift in
            min(1, max(0, 1 - (abs(shift) - 15) / 105))
        }
        return NightQuality(
            sufficiency: min(1, s.asleepSeconds / max(goalSeconds, 1)),
            efficiency: s.inBedSeconds > 0 ? min(1, s.asleepSeconds / s.inBedSeconds) : 0,
            recovery: s.motionAvailable ? min(1, deepShare / deepTarget) : nil,
            consistency: consistency)
    }

    /// One plain tip about the weakest bar, or praise when every bar is high.
    public struct Focus: Sendable, Hashable {
        public var title: String
        public var text: String
    }

    public func focus(_ s: NightSummary) -> Focus {
        let bars: [(String, Double)] = [("sufficiency", sufficiency), ("efficiency", efficiency),
                                        ("recovery", recovery ?? 1), ("consistency", consistency ?? 1)]
        guard let weakest = bars.min(by: { $0.1 < $1.1 }), weakest.1 < 0.85 else {
            return Focus(title: "A well rounded night",
                         text: "Enough sleep and little time awake in bed. Keep the same rhythm tonight.")
        }
        let percent = { (value: Double) in Int((value * 100).rounded()) }
        switch weakest.0 {
        case "sufficiency":
            return Focus(title: "Sufficiency needs more sleep time",
                         text: "You slept \(SleepAnalysis.durationText(s.asleepSeconds)). Most adults need 7 to 9 hours, and the extra time is when your body recovers.")
        case "efficiency":
            return Focus(title: "Time in bed went to waking",
                         text: "\(percent(efficiency))% of your time in bed was sleep. Going to bed when sleepy, and leaving the phone face down, helps.")
        case "recovery":
            let share = s.asleepSeconds > 0 ? s.deepSeconds / s.asleepSeconds : 0
            return Focus(title: "Not much deep sleep",
                         text: "Deep sleep was \(percent(share))% of the night. Regular hours, a cool dark room and no late alcohol help.")
        default:
            return Focus(title: "Your bedtime moved",
                         text: "Falling asleep within half an hour of the same time each night makes it come easier.")
        }
    }
}

/// A plain verdict for one night metric.
public enum NightStatus: String, Sendable, Hashable {
    case good, short, long, high

    public var title: String {
        switch self {
        case .good: "Good"
        case .short: "Short"
        case .long: "Long"
        case .high: "High"
        }
    }

    public var isGood: Bool { self == .good }

    /// Time asleep: good from 7 hours (the goal) up to 9, short below, long above.
    public static func asleep(_ seconds: Double, goalSeconds: Double = 7 * 3600) -> NightStatus {
        seconds < goalSeconds ? .short : (seconds > 9 * 3600 ? .long : .good)
    }

    /// Deep sleep share: adults spend about 13 to 23 % of their sleep in deep sleep.
    public static func deep(share: Double) -> NightStatus {
        share < 0.13 ? .short : (share > 0.23 ? .high : .good)
    }

    /// Falling asleep: within 30 minutes is good, longer is long.
    public static func latency(seconds: Double) -> NightStatus {
        seconds <= 30 * 60 ? .good : .long
    }
}

/// The room through the night, from the microphone's loudness readings. Levels are relative to
/// the room's own quiet level (the night's median): an iPhone microphone is not a calibrated
/// sound meter, so FORM never shows decibels as if it were one.
public struct NightNoise: Sendable, Hashable {
    public enum Verdict: String, Sendable { case quiet, someNoise, noisy
        public var title: String {
            switch self {
            case .quiet: "Quiet room"
            case .someNoise: "Some noise"
            case .noisy: "Noisy room"
            }
        }
    }

    public struct Bucket: Sendable, Hashable, Identifiable {
        public var start: Date
        /// Average loudness above the quiet level, dB, never below 0.
        public var aboveQuiet: Double
        public var id: Date { start }
    }

    /// Minutes 10 dB or more above the quiet level.
    public var loudMinutes: Int
    /// The loudest minute's start.
    public var noisiest: Date?
    public var verdict: Verdict
    /// 15 minute averages across the night.
    public var buckets: [Bucket]

    public static let bucketMinutes = 15

    /// nil without loudness readings (no microphone).
    public static func make(_ session: NightSession) -> NightNoise? {
        guard let quiet = NightEstimator.baseline(session.minutes) else { return nil }
        let heard = session.minutes.filter { $0.level != nil }
        let loud = heard.filter { ($0.level ?? quiet) - quiet >= NightEstimator.loudDecibels }
        let loudest = heard.max { ($0.peak ?? $0.level ?? quiet) < ($1.peak ?? $1.level ?? quiet) }
        let groups = Dictionary(grouping: heard) { $0.index / bucketMinutes }
        let buckets = groups.keys.sorted().map { key in
            let levels = (groups[key] ?? []).compactMap(\.level)
            let average = levels.reduce(0, +) / Double(max(1, levels.count))
            return Bucket(start: session.date(ofMinute: key * bucketMinutes), aboveQuiet: max(0, average - quiet))
        }
        let verdict: Verdict = loud.count <= 5 ? .quiet : (loud.count <= 30 ? .someNoise : .noisy)
        return NightNoise(loudMinutes: loud.count,
                          noisiest: loud.isEmpty ? nil : loudest.map { session.date(ofMinute: $0.index) },
                          verdict: verdict, buckets: buckets)
    }
}
