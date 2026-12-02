import Foundation
import FormCore

// Adapted from fud-ai (github.com/apoorvdarshan/fud-ai, Models/BarcodeLabelMemory.swift), MIT
// licence. See NOTICES.md.

/// Nutrition labels the person scanned for barcodes FORM's food database doesn't know, kept on
/// this iPhone so the next scan of the same barcode opens the label straight away. The label's
/// own text is kept and read again, so a better reader improves old labels too. Leading zeros
/// don't matter: UPC-A and EAN-13 forms of a code share one label.
enum BarcodeLabelMemory {
    private static let key = "nutrition.barcodeLabels.v1"
    private static let limit = 200

    static func text(for code: String) -> String? {
        stored()[core(code)]
    }

    static func save(_ text: String, for code: String) {
        var labels = stored()
        labels[core(code)] = String(text.prefix(20_000))
        if labels.count > limit {
            for extra in labels.keys.sorted().prefix(labels.count - limit) { labels[extra] = nil }
        }
        UserDefaults.standard.set(labels, forKey: key)
    }

    private static func stored() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    private static func core(_ code: String) -> String {
        let digits = code.filter(\.isNumber)
        let trimmed = String(digits.drop { $0 == "0" })
        return trimmed.isEmpty ? digits : trimmed
    }
}
