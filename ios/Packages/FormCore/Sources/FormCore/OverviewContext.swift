import Foundation

/// What the Overview page and the weekly plan know about the person. Built on the phone from
/// Apple Health and FORM's logs; pure data, no I/O. Every daily series leaves out days without
/// data (a missing day is never zero), oldest first.
public struct OverviewContext: Sendable, Codable, Equatable {
    /// Profile facts and FORM's safety flags. Everything optional means "not given".
    public struct Person: Sendable, Codable, Equatable {
        public var ageYears: Int?
        public var sex: EquationSex
        public var heightCm: Double?
        public var weightKg: Double?
        public var clearance: ClearanceStatus
        public var isPregnantOrBreastfeeding: Bool
        public var hasEatingDisorderHistory: Bool
        public var kidneyImpaired: Bool
        /// FORM's energy range from `EnergyPlanner` (nil when withheld for safety).
        public var calories: ValueRange?
        /// FORM's protein range (nil when withheld).
        public var proteinG: ValueRange?
        /// First weight milestone, kg.
        public var milestoneKg: Double?
        /// The Water page's daily goal, so the plan and the Water page agree.
        public var waterGoalMl: Double?
        /// "vegetarian", "vegan"... for diet tips.
        public var diet: String?

        public init(ageYears: Int? = nil, sex: EquationSex = .unspecified, heightCm: Double? = nil, weightKg: Double? = nil,
                    clearance: ClearanceStatus = .notYet, isPregnantOrBreastfeeding: Bool = false,
                    hasEatingDisorderHistory: Bool = false, kidneyImpaired: Bool = false,
                    calories: ValueRange? = nil, proteinG: ValueRange? = nil, milestoneKg: Double? = nil,
                    waterGoalMl: Double? = nil, diet: String? = nil) {
            self.ageYears = ageYears; self.sex = sex; self.heightCm = heightCm; self.weightKg = weightKg
            self.clearance = clearance; self.isPregnantOrBreastfeeding = isPregnantOrBreastfeeding
            self.hasEatingDisorderHistory = hasEatingDisorderHistory; self.kidneyImpaired = kidneyImpaired
            self.calories = calories; self.proteinG = proteinG; self.milestoneKg = milestoneKg; self.waterGoalMl = waterGoalMl
            self.diet = diet
        }
    }

    public var now: Date
    public var person: Person
    /// The daily step goal the Steps page uses (streaks and capsules).
    public var stepGoal: Double
    public var steps: [DatedValue]
    /// Apple exercise minutes (moderate or harder), daily.
    public var activeMinutes: [DatedValue]
    public var distanceMeters: [DatedValue]
    public var activeKcal: [DatedValue]
    /// Hours asleep, dated by the day the night ended.
    public var sleepHours: [DatedValue]
    public var waterMl: [DatedValue]
    /// Protein eaten (planned meals never count).
    public var proteinG: [DatedValue]
    public var weightsKg: [DatedValue]
    /// Hourly step buckets (date = start of the hour) for recent days including today.
    public var hourlySteps: [DatedValue]
    /// Sample data, never sent to an AI and labelled in the UI.
    public var isSampleData: Bool

    public init(now: Date, person: Person = Person(), stepGoal: Double = DailyInsights.defaultStepGoal,
                steps: [DatedValue] = [], activeMinutes: [DatedValue] = [], distanceMeters: [DatedValue] = [],
                activeKcal: [DatedValue] = [], sleepHours: [DatedValue] = [], waterMl: [DatedValue] = [],
                proteinG: [DatedValue] = [], weightsKg: [DatedValue] = [], hourlySteps: [DatedValue] = [],
                isSampleData: Bool = false) {
        self.now = now; self.person = person; self.stepGoal = stepGoal
        self.steps = steps; self.activeMinutes = activeMinutes; self.distanceMeters = distanceMeters
        self.activeKcal = activeKcal; self.sleepHours = sleepHours; self.waterMl = waterMl
        self.proteinG = proteinG; self.weightsKg = weightsKg; self.hourlySteps = hourlySteps
        self.isSampleData = isSampleData
    }
}

/// Small date and series helpers shared by the Overview engine.
public enum OverviewDates {
    /// Monday 00:00 of the week containing `date` (ISO weeks, whatever the locale's first weekday).
    public static func weekStart(_ date: Date, calendar: Calendar) -> Date {
        var c = calendar
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The seven days of the week starting at `start`.
    public static func days(from start: Date, count: Int = 7, calendar: Calendar) -> [Date] {
        (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// One value per day (summed), keyed by start of day.
    public static func byDay(_ series: [DatedValue], calendar: Calendar) -> [Date: Double] {
        var out: [Date: Double] = [:]
        for v in series where v.value.isFinite { out[calendar.startOfDay(for: v.date), default: 0] += v.value }
        return out
    }

    /// Values on days in `[from, to)`, days without data left out.
    public static func values(_ series: [DatedValue], from: Date, to: Date, calendar: Calendar) -> [Double] {
        byDay(series, calendar: calendar).filter { $0.key >= from && $0.key < to }.sorted { $0.key < $1.key }.map(\.value)
    }

    public static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
