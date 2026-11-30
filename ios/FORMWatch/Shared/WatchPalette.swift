import SwiftUI

/// FORM colours for the watch, matching the iPhone theme's dark appearance (V4_BRIEF §2.1). The
/// watch is always dark, so each theme has one canvas and one accent. The theme arrives with the
/// iPhone's snapshot (`WatchSnapshotCache.theme`). Compiled into the watch app and its widgets.
enum WatchPalette {
    /// The theme's dark canvas (cobalt #2419D6).
    static var canvas: Color { hex(theme.canvas) }
    /// The theme's accent on a dark canvas (cobalt volt #EEFF3A). Energy, water, primary buttons.
    static var volt: Color { hex(theme.accent) }
    /// Text on the accent, #0B0A1F.
    static let onVolt = Color(red: 11 / 255, green: 10 / 255, blue: 31 / 255)
    /// Protein series, #FF9A62.
    static let protein = Color(red: 255 / 255, green: 154 / 255, blue: 98 / 255)
    /// Move series (steps), #7DE3FF.
    static let move = Color(red: 125 / 255, green: 227 / 255, blue: 255 / 255)
    /// Secondary text on the canvas. White at 88% is the Jade dark minimum for 4.5:1 (V4_BRIEF §2.1),
    /// so it clears every dark canvas (80% measured 4.0:1 on Jade).
    static let secondaryText = Color.white.opacity(0.88)

    private static var theme: (canvas: UInt32, accent: UInt32) {
        switch WatchSnapshotCache.theme {
        case "daylight": (0x0E1630, 0x8AB4FF)
        case "sun": (0x5C4300, 0xFFD23F)
        case "ember": (0xA8360B, 0xFFE1CF)
        case "berry": (0x8E0B4D, 0xA6FFD9)
        case "jade": (0x0B7A50, 0xB8FFDC)
        case "lagoon": (0x0A4D53, 0xFFB59A)
        case "peach": (0x2A1712, 0xFFB08A)
        case "mint": (0x0C2A22, 0x7DF0C0)
        case "lavender": (0x1A1438, 0xC7B8FF)
        case "sky": (0x0C1E36, 0x8AB4FF)
        case "lemon": (0x2A2408, 0xFFD23F)
        case "rose": (0x2E1020, 0xFF8EC0)
        case "sage": (0x18241A, 0xB8E6A0)
        case "sorbet": (0x2E1410, 0xFF9A7A)
        case "midnight": (0x000000, 0xEEFF3A)
        default: (0x2419D6, 0xEEFF3A)
        }
    }

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
