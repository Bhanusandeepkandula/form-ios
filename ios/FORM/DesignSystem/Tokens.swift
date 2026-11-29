import SwiftUI
import UIKit

// Role-named tokens from DESIGN.md §2–4. Views never use raw hex, sizes or radii.

extension Color {
    init(light: UInt32, dark: UInt32, alpha: Double = 1) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: alpha)
        })
    }

    init(hex: UInt32, alpha: Double = 1) { self.init(light: hex, dark: hex, alpha: alpha) }
}

enum Palette {
    static let heroCanvas = Color(light: 0x3021FB, dark: 0x2418E0)
    static let heroCanvasDeep = Color(light: 0x1F14B8, dark: 0x160E8F)
    static let heroTrack = Color(light: 0x5A63F6, dark: 0x4A4FE6)
    static let onHero = Color.white
    static let onHeroSecondary = Color.white.opacity(0.8)

    static let canvas = Color(light: 0xF2F2F7, dark: 0x07061A)
    static let sheet = Color(light: 0xFFFFFF, dark: 0x14132E)
    static let sheetRaised = Color(light: 0xF6F6FB, dark: 0x1D1C3D)
    static let hairline = Color(light: 0xE3E3EC, dark: 0x2A2950)

    static let ink = Color(light: 0x0B0A1F, dark: 0xF6F6FB)
    static let inkSecondary = Color(light: 0x5D5C78, dark: 0xA9A8C8)
    static let inkTertiary = Color(light: 0x6E6D88, dark: 0x8584A8)

    static let volt = Color(hex: 0xEEFF3A)
    static let onVolt = Color(hex: 0x0B0A1F)
    static let flare = Color(light: 0xFF4F1F, dark: 0xFF6A3D)
    static let aqua = Color(light: 0x3FA9FF, dark: 0x5DB8FF)
    static let fresh = Color(light: 0x1FD67A, dark: 0x3BE38E)

    static var heroGradient: LinearGradient {
        LinearGradient(colors: [heroCanvas, heroCanvasDeep], startPoint: .top, endPoint: .bottom)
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
    static let sheet: CGFloat = 32
    static let card: CGFloat = 24
    static let well: CGFloat = 16
    static let chip: CGFloat = 12
}

enum Size {
    static let primaryButton: CGFloat = 56
    static let minTouch: CGFloat = 44
    static let icon: CGFloat = 20
    static let capsuleColumn: CGFloat = 34
}

enum Motion {
    /// Spring presets from DESIGN.md §7. Use `Motion.resolve(_:)` so Reduce Motion is honoured.
    static var fill: Animation { .spring(duration: 0.6, bounce: 0.15) }
    static var step: Animation { .smooth(duration: 0.45) }
    static var tap: Animation { .bouncy(duration: 0.3) }
    static var number: Animation { .snappy }

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.2) : animation
    }
}
