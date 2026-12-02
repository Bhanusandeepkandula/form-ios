import Foundation

/// What this person's devices record, read from Health on the phone: which cards FORM can show.
/// A card shows when its own inputs exist and hides otherwise; this is the summary for whole
/// sections (heart, stress, zones), so a phone-only person never sees empty watch cards.
public struct DeviceCapabilities: Codable, Sendable, Equatable {
    /// Heart rate samples from an Apple Watch (or another wearable) in the last 14 days.
    public var wearableHeartRate: Bool
    /// Sleep stages (core, deep, REM) from any source in the last 14 days.
    public var sleepStages: Bool
    /// HRV readings in the last 14 days.
    public var heartRateVariability: Bool
    /// Sleeping wrist temperature (Apple Watch Series 8 or later, Ultra).
    public var wristTemperature: Bool

    public init(wearableHeartRate: Bool = false, sleepStages: Bool = false,
                heartRateVariability: Bool = false, wristTemperature: Bool = false) {
        self.wearableHeartRate = wearableHeartRate
        self.sleepStages = sleepStages
        self.heartRateVariability = heartRateVariability
        self.wristTemperature = wristTemperature
    }

    public static let phoneOnly = DeviceCapabilities()

    /// A watch or band is worn: heart, recovery and stress sections show.
    public var hasWearable: Bool { wearableHeartRate || heartRateVariability }

    /// Health source product types look like "Watch7,1"; iPhones are "iPhone17,2".
    public static func isWearable(productType: String?, bundleID: String) -> Bool {
        if let productType, productType.hasPrefix("Watch") { return true }
        // Other bands write through their own apps.
        let bands = ["com.ouraring", "com.whoop", "com.garmin", "com.fitbit", "com.polar", "com.withings", "com.huami", "com.coros"]
        return bands.contains { bundleID.lowercased().hasPrefix($0) }
    }
}
