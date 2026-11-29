import Foundation

/// How a value was obtained. Shown next to every number in the UI.
public enum Provenance: String, Codable, Sendable, CaseIterable {
    case measured     // device or user-entered measurement
    case estimated    // derived by an equation or model
    case planned      // part of a plan, not yet happened
    case projected    // forward-looking range
    case missing      // unknown — never treated as zero
}

/// A number with its kind. `value == nil` means unknown.
public struct Reading: Codable, Sendable, Equatable {
    public var value: Double?
    public var provenance: Provenance

    public init(_ value: Double?, _ provenance: Provenance) {
        self.value = value
        self.provenance = value == nil ? .missing : provenance
    }

    public static let missing = Reading(nil, .missing)
}

public enum Units {
    public static let cmPerInch = 2.54
    public static let kgPerPound = 0.45359237

    public static func centimeters(feet: Int, inches: Double) -> Double {
        (Double(feet) * 12 + inches) * cmPerInch
    }

    public static func kilograms(pounds: Double) -> Double { pounds * kgPerPound }
    public static func pounds(kilograms: Double) -> Double { kilograms / kgPerPound }

    /// Rounds to the nearest multiple of `step` (e.g. 50 kcal, 10 g).
    public static func round(_ value: Double, toNearest step: Double) -> Double {
        (value / step).rounded(.toNearestOrAwayFromZero) * step
    }
}

/// Inclusive numeric range used for every recommendation — FORM never gives a single "magic" number.
public struct ValueRange: Codable, Sendable, Equatable {
    public var lower: Double
    public var upper: Double

    public init(_ lower: Double, _ upper: Double) {
        self.lower = min(lower, upper)
        self.upper = max(lower, upper)
    }

    public var midpoint: Double { (lower + upper) / 2 }
    public func contains(_ value: Double) -> Bool { value >= lower && value <= upper }
}
