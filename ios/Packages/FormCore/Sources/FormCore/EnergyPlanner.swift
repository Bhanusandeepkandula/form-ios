import Foundation

public enum KidneyStatus: String, Codable, Sendable, CaseIterable {
    case unknown          // never tested / not sure — protein shown as provisional, ask to confirm
    case normal           // confirmed normal by a clinician or lab
    case impaired         // known kidney disease — protein target withheld, clinician sets it
}

public enum ClearanceStatus: String, Codable, Sendable, CaseIterable {
    case cleared          // clinician OK'd exercise
    case notYet           // hasn't been evaluated — walking + mobility only
    case restricted       // clinician gave limits — follow them, no strength progression by FORM
}

/// Everything the engine needs. Optional = user skipped (unknown is not zero).
public struct PlanInput: Codable, Sendable, Equatable {
    public var ageYears: Int?
    public var heightCm: Double?
    public var weightKg: Double?
    public var sex: EquationSex
    public var activity: ActivityLevel?
    public var population: BMIPopulation
    public var waistCm: Double?
    public var kidney: KidneyStatus
    public var clearance: ClearanceStatus
    public var isPregnantOrBreastfeeding: Bool
    public var hasEatingDisorderHistory: Bool
    /// Clinician-approved overrides always win over equations.
    public var clinicianCalorieRange: ValueRange?
    public var clinicianProteinRange: ValueRange?

    public init(ageYears: Int?, heightCm: Double?, weightKg: Double?, sex: EquationSex,
                activity: ActivityLevel?, population: BMIPopulation = .general, waistCm: Double? = nil,
                kidney: KidneyStatus = .unknown, clearance: ClearanceStatus = .notYet,
                isPregnantOrBreastfeeding: Bool = false, hasEatingDisorderHistory: Bool = false,
                clinicianCalorieRange: ValueRange? = nil, clinicianProteinRange: ValueRange? = nil) {
        self.ageYears = ageYears; self.heightCm = heightCm; self.weightKg = weightKg; self.sex = sex
        self.activity = activity; self.population = population; self.waistCm = waistCm
        self.kidney = kidney; self.clearance = clearance
        self.isPregnantOrBreastfeeding = isPregnantOrBreastfeeding
        self.hasEatingDisorderHistory = hasEatingDisorderHistory
        self.clinicianCalorieRange = clinicianCalorieRange; self.clinicianProteinRange = clinicianProteinRange
    }
}

/// Why a part of the plan cannot be produced. Shown verbatim (lowercase voice) in the UI.
public enum PlanBlocker: String, Codable, Sendable, Equatable {
    case missingAge, missingHeight, missingWeight, missingActivity
    case underAdultAge
    case pregnancyNeedsClinician
    case eatingDisorderNeedsClinician
    case underweightNoDeficit
    case kidneyNeedsClinician

    public var message: String {
        switch self {
        case .missingAge: "add your age to estimate energy needs."
        case .missingHeight: "add your height to estimate energy needs."
        case .missingWeight: "add your weight to estimate energy needs."
        case .missingActivity: "tell us how active you are to estimate daily energy."
        case .underAdultAge: "these equations are for adults. a clinician should set targets under 18."
        case .pregnancyNeedsClinician: "during pregnancy or breastfeeding, calorie targets should come from your clinician."
        case .eatingDisorderNeedsClinician: "with a history of disordered eating, FORM won't set a calorie deficit. a clinician can set safe targets."
        case .underweightNoDeficit: "your BMI is below the healthy range, so FORM won't suggest eating less."
        case .kidneyNeedsClinician: "with kidney disease, protein should be set by your clinician."
        }
    }
}

public enum PlanNote: String, Codable, Sendable, Equatable {
    case confirmKidneyForProtein
    case sexUnspecifiedRange
    case exerciseLimitedUntilCleared
    case clinicianOverrideApplied
    case estimatesNotMeasurements

    public var message: String {
        switch self {
        case .confirmKidneyForProtein: "protein is provisional until kidney function is confirmed normal."
        case .sexUnspecifiedRange: "energy shown as a wider range because the equation choice was skipped."
        case .exerciseLimitedUntilCleared: "walking and gentle mobility only until a clinician clears you for strength training."
        case .clinicianOverrideApplied: "your clinician's targets are being used."
        case .estimatesNotMeasurements: "these are estimates from equations, not measurements. they'll be calibrated with 2–4 weeks of your real data."
        }
    }
}

public struct EnergyPlan: Codable, Sendable, Equatable {
    public var bmi: Double?
    public var bmiBand: BMIBand?
    public var waistToHeight: Double?
    public var bmr: ValueRange?
    public var tdee: ValueRange?
    public var calories: ValueRange?
    public var protein: ValueRange?
    public var fat: ValueRange?
    public var carbs: ValueRange?
    public var expectedWeeklyLossKg: ValueRange?
    public var milestones: [Milestone]
    public var blockers: [PlanBlocker]
    public var notes: [PlanNote]
}

public struct Milestone: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(percent)" }
    public var percent: Double
    public var targetKg: Double
}

public enum EnergyPlanner {
    /// kcal per kg of body-weight change — conventional approximation, used only for ranges.
    public static let kcalPerKg = 7700.0
    public static let maxWeeklyLossFraction = 0.01   // never plan faster than 1 % body weight / week
    public static func calorieFloor(for sex: EquationSex) -> Double { sex == .female ? 1200 : 1500 }

