import Foundation

// Adapted from fud-ai (github.com/apoorvdarshan/fud-ai, Models/ServingAmountExpression.swift),
// MIT licence. See NOTICES.md.

/// A typed amount that may be a little sum: "150", "1,5", "120+35", "2 x 45", "300-20".
/// Multiplication goes before addition and subtraction. Nil for anything else, or a result that
/// isn't above zero.
public enum AmountExpression {
    public static func evaluate(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "X", with: "*").replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.count <= 40,
              cleaned.allSatisfy({ "0123456789.+-*".contains($0) }) else { return nil }
        var total = 0.0
        var sign = 1.0
        var term = ""
        func flush() -> Bool {
            let factors = term.split(separator: "*", omittingEmptySubsequences: false)
            guard !factors.isEmpty else { return false }
            var product = 1.0
            for f in factors {
                guard let v = Double(f), v.isFinite else { return false }
                product *= v
            }
            total += sign * product
            term = ""
            return true
        }
        for c in cleaned {
            if c == "+" || c == "-" {
                guard flush() else { return nil }
                sign = c == "+" ? 1 : -1
            } else {
                term.append(c)
            }
        }
        guard flush(), total > 0, total.isFinite else { return nil }
        return total
    }
}
