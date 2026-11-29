import Foundation

// Readiness from sleep, how you feel, and heart data when Apple Health has it (brief §7).
// No invented score: the level comes from counting clear, listed reasons. Missing data is
// neutral, because HealthKit read denial looks exactly like having no data.
// Readiness changes training only. It never reduces food.

public enum ReadinessLevel: String, Codable, Sendable, CaseIterable {
    case low, normal, good

    public var title: String {
        switch self {
        case .low: "Low"
        case .normal: "Normal"
        case .good: "Good"
        }
    }
}

public enum SessionProposalKind: String, Codable, Sendable {
    case asPlanned
    case lighter
    case restOrWalk

    public var title: String {
        switch self {
        case .asPlanned: "Train as planned"
        case .lighter: "Lighter session suggested"
        case .restOrWalk: "Rest or an easy walk suggested"
        }
    }
}

public struct RecoveryInput: Codable, Sendable, Equatable {
    /// Asleep time last night from the chosen source. nil = no data.
    public var lastNightAsleepSeconds: Double?
    /// 1 (fresh) to 5 (exhausted).
    public var fatigue: Int?
    /// 1 (none) to 5 (very sore).
    public var soreness: Int?
    public var restingHeartRate: Double?
    public var restingHeartRateBaseline: Double?
    public var hrvMs: Double?
    public var hrvBaselineMs: Double?
    public var painInLastSession: Bool
    /// Completed strength sessions in the last 48 hours.
    public var hardSessionsLast48h: Int

    public init(lastNightAsleepSeconds: Double? = nil, fatigue: Int? = nil, soreness: Int? = nil,
                restingHeartRate: Double? = nil, restingHeartRateBaseline: Double? = nil,
                hrvMs: Double? = nil, hrvBaselineMs: Double? = nil, painInLastSession: Bool = false, hardSessionsLast48h: Int = 0) {
        self.lastNightAsleepSeconds = lastNightAsleepSeconds; self.fatigue = fatigue; self.soreness = soreness
        self.restingHeartRate = restingHeartRate; self.restingHeartRateBaseline = restingHeartRateBaseline
        self.hrvMs = hrvMs; self.hrvBaselineMs = hrvBaselineMs; self.painInLastSession = painInLastSession
        self.hardSessionsLast48h = hardSessionsLast48h
    }
}

public enum ReadinessFactor: String, Codable, Sendable {
    case sleepVeryShort, sleepShort, sleepEnough
    case fatigueVeryHigh, fatigueHigh, fatigueLow
    case sorenessVeryHigh, sorenessHigh
    case restingHeartRateUp, hrvDown
    case painLastSession, backToBackSessions
    case noData
}

public enum ReadinessEffect: String, Codable, Sendable {
    /// On its own enough to make the day lighter.
    case strongNegative
    case negative
    case neutral
    case positive
}

public struct ReadinessReason: Codable, Sendable, Hashable {
    public var factor: ReadinessFactor
    public var effect: ReadinessEffect
    public var text: String
}

public struct ReadinessAssessment: Codable, Sendable, Equatable {
    public var level: ReadinessLevel
    public var reasons: [ReadinessReason]
    public var proposal: SessionProposalKind
    /// Always false. Poor recovery never cuts food (brief §6).
    public var changesFood: Bool { false }
    public var foodNote: String { "Food targets stay the same." }
}

public enum Readiness {
    public static let shortSleepSeconds: Double = 6 * 3600
    public static let veryShortSleepSeconds: Double = 5 * 3600
    public static let enoughSleepSeconds: Double = 7 * 3600
    /// Resting heart rate this many bpm above your own baseline counts against readiness.
    public static let restingHeartRateRise: Double = 7
    /// HRV this far below your own baseline counts against readiness.
    public static let hrvDropFraction: Double = 0.2

    public static func assess(_ input: RecoveryInput) -> ReadinessAssessment {
        var reasons: [ReadinessReason] = []
        func add(_ f: ReadinessFactor, _ e: ReadinessEffect, _ text: String) { reasons.append(ReadinessReason(factor: f, effect: e, text: text)) }

        if let asleep = input.lastNightAsleepSeconds {
            let text = "Slept \(SleepAnalysis.durationText(asleep))"
            if asleep < veryShortSleepSeconds { add(.sleepVeryShort, .strongNegative, text + ", under 5 hours") }
            else if asleep < shortSleepSeconds { add(.sleepShort, .negative, text + ", under 6 hours") }
            else if asleep >= enoughSleepSeconds { add(.sleepEnough, .positive, text) }
        }
        if let f = input.fatigue {
            if f >= 5 { add(.fatigueVeryHigh, .strongNegative, "Feeling exhausted") }
            else if f == 4 { add(.fatigueHigh, .negative, "Feeling tired") }
            else if f <= 2 { add(.fatigueLow, .positive, "Feeling fresh") }
        }
        if let s = input.soreness {
            if s >= 5 { add(.sorenessVeryHigh, .strongNegative, "Very sore") }
            else if s == 4 { add(.sorenessHigh, .negative, "Sore") }
        }
        if let hr = input.restingHeartRate, let base = input.restingHeartRateBaseline, hr - base >= restingHeartRateRise {
            add(.restingHeartRateUp, .negative, "Resting heart rate \(Int((hr - base).rounded())) bpm above your usual")
        }
        if let hrv = input.hrvMs, let base = input.hrvBaselineMs, base > 0, hrv <= base * (1 - hrvDropFraction) {
            add(.hrvDown, .negative, "Heart rate variability \(Int(((1 - hrv / base) * 100).rounded()))% below your usual")
        }
        if input.painInLastSession { add(.painLastSession, .negative, "Pain flagged last session") }
        if input.hardSessionsLast48h >= 2 { add(.backToBackSessions, .negative, "\(input.hardSessionsLast48h) strength sessions in 2 days") }

        let strong = reasons.filter { $0.effect == .strongNegative }.count
        let negative = reasons.filter { $0.effect == .negative }.count
        let positive = reasons.filter { $0.effect == .positive }.count

        if reasons.isEmpty {
            let hasAnything = input.lastNightAsleepSeconds != nil || input.fatigue != nil || input.soreness != nil
                || input.restingHeartRate != nil || input.hrvMs != nil
            add(.noData, .neutral, hasAnything ? "Nothing stands out today" : "No recovery data yet, so planned as usual")
        }

        let level: ReadinessLevel
        let proposal: SessionProposalKind
        if strong >= 2 || (strong >= 1 && negative >= 2) {
            level = .low; proposal = .restOrWalk
        } else if strong >= 1 || negative >= 2 {
            level = .low; proposal = .lighter
        } else if negative == 1 {
            level = .normal; proposal = .asPlanned
        } else if positive >= 2 {
            level = .good; proposal = .asPlanned
        } else {
            level = .normal; proposal = .asPlanned
        }
        return ReadinessAssessment(level: level, reasons: reasons, proposal: proposal)
    }

    /// Your own baseline: the mean of earlier values, excluding the latest one. Needs at least
    /// `minimumCount` earlier values, otherwise nil (no comparison is made).
    public static func baseline(_ series: [DatedValue], minimumCount: Int = 7) -> Double? {
        let sorted = series.sorted { $0.date < $1.date }
        let earlier = sorted.dropLast()
        guard earlier.count >= minimumCount else { return nil }
        return earlier.map(\.value).reduce(0, +) / Double(earlier.count)
    }
}
