import SwiftUI

/// FORM colours for the watch, matching `Palette` in the iPhone app (dark appearance). The watch
/// is always dark, so each colour has one value. Compiled into the watch app and its widgets.
enum WatchPalette {
    /// Cobalt canvas, #2419D6.
    static let canvas = Color(red: 36 / 255, green: 25 / 255, blue: 214 / 255)
    /// Volt accent, #EEFF3A. Energy, water and primary buttons.
    static let volt = Color(red: 238 / 255, green: 255 / 255, blue: 58 / 255)
    /// Text on volt, #0B0A1F.
    static let onVolt = Color(red: 11 / 255, green: 10 / 255, blue: 31 / 255)
    /// Protein series, #FF9A62.
    static let protein = Color(red: 255 / 255, green: 154 / 255, blue: 98 / 255)
    /// Move series (steps), #7DE3FF.
    static let move = Color(red: 125 / 255, green: 227 / 255, blue: 255 / 255)
    /// Secondary text on the canvas. White at 80% keeps contrast above 4.5:1 on cobalt.
    static let secondaryText = Color.white.opacity(0.8)
}
