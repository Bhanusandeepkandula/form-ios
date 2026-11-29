import Foundation

public extension PlanInput {
    /// Editable development fixture from the product brief. Used for previews, UI tests and
    /// demo mode only — never as business logic. Real users enter their own profile.
    static let ownerFixture = PlanInput(
        ageYears: 26,
        heightCm: Units.centimeters(feet: 6, inches: 0),
        weightKg: 150,
        sex: .male,
        activity: .sedentary,
        population: .asian,
        kidney: .unknown,
        clearance: .notYet
    )
}

/// Synthetic series for previews and screenshots. Clearly labelled as demo data in the UI.
public enum DemoSeries {
    public static func weights(endingAt end: Date = .now, days: Int = 42, start: Double = 150,
                               weeklyChange: Double = -0.6, calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        let noise: [Double] = [0.3, -0.2, 0.1, -0.4, 0.2, 0.0, -0.1, 0.4, -0.3, 0.1]
        return (0..<days).compactMap { i -> DatedValue? in
            if i % 5 == 3 { return nil } // realistic missed weigh-ins
            guard let d = calendar.date(byAdding: .day, value: i - days + 1, to: calendar.startOfDay(for: end)) else { return nil }
            return DatedValue(date: d, value: start + weeklyChange / 7 * Double(i) + noise[i % noise.count])
        }
    }

    public static func dailyKcal(endingAt end: Date = .now, days: Int = 30, calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        let pattern: [Double] = [2310, 2180, 2450, 2260, 2390, 2040, 2620, 2280, 2210, 2350]
        return (0..<days).compactMap { i in
            calendar.date(byAdding: .day, value: i - days + 1, to: calendar.startOfDay(for: end))
                .map { DatedValue(date: $0, value: pattern[i % pattern.count]) }
        }
    }

    public static func weekSteps(endingAt end: Date = .now, calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        let steps: [Double] = [3120, 4380, 2950, 5210, 4040, 6120, 3627]
        return (0..<7).compactMap { i in
            calendar.date(byAdding: .day, value: i - 6, to: calendar.startOfDay(for: end)).map { DatedValue(date: $0, value: steps[i]) }
        }
    }
}
