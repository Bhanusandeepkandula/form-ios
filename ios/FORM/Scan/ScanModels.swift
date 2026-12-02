import Foundation
import FormCore

/// One food the vision model thinks it sees. Every number is an estimate with a range.
/// Matches `ScanCandidate` in backend/app/schemas/api.py (`grams {low, high}`,
/// `estimated_nutrition {energy_kcal, protein_g, source, verified}`) and also the flat
/// `grams_low`/`kcal_low` shape.
struct ScanCandidate: Decodable, Sendable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var gramsLow: Double
    var gramsHigh: Double
    /// nil when the server found no food-data match. Never shown as zero.
    var kcalLow: Double?
    var kcalHigh: Double?
    var proteinLow: Double?
    var proteinHigh: Double?
    /// 0...1.
    var confidence: Double?
    var assumptions: [String]
    var preparation: String?
    var mayContainHiddenFat: Bool
    var nutritionSource: String?
    var nutritionVerified: Bool?
    /// Set when there is both a database number and an AI one to pick between (per 100 g).
    var databaseKey: String?
    var databasePer100: FoodValueMemory.Value?
    var aiPer100: FoodValueMemory.Value?

    init(name: String, gramsLow: Double, gramsHigh: Double, kcalLow: Double?, kcalHigh: Double?,
         proteinLow: Double? = nil, proteinHigh: Double? = nil, confidence: Double?, assumptions: [String],
         preparation: String? = nil, mayContainHiddenFat: Bool = false, nutritionSource: String? = nil,
         nutritionVerified: Bool? = nil) {
        self.name = name
        self.gramsLow = min(gramsLow, gramsHigh); self.gramsHigh = max(gramsLow, gramsHigh)
        if let kcalLow, let kcalHigh {
            self.kcalLow = min(kcalLow, kcalHigh); self.kcalHigh = max(kcalLow, kcalHigh)
        }
        if let proteinLow, let proteinHigh {
            self.proteinLow = min(proteinLow, proteinHigh); self.proteinHigh = max(proteinLow, proteinHigh)
        }
        self.confidence = confidence; self.assumptions = assumptions; self.preparation = preparation
        self.mayContainHiddenFat = mayContainHiddenFat; self.nutritionSource = nutritionSource
        self.nutritionVerified = nutritionVerified
    }

    init(from decoder: any Decoder) throws {
        let v = try JSONValue(from: decoder)
        func range(_ value: JSONValue?) -> (Double, Double)? {
            guard let low = value?["low"]?.doubleValue else { return nil }
            return (low, value?["high"]?.doubleValue ?? low)
        }
        let nutrition = v["estimated_nutrition"]
        let grams = range(v["grams"])
            ?? v["grams_low"]?.doubleValue.map { ($0, v["grams_high"]?.doubleValue ?? $0) }
        guard let grams else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Candidate without grams"))
        }
        let kcal = range(nutrition?["energy_kcal"])
            ?? v["kcal_low"]?.doubleValue.map { ($0, v["kcal_high"]?.doubleValue ?? $0) }
        let protein = range(nutrition?["protein_g"])
            ?? v["protein_g"]?.doubleValue.map { ($0, $0) }
        var confidence = v["confidence"]?.doubleValue
        if confidence == nil, let word = v["confidence"]?.stringValue?.lowercased() {
            confidence = ["low": 0.3, "medium": 0.6, "moderate": 0.6, "high": 0.85][word]
        }
        if let c = confidence, c > 1 { confidence = c / 100 }
        self.init(name: v["name"]?.stringValue ?? "Food", gramsLow: grams.0, gramsHigh: grams.1,
                  kcalLow: kcal?.0, kcalHigh: kcal?.1, proteinLow: protein?.0, proteinHigh: protein?.1,
                  confidence: confidence.map { min(1, max(0, $0)) },
                  assumptions: v["assumptions"]?.arrayValue?.compactMap(\.stringValue) ?? [],
                  preparation: v["preparation"]?.stringValue,
                  mayContainHiddenFat: v["may_contain_hidden_fat"]?.boolValue ?? false,
                  nutritionSource: nutrition?["source"]?.stringValue,
                  nutritionVerified: nutrition?["verified"]?.boolValue)
        // A catalog food with the model's own number beside it.
        if let key = v["food_key"]?.stringValue, let ai = v["ai_per_100g"]?["kcal"]?.doubleValue,
           let kcalHigh, gramsHigh > 0 {
            databaseKey = FoodValueMemory.key(.food(key))
            databasePer100 = FoodValueMemory.Value(kcal: kcalHigh / gramsHigh * 100,
                                                   protein: proteinHigh.map { $0 / gramsHigh * 100 })
            aiPer100 = FoodValueMemory.Value(kcal: ai, protein: v["ai_per_100g"]?["protein"]?.doubleValue)
        }
    }

    var gramsMid: Double { (gramsLow + gramsHigh) / 2 }
    var proteinMid: Double? { proteinLow.flatMap { low in proteinHigh.map { (low + $0) / 2 } } }

    var confidenceTitle: String {
        guard let confidence else { return "Confidence unknown" }
        switch confidence {
        case ..<0.45: return "Low confidence"
        case ..<0.75: return "Medium confidence"
        default: return "High confidence"
        }
    }
}