    public static func make(_ input: PlanInput) -> EnergyPlan {
        var blockers: [PlanBlocker] = []
        var notes: [PlanNote] = [.estimatesNotMeasurements]

        let bmi = input.weightKg.flatMap { w in input.heightCm.flatMap { BodyMetrics.bmi(weightKg: w, heightCm: $0) } }
        let band = bmi.map { BodyMetrics.bmiBand($0, population: input.population) }
        let wht = input.waistCm.flatMap { w in input.heightCm.flatMap { BodyMetrics.waistToHeight(waistCm: w, heightCm: $0) } }

        if input.ageYears == nil { blockers.append(.missingAge) }
        if input.heightCm == nil { blockers.append(.missingHeight) }
        if input.weightKg == nil { blockers.append(.missingWeight) }
        if input.activity == nil { blockers.append(.missingActivity) }
        if let age = input.ageYears, age < 18 { blockers.append(.underAdultAge) }
        if input.sex == .unspecified { notes.append(.sexUnspecifiedRange) }
        if input.clearance != .cleared { notes.append(.exerciseLimitedUntilCleared) }

        var milestones: [Milestone] = []
        if let w = input.weightKg, let band, band != .underweight, band != .healthy {
            milestones = [0.05, 0.075, 0.10].map { Milestone(percent: $0 * 100, targetKg: (w * (1 - $0) * 10).rounded() / 10) }
        }

        guard let age = input.ageYears, let h = input.heightCm, let w = input.weightKg, let activity = input.activity, age >= 18 else {
            return EnergyPlan(bmi: bmi, bmiBand: band, waistToHeight: wht, bmr: nil, tdee: nil, calories: nil, protein: nil,
                              fat: nil, carbs: nil, expectedWeeklyLossKg: nil, milestones: milestones, blockers: blockers, notes: notes)
        }

        let bmr = BodyMetrics.mifflinStJeor(weightKg: w, heightCm: h, ageYears: age, sex: input.sex)
        let tdee = ValueRange(bmr.lower * activity.factor, bmr.upper * activity.factor)

        // Calories
        var calories: ValueRange?
        var loss: ValueRange?
        if let override = input.clinicianCalorieRange {
            calories = override
            notes.append(.clinicianOverrideApplied)
        } else if input.isPregnantOrBreastfeeding {
            blockers.append(.pregnancyNeedsClinician)
        } else if input.hasEatingDisorderHistory {
            blockers.append(.eatingDisorderNeedsClinician)
        } else if band == .underweight {
            blockers.append(.underweightNoDeficit)
        } else {
            let (deficitLow, deficitHigh) = deficits(tdee: tdee.midpoint, band: band ?? .overweight)
            let maxDeficitByRate = w * maxWeeklyLossFraction * kcalPerKg / 7
            let dLow = min(deficitLow, maxDeficitByRate)
            let dHigh = min(deficitHigh, maxDeficitByRate)
            let floor = calorieFloor(for: input.sex)
            let upper = max(floor, Units.round(tdee.upper - dLow, toNearest: 50))
            let lower = max(floor, Units.round(tdee.lower - dHigh, toNearest: 50))
            calories = ValueRange(lower, upper)
            loss = ValueRange((tdee.midpoint - upper) * 7 / kcalPerKg, (tdee.midpoint - lower) * 7 / kcalPerKg)
        }

        // Protein — g/kg of reference weight (weight at BMI 25 when BMI > 25), rounded to 10 g.
        var protein: ValueRange?
        if let override = input.clinicianProteinRange {
            protein = override
            if !notes.contains(.clinicianOverrideApplied) { notes.append(.clinicianOverrideApplied) }
        } else if input.kidney == .impaired {
            blockers.append(.kidneyNeedsClinician)
        } else {
            let ref = (bmi ?? 0) > 25 ? BodyMetrics.weight(atBMI: 25, heightCm: h) : w
            protein = ValueRange(Units.round(ref * 1.45, toNearest: 10), Units.round(ref * 1.65, toNearest: 10))
            if input.kidney == .unknown { notes.append(.confirmKidneyForProtein) }
        }

        // Fat 25–30 % of energy; carbs fill the remainder (4/4/9 kcal per gram).
        var fat: ValueRange?
        var carbs: ValueRange?
        if let c = calories {
            let f = ValueRange(Units.round(c.lower * 0.25 / 9, toNearest: 5), Units.round(c.upper * 0.30 / 9, toNearest: 5))
            fat = f
            if let p = protein {
                let cLow = (c.lower - p.upper * 4 - f.upper * 9) / 4
                let cHigh = (c.upper - p.lower * 4 - f.lower * 9) / 4
                carbs = ValueRange(Units.round(max(0, cLow), toNearest: 5), Units.round(max(0, cHigh), toNearest: 5))
            }
        }

        return EnergyPlan(bmi: bmi, bmiBand: band, waistToHeight: wht, bmr: bmr, tdee: tdee, calories: calories,
                          protein: protein, fat: fat, carbs: carbs, expectedWeeklyLossKg: loss,
                          milestones: milestones, blockers: blockers, notes: notes)
    }

    /// Daily deficit bounds. Larger bodies tolerate a larger absolute deficit; healthy-range BMI gets a gentle one.
    static func deficits(tdee: Double, band: BMIBand) -> (low: Double, high: Double) {
        switch band {
        case .underweight: return (0, 0)
        case .healthy: return (min(300, 0.15 * tdee), min(500, 0.20 * tdee))
        default: return (min(600, 0.20 * tdee), min(800, 0.27 * tdee))
        }
    }

    /// Energy from macros using approximate Atwater factors.
    public static func kcal(proteinG: Double, carbsG: Double, fatG: Double, alcoholG: Double = 0) -> Double {
        proteinG * 4 + carbsG * 4 + fatG * 9 + alcoholG * 7
    }
}
