import Foundation

public struct DatedValue: Codable, Sendable, Equatable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var value: Double
    public init(date: Date, value: Double) { self.date = date; self.value = value }
}

public struct WeightTrend: Codable, Sendable, Equatable {
    /// kg per week; negative = losing. nil when data is insufficient.
    public var weeklyChangeKg: Double?
    public var movingAverage: [DatedValue]
    public var latestAverageKg: Double?
    public var confidence: Confidence
    public var isRapidLoss: Bool
    public var isPlateau: Bool

    public enum Confidence: String, Codable, Sendable { case insufficient, low, moderate, high }
}

public enum Trends {
    /// Trailing moving average over `days` calendar days (inclusive of the day). Days with no
    /// entry are skipped; a point needs at least `minimumEntries` values in its window.
    public static func movingAverage(_ series: [DatedValue], days: Int = 7, minimumEntries: Int = 3,
                                     calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        let daily = dailyMeans(series, calendar: calendar)
        return daily.compactMap { point in
            guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: point.date) else { return nil }
            let window = daily.filter { $0.date >= start && $0.date <= point.date }
            guard window.count >= minimumEntries else { return nil }
            return DatedValue(date: point.date, value: window.map(\.value).reduce(0, +) / Double(window.count))
        }
    }

    /// Multiple weigh-ins on one day collapse to their mean so one busy day can't dominate.
    public static func dailyMeans(_ series: [DatedValue], calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        let groups = Dictionary(grouping: series) { calendar.startOfDay(for: $0.date) }
        return groups.map { DatedValue(date: $0.key, value: $0.value.map(\.value).reduce(0, +) / Double($0.value.count)) }
            .sorted { $0.date < $1.date }
    }

    /// Least-squares slope in units per day.
    public static func slopePerDay(_ series: [DatedValue]) -> Double? {
        guard series.count >= 2, let t0 = series.first?.date else { return nil }
        let xs = series.map { $0.date.timeIntervalSince(t0) / 86_400 }
        let ys = series.map(\.value)
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let sxx = zip(xs, xs).map { ($0 - mx) * ($1 - mx) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +)
        return sxy / sxx
    }

    /// 28-day weight trend. Needs ≥ 8 daily values spanning ≥ 14 days; never reacts to one day.
    public static func weightTrend(_ series: [DatedValue], asOf now: Date, calendar: Calendar = .gregorianUTC) -> WeightTrend {
        let daily = dailyMeans(series, calendar: calendar)
        let ma = movingAverage(series, calendar: calendar)
        guard let start = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: now)) else {
            return WeightTrend(weeklyChangeKg: nil, movingAverage: ma, latestAverageKg: ma.last?.value, confidence: .insufficient, isRapidLoss: false, isPlateau: false)
        }
        let window = daily.filter { $0.date >= start && $0.date <= now }
        let span = (window.last?.date.timeIntervalSince(window.first?.date ?? now) ?? 0) / 86_400
        guard window.count >= 8, span >= 14, let slope = slopePerDay(window) else {
            return WeightTrend(weeklyChangeKg: nil, movingAverage: ma, latestAverageKg: ma.last?.value, confidence: .insufficient, isRapidLoss: false, isPlateau: false)
        }
        let weekly = slope * 7
        let confidence: WeightTrend.Confidence = window.count >= 20 ? .high : (window.count >= 12 ? .moderate : .low)
        let reference = ma.last?.value ?? window.last?.value ?? 0
        let rapid = reference > 0 && -weekly > reference * EnergyPlanner.maxWeeklyLossFraction
        let plateau = span >= 21 && abs(weekly) < 0.1
        return WeightTrend(weeklyChangeKg: weekly, movingAverage: ma, latestAverageKg: ma.last?.value,
                           confidence: confidence, isRapidLoss: rapid, isPlateau: plateau)
    }

    /// Weeks to reach `targetKg` at the current rate ± 25 %. nil if not moving toward the target.
    public static func weeksToTarget(currentKg: Double, targetKg: Double, weeklyChangeKg: Double?) -> ValueRange? {
        guard let rate = weeklyChangeKg, rate != 0 else { return nil }
        let remaining = targetKg - currentKg
        guard remaining != 0, (remaining < 0) == (rate < 0) else { return nil }
        let weeks = remaining / rate
        return ValueRange(weeks / 1.25, weeks / 0.75)
    }
}

public extension Calendar {
    static var gregorianUTC: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
}
