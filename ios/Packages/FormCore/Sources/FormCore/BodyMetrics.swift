import Foundation

public enum EquationSex: String, Codable, Sendable, CaseIterable {
    case male, female
    /// User skipped or prefers not to say: FORM shows the range spanned by both equations.
    case unspecified
}

public enum BMIPopulation: String, Codable, Sendable {
    /// WHO international cut-offs.
    case general
    /// WHO Expert Consultation (Lancet 2004) public-health action points for Asian populations:
    /// 23, 27.5, 32.5, 37.5. Also used by NICE NG246 for South Asian adults.
    case asian
}

public enum BMIBand: String, Codable, Sendable {
    case underweight, healthy, overweight, obesity1, obesity2, obesity3

    public var title: String {
        switch self {
        case .underweight: "Below healthy range"
        case .healthy: "Healthy range"
        case .overweight: "Increased risk"
        case .obesity1: "High risk"
        case .obesity2: "Very high risk"
        case .obesity3: "Very high risk"
        }
    }
}

public enum WaistToHeightBand: String, Codable, Sendable {
    /// NICE NG246: 0.4–0.49 healthy, 0.5–0.59 increased, ≥ 0.6 high.
    case low, healthy, increased, high
}

public enum BodyMetrics {
    /// BMI = kg / m². Screening metric only.
    public static func bmi(weightKg: Double, heightCm: Double) -> Double? {
        guard weightKg > 0, heightCm > 0 else { return nil }
        let m = heightCm / 100
        return weightKg / (m * m)
    }

    public static func bmiBand(_ bmi: Double, population: BMIPopulation) -> BMIBand {
        let cuts: [Double] = population == .asian ? [18.5, 23, 27.5, 32.5, 37.5] : [18.5, 25, 30, 35, 40]
        switch bmi {
        case ..<cuts[0]: return .underweight
        case ..<cuts[1]: return .healthy
        case ..<cuts[2]: return .overweight
        case ..<cuts[3]: return .obesity1
        case ..<cuts[4]: return .obesity2
        default: return .obesity3
        }
    }

    /// Weight at a given BMI for this height — used as the protein reference weight.
    public static func weight(atBMI bmi: Double, heightCm: Double) -> Double {
        let m = heightCm / 100
        return bmi * m * m
    }

    public static func waistToHeight(waistCm: Double, heightCm: Double) -> Double? {
        guard waistCm > 0, heightCm > 0 else { return nil }
        return waistCm / heightCm
    }

    public static func waistToHeightBand(_ ratio: Double) -> WaistToHeightBand {
        switch ratio {
        case ..<0.4: .low
        case ..<0.5: .healthy
        case ..<0.6: .increased
        default: .high
        }
    }

    /// Mifflin–St Jeor (Am J Clin Nutr 1990) resting energy: 10·kg + 6.25·cm − 5·age + s,
    /// s = +5 male, −161 female. `unspecified` returns both bounds.
    public static func mifflinStJeor(weightKg: Double, heightCm: Double, ageYears: Int, sex: EquationSex) -> ValueRange {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(ageYears)
        switch sex {
        case .male: return ValueRange(base + 5, base + 5)
        case .female: return ValueRange(base - 161, base - 161)
        case .unspecified: return ValueRange(base - 161, base + 5)
        }
    }
}

public enum ActivityLevel: String, Codable, Sendable, CaseIterable {
    case sedentary, light, moderate, active, veryActive

    /// Conventional activity multipliers applied to BMR.
    public var factor: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        case .veryActive: 1.9
        }
    }

    public var title: String {
        switch self {
        case .sedentary: "Mostly sitting"
        case .light: "On my feet sometimes"
        case .moderate: "Active most days"
        case .active: "Hard training or physical job"
        case .veryActive: "Athlete level"
        }
    }
}
