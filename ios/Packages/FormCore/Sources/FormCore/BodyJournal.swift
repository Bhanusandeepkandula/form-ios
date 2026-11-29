import Foundation

// Optional health journal (brief §13). Values, units and reference ranges come from the user's
// own report or monitor. FORM records and charts them; it never interprets, diagnoses or scores risk.

public enum BodyLabKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case hba1c, fastingGlucose, bloodPressure, totalCholesterol, ldl, hdl, triglycerides
    case tsh, alt, ast, creatinine, egfr, other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hba1c: "HbA1c"
        case .fastingGlucose: "Fasting glucose"
        case .bloodPressure: "Blood pressure"
        case .totalCholesterol: "Total cholesterol"
        case .ldl: "LDL cholesterol"
        case .hdl: "HDL cholesterol"
        case .triglycerides: "Triglycerides"
        case .tsh: "TSH"
        case .alt: "ALT"
        case .ast: "AST"
        case .creatinine: "Creatinine"
        case .egfr: "eGFR"
        case .other: "Other"
        }
    }

    /// Units offered for entry. The first is the one charts use.
    public var units: [String] {
        switch self {
        case .hba1c: ["%", "mmol/mol"]
        case .fastingGlucose: ["mg/dL", "mmol/L"]
        case .bloodPressure: ["mmHg"]
        case .totalCholesterol, .ldl, .hdl, .triglycerides: ["mg/dL", "mmol/L"]
        case .tsh: ["mIU/L", "µIU/mL"]
        case .alt, .ast: ["U/L"]
        case .creatinine: ["mg/dL", "µmol/L"]
        case .egfr: ["mL/min/1.73m²"]
        case .other: []
        }
    }

    public var chartUnit: String? { units.first }

    /// Blood pressure has two numbers (systolic over diastolic).
    public var hasSecondValue: Bool { self == .bloodPressure }

    /// Fractional digits worth showing in `chartUnit`.
    public var decimals: Int {
        switch self {
        case .hba1c, .tsh, .creatinine: 1
        default: 0
        }
    }
}

public enum BodyLabUnits {
    /// Converts between the units a lab offers. nil when the pair is unknown (values are then
    /// charted only alongside entries in the same unit).
    public static func convert(_ value: Double, kind: BodyLabKind, from: String, to: String) -> Double? {
        if from == to { return value }
        switch (kind, from, to) {
        // IFCC–NGSP master equation: mmol/mol = (% − 2.15) × 10.929
        case (.hba1c, "%", "mmol/mol"): return (value - 2.15) * 10.929
        case (.hba1c, "mmol/mol", "%"): return value / 10.929 + 2.15
        case (.fastingGlucose, "mmol/L", "mg/dL"): return value * 18.016
        case (.fastingGlucose, "mg/dL", "mmol/L"): return value / 18.016
        case (.totalCholesterol, "mmol/L", "mg/dL"), (.ldl, "mmol/L", "mg/dL"), (.hdl, "mmol/L", "mg/dL"): return value * 38.67
        case (.totalCholesterol, "mg/dL", "mmol/L"), (.ldl, "mg/dL", "mmol/L"), (.hdl, "mg/dL", "mmol/L"): return value / 38.67
        case (.triglycerides, "mmol/L", "mg/dL"): return value * 88.57
        case (.triglycerides, "mg/dL", "mmol/L"): return value / 88.57
        case (.tsh, "mIU/L", "µIU/mL"), (.tsh, "µIU/mL", "mIU/L"): return value
        case (.creatinine, "µmol/L", "mg/dL"): return value / 88.42
        case (.creatinine, "mg/dL", "µmol/L"): return value * 88.42
        default: return nil
        }
    }
}

/// Where a value sits against the reference range the user copied from their own report.
public enum BodyReferencePosition: String, Codable, Sendable {
    case noRange, below, within, above

    public static func of(_ value: Double, low: Double?, high: Double?) -> BodyReferencePosition {
        if low == nil, high == nil { return .noRange }
        if let low, value < low { return .below }
        if let high, value > high { return .above }
        return .within
    }

    /// Plain description, never a diagnosis.
    public var text: String? {
        switch self {
        case .noRange: nil
        case .below: "Below the range on your report"
        case .within: "Within the range on your report"
        case .above: "Above the range on your report"
        }
    }
}

public enum BodySymptomKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case hunger, fatigue, cravings, dizziness, headache, poorSleep, soreness, lowMood, bloating, constipation
    case skin, foot, nail
    case chestPain, fainting, breathlessness

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hunger: "Hunger"
        case .fatigue: "Fatigue"
        case .cravings: "Cravings"
        case .dizziness: "Dizziness"
        case .headache: "Headache"
        case .poorSleep: "Poor sleep"
        case .soreness: "Muscle soreness"
        case .lowMood: "Low mood"
        case .bloating: "Bloating"
        case .constipation: "Constipation"
        case .skin: "Skin observation"
        case .foot: "Foot observation"
        case .nail: "Nail observation"
        case .chestPain: "Chest pain"
        case .fainting: "Fainting"
        case .breathlessness: "Severe breathlessness"
        }
    }

    /// Observations are notes, rated without a severity.
    public var isObservation: Bool { self == .skin || self == .foot || self == .nail }

    /// Symptoms that always show the urgent-care line.
    public var isUrgent: Bool { self == .chestPain || self == .fainting || self == .breathlessness }
}

public enum BodyJournalCopy {
    /// The app-wide urgent-care line.
    public static let urgentCare = "Stop and get urgent care if you have chest pain, fainting or severe breathlessness."
    public static let notADiagnosis = "FORM keeps this record for you and your clinician. It doesn't diagnose."
}
