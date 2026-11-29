import Foundation

/// The four big portion choices in the log flow: a small, regular, large or double helping of
/// whatever measure is selected. Quantities snap to the measure's step and stay in its range.
public struct FoodPortionPreset: Sendable, Hashable, Identifiable {
    public enum Size: String, Sendable, CaseIterable {
        case small, regular, large, double

        public var title: String {
            switch self {
            case .small: "Small"
            case .regular: "Regular"
            case .large: "Large"
            case .double: "Double"
            }
        }

        public var multiplier: Double {
            switch self {
            case .small: 0.5
            case .regular: 1
            case .large: 1.5
            case .double: 2
            }
        }
    }

    public var size: Size
    public var quantity: Double
    public var id: String { size.rawValue }

    public static func presets(for measure: PortionMeasure) -> [FoodPortionPreset] {
        func quantity(_ size: Size) -> Double {
            MealLogging.step(measure.defaultQuantity * size.multiplier, by: 0, in: measure.range, snap: measure.step)
        }
        // Two sizes that snap to the same amount would be one choice twice; Regular keeps its name.
        var seen: Set<Double> = [quantity(.regular)]
        return Size.allCases.compactMap { size in
            let q = quantity(size)
            guard size == .regular || seen.insert(q).inserted else { return nil }
            return FoodPortionPreset(size: size, quantity: q)
        }
    }
}

extension MealLogging {
    /// Snaps `value + delta` to `snap` (defaults to the delta) and clamps it to the range.
    static func step(_ value: Double, by delta: Double, in range: ClosedRange<Double>, snap: Double) -> Double {
        let unit = abs(snap) > 0 ? abs(snap) : 1
        let snapped = ((value + delta) / unit).rounded() * unit
        return min(range.upperBound, max(range.lowerBound, snapped))
    }
}
