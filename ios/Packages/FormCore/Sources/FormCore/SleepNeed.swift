import Foundation

// Ideas adapted from Loopr (github.com/datPascal/Loopr, SleepKit and AnalyticsKit/Sleep), MIT
// licence. See NOTICES.md at the repository root.

/// The last 14 nights against the sleep goal. A night with no data is a gap, never a zero.
public struct SleepDebt: Sendable, Equatable {
    /// Each of the 14 nights, oldest first; nil difference when nothing was recorded.
    public var nights: [(night: Date, differenceSeconds: Double?)]
    /// Nights with data.
    public var measuredNights: Int
    /// Sum of asleep minus goal over the measured nights; negative is behind.
    public var netSeconds: Double
    /// Within 15 minutes either way.
    public var isEven: Bool { abs(netSeconds) <= 15 * 60 }
    /// Minutes earlier to bed each night for a week to make it up, 10 to 60 in 5 minute steps;
    /// nil when not behind.
    public var catchUpMinutesPerNight: Int? {
        guard !isEven, netSeconds < 0 else { return nil }
        let perNight = (-netSeconds / 60 / 7 / 5).rounded() * 5
        return Int(min(max(perNight, 10), 60))
    }

    public static func == (a: SleepDebt, b: SleepDebt) -> Bool {
        a.measuredNights == b.measuredNights && a.netSeconds == b.netSeconds
            && a.nights.map(\.night) == b.nights.map(\.night)
            && a.nights.map(\.differenceSeconds) == b.nights.map(\.differenceSeconds)
    }
}

/// A clock range on a noon-to-noon scale, in minutes after noon (so 23:30 is 690 and 07:00 is 1140).
public struct ClockRange: Sendable, Equatable {
    public var lower: Double
    public var upper: Double
    /// "23:10" for a value on the noon-to-noon scale.
    public static func clock(_ minutesAfterNoon: Double) -> String {
        let total = (Int(minutesAfterNoon.rounded()) + 12 * 60) % (24 * 60)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

public enum SleepRegularityBand: String, Sendable {
    case veryRegular, regular, somewhatIrregular, irregular
    public var title: String {
        switch self {
        case .veryRegular: "Very regular"
        case .regular: "Regular"
        case .somewhatIrregular: "Somewhat irregular"
        case .irregular: "Irregular"
        }
    }
}

public enum SleepNeed {
    /// 14 nights ending last night, against `goalSeconds`. Nil under 3 measured nights.
    public static func debt(_ nights: [SleepNight], goalSeconds: Double, asOf now: Date, calendar: Calendar) -> SleepDebt? {
        let byNight = Dictionary(nights.compactMap { n in n.asleepSeconds.map { (calendar.startOfDay(for: n.night), $0) } },
                                 uniquingKeysWith: max)
        let today = calendar.startOfDay(for: now)
        let days = (0..<14).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let rows = days.map { day in (night: day, differenceSeconds: byNight[day].map { $0 - goalSeconds }) }
        let measured = rows.compactMap(\.differenceSeconds)
        guard measured.count >= 3 else { return nil }
        return SleepDebt(nights: rows, measuredNights: measured.count, netSeconds: measured.reduce(0, +))
    }

    /// The sleep this person seems to need: the 75th percentile of free nights (Saturday and
    /// Sunday mornings) in the last 28 days. Nil with no free night or under 3 nights in all.
    public static func need(_ nights: [SleepNight], asOf now: Date, calendar: Calendar) -> Double? {
        guard let start = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: now)) else { return nil }
        let recent = nights.filter { $0.night >= start && $0.night <= now && $0.asleepSeconds != nil }
        guard recent.count >= 3 else { return nil }
        let free = recent.filter { [1, 7].contains(calendar.component(.weekday, from: $0.night)) }.compactMap(\.asleepSeconds)
        guard !free.isEmpty else { return nil }
        return percentile(free, 0.75)
    }

    /// Where most bedtimes (or wake times) fall in the last 14 nights: the middle half with 5 or
    /// more nights, the full range with 2 to 4, nil under 2.
    public static func range(_ times: [Date], asOf now: Date, calendar: Calendar) -> ClockRange? {
        guard let start = calendar.date(byAdding: .day, value: -14, to: now) else { return nil }
        let minutes = times.filter { $0 >= start && $0 <= now }.map { minutesAfterNoon($0, calendar: calendar) }
        guard minutes.count >= 2 else { return nil }
        if minutes.count >= 5 { return ClockRange(lower: percentile(minutes, 0.25), upper: percentile(minutes, 0.75)) }
        return ClockRange(lower: minutes.min()!, upper: minutes.max()!)
    }

