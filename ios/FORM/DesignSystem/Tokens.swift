import SwiftUI
import UIKit

// Role-named tokens from DESIGN.md. FORM's own palette from the product brief.
// Views never use raw hex, sizes or radii.

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: 1)
        })
    }
}

enum Palette {
    /// App background.
    static let canvas = Color(light: 0xF7F8F4, dark: 0x101310)
    /// Panels that group content.
    static let surface = Color(light: 0xFFFFFF, dark: 0x1B211C)
    /// Wells, tracks and unselected choices.
    static let elevated = Color(light: 0xEEF1EA, dark: 0x252D25)
    static let hairline = Color(light: 0xE1E6DC, dark: 0x2E372F)

    static let ink = Color(light: 0x172018, dark: 0xF5F7F2)
    static let inkSecondary = Color(light: 0x566055, dark: 0xA5ADA4)
    static let inkTertiary = Color(light: 0x687266, dark: 0x8B9489)

    /// Progress, selection and the primary action.
    static let accent = Color(light: 0x45693C, dark: 0xC5EF86)
    /// Text and symbols placed on `accent`.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x101310)
    /// Over target, warnings, things that need a look. Never used for shame.
    static let attention = Color(light: 0xA4570F, dark: 0xF2B35E)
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
    static let panel: CGFloat = 24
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
