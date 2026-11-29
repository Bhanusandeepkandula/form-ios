import Foundation

// Sleep from HealthKit category samples or manual logs (brief §7). FORM does not detect sleep
// itself and never invents a sleep score. Each night is labelled by the day you woke up.

public enum SleepStage: String, Codable, Sendable, CaseIterable {
    case inBed, awake, asleepUnspecified, asleepCore, asleepDeep, asleepREM

    public var isAsleep: Bool {
        switch self {
        case .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM: true
        case .inBed, .awake: false
        }
    }
}

/// Where sleep data came from. `id` is the app's bundle identifier for HealthKit data, so
/// ShutEye, Apple Watch and other apps stay distinguishable.
public struct SleepSource: Codable, Sendable, Hashable {
    public static let manualID = "manual"

    public var id: String
    public var name: String

    public init(id: String, name: String) { self.id = id; self.name = name }

    public static var manual: SleepSource { SleepSource(id: manualID, name: "Logged by you") }
    public var isManual: Bool { id == Self.manualID }
}

public struct SleepSample: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var stage: SleepStage
    public var source: SleepSource

    public init(id: UUID = UUID(), start: Date, end: Date, stage: SleepStage, source: SleepSource) {
        self.id = id; self.start = start; self.end = end; self.stage = stage; self.source = source
    }
}

/// One source's view of one night. Unknown parts stay nil, never zero.
public struct SleepNight: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(Int(night.timeIntervalSince1970))|\(source.id)" }
    /// Start of the day you woke up.
    public var night: Date
    public var source: SleepSource
    public var asleepSeconds: Double?
    public var inBedSeconds: Double?
    public var awakeSeconds: Double?
    public var coreSeconds: Double?
    public var deepSeconds: Double?
    public var remSeconds: Double?
    /// First time asleep (or in bed when only in-bed data exists).
    public var bedtime: Date?
    public var wakeTime: Date?
    /// Breaks of 5 minutes or more between stretches of sleep.
    public var interruptions: Int?

    public init(night: Date, source: SleepSource, asleepSeconds: Double?, inBedSeconds: Double? = nil, awakeSeconds: Double? = nil,
                coreSeconds: Double? = nil, deepSeconds: Double? = nil, remSeconds: Double? = nil,
                bedtime: Date? = nil, wakeTime: Date? = nil, interruptions: Int? = nil) {
        self.night = night; self.source = source; self.asleepSeconds = asleepSeconds; self.inBedSeconds = inBedSeconds
        self.awakeSeconds = awakeSeconds; self.coreSeconds = coreSeconds; self.deepSeconds = deepSeconds
        self.remSeconds = remSeconds; self.bedtime = bedtime; self.wakeTime = wakeTime; self.interruptions = interruptions
    }

    public var hasStages: Bool { coreSeconds != nil || deepSeconds != nil || remSeconds != nil }
    public var asleepHours: Double? { asleepSeconds.map { $0 / 3600 } }
}

public enum SleepConsistency: String, Codable, Sendable {
    /// Bedtime varies by 30 minutes or less (standard deviation).
    case steady
    /// 31–60 minutes.
    case variable
    /// More than an hour.
    case irregular

    public var title: String {
        switch self {
        case .steady: "Steady bedtime"
        case .variable: "Bedtime varies"
        case .irregular: "Irregular bedtime"
        }
    }
}

public struct SleepWeekSummary: Codable, Sendable, Equatable {
    /// Nights in the last 7 days with asleep time recorded.
    public var nights: Int
    public var averageAsleepSeconds: Double?
    public var averageInBedSeconds: Double?
    /// Standard deviation of bedtime over the last 7 nights, in minutes. Needs 3 nights.
    public var bedtimeSpreadMinutes: Double?
    public var consistency: SleepConsistency?
    public var priorWeekAverageAsleepSeconds: Double?
    /// This week's average minus last week's. Needs 3 nights in each week.
    public var changeVsPriorWeekSeconds: Double?
    /// Hours asleep for each night of the last 7 days that has data, oldest first.
    public var series: [DatedValue]
}

public enum SleepAnalysis {
    static let interruptionGap: TimeInterval = 5 * 60

