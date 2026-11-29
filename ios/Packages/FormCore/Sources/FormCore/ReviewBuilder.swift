import Foundation

// Weekly review (brief §13): achievements, adherence, trend with confidence, what is uncertain,
// and proposed changes. Proposals are suggestions only, nothing changes without confirmation,
// and no suggestion ever cuts food, adds compensatory exercise or doubles a missed session.

public struct ReviewDay: Codable, Sendable, Equatable {
    public var date: Date
    /// nil when nothing was logged that day (unknown, not zero).
    public var eatenKcal: Double?
    public var proteinG: Double?
    public var hasEstimates: Bool

    public init(date: Date, eatenKcal: Double?, proteinG: Double?, hasEstimates: Bool = false) {
        self.date = date; self.eatenKcal = eatenKcal; self.proteinG = proteinG; self.hasEstimates = hasEstimates
    }
}

public struct ReviewInput: Sendable {
    public var weekStart: Date
    public var days: [ReviewDay]
    public var calorieTarget: ValueRange?
    public var proteinTarget: ValueRange?
    /// Full weigh-in history; the trend needs more than one week.
    public var weights: [DatedValue]
    public var expectedWeeklyLossKg: ValueRange?
    /// nil when FORM has no workout plan for the week.
    public var workoutsPlanned: Int?
    public var workoutsCompleted: Int?
    public var waistChange: BodyChange?
    public var now: Date
    public var calendar: Calendar

    public init(weekStart: Date, days: [ReviewDay], calorieTarget: ValueRange?, proteinTarget: ValueRange?,
                weights: [DatedValue], expectedWeeklyLossKg: ValueRange? = nil, workoutsPlanned: Int? = nil,
                workoutsCompleted: Int? = nil, waistChange: BodyChange? = nil, now: Date, calendar: Calendar) {
        self.weekStart = weekStart; self.days = days; self.calorieTarget = calorieTarget; self.proteinTarget = proteinTarget
        self.weights = weights; self.expectedWeeklyLossKg = expectedWeeklyLossKg; self.workoutsPlanned = workoutsPlanned
        self.workoutsCompleted = workoutsCompleted; self.waistChange = waistChange; self.now = now; self.calendar = calendar
    }
}

public struct ReviewItem: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case loggingStreak, energyInRange, proteinInRange, workouts, weighIns, trendDown, waistDown
    }
    public var id: Kind { kind }
    public var kind: Kind
    public var value: Double
    public var text: String
}

public struct ReviewAdherence: Codable, Sendable, Equatable {
    public var daysInWeek: Int
    public var daysLogged: Int
    /// Counted only over logged days.
    public var energyDaysInRange: Int
    public var energyDaysBelowRange: Int
    public var energyDaysAboveRange: Int
    public var proteinDaysInRange: Int
    public var workoutsPlanned: Int?
    public var workoutsCompleted: Int?

    public var loggingRate: Double { daysInWeek > 0 ? Double(daysLogged) / Double(daysInWeek) : 0 }
}

public struct ReviewTrend: Codable, Sendable, Equatable {
    public var weeklyChangeKg: Double?
    public var latestAverageKg: Double?
    public var confidence: WeightTrend.Confidence
    public var weighInsThisWeek: Int
    public var isRapidLoss: Bool
    public var isPlateau: Bool
}

public struct ReviewSuggestion: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// Losing faster than 1 % a week: eat a little more.
        case addFood
        /// Several days under the range: eating less doesn't help.
        case eatToRange
        case addProtein
        /// A plateau with steady habits: keep going, don't restrict further.
        case holdSteady
        /// Slower than expected: move the date, never the restriction.
        case reviseTimeline
        case simplerLogging
        /// Missed sessions move to a better day; they are never doubled up.
        case moveSession
    }
    public var id: Kind { kind }
    public var kind: Kind
    public var title: String
    public var reason: String
    /// Always true. The review proposes; the user decides.
    public var requiresConfirmation: Bool
}

