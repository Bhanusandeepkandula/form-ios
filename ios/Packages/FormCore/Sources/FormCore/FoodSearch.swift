import Foundation

// Adapted from OpenNutriTracker (github.com/simonoppowa/OpenNutriTracker: util/meal_relevance_ranker,
// util/soft_text_score), GNU GPL-3.0. See NOTICES.md.

/// Matching and ranking typed food names: plurals and singulars meet ("eggs" finds "Egg"), a word
/// may be typed in part ("chick" finds "Chickpeas"), and close names rank by a soft word overlap
/// that gives credit for shared beginnings of at least 3 letters.
public enum FoodSearch {
    /// Lowercased, accents folded, split on anything that isn't a letter or digit.
    public static func tokens(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// The singular of a common English plural: berries → berry, tomatoes → tomato,
    /// sandwiches → sandwich, eggs → egg. Short words and "ss" endings stay.
    public static func stem(_ word: String) -> String {
        guard word.count > 3 else { return word }
        if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        for ending in ["oes", "ches", "shes", "xes", "sses"] where word.hasSuffix(ending) { return String(word.dropLast(2)) }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us") { return String(word.dropLast()) }
        return word
    }

    /// Every typed word starts some word of the name, after both are made singular.
    public static func matches(_ query: String, _ name: String) -> Bool {
        let q = tokens(query).map(stem)
        guard !q.isEmpty else { return false }
        let n = tokens(name).map(stem)
        return q.allSatisfy { word in n.contains { $0.hasPrefix(word) } }
    }

    /// 0 to 1: 1 for the same words; otherwise a soft overlap (whole words 1, a shared beginning
    /// of 3 or more letters its share of the longer word), +0.2 when the name contains the
    /// query, +0.15 when it starts with it, at most 0.9.
    public static func score(_ query: String, _ name: String) -> Double {
        let q = tokens(query).map(stem), n = tokens(name).map(stem)
        guard !q.isEmpty, !n.isEmpty else { return 0 }
        if q == n { return 1 }
        func similarity(_ a: String, _ b: String) -> Double {
            if a == b { return 1 }
            let shared = zip(a, b).prefix { $0 == $1 }.count
            return shared >= 3 ? Double(shared) / Double(max(a.count, b.count)) : 0
        }
        let overlap = q.map { w in n.map { similarity(w, $0) }.max() ?? 0 }.reduce(0, +)
        var s = 2 * overlap / Double(q.count + n.count)
        let phrase = q.joined(separator: " "), whole = n.joined(separator: " ")
        if whole.contains(phrase) { s += 0.2 }
        if whole.hasPrefix(phrase) { s += 0.15 }
        return min(s, 0.9)
    }
}
