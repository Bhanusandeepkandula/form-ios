import Foundation

/// The unit the Water screens show. Everything is stored in millilitres; this only converts and
/// formats. Saved under `WaterUnit.storageKey` (AppStorage).
public enum WaterUnit: String, CaseIterable, Sendable, Identifiable {
    case ml, oz

    public static let storageKey = "water.unit"
    /// US fluid ounce.
    public static let mlPerOz = 29.5735

    public var id: String { rawValue }
    public var symbol: String { rawValue }
    public var title: String { self == .ml ? "Millilitres" : "Ounces" }

    /// One step of the amount slider, in this unit: 50 ml or 2 oz.
    public var step: Double { self == .ml ? 50 : 2 }
    /// The amounts the slider offers, in this unit: 50 to 1,000 ml or 2 to 40 oz, 20 steps each.
    public var sliderValues: [Double] { (1...20).map { Double($0) * step } }
    /// Where the slider starts: a glass.
    public var defaultAmount: Double { self == .ml ? 250 : 8 }

    public func fromMl(_ ml: Double) -> Double { self == .ml ? ml : ml / Self.mlPerOz }
    public func toMl(_ value: Double) -> Double { self == .ml ? value : value * Self.mlPerOz }

    /// "350" or "12": whole units, no symbol.
    public func amount(_ ml: Double, _ locale: Locale = .current) -> String {
        Hydration.number(fromMl(ml).rounded(), locale, 0)
    }

    /// "350 ml" or "12 oz".
    public func volume(_ ml: Double, _ locale: Locale = .current) -> String {
        "\(amount(ml, locale)) \(symbol)"
    }

    /// Totals and goals split for a numeral: ("2.5", "L") or ("350", "ml") in ml, ("84", "oz") in oz.
    public func totalParts(_ ml: Double, _ locale: Locale = .current) -> (value: String, unit: String) {
        if self == .ml, ml >= 1_000 { return (Hydration.litresValue(ml, locale), "L") }
        return (amount(ml, locale), symbol)
    }

    /// "2.5 L", "350 ml", "84 oz".
    public func total(_ ml: Double, _ locale: Locale = .current) -> String {
        let parts = totalParts(ml, locale)
        return "\(parts.value) \(parts.unit)"
    }

    /// For VoiceOver: "350 millilitres", "1 ounce", "12 ounces".
    public func spoken(_ ml: Double, _ locale: Locale = .current) -> String {
        let value = fromMl(ml).rounded()
        let word = self == .ml ? (value == 1 ? "millilitre" : "millilitres") : (value == 1 ? "ounce" : "ounces")
        return "\(amount(ml, locale)) \(word)"
    }

    /// The slider index closest to an amount in millilitres.
    public func nearestIndex(toMl ml: Double) -> Int {
        let values = sliderValues
        let target = fromMl(ml)
        return values.indices.min { abs(values[$0] - target) < abs(values[$1] - target) } ?? 0
    }
}
