import SwiftUI
import UIKit

// Role-named tokens from DESIGN.md v3. Bold blue canvas, white panels, yellow-green progress,
// signal orange for attention. Views never use raw hex, sizes or radii.

extension Color {
    init(light: UInt32, dark: UInt32, alpha: CGFloat = 1) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: alpha)
        })
    }

    init(hex: UInt32) { self.init(light: hex, dark: hex) }
}

enum Palette {
    // Canvas: the blue screen everything sits on.
    static let canvas = Color(light: 0x3124F6, dark: 0x2419D6)
    static let canvasTrack = Color(light: 0x5A63F6, dark: 0x4A4FE6)
    static let onCanvas = Color.white
    static let volt = Color(hex: 0xEEFF3A)
    static let onVolt = Color(hex: 0x0B0A1F)
    static let attentionOnCanvas = Color(hex: 0xFFC4A3)

    // Panels: white (light) or deep navy (dark) blocks that hold detail.
    static let surface = Color(light: 0xFFFFFF, dark: 0x12102F)
    static let elevated = Color(light: 0xF1F1F8, dark: 0x1C1A44)
    static let hairline = Color(light: 0xE4E4EE, dark: 0x2A2850)
    static let ink = Color(light: 0x0B0A1F, dark: 0xF5F5FA)
    static let inkSecondary = Color(light: 0x5A5975, dark: 0xABAACB)
    static let inkTertiary = Color(light: 0x6B6A86, dark: 0x8988AC)
    static let panelAccent = Color(light: 0x3124F6, dark: 0xEEFF3A)
    static let onPanelAccent = Color(light: 0xFFFFFF, dark: 0x0B0A1F)
    static let attention = Color(light: 0xBF3F0A, dark: 0xFF7A45)
    static let success = Color(light: 0x0F7B4A, dark: 0x3DDC97)

    // Data series on the blue canvas (rings, legends). Each passes 3:1 against `canvas`.
    static let seriesEnergy = volt
    static let seriesProtein = Color(hex: 0xFF9A62)
    static let seriesMove = Color(hex: 0x7DE3FF)
    static let seriesSleep = Color(hex: 0xC7B8FF)
}

/// Which surface a view sits on. Components read it and pick their colours, so the same
/// gauge or row works on the blue canvas and inside a white panel.
enum SurfaceTone: Sendable {
    case canvas, panel

    var ink: Color { self == .canvas ? Palette.onCanvas : Palette.ink }
    var ink2: Color { self == .canvas ? Palette.onCanvas.opacity(0.8) : Palette.inkSecondary }
    var ink3: Color { self == .canvas ? Palette.onCanvas.opacity(0.72) : Palette.inkTertiary }
    var hairline: Color { self == .canvas ? Palette.canvasTrack : Palette.hairline }
    var track: Color { self == .canvas ? Palette.canvasTrack : Palette.elevated }
    var accent: Color { self == .canvas ? Palette.volt : Palette.panelAccent }
    var onAccent: Color { self == .canvas ? Palette.onVolt : Palette.onPanelAccent }
    var attention: Color { self == .canvas ? Palette.attentionOnCanvas : Palette.attention }
    /// Unselected choices, tags and notices.
    var unselected: Color { self == .canvas ? Palette.onCanvas.opacity(0.14) : Palette.elevated }
    /// Past values in a series (today uses `accent`).
    var muted: Color { self == .canvas ? Palette.onCanvas : Palette.inkSecondary }
}

extension EnvironmentValues {
    @Entry var surfaceTone: SurfaceTone = .panel
}

extension View {
    /// Sets the surface tone and the matching primary/secondary/tertiary text styles.
    func tone(_ tone: SurfaceTone) -> some View {
        environment(\.surfaceTone, tone)
            .foregroundStyle(tone.ink, tone.ink2, tone.ink3)
    }
}

enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
    static let gutter: CGFloat = 20
}

enum Radius {
    static let panel: CGFloat = 28
    static let well: CGFloat = 16
    static let chip: CGFloat = 12
}

enum Size {
    static let minTouch: CGFloat = 44
    static let choiceRow: CGFloat = 60
}

enum Motion {
    /// Spring presets (DESIGN.md §7). Use `Motion.resolve(_:reduceMotion:)` so Reduce Motion is honoured.
    static var fill: Animation { .spring(duration: 0.6, bounce: 0.15) }
    static var step: Animation { .smooth(duration: 0.45) }
    static var tap: Animation { .bouncy(duration: 0.3) }
    static var number: Animation { .snappy }

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.2) : animation
    }
}
