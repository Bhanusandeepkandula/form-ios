import Foundation

// Adapted from Loopr (github.com/datPascal/Loopr, FoodKit/FoodLocalCapture.swift), MIT licence.
// See NOTICES.md at the repository root.

/// What a photographed nutrition label says, read on the phone from recognised text. Only one
/// per-100 column is taken; a label with two columns or a per-serving column stays for the person
/// to choose, and a value that can't be read for certain is left out, never guessed.
public struct NutritionLabelReading: Sendable, Hashable {
    public enum Basis: String, Sendable { case per100g, per100ml }
    public enum Nutrient: String, Sendable, CaseIterable { case energy, protein, carbs, fat, fibre, sugar, salt, caffeine }

    /// The raw recognised text, kept with the food so the values can be checked later.
    public var text: String
    /// Nil when the label's column is unclear.
    public var basis: Basis?
    /// kcal, grams (caffeine in mg), for 100 g or 100 ml.
    public var values: [Nutrient: Double]
    /// Plain sentences on what to check.
    public var issues: [String]
}

public enum NutritionLabelParser {
    public static func parse(_ text: String) -> NutritionLabelReading {
        let input = String(text.prefix(20_000))
        let lower = input.lowercased().replacingOccurrences(of: "\u{00a0}", with: " ")
        let grams = lower.range(of: #"(?:per|pour|par|pro|/)\s*100\s*g\b"#, options: .regularExpression) != nil
        let ml = lower.range(of: #"(?:per|pour|par|pro|/)\s*100\s*ml\b"#, options: .regularExpression) != nil
        let serving = lower.range(of: #"per\s+(?:serving|portion|serve)|par\s+portion|pro\s+portion"#, options: .regularExpression) != nil
        guard grams != ml, !serving else {
            return .init(text: input, basis: nil, values: [:],
                         issues: ["Choose one nutrition column and enter its amount. The label's column is unclear."])
        }
        // Name patterns, the unit the value is in, and a factor into FORM's unit.
        let definitions: [(NutritionLabelReading.Nutrient, String, String, Double)] = [
            (.energy, #"(?:energy|énergie|energie|calories)"#, "kcal", 1),
            (.protein, #"(?:protein|proteins|protéines|eiweiß|eiweiss)"#, "g", 1),
            (.carbs, #"(?:carbohydrate|carbohydrates|total carbohydrate|total carbohydrates|glucides|kohlenhydrate)"#, "g", 1),
            (.fat, #"(?:fat|total fat|matières grasses|fett)"#, "g", 1),
            (.fibre, #"(?:fiber|fibre|fibres|dietary fiber|dietary fibre|ballaststoffe)"#, "g", 1),
            (.sugar, #"(?:sugars|sugar|total sugars|dont sucres|davon zucker)"#, "g", 1),
            (.salt, #"(?:salt|sel|salz)"#, "g", 1),
            // Indian and US labels give sodium in mg: salt is sodium × 2.5.
            (.salt, #"(?:sodium)"#, "mg", 2.5 / 1000),
            (.caffeine, #"(?:caffeine|caféine|koffein)"#, "mg", 1),
        ]
        var values: [NutritionLabelReading.Nutrient: Double] = [:]
        var issues: [String] = []
        let lines = lower.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        for (nutrient, names, unit, factor) in definitions where values[nutrient] == nil {
            var readings: [Double] = []
            for line in lines {
                guard line.range(of: "^" + names + #"\b"#, options: .regularExpression) != nil else { continue }
                if nutrient == .sugar, line.contains("added") { continue } // "added sugars" is a part of sugars
                guard !line.contains("<"), !line.contains(">"), !line.contains("~"), let number = value(in: line, unit: unit) else {
                    issues.append("Check \(nutrient.rawValue) on the label.")
                    continue
                }
                readings.append(number * factor)
            }
            if readings.count == 1 { values[nutrient] = readings[0] }
            else if readings.count > 1 { issues.append("More than one \(nutrient.rawValue) value was found.") }
        }
        if values.isEmpty { issues.append("No clear values were found. Enter them from the label.") }
        issues += FoodChecks.impossible(per100: values[.protein], carbs: values[.carbs], fat: values[.fat], sugar: values[.sugar],
                                        fibre: values[.fibre])
        if let kcal = values[.energy], let p = values[.protein], let c = values[.carbs], let f = values[.fat],
           FoodChecks.caloriesDoubtful(kcal: kcal, protein: p, carbs: c, fat: f) {
            issues.append(FoodChecks.caloriesNote)
        }
        return .init(text: input, basis: grams ? .per100g : .per100ml, values: values, issues: issues)
    }

    /// The one value on a line in `unit`: "520 kcal" and the Indian "Energy (kcal) 520" both read
    /// 520. Nil when there is none or more than one.
    static func value(in line: String, unit: String) -> Double? {
        let after = #"(?<![\d.,])\b(\d+(?:[.,]\d+)?)\s*"# + unit + #"\b"#
        let matches = numbers(line, pattern: after)
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty, line.contains("(" + unit + ")") {
            let bare = numbers(line, pattern: #"(?<![\d.,])\b(\d+(?:[.,]\d+)?)\b"#)
            if bare.count == 1 { return bare[0] }
        }
        return nil
    }

    private static func numbers(_ line: String, pattern: String) -> [Double] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: line) else { return nil }
            return Double(line[range].replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
        }
    }
}
