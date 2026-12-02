import SwiftUI

// Role-named tokens from DESIGN.md v4. A saturated theme canvas, white sheets rising from the
// bottom, pastel insight cards. Colours come from the current theme (ThemeTokens.swift), read
// through the observable `ThemeStore`, so every view that draws a token repaints on a change.
// Views never use raw hex, sizes or radii.

enum Palette {
    private static var theme: ThemeColors { ThemeStore.shared.theme.colors }
    /// The person's accent from You > Appearance, when they picked one over the theme's.
    private static var accentOverride: AccentChoice.Colors? { ThemeStore.shared.accent.colors }

    // Canvas: the theme screen everything sits on.
    static var canvas: Color { theme.canvas }
    /// Muted bars, tracks and hairlines on the canvas (measured 3:1 minimum).
    static var canvasTrack: Color { theme.track }
    static var onCanvas: Color { theme.onCanvas }
    /// Secondary text on the canvas (measured 4.5:1 minimum).
    static var onCanvasSecondary: Color { theme.onCanvas2 }
    /// The accent on the canvas. Named "volt" since v3; it is the theme's canvas accent and is never drawn on white.
    static var volt: Color { accentOverride?.accent ?? theme.accent }
    static var onVolt: Color { accentOverride?.onAccent ?? theme.onAccent }
    static var attentionOnCanvas: Color { theme.attentionOnCanvas }
    /// Fill behind text on the canvas (tags, notices, unselected choices, the glass fallback).
    /// Saturated canvases are shaded away from their text, so the text gains contrast instead of
    /// losing it (a white lift took white text under 4.5:1 on Jade, Ember and Berry). Near-white
    /// and near-black canvases (Daylight, Midnight) take a light tint in their text colour so the
    /// shape still shows. Put `tone.ink` text on it, never `ink2`.
    static var canvasWell: Color {
        let id = ThemeStore.shared.theme
        let black: UInt32 = 0x000000, white: UInt32 = 0xFFFFFF, ink: UInt32 = 0x0B0A1F
        let light: (UInt32, CGFloat) = switch id {
        case .daylight, .peach, .mint, .lavender, .sky, .lemon, .rose, .sage, .sorbet: (ink, 0.08)
        case .midnight: (white, 0.16)
        default: theme.canvasUsesLightText ? (black, 0.18) : (white, 0.30)
        }
        let dark: (UInt32, CGFloat) = id == .daylight || id == .midnight ? (white, 0.16) : (black, 0.18)
        return Color(light: light.0, lightAlpha: light.1, dark: dark.0, darkAlpha: dark.1)
    }

    // Night canvas (Sleep).
    static var canvasNight: Color { theme.night }
    static var onNight: Color { theme.onNight }
    static var onNightSecondary: Color { theme.onNight2 }
    static var nightTrack: Color { theme.nightTrack }
    static var nightAccent: Color { theme.nightAccent }

    // Panels: white (light) or near-black (dark) sheets that hold detail. Shared by every theme.
    static var surface: Color { theme.surface }
    static var elevated: Color { theme.elevated }
    static var hairline: Color { theme.hairline }
    static var ink: Color { Color(light: 0x0B0A1F, dark: 0xF5F5FA) }
    static var inkSecondary: Color { Color(light: 0x5A5975, dark: 0xABAACB) }
    static var inkTertiary: Color { Color(light: 0x6B6A86, dark: 0x8988AC) }
    static var panelAccent: Color { accentOverride?.panelAccent ?? theme.panelAccent }
    static var onPanelAccent: Color { accentOverride?.onPanelAccent ?? theme.onPanelAccent }
    static var attention: Color { Color(light: 0xBF3F0A, dark: 0xFF7A45) }
    static var success: Color { Color(light: 0x0F7B4A, dark: 0x3DDC97) }

    /// Warm glow for celebrations (canvas only).
    static var glowWarm: Color { Color(hex: 0xFF6A2B) }

    // Data series on the canvas (rings, legends). Each passes 3:1 against the theme canvas.
    static var seriesEnergy: Color { volt }
    static var seriesProtein: Color { theme.seriesProtein }
    static var seriesMove: Color { theme.seriesMove }
    static var seriesSleep: Color { theme.seriesSleep }
}

/// Insight card fills. Same in light and dark; text on them is always light-mode ink.
enum Pastel: String, CaseIterable, Sendable {
    case lemon, pistachio, mint, blush, lilac, sky, peach

    var color: Color {
        switch self {
        case .lemon: Color(hex: 0xFFEC5C)
        case .pistachio: Color(hex: 0xD4F7A8)
        case .mint: Color(hex: 0xC9F5E0)
        case .blush: Color(hex: 0xFFD9E6)
        case .lilac: Color(hex: 0xCFC1FF)
        case .sky: Color(hex: 0xB3DBFF)
        case .peach: Color(hex: 0xFFE1CF)
        }
    }

