import Foundation

// Adapted from OpenNutriTracker (github.com/simonoppowa/OpenNutriTracker: meal_nutriments_entity,
// barcode_check_digit, products_repository; GPL-3.0) and fud-ai (github.com/apoorvdarshan/fud-ai:
// BarcodeProductLookup, MIT). See NOTICES.md.

/// Checks that catch impossible or doubtful food numbers before they reach the food log.
public enum FoodChecks {
    /// Calories from protein, carbs and fat (4, 4 and 9 kcal a gram).
    public static func atwaterKcal(protein: Double, carbs: Double, fat: Double) -> Double {
        4 * protein + 4 * carbs + 9 * fat
    }

    /// The stated calories are more than 25 % away from what the macros add up to. Small foods
    /// (under 40 kcal either way) are never flagged: rounding on labels swamps them.
    public static func caloriesDoubtful(kcal: Double, protein: Double, carbs: Double, fat: Double) -> Bool {
        let expected = atwaterKcal(protein: protein, carbs: carbs, fat: fat)
        let larger = max(kcal, expected)
        guard larger >= 40, expected > 0 else { return false }
        return abs(kcal - expected) / larger > 0.25
    }

    /// Values per 100 g that can't all be true, with 1 g slack, as plain sentences.
    public static func impossible(per100 protein: Double?, carbs: Double?, fat: Double?, sugar: Double?,
                                  saturatedFat: Double? = nil, fibre: Double? = nil) -> [String] {
        var out: [String] = []
        if let sugar, let carbs, sugar > carbs + 1 { out.append("Sugar is higher than carbs. Check both on the label.") }
        if let saturatedFat, let fat, saturatedFat > fat + 1 { out.append("Saturated fat is higher than fat. Check both on the label.") }
        if (protein ?? 0) + (carbs ?? 0) + (fat ?? 0) > 101 { out.append("Protein, carbs and fat add up to more than 100 g in 100 g.") }
        if let fibre, fibre > 101 { out.append("Fibre is more than 100 g in 100 g.") }
        return out
    }

    /// The sentence for doubtful calories.
    public static let caloriesNote = "The calories don't match the protein, carbs and fat. Check them."
}

/// Retail barcodes: the check digit, and one form for every way the same product is written.
public enum Barcode {
    /// EAN-8, UPC-A, EAN-13 and GTIN-14 whose last digit matches the Mod-10 check. Other lengths
    /// (store codes, Code 128) pass unchecked.
    public static func isValid(_ code: String) -> Bool {
        let digits = code.compactMap(\.wholeNumberValue)
        guard digits.count == code.count else { return false }
        guard [8, 12, 13, 14].contains(digits.count) else { return !digits.isEmpty }
        let body = digits.dropLast()
        var sum = 0
        for (i, d) in body.reversed().enumerated() { sum += d * (i % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10 == digits.last
    }

    /// The same product as UPC-A (12), EAN-13 and GTIN-14: leading zeros dropped and added back.
    public static func variants(_ code: String) -> [String] {
        let digits = code.filter(\.isNumber)
        let core = String(digits.drop { $0 == "0" })
        guard !core.isEmpty else { return [digits] }
        var out = [digits]
        for length in [8, 12, 13, 14] where length >= core.count {
            let padded = String(repeating: "0", count: length - core.count) + core
            if !out.contains(padded) { out.append(padded) }
        }
        return out
    }
}