    /// The night a moment belongs to: a night runs from noon to noon and is named for the
    /// morning it ends on. 11 pm Sunday and 2 am Monday both belong to Monday.
    public static func nightKey(for date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date.addingTimeInterval(12 * 3600))
    }

    /// One `SleepNight` per night and source. Overlapping samples from the same source are
    /// merged so nothing is counted twice.
    public static func nights(from samples: [SleepSample], calendar: Calendar) -> [SleepNight] {
        let groups = Dictionary(grouping: samples.filter { $0.end > $0.start }) { sample in
            NightSourceKey(night: nightKey(for: sample.start, calendar: calendar), source: sample.source)
        }
        return groups.map { key, samples in night(key.night, key.source, samples) }
            .sorted { ($0.night, $0.source.id) < ($1.night, $1.source.id) }
    }

    private struct NightSourceKey: Hashable { let night: Date; let source: SleepSource }

    static func night(_ night: Date, _ source: SleepSource, _ samples: [SleepSample]) -> SleepNight {
        func intervals(_ stages: Set<SleepStage>) -> [DateInterval] {
            merge(samples.filter { stages.contains($0.stage) }.map { DateInterval(start: $0.start, end: $0.end) })
        }
        func total(_ list: [DateInterval]) -> Double? { list.isEmpty ? nil : list.map(\.duration).reduce(0, +) }

        let asleep = intervals([.asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM])
        let inBed = intervals([.inBed])
        var gaps = 0
        for (a, b) in zip(asleep, asleep.dropFirst()) where b.start.timeIntervalSince(a.end) >= interruptionGap { gaps += 1 }
        return SleepNight(night: night, source: source,
                          asleepSeconds: total(asleep), inBedSeconds: total(inBed), awakeSeconds: total(intervals([.awake])),
                          coreSeconds: total(intervals([.asleepCore])), deepSeconds: total(intervals([.asleepDeep])),
                          remSeconds: total(intervals([.asleepREM])),
                          bedtime: asleep.first?.start ?? inBed.first?.start,
                          wakeTime: asleep.last?.end ?? inBed.last?.end,
                          interruptions: asleep.isEmpty ? nil : gaps)
    }

    /// Union of intervals, sorted.
    public static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    /// Picks one source per night so overlapping apps aren't added together. Order: a night you
    /// logged yourself, then your preferred source, then a source with sleep stages, then the
    /// source with the most recorded sleep. Ties break by source id so the result is stable.
    public static func onePerNight(_ nights: [SleepNight], preferredSourceID: String? = nil) -> [SleepNight] {
        Dictionary(grouping: nights, by: \.night).values.compactMap { candidates in
            candidates.min { a, b in rank(a, preferredSourceID) < rank(b, preferredSourceID) }
        }
        .sorted { $0.night < $1.night }
    }

    private static func rank(_ n: SleepNight, _ preferred: String?) -> (Int, Int, Int, Double, String) {
        (n.source.isManual ? 0 : 1,
         n.source.id == preferred ? 0 : 1,
         n.hasStages ? 0 : 1,
         -(n.asleepSeconds ?? -1),
         n.source.id)
    }

    /// Duration, consistency and 7-day trend from one-per-night data.
    public static func weekSummary(_ nights: [SleepNight], asOf now: Date, calendar: Calendar) -> SleepWeekSummary {
        let today = calendar.startOfDay(for: now)
        func window(_ fromDaysAgo: Int, _ toDaysAgo: Int) -> [SleepNight] {
            guard let start = calendar.date(byAdding: .day, value: -fromDaysAgo, to: today),
                  let end = calendar.date(byAdding: .day, value: -toDaysAgo, to: today) else { return [] }
            return nights.filter { $0.night >= start && $0.night <= end }
        }
        func average(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }

        let week = window(6, 0)
        let prior = window(13, 7)
        let asleep = week.compactMap(\.asleepSeconds)
        let priorAsleep = prior.compactMap(\.asleepSeconds)

        // Bedtime as minutes after the noon that starts the night, so 11 pm and 1 am compare linearly.
        let bedtimes = week.compactMap { n -> Double? in
            guard let bed = n.bedtime else { return nil }
            return bed.timeIntervalSince(n.night.addingTimeInterval(-12 * 3600)) / 60
        }
        var spread: Double?
        if bedtimes.count >= 3, let mean = average(bedtimes) {
            spread = (bedtimes.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(bedtimes.count)).squareRoot()
        }
        let consistency: SleepConsistency? = spread.map { $0 <= 30 ? .steady : ($0 <= 60 ? .variable : .irregular) }

        let thisAverage = average(asleep)
        let priorAverage = average(priorAsleep)
        var change: Double?
        if asleep.count >= 3, priorAsleep.count >= 3, let a = thisAverage, let b = priorAverage { change = a - b }

        return SleepWeekSummary(
            nights: asleep.count, averageAsleepSeconds: thisAverage,
            averageInBedSeconds: average(week.compactMap(\.inBedSeconds)),
            bedtimeSpreadMinutes: spread, consistency: consistency,
            priorWeekAverageAsleepSeconds: priorAverage, changeVsPriorWeekSeconds: change,
            series: week.compactMap { n in n.asleepSeconds.map { DatedValue(date: n.night, value: $0 / 3600) } })
    }

    /// A manual entry: bedtime and wake time, minus any time you remember lying awake.
    public static func manualNight(bedtime: Date, wakeTime: Date, awakeMinutes: Double = 0, calendar: Calendar) -> SleepNight? {
        guard wakeTime > bedtime, wakeTime.timeIntervalSince(bedtime) <= 20 * 3600 else { return nil }
        let inBed = wakeTime.timeIntervalSince(bedtime)
        let awake = max(0, min(awakeMinutes * 60, inBed))
        return SleepNight(night: nightKey(for: bedtime, calendar: calendar), source: .manual,
                          asleepSeconds: inBed - awake, inBedSeconds: inBed, awakeSeconds: awakeMinutes > 0 ? awake : nil,
                          bedtime: bedtime, wakeTime: wakeTime)
    }

    /// "7 h 20 min". Missing is a dash.
    public static func durationText(_ seconds: Double?) -> String {
        guard let seconds else { return "–" }
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}
