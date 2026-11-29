import Foundation

// Tape measurements and measured body fat (brief §13). Values are stored canonically in
// centimetres or percent; the original unit is kept by the app for display and audit.

public enum BodySite: String, Codable, Sendable, CaseIterable, Identifiable {
    case waist, chest, arm, hips, bodyFat

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .waist: "Waist"
        case .chest: "Chest"
        case .arm: "Upper arm"
        case .hips: "Hips"
        case .bodyFat: "Body fat"
        }
    }

    public var isLength: Bool { self != .bodyFat }

    /// Changes smaller than this are within normal measuring error, so FORM doesn't call them a
    /// change. Tape: about 1 cm between sessions. Body fat: consumer scales and calipers vary by
    /// a percentage point or more from day to day.
    public var noiseThreshold: Double { isLength ? 1.0 : 1.5 }

    /// Plausible entry bounds in canonical units, to catch typos (not to judge the body).
    public var plausibleRange: ClosedRange<Double> {
        switch self {
        case .waist: 40...250
        case .chest: 50...250
        case .arm: 15...90
        case .hips: 50...250
        case .bodyFat: 2...75
        }
    }
}

public enum BodyLengthUnit: String, Codable, Sendable, CaseIterable {
    case centimeters, inches

    public var symbol: String { self == .centimeters ? "cm" : "in" }

    public func toCentimeters(_ value: Double) -> Double { self == .centimeters ? value : value * Units.cmPerInch }
    public func fromCentimeters(_ cm: Double) -> Double { self == .centimeters ? cm : cm / Units.cmPerInch }
}

/// How body fat was measured. Anything not measured is not stored as body fat.
public enum BodyFatMethod: String, Codable, Sendable, CaseIterable {
    case dexa, bioimpedanceScale, calipers, clinician, other

    public var title: String {
        switch self {
        case .dexa: "DEXA scan"
        case .bioimpedanceScale: "Smart scale"
        case .calipers: "Calipers"
        case .clinician: "Clinician"
        case .other: "Other"
        }
    }
}

public struct BodyPoint: Codable, Sendable, Equatable, Identifiable {
    public var id: Date { date }
    public var date: Date
    /// Canonical value: centimetres for lengths, percent for body fat.
    public var value: Double
    public var provenance: Provenance

    public init(date: Date, value: Double, provenance: Provenance = .measured) {
        self.date = date; self.value = value; self.provenance = provenance
    }
}

public struct BodyChange: Codable, Sendable, Equatable {
    public var site: BodySite
    public var baseline: BodyPoint
    public var latest: BodyPoint
    /// latest − baseline, canonical units. Negative = smaller.
    public var delta: Double
    public var percentChange: Double?
    public var days: Int
    /// True when |delta| is under the site's measuring error.
    public var isWithinNoise: Bool
}

public struct WaistToHeight: Codable, Sendable, Equatable {
    public var ratio: Double
    public var band: WaistToHeightBand
}

public enum BodyMath {
    /// Waist-to-height ratio and NICE NG246 band, built on `BodyMetrics`.
    public static func waistToHeight(waistCm: Double?, heightCm: Double?) -> WaistToHeight? {
        guard let waistCm, let heightCm, let ratio = BodyMetrics.waistToHeight(waistCm: waistCm, heightCm: heightCm) else { return nil }
        return WaistToHeight(ratio: ratio, band: BodyMetrics.waistToHeightBand(ratio))
    }

    /// Only measured points count; estimates and missing values never form a baseline.
    public static func measured(_ points: [BodyPoint]) -> [BodyPoint] {
        points.filter { $0.provenance == .measured }.sorted { $0.date < $1.date }
    }

    /// Change from the first measured point on or after `since` (or the first ever) to the latest.
    /// nil with fewer than two measured points.
    public static func change(_ points: [BodyPoint], site: BodySite, since: Date? = nil,
                              calendar: Calendar = .gregorianUTC) -> BodyChange? {
        let series = measured(points).filter { since == nil || $0.date >= since! }
        guard series.count >= 2, let first = series.first, let last = series.last, last.date > first.date else { return nil }
        let delta = last.value - first.value
        let pct = first.value > 0 ? delta / first.value * 100 : nil
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first.date), to: calendar.startOfDay(for: last.date)).day ?? 0
        return BodyChange(site: site, baseline: first, latest: last, delta: delta, percentChange: pct, days: days,
                          isWithinNoise: abs(delta) < site.noiseThreshold)
    }

    /// Validates a user entry and converts it to canonical units. nil if implausible.
    public static func canonical(_ value: Double, site: BodySite, unit: BodyLengthUnit) -> Double? {
        let v = site.isLength ? unit.toCentimeters(value) : value
        return site.plausibleRange.contains(v) ? v : nil
    }

    /// Progress toward a weight milestone, 0…1. nil when the start, current or target is unknown
    /// or the target is not below the start.
    public static func milestoneProgress(startKg: Double?, currentKg: Double?, targetKg: Double?) -> Double? {
        guard let startKg, let currentKg, let targetKg, startKg > targetKg else { return nil }
        return min(1, max(0, (startKg - currentKg) / (startKg - targetKg)))
    }
}
