import Foundation

// Ideas adapted from Loopr (github.com/datPascal/Loopr, DesignSystem/MetricChartData and
// AnalyticsKit/Monitors/OvernightVitalsCheck), MIT licence. See NOTICES.md.

/// A person's usual range for a daily reading: median ± 1.4826 × median absolute deviation
/// (floor 1 % of the median) over the 30 days before today. Today never counts toward its own
/// usual, and a range needs 14 days.
public enum PersonalBaseline {
    public static let windowDays = 30
    public static let minimumDays = 14

    public static func band(_ series: [DatedValue], asOf now: Date, calendar: Calendar) -> ClosedRange<Double>? {
        let values = prior(series, asOf: now, calendar: calendar)
        guard values.count >= minimumDays else { return nil }
        let m = median(values)
        let spread = max(1.4826 * mad(values, around: m), abs(m) * 0.01)
        return (m - spread)...(m + spread)
    }

    /// Days with a reading in the window, for "Learning your usual, 4 of 14 days".
    public static func daysCounted(_ series: [DatedValue], asOf now: Date, calendar: Calendar) -> Int {
        prior(series, asOf: now, calendar: calendar).count
    }

    static func prior(_ series: [DatedValue], asOf now: Date, calendar: Calendar) -> [Double] {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -windowDays, to: today) else { return [] }
        return series.filter { $0.date >= start && $0.date < today && $0.value.isFinite }.map(\.value)
    }

    static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    static func mad(_ values: [Double], around m: Double) -> Double {
        median(values.map { abs($0 - m) })
    }
}

/// Overnight readings against the person's own usual: resting heart rate, HRV, breathing rate
/// and wrist temperature. A night is flagged when two or more are outside their range and at
/// least one is not temperature; FORM speaks up only on the second flagged night in a row. It
/// says what moved, never what it means medically.
public enum OvernightCheck {
    public enum Signal: String, Sendable, CaseIterable {
        case restingHeartRate, heartRateVariability, breathingRate, wristTemperature

        public var title: String {
            switch self {
            case .restingHeartRate: "Resting heart rate"
            case .heartRateVariability: "Heart rate variability"
            case .breathingRate: "Breathing rate"
            case .wristTemperature: "Wrist temperature"
            }
        }

        /// The narrowest half-width a range may have, so steady readings don't flag on noise.
        func minimumHalfWidth(median: Double) -> Double {
            switch self {
            case .restingHeartRate: 3
            case .heartRateVariability: abs(median) * 0.15
            case .breathingRate: 1
            case .wristTemperature: 0.3
            }
        }
    }

    public struct Outside: Sendable, Equatable {
        public var signal: Signal
        public var value: Double
        public var usual: ClosedRange<Double>
        public var isHigh: Bool { value > usual.upperBound }
    }

    /// Signals outside their range on `day`; empty when the night isn't flagged.
    public static func flagged(_ readings: [Signal: [DatedValue]], day: Date, calendar: Calendar) -> [Outside] {
        let start = calendar.startOfDay(for: day)
        var outside: [Outside] = []
        for signal in Signal.allCases {
            guard let series = readings[signal],
                  let today = series.last(where: { calendar.isDate($0.date, inSameDayAs: start) })?.value else { continue }
            let values = PersonalBaseline.prior(series, asOf: start, calendar: calendar)
            guard values.count >= PersonalBaseline.minimumDays else { continue }
            let m = PersonalBaseline.median(values)
            let half = max(2.5 * 1.4826 * PersonalBaseline.mad(values, around: m), signal.minimumHalfWidth(median: m))
            let usual = (m - half)...(m + half)
            if !usual.contains(today) { outside.append(Outside(signal: signal, value: today, usual: usual)) }
        }
        guard outside.count >= 2, outside.contains(where: { $0.signal != .wristTemperature }) else { return [] }
        return outside
    }

    /// What to show this morning: the signals outside range when last night and the night
    /// before were both flagged; nil otherwise.
    public static func headsUp(_ readings: [Signal: [DatedValue]], asOf now: Date, calendar: Calendar) -> [Outside]? {
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }
        let last = flagged(readings, day: today, calendar: calendar)
        guard !last.isEmpty, !flagged(readings, day: yesterday, calendar: calendar).isEmpty else { return nil }
        return last
    }
}
