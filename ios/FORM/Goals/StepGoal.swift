import Foundation
import FormCore

/// The person's daily step goal, set on the Steps goal page. Stored in the app's defaults (the
/// widgets and the watch get it through the snapshot). Unset means FormCore's default, 6,000.
enum StepGoal {
    /// UserDefaults key, in steps. 0 or missing means the default.
    static let storageKey = "form.steps.goal"
    static let range: ClosedRange<Double> = 1_000...30_000
    static let step: Double = 500

    /// The goal every screen reads: the stored value, or the default.
    static var current: Double { stored() }

    static func stored(_ defaults: UserDefaults = .standard) -> Double {
        let value = defaults.double(forKey: storageKey)
        return value > 0 ? value : DailyInsights.defaultStepGoal
    }

    /// The next value on the 500-step grid, up or down, kept inside `range`. A value off the grid
    /// (an old or hand-set goal) moves to the nearest grid line in that direction.
    static func stepped(_ value: Double, up: Bool) -> Double {
        let q = value / step
        let next = up ? ((q + 1e-6).rounded(.down) + 1) * step : ((q - 1e-6).rounded(.up) - 1) * step
        return min(max(next, range.lowerBound), range.upperBound)
    }

    /// Every 5,000 steps gets the stronger haptic tick.
    static func isRound(_ value: Double) -> Bool { Int(value.rounded()) % 5_000 == 0 }

    /// One short note for the value on the goal page.
    // Sources:
    // - Paluch AE et al. Daily steps and all-cause mortality: a meta-analysis of 15 international
    //   cohorts. Lancet Public Health 2022;7(3):e219-e228. Risk falls steeply from low step counts
    //   and levels off around 6,000-8,000 a day for adults 60 and over, 8,000-10,000 for younger adults.
    // - Paluch AE et al. Steps per day and all-cause mortality in middle-aged adults (CARDIA).
    //   JAMA Netw Open 2021;4(9):e2124516. 7,000 or more a day linked to 50-70% lower mortality.
    // - Saint-Maurice PF et al. Association of daily step count and step intensity with mortality.
    //   JAMA 2020;323(12):1151-1160. 8,000 vs 4,000 a day linked to 51% lower all-cause mortality.
    // - Tudor-Locke C, Bassett DR. How many steps/day are enough? Sports Med 2004;34(1):1-8.
    //   10,000 traces back to a 1960s Japanese pedometer ("manpo-kei", 10,000 steps meter).
    // - ACSM's Guidelines for Exercise Testing and Prescription, 11th ed. (2021): progress volume
    //   gradually to limit injury risk.
    static func note(for value: Double) -> String {
        switch value {
        case ..<5_000:
            "A gentle start. Adding steps to a low daily count brings the biggest health gains."
        case ..<7_000:
            "Solid ground. In large studies, risk keeps falling as daily steps climb toward 7,000."
        case ..<9_000:
            "7,000 to 8,000 steps a day is linked to a lower risk of early death."
        case 10_000:
            "10,000 is a popular round goal. It traces back to a 1960s pedometer in Japan."
        case ..<15_000:
            "Benefits level off around 8,000 to 10,000 a day for adults under 60, and earlier after 60."
        default:
            "A big goal. Build up over a few weeks so your legs and feet can adapt."
        }
    }
}
