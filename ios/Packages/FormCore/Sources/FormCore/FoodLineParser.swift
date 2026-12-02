import Foundation

// Adapted from Loopr (github.com/datPascal/Loopr, FoodKit/FoodLocalCapture.swift), MIT licence.
// See NOTICES.md at the repository root.

/// One food a person typed or said, read on the phone with no AI: what it is and how much. It never
/// invents numbers; FORM's food database supplies them, and anything it can't match is left for
/// the person ("Find a match"), never logged as zero.
public struct FoodLine: Sendable, Equatable {
    public enum Unit: String, Sendable { case grams, millilitres, serving, piece }
    public var name: String
    public var amount: Double
    public var unit: Unit
}

public enum FoodLineParser {
    /// Each line or ";" part is one food: "150 g chicken", "2 roti", "two boiled eggs",
    /// "1 katori dal", "a cup of chai", "half a plate of rice".
    public static func parse(_ text: String) -> [FoodLine] {
        guard text.count <= 10_000 else { return [] }
        let parts = text.components(separatedBy: CharacterSet(charactersIn: ";\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.prefix(100).compactMap(line)
    }

    static func line(_ text: String) -> FoodLine? {
        var name = text
        var amount = 1.0
        var unit = FoodLine.Unit.serving
        // "150 g chicken" keeps its unit; a bare number counts pieces ("2 roti"); "1,5" reads 1.5.
        let pattern = #"^(\d+(?:[.,]\d+)?)(?:\s*(g|gm|gms|grams?|ml|millilitres?|milliliters?|servings?|pieces?|pcs?)\s+|\s*x\s+|\s+)(.+)$"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let amountRange = Range(match.range(at: 1), in: text), let nameRange = Range(match.range(at: 3), in: text),
           let value = Double(text[amountRange].replacingOccurrences(of: ",", with: ".")), value.isFinite, value > 0 {
            amount = value
            name = String(text[nameRange])
            if let unitRange = Range(match.range(at: 2), in: text) {
                let label = text[unitRange].lowercased()
                unit = label.hasPrefix("g") ? .grams : label.hasPrefix("m") ? .millilitres
                    : label.hasPrefix("p") ? .piece : .serving
            } else {
                unit = .piece
            }
        } else if let spoken = spokenAmount(text) {
            amount = spoken.amount
            name = spoken.name
            unit = .piece
        }
        // "slice of bread" and "2 slices of bread" both count slices; "1 cup of chai" a helping.
        if unit == .piece || unit == .serving, let measured = measure(name) {
            name = measured.name
            unit = measured.unit
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, amount <= 100_000 else { return nil }
        return FoodLine(name: name, amount: amount, unit: unit)
    }

    /// Words people type and say amounts with.
    static let amountWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "half": 0.5, "half a": 0.5, "a couple of": 2, "a dozen": 12,
    ]

    /// "two boiled eggs" gives 2 and "boiled eggs". Longest first, so "a couple of" wins over "a".
    static func spokenAmount(_ text: String) -> (amount: Double, name: String)? {
        let lowered = text.lowercased()
        for word in amountWords.keys.sorted(by: { $0.count > $1.count }) where lowered.hasPrefix(word + " ") {
            let rest = text.dropFirst(word.count + 1).trimmingCharacters(in: .whitespaces)
            guard !rest.isEmpty, let amount = amountWords[word] else { continue }
            return (amount, rest)
        }
        return nil
    }

    /// "slice of toast" counts slices; "katori of dal", "cup of chai", "plate of rice", "tbsp of
    /// ghee" count helpings, which the food database turns into grams.
    static func measure(_ name: String) -> (name: String, unit: FoodLine.Unit)? {
        let pattern = #"^(slices?|pieces?|cups?|glass(?:es)?|bowls?|katoris?|plates?|tbsps?|tablespoons?|tsps?|teaspoons?|portions?|servings?)\s+(?:of\s+)?(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let wordRange = Range(match.range(at: 1), in: name), let restRange = Range(match.range(at: 2), in: name) else { return nil }
        let word = name[wordRange].lowercased()
        return (String(name[restRange]), word.hasPrefix("slice") || word.hasPrefix("piece") ? .piece : .serving)
    }
}