    /// Colours for a run of cards on one page, so no two share one: the `index`th colour in an
    /// order that alternates warm and cool, leaving out colours a fixed card nearby already uses.
    static func distinct(_ index: Int, skipping used: [Pastel] = []) -> Pastel {
        let free = [Pastel.pistachio, .sky, .lemon, .lilac, .blush, .peach, .mint].filter { !used.contains($0) }
        return free[index % free.count]
    }
}

/// Which surface a view sits on. Components read it and pick their colours, so the same
/// chart or row works on the theme canvas, the night canvas and inside a white sheet.
enum SurfaceTone: Sendable {
    case canvas, panel, night

    var background: Color {
        switch self {
        case .canvas: Palette.canvas
        case .panel: Palette.surface
        case .night: Palette.canvasNight
        }
    }

    var ink: Color {
        switch self {
        case .canvas: Palette.onCanvas
        case .panel: Palette.ink
        case .night: Palette.onNight
        }
    }

    var ink2: Color {
        switch self {
        case .canvas: Palette.onCanvasSecondary
        case .panel: Palette.inkSecondary
        case .night: Palette.onNightSecondary
        }
    }

    /// No fainter third tier on a canvas: tertiary uses the secondary minimum.
    var ink3: Color { self == .panel ? Palette.inkTertiary : ink2 }

    var hairline: Color {
        switch self {
        case .canvas: Palette.canvasTrack
        case .panel: Palette.hairline
        case .night: Palette.nightTrack
        }
    }

    var track: Color {
        switch self {
        case .canvas: Palette.canvasTrack
        case .panel: Palette.elevated
        case .night: Palette.nightTrack
        }
    }

    var accent: Color {
        switch self {
        case .canvas: Palette.volt
        case .panel: Palette.panelAccent
        case .night: Palette.nightAccent
        }
    }

    var onAccent: Color {
        switch self {
        case .canvas: Palette.onVolt
        case .panel: Palette.onPanelAccent
        case .night: Color(hex: 0x0B0A1F)
        }
    }

    /// Tinted glass buttons (You > Appearance): the theme's own accent on every surface, the
    /// canvas and white sheets alike, so every tinted button is one colour (owner's call,
    /// 2026-11-30; ink on the accent measures 17.6:1). The night canvas keeps its accent.
    var tintedAccent: Color { self == .night ? Palette.nightAccent : Palette.volt }
    var onTintedAccent: Color { self == .night ? Color(hex: 0x0B0A1F) : Palette.onVolt }

    var attention: Color {
        switch self {
        case .canvas: Palette.attentionOnCanvas
        case .panel: Palette.attention
        case .night: Color(hex: 0xFFC4A3)
        }
    }

    /// Unselected choices, tags and notices.
    var unselected: Color { self == .panel ? Palette.elevated : ink.opacity(0.14) }

    /// Fill behind small `ink` text (tags, notices, unselected choices, glass fallback) that keeps
    /// it at 4.5:1 on every theme. On the canvas it is `Palette.canvasWell`.
    var well: Color {
        switch self {
        case .canvas: Palette.canvasWell
        case .panel: Palette.elevated
        case .night: ink.opacity(0.14)
        }
    }

    /// Past values in a series (today uses `ink` on a canvas, `accent` in a panel).
    var muted: Color { self == .panel ? Palette.inkSecondary : track }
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

extension EnvironmentValues {
    /// Card corners: `Radius.card` on the canvas. Inside a rounded container (the white sheet)
    /// it is the container's radius less its inset, so the corners run concentric.
    @Entry var cardRadius: CGFloat = Radius.card
}

enum Radius {
    /// Top corners of the white sheet and of presented sheets.
    static let sheet: CGFloat = 40
    static let card: CGFloat = 28
    static let panel: CGFloat = 28
    static let tile: CGFloat = 20
    static let well: CGFloat = 16
    static let chip: CGFloat = 12
}

enum Size {
    static let minTouch: CGFloat = 44
    static let pill: CGFloat = 44
    static let glassControl: CGFloat = 48
    static let choiceRow: CGFloat = 60
}

enum Motion {
    /// Spring presets (DESIGN.md §6). Use `Motion.resolve(_:reduceMotion:)` so Reduce Motion is honoured.
    static var fill: Animation { .spring(duration: 0.6, bounce: 0.15) }
    static var step: Animation { .smooth(duration: 0.45) }
    static var tap: Animation { .bouncy(duration: 0.3) }
    static var number: Animation { .snappy }

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.2) : animation
    }
}