    /// When to be asleep tonight: the usual wake time (median of the last 14, needs 3) minus the
    /// goal and any catch-up minutes, rounded to 5 minutes. Minutes after noon.
    public static func tonightBedtime(wakeTimes: [Date], goalSeconds: Double, catchUpMinutes: Int?, asOf now: Date, calendar: Calendar) -> Double? {
        guard let start = calendar.date(byAdding: .day, value: -14, to: now) else { return nil }
        let wakes = wakeTimes.filter { $0 >= start && $0 <= now }.map { minutesAfterNoon($0, calendar: calendar) }
        guard wakes.count >= 3 else { return nil }
        let asleep = percentile(wakes, 0.5) - goalSeconds / 60 - Double(catchUpMinutes ?? 0)
        return (asleep / 5).rounded() * 5
    }

    /// Sleep Regularity Index, -100 to 100 (in practice 0 to 100): how often each minute is asleep
    /// or awake the same as 24 hours later, over up to 29 back-to-back nights ending with the
    /// latest. `asleep` maps each night (start of its wake day) to its asleep intervals. Nil under
    /// 2 back-to-back nights.
    public static func regularityIndex(_ asleep: [Date: [DateInterval]], calendar: Calendar) -> Double? {
        let days = asleep.keys.map { calendar.startOfDay(for: $0) }.sorted(by: >)
        guard var expected = days.first else { return nil }
        var run: [Date] = []
        for day in days {
            guard day == expected, run.count < 29 else { break }
            run.append(day)
            expected = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        guard run.count >= 2 else { return nil }
        // Noon before the wake day to noon of the wake day, one flag a minute.
        let grids: [[Bool]] = run.reversed().map { day in
            let noon = calendar.date(byAdding: .hour, value: -12, to: day) ?? day
            var grid = [Bool](repeating: false, count: 1440)
            for interval in asleep[day] ?? asleep.first(where: { calendar.isDate($0.key, inSameDayAs: day) })?.value ?? [] {
                let from = max(0, Int(interval.start.timeIntervalSince(noon) / 60))
                let to = min(1440, Int(interval.end.timeIntervalSince(noon) / 60))
                if from < to { for m in from..<to { grid[m] = true } }
            }
            return grid
        }
        var agree = 0, pairs = 0
        for i in 1..<grids.count {
            for m in 0..<1440 { pairs += 1; if grids[i][m] == grids[i - 1][m] { agree += 1 } }
        }
        return 200 * Double(agree) / Double(pairs) - 100
    }

    public static func band(_ index: Double) -> SleepRegularityBand {
        index >= 80 ? .veryRegular : index >= 60 ? .regular : index >= 40 ? .somewhatIrregular : .irregular
    }

    /// Minutes after noon, so a night never wraps midnight.
    public static func minutesAfterNoon(_ date: Date, calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        return minutes >= 720 ? minutes - 720 : minutes + 720
    }

    /// Linear interpolation between the closest ranks.
    static func percentile(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        let rank = p * Double(sorted.count - 1)
        let low = Int(rank.rounded(.down)), high = Int(rank.rounded(.up))
        return sorted[low] + (sorted[high] - sorted[low]) * (rank - Double(low))
    }
}

/// Last night's share of one stage against the person's usual (middle half of the 30 nights
/// before, needs 5 with stages). Watch or band nights only.
public struct StageShare: Sendable, Equatable {
    public enum Stage: String, Sendable { case deep, rem, core }
    public var stage: Stage
    /// Share of time asleep, 0 to 1.
    public var share: Double
    public var usual: ClosedRange<Double>?

    public var title: String {
        switch stage { case .deep: "Deep"; case .rem: "REM"; case .core: "Core" }
    }
}

extension SleepNeed {
    public static func stageShares(lastNight: SleepNight, history: [SleepNight]) -> [StageShare] {
        func shares(_ n: SleepNight) -> [StageShare.Stage: Double]? {
            guard n.hasStages else { return nil }
            let deep = n.deepSeconds ?? 0, rem = n.remSeconds ?? 0, core = n.coreSeconds ?? 0
            let total = deep + rem + core
            guard total > 0 else { return nil }
            return [.deep: deep / total, .rem: rem / total, .core: core / total]
        }
        guard let last = shares(lastNight) else { return [] }
        let before = history.filter { $0.night < lastNight.night }.suffix(30).compactMap(shares)
        return [StageShare.Stage.deep, .rem, .core].map { stage in
            let values = before.compactMap { $0[stage] }
            let usual = values.count >= 5 ? percentile(values, 0.25)...percentile(values, 0.75) : nil
            return StageShare(stage: stage, share: last[stage] ?? 0, usual: usual)
        }
    }
}