/// A clarifying question from the server. Accepts a plain string or `{id, text, options}`.
struct ScanQuestion: Decodable, Sendable, Equatable, Identifiable {
    var id: String
    var text: String
    var options: [String]

    enum CodingKeys: String, CodingKey { case id, text, question, options }

    init(id: String, text: String, options: [String] = []) {
        self.id = id; self.text = text; self.options = options
    }

    init(from decoder: any Decoder) throws {
        if let s = try? decoder.singleValueContainer().decode(String.self) {
            self.init(id: s, text: s)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let text = (try? c.decode(String.self, forKey: .text)) ?? (try? c.decode(String.self, forKey: .question)) ?? ""
        self.init(id: (try? c.decode(String.self, forKey: .id)) ?? text, text: text,
                  options: (try? c.decode([String].self, forKey: .options)) ?? [])
    }

    /// FORM always asks about oil and sauces itself, with numbers attached, so server
    /// questions on the same topic are folded into those.
    var isAboutOilOrSauce: Bool {
        let t = text.lowercased()
        return ["oil", "ghee", "butter", "sauce", "gravy", "chutney", "dressing"].contains { t.contains($0) }
    }
}

/// `POST /v1/meals/scan` response (`MealScanOut`). Scans are never saved by the server; the
/// app logs the meal only after the user reviews it.
struct ScanResult: Decodable, Sendable, Equatable {
    var candidates: [ScanCandidate]
    var questions: [ScanQuestion]
    var notes: String?
    var overallConfidence: Double?

    enum CodingKeys: String, CodingKey {
        case candidates, questions, clarifyingQuestions = "clarifying_questions", notes, overallConfidence = "overall_confidence"
    }

    init(candidates: [ScanCandidate], questions: [ScanQuestion], notes: String? = nil, overallConfidence: Double? = nil) {
        self.candidates = candidates; self.questions = questions; self.notes = notes; self.overallConfidence = overallConfidence
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Decode one by one so a single malformed candidate doesn't drop the whole scan.
        let raw = (try? c.decode([JSONValue].self, forKey: .candidates)) ?? []
        candidates = raw.compactMap { value in
            (try? JSONCoding.encoder().encode(value)).flatMap { try? JSONCoding.decoder().decode(ScanCandidate.self, from: $0) }
        }
        questions = (try? c.decode([ScanQuestion].self, forKey: .clarifyingQuestions))
            ?? (try? c.decode([ScanQuestion].self, forKey: .questions)) ?? []
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        overallConfidence = try? c.decodeIfPresent(Double.self, forKey: .overallConfidence)
    }
}

/// Cooking fat the photo can't show. Energy from fat at 9 kcal/g; a teaspoon of oil or ghee is
/// about 4.5 g and a tablespoon about 13.6 g (USDA FoodData Central oil entries, not fetched
/// live, so `verified` is false).
enum OilAmount: String, CaseIterable, Identifiable, Sendable {
    case noExtra, little, tablespoon, more, unsure
    var id: String { rawValue }

    var title: String {
        switch self {
        case .noExtra: "None that isn't listed"
        case .little: "A little, about a teaspoon"
        case .tablespoon: "About a tablespoon"
        case .more: "More than a tablespoon"
        case .unsure: "Not sure"
        }
    }

    var kcal: ValueRange? {
        switch self {
        case .noExtra: ValueRange(0, 0)
        case .little: ValueRange(35, 45)
        case .tablespoon: ValueRange(110, 130)
        case .more: ValueRange(220, 300)
        case .unsure: nil
        }
    }

    static let source = "Fat 9 kcal/g; 1 tsp oil ≈ 4.5 g, 1 tbsp ≈ 13.6 g (USDA FoodData Central, not verified live)"
    static let verified = false
}

enum SauceAmount: String, CaseIterable, Identifiable, Sendable {
    case noSauce, included, notIncluded
    var id: String { rawValue }

    var title: String {
        switch self {
        case .noSauce: "No sauce on the side"
        case .included: "Yes, it's in the list"
        case .notIncluded: "Yes, not in the list"
        }
    }
}

/// The edited, estimate-labelled entry the review hands to the app. Never saved automatically.
struct ScannedMeal: Sendable, Equatable {
    struct Item: Sendable, Equatable {
        var name: String
        var grams: Double
        /// nil when the food had no energy estimate.
        var kcal: ValueRange?
        var proteinG: Double?
    }

    var name: String
    var items: [Item]
    var kcal: ValueRange
    var proteinG: Double?
    var notes: [String]
    let provenance = Provenance.estimated
    let source = "photo_scan"

    /// The single number to store where a range can't be stored yet (midpoint of the range).
    var kcalMidpoint: Double { (kcal.midpoint).rounded() }
}
