import Foundation

// Ideas adapted from Loopr (github.com/datPascal/Loopr, DomainKit/HeartRateZones,
// AnalyticsKit/Vitals/CardioFitness, TimedHeartRateRecovery), MIT licence. See NOTICES.md.

/// Heart rate zones by heart rate reserve (Karvonen): each edge is resting + share × (max −
/// resting), at 50, 60, 70, 80 and 90 percent. Without a resting heart rate, a share of max.
public struct HeartZone: Sendable, Equatable {
    public var number: Int
    public var lower: Int
    public var upper: Int
    public var title: String {
        switch number {
        case 1: "Easy"
        case 2: "Steady"
        case 3: "Moderate"
        case 4: "Hard"
        default: "Maximum"
        }
    }
}

public enum HeartFitness {
    /// Tanaka: 208 − 0.7 × age, for ages 13 to 120.
    public static func maxHeartRate(age: Int?) -> Double? {
        guard let age, (13...120).contains(age) else { return nil }
        return 208 - 0.7 * Double(age)
    }

    /// Median of the last 14 daily resting heart rates between 30 and 120 bpm; nil under 3.
    public static func restingForZones(_ series: [DatedValue]) -> Double? {
        let values = series.suffix(14).map(\.value).filter { (30...120).contains($0) }
        guard values.count >= 3 else { return nil }
        return PersonalBaseline.median(values)
    }

    public static func zones(max: Double, resting: Double?) -> [HeartZone] {
        let edges: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9, 1.0]
        let bpm = edges.map { share -> Int in
            let value = resting.map { $0 + share * (max - $0) } ?? share * max
            return Int(value.rounded())
        }
        return (0..<5).map { HeartZone(number: $0 + 1, lower: bpm[$0], upper: bpm[$0 + 1] - ($0 < 4 ? 1 : 0)) }
    }

    /// Cardio fitness (VO2 max) for the last 42 days: the median of readings on at least 3 days
    /// spanning at least 14 days, and the change from the 42 days before when those qualify too.
    public struct Fitness: Sendable, Equatable {
        public var value: Double
        public var change: Double?
        public var readings: Int
    }

    public static func cardioFitness(_ samples: [DatedValue], asOf now: Date, calendar: Calendar) -> Fitness? {
        func window(endingDaysAgo offset: Int) -> (value: Double, count: Int)? {
            guard let end = calendar.date(byAdding: .day, value: -offset, to: now),
                  let start = calendar.date(byAdding: .day, value: -42, to: end) else { return nil }
            let inside = samples.filter { $0.date > start && $0.date <= end && $0.value > 5 && $0.value < 100 }
            let days = Set(inside.map { calendar.startOfDay(for: $0.date) })
            guard inside.count >= 3, days.count >= 3, let first = days.min(), let last = days.max(),
                  last.timeIntervalSince(first) >= 14 * 86_400 else { return nil }
            return (PersonalBaseline.median(inside.map(\.value)), inside.count)
        }
        guard let now42 = window(endingDaysAgo: 0) else { return nil }
        let before = window(endingDaysAgo: 42)
        return Fitness(value: now42.value, change: before.map { now42.value - $0.value }, readings: now42.count)
    }

    /// The latest one-minute heart rate recovery after a workout and the usual range of the 20
    /// before it (middle half, needs 5).
    public struct Recovery: Sendable, Equatable {
        public var latest: Double
        public var usual: ClosedRange<Double>?
        public var earlierCount: Int
    }

    public static func recovery(_ samples: [DatedValue]) -> Recovery? {
        let sorted = samples.filter { $0.value > 0 && $0.value < 120 }.sorted { $0.date < $1.date }
        guard let latest = sorted.last else { return nil }
        let before = sorted.dropLast().suffix(20).map(\.value)
        let usual = before.count >= 5 ? SleepNeed.percentile(before, 0.25)...SleepNeed.percentile(before, 0.75) : nil
        return Recovery(latest: latest.value, usual: usual, earlierCount: before.count)
    }
}