public struct WeeklyReview: Codable, Sendable, Equatable {
    public var weekStart: Date
    public var weekEnd: Date
    public var achievements: [ReviewItem]
    public var adherence: ReviewAdherence
    public var trend: ReviewTrend
    public var uncertainties: [String]
    public var suggestions: [ReviewSuggestion]
}

public enum ReviewBuilder {
    public static func build(_ input: ReviewInput) -> WeeklyReview {
        let cal = input.calendar
        let start = cal.startOfDay(for: input.weekStart)
        let end = cal.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        let week = input.days.filter { $0.date >= start && $0.date < end }
        let logged = week.filter { $0.eatenKcal != nil }

        var inRange = 0, below = 0, above = 0, proteinOK = 0
        for day in logged {
            if let kcal = day.eatenKcal, let target = input.calorieTarget {
                if kcal < target.lower { below += 1 } else if kcal > target.upper { above += 1 } else { inRange += 1 }
            }
            if let p = day.proteinG, let target = input.proteinTarget, p >= target.lower { proteinOK += 1 }
        }
        let adherence = ReviewAdherence(daysInWeek: 7, daysLogged: logged.count, energyDaysInRange: inRange,
                                        energyDaysBelowRange: below, energyDaysAboveRange: above, proteinDaysInRange: proteinOK,
                                        workoutsPlanned: input.workoutsPlanned, workoutsCompleted: input.workoutsCompleted)

        let weightTrend = Trends.weightTrend(input.weights.filter { $0.date < end }, asOf: min(input.now, end), calendar: cal)
        let weighIns = Trends.dailyMeans(input.weights, calendar: cal).filter { $0.date >= start && $0.date < end }.count
        let trend = ReviewTrend(weeklyChangeKg: weightTrend.weeklyChangeKg, latestAverageKg: weightTrend.latestAverageKg,
                                confidence: weightTrend.confidence, weighInsThisWeek: weighIns,
                                isRapidLoss: weightTrend.isRapidLoss, isPlateau: weightTrend.isPlateau)

        return WeeklyReview(weekStart: start, weekEnd: end,
                            achievements: achievements(adherence: adherence, trend: trend, waist: input.waistChange, hasTargets: input.calorieTarget != nil),
                            adherence: adherence, trend: trend,
                            uncertainties: uncertainties(adherence: adherence, trend: trend, week: week, waist: input.waistChange),
                            suggestions: suggestions(adherence: adherence, trend: trend, expected: input.expectedWeeklyLossKg, input: input))
    }

    static func n(_ v: Double, _ digits: Int = 1) -> String {
        v.formatted(.number.precision(.fractionLength(digits)))
    }

    static func achievements(adherence a: ReviewAdherence, trend t: ReviewTrend, waist: BodyChange?, hasTargets: Bool) -> [ReviewItem] {
        var items: [ReviewItem] = []
        if a.daysLogged >= 4 {
            items.append(ReviewItem(kind: .loggingStreak, value: Double(a.daysLogged), text: "Logged food on \(a.daysLogged) of 7 days"))
        }
        if hasTargets, a.energyDaysInRange > 0 {
            items.append(ReviewItem(kind: .energyInRange, value: Double(a.energyDaysInRange),
                                    text: a.energyDaysInRange == 1 ? "1 day in your energy range" : "\(a.energyDaysInRange) days in your energy range"))
        }
        if a.proteinDaysInRange > 0 {
            items.append(ReviewItem(kind: .proteinInRange, value: Double(a.proteinDaysInRange),
                                    text: a.proteinDaysInRange == 1 ? "Protein reached on 1 day" : "Protein reached on \(a.proteinDaysInRange) days"))
        }
        if let done = a.workoutsCompleted, done > 0 {
            items.append(ReviewItem(kind: .workouts, value: Double(done), text: done == 1 ? "1 workout done" : "\(done) workouts done"))
        }
        if t.weighInsThisWeek >= 3 {
            items.append(ReviewItem(kind: .weighIns, value: Double(t.weighInsThisWeek), text: "\(t.weighInsThisWeek) weigh-ins this week"))
        }
        if let w = t.weeklyChangeKg, w <= -0.1, !t.isRapidLoss, t.confidence != .insufficient {
            items.append(ReviewItem(kind: .trendDown, value: w, text: "7-day average down \(n(-w)) kg a week"))
        }
        if let waist, !waist.isWithinNoise, waist.delta < 0, waist.site == .waist {
            items.append(ReviewItem(kind: .waistDown, value: waist.delta, text: "Waist down \(n(-waist.delta)) cm since you started"))
        }
        return items
    }

