import Foundation

/// Number formatting for the watch. Locale-aware grouping, no decimals.
enum WatchFormat {
    /// 1420 → "1,420".
    static func whole(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number)
    }

    /// 1420 → "1.4K", for complications where space is tight.
    static func compact(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.notation(.compactName))
    }
}