    static func uncertainties(adherence a: ReviewAdherence, trend t: ReviewTrend, week: [ReviewDay], waist: BodyChange?) -> [String] {
        var notes: [String] = []
        if t.confidence == .insufficient {
            notes.append("The trend needs about 2 weeks of weigh-ins.")
        } else if t.confidence == .low {
            notes.append("The trend is based on few weigh-ins, so treat it as a rough guide.")
        }
        if t.weighInsThisWeek < 3 {
            notes.append(t.weighInsThisWeek == 1 ? "Only 1 weigh-in this week." : "Only \(t.weighInsThisWeek) weigh-ins this week.")
        }
        let missing = a.daysInWeek - a.daysLogged
        if missing > 0 {
            notes.append(missing == 1 ? "1 day has no meal logs. Adherence covers the days you logged."
                                      : "\(missing) days have no meal logs. Adherence covers the days you logged.")
        }
        if week.contains(where: \.hasEstimates) {
            notes.append("Some meals were estimates, so energy totals are approximate.")
        }
        if let waist, waist.isWithinNoise {
            notes.append("Waist changes under 1 cm are within tape error.")
        }
        return notes
    }

    static func suggestions(adherence a: ReviewAdherence, trend t: ReviewTrend, expected: ValueRange?, input: ReviewInput) -> [ReviewSuggestion] {
        var out: [ReviewSuggestion] = []
        func add(_ kind: ReviewSuggestion.Kind, _ title: String, _ reason: String) {
            out.append(ReviewSuggestion(kind: kind, title: title, reason: reason, requiresConfirmation: true))
        }
        if t.isRapidLoss {
            add(.addFood, "Add a snack most days",
                "You're losing faster than 1% of your weight a week. A little more food protects muscle and energy.")
        }
        if a.energyDaysBelowRange >= 3 {
            add(.eatToRange, "Eat up to your range",
                "You ate below your range on \(a.energyDaysBelowRange) days. Eating less doesn't make progress safer or faster.")
        }
        if input.proteinTarget != nil, a.daysLogged >= 4, a.proteinDaysInRange * 2 < a.daysLogged {
            add(.addProtein, "Add protein to one meal", "Protein reached its range on \(a.proteinDaysInRange) of \(a.daysLogged) logged days.")
        }
        if t.isPlateau, !t.isRapidLoss {
            add(.holdSteady, "Keep the plan for two more weeks",
                "Weight often pauses for a few weeks. FORM won't cut food further to hit a date.")
        } else if let w = t.weeklyChangeKg, let expected, t.confidence == .moderate || t.confidence == .high,
                  -w < expected.lower * 0.5, !t.isRapidLoss {
            add(.reviseTimeline, "Give the milestone more time",
                "Progress is slower than the plan expected. Moving the date is safer than eating less.")
        }
        if a.daysLogged < 4 {
            add(.simplerLogging, "Log one meal a day", "A few quick logs make next week's review more accurate.")
        }
        if let planned = a.workoutsPlanned, let done = a.workoutsCompleted, done < planned {
            add(.moveSession, "Move a session to an easier day", "Missed sessions aren't doubled up. Pick a day that fits better.")
        }
        return out
    }
}
