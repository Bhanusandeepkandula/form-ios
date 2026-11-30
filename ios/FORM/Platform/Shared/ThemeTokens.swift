import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Theme tokens shared by the app and the widget extension (V4_BRIEF §2.1, §4.1).
// Every pair below was measured for WCAG contrast; keep the values and the minimum opacities.

enum ThemeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case cobalt, daylight, sun, ember, berry, jade, lagoon, midnight
    // Light gradients: pastel two-hue canvases with ink text (deep tinted canvases in dark mode).
    case peach, mint, lavender, sky, lemon, rose, sage, sorbet

    var id: String { rawValue }

    static var appGroup: String { AppGroup.identifier }
    static let storageKey = "form.theme"

    var displayName: String {
        switch self {
        case .cobalt: "Cobalt"
        case .daylight: "Daylight"
        case .sun: "Sun"
        case .ember: "Ember"
        case .berry: "Berry"
        case .jade: "Jade"
        case .lagoon: "Lagoon"
        case .midnight: "Midnight"
        case .peach: "Peach"
        case .mint: "Mint"
        case .lavender: "Lavender"
        case .sky: "Sky"
        case .lemon: "Lemon"
        case .rose: "Rose"
        case .sage: "Sage"
        case .sorbet: "Sorbet"
        }
    }

    /// The persisted theme (App Group defaults, so widgets follow the app).
    static var current: ThemeID {
        defaults?.string(forKey: storageKey).flatMap(ThemeID.init(rawValue:)) ?? .cobalt
    }

    // UserDefaults is thread-safe; one instance avoids re-opening the suite on every Palette read.
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: appGroup)
}

/// An optional accent that replaces the theme's own (You > Appearance > Accent colour). Stored
/// in the App Group next to the theme so widgets can follow. Every on-colour was picked by
/// measured WCAG contrast (DESIGN.md, Accent override): `onAccent` is ink or white, whichever
/// is 4.5:1 or better; `panelAccent` is deepened on the white panel (light) and lightened on
/// the dark panel where the vivid accent misses 4.5:1 as text.
enum AccentChoice: String, CaseIterable, Codable, Sendable, Identifiable {
    case theme, electricBlue, violet, hotPink, coral, tangerine, sunflower, lime, mint, teal, ice

    var id: String { rawValue }
    static let storageKey = "form.accent"

    static var current: AccentChoice {
        ThemeID.defaults?.string(forKey: storageKey).flatMap(AccentChoice.init(rawValue:)) ?? .theme
    }

    var displayName: String {
        switch self {
        case .theme: "Theme default"
        case .electricBlue: "Electric blue"
        case .violet: "Violet"
        case .hotPink: "Hot pink"
        case .coral: "Coral"
        case .tangerine: "Tangerine"
        case .sunflower: "Sunflower"
        case .lime: "Lime"
        case .mint: "Mint"
        case .teal: "Teal"
        case .ice: "Ice"
        }
    }

    struct Colors: Sendable {
        let accent: Color
        let onAccent: Color
        let panelAccent: Color
        let onPanelAccent: Color
    }

    /// nil for `.theme`: the theme's own accent applies.
    var colors: Colors? {
        guard let s = spec else { return nil }
        let white: UInt32 = 0xFFFFFF, ink: UInt32 = 0x0B0A1F
        return Colors(accent: Color(hex: s.accent),
                      onAccent: Color(hex: s.onAccent),
                      panelAccent: Color(light: s.panel.0, dark: s.panel.1),
                      onPanelAccent: Color(light: white, dark: ink))
    }

    /// (accent, on accent, panelAccent light / dark). Keep in step with DESIGN.md.
    private var spec: (accent: UInt32, onAccent: UInt32, panel: (UInt32, UInt32))? {
        let white: UInt32 = 0xFFFFFF, ink: UInt32 = 0x0B0A1F
        switch self {
        case .theme: return nil
        case .electricBlue: return (0x2563EB, white, (0x2563EB, 0x7FA6FF))
        case .violet: return (0x8B5CF6, ink, (0x6D3BE8, 0xB39BFF))
        case .hotPink: return (0xFF3D9A, ink, (0xC8106A, 0xFF3D9A))
        case .coral: return (0xFF6B5A, ink, (0xC2321C, 0xFF6B5A))
        case .tangerine: return (0xFF8A1F, ink, (0xA34A00, 0xFF8A1F))
        case .sunflower: return (0xFFD21F, ink, (0x8A5A00, 0xFFD21F))
        case .lime: return (0xB6F23A, ink, (0x4A7A00, 0xB6F23A))
        case .mint: return (0x3DEBB0, ink, (0x0B7A50, 0x3DEBB0))
        case .teal: return (0x14C8C8, ink, (0x0B6E70, 0x14C8C8))
        case .ice: return (0x8FE3FF, ink, (0x0B6A9A, 0x8FE3FF))
        }
    }
}

/// Resolved colours for one theme. Every value is a light/dark dynamic colour.
struct ThemeColors: Sendable {
    // Canvas: the saturated theme screen.
    let canvas: Color
    /// The bottom stop of the canvas's soft top-to-bottom gradient (`ThemeCanvasBackground`).
    /// Always shifted away from the on-canvas text, so every canvas pair holds on both stops.
    let canvasEnd: Color
    let onCanvas: Color
    /// Secondary (and tertiary) text on the canvas, at the measured 4.5:1 minimum opacity.
    let onCanvas2: Color
    /// Muted chart bars, tracks and hairlines on the canvas, at the measured 3:1 minimum opacity.
    let track: Color
    let accent: Color
    let onAccent: Color
    let attentionOnCanvas: Color
    /// True when the light-mode canvas carries white text (Cobalt, Berry, Midnight). Dark-mode
    /// canvases always carry white text.
    let canvasUsesLightText: Bool
    // Panels: white sheets and cards.
    let surface: Color
    let elevated: Color
    let hairline: Color
    let panelAccent: Color
    let onPanelAccent: Color
    // Night canvas (Sleep).
    let night: Color
    let onNight: Color
    let onNight2: Color
    let nightTrack: Color
    let nightAccent: Color
    // Data series drawn on the canvas (each 3:1 against it).
    let seriesProtein: Color
    let seriesMove: Color
    let seriesSleep: Color
}

extension ThemeID {
    var colors: ThemeColors { Self.resolved[self] ?? Self.cobalt.makeColors() }

    private static let resolved: [ThemeID: ThemeColors] =
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.makeColors()) })

    private func makeColors() -> ThemeColors {
        let s = spec
        let white: UInt32 = 0xFFFFFF, ink: UInt32 = 0x0B0A1F
        // Cobalt keeps its navy panels in dark mode; the others use a neutral near-black.
        let darkPanel: (UInt32, UInt32, UInt32) = self == .cobalt ? (0x12102F, 0x1C1A44, 0x2A2850) : (0x16161C, 0x222229, 0x2E2E36)
        return ThemeColors(
            canvas: Color(light: s.canvas.0, dark: s.canvas.1),
            canvasEnd: Color(light: s.canvasEnd.0, dark: s.canvasEnd.1),
            onCanvas: Color(light: s.onCanvasLight, dark: white),
            onCanvas2: Color(light: s.onCanvasLight, lightAlpha: s.secondary.0, dark: white, darkAlpha: s.secondary.1),
            track: Color(light: s.onCanvasLight, lightAlpha: s.track.0, dark: white, darkAlpha: s.track.1),
            accent: Color(light: s.accent.0, dark: s.accent.1),
            onAccent: Color(light: s.onAccent.0, dark: s.onAccent.1),
            attentionOnCanvas: Color(light: s.attention.0, dark: s.attention.1),
            canvasUsesLightText: s.onCanvasLight == white,
            surface: Color(light: 0xFFFFFF, dark: darkPanel.0),
            elevated: Color(light: 0xF1F1F8, dark: darkPanel.1),
            hairline: Color(light: 0xE4E4EE, dark: darkPanel.2),
            panelAccent: Color(light: s.panelAccent.0, dark: s.panelAccent.1),
            onPanelAccent: Color(light: white, dark: ink),
            night: Color(hex: s.night),
            onNight: Color(hex: white),
            onNight2: Color(light: white, lightAlpha: 0.47, dark: white, darkAlpha: 0.47),
            nightTrack: Color(light: white, lightAlpha: 0.35, dark: white, darkAlpha: 0.35),
            nightAccent: Color(hex: s.nightAccent),
            seriesProtein: Color(light: s.series.0.0, dark: s.series.1.0),
            seriesMove: Color(light: s.series.0.1, dark: s.series.1.1),
            seriesSleep: Color(light: s.series.0.2, dark: s.series.1.2)
        )
    }

    private struct Spec {
        var canvas: (UInt32, UInt32)
        var canvasEnd: (UInt32, UInt32)
        var onCanvasLight: UInt32
        var secondary: (CGFloat, CGFloat)
        var track: (CGFloat, CGFloat)
        var accent: (UInt32, UInt32)
        var onAccent: (UInt32, UInt32)
        var panelAccent: (UInt32, UInt32)
        var attention: (UInt32, UInt32)
        var night: UInt32
        var nightAccent: UInt32
        /// (protein, move, sleep) light, then dark.
        var series: ((UInt32, UInt32, UInt32), (UInt32, UInt32, UInt32))
    }

    private var spec: Spec {
        let ink: UInt32 = 0x0B0A1F, white: UInt32 = 0xFFFFFF
        let brightSeries: (UInt32, UInt32, UInt32) = (0xFF9A62, 0x7DE3FF, 0xC7B8FF)
        // Deeper than Daylight's series: the bright pastel canvases need them for 3:1.
        let deepSeries: (UInt32, UInt32, UInt32) = (0x7A2A00, 0x064A30, 0x3B1080)
        switch self {
        case .cobalt:
            return Spec(canvas: (0x3124F6, 0x2B1FD0), canvasEnd: (0x2A16D2, 0x170A52), onCanvasLight: white, secondary: (0.72, 0.67), track: (0.52, 0.54),
                        accent: (0xEEFF3A, 0xEEFF3A), onAccent: (ink, ink), panelAccent: (0x3124F6, 0xEEFF3A),
                        attention: (0xFFC4A3, 0xFFC4A3), night: 0x100C52, nightAccent: 0xC7B8FF,
                        series: (brightSeries, brightSeries))
        case .daylight:
            return Spec(canvas: (0xEEF3FF, 0x10204E), canvasEnd: (0xF8F4FF, 0x0A0F2A), onCanvasLight: ink, secondary: (0.57, 0.52), track: (0.45, 0.42),
                        accent: (0x1A5FE0, 0x8AB4FF), onAccent: (white, ink), panelAccent: (0x1A5FE0, 0x8AB4FF),
                        attention: (0xBF3F0A, 0xFFC4A3), night: 0x0A1230, nightAccent: 0x8AB4FF,
                        series: ((0xC2410C, 0x0B7A50, 0x5B21B6), brightSeries))
        case .sun:
            return Spec(canvas: (0xFFD23F, 0x8A3C00), canvasEnd: (0xFFE070, 0x6A0E1C), onCanvasLight: ink, secondary: (0.60, 0.73), track: (0.46, 0.57),
                        accent: (0x3124F6, 0xFFD23F), onAccent: (white, ink), panelAccent: (0x3124F6, 0xFFD23F),
                        attention: (ink, 0xFFE1CF), night: 0x24080A, nightAccent: 0xFFD23F,
                        series: ((0xC2410C, 0x0B7A50, 0x5B21B6), (0xFFE08A, 0x7DE3FF, 0xD9CCFF)))
        case .ember:
            return Spec(canvas: (0xFF5A1F, 0x9E1424), canvasEnd: (0xFF4F3A, 0x480826), onCanvasLight: ink, secondary: (0.77, 0.73), track: (0.56, 0.59),
                        accent: (ink, 0xFFE1CF), onAccent: (white, ink), panelAccent: (0xC2410C, 0xFF8A5B),
                        attention: (ink, 0xFFE1CF), night: 0x24040E, nightAccent: 0xFF8A5B,
                        series: ((white, 0x5A1A00, 0x2E0619), (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .jade:
            return Spec(canvas: (0x16C47F, 0x06684A), canvasEnd: (0x2DD3A0, 0x03292E), onCanvasLight: ink, secondary: (0.66, 0.78), track: (0.50, 0.60),
                        accent: (ink, 0xB8FFDC), onAccent: (white, ink), panelAccent: (0x0B7A50, 0x5BE3A9),
                        attention: (ink, 0xFFFFFF), night: 0x021E1C, nightAccent: 0x5BE3A9,
                        series: ((0x5A1A00, 0x03281A, 0x5B21B6), (0xFFE08A, 0x7DE3FF, 0xC7B8FF)))
        case .berry:
            return Spec(canvas: (0xC2106A, 0x9A0C5E), canvasEnd: (0xA60D78, 0x48105E), onCanvasLight: white, secondary: (0.85, 0.74), track: (0.63, 0.60),
                        accent: (0xA6FFD9, 0xA6FFD9), onAccent: (ink, ink), panelAccent: (0xC2106A, 0xFF8EC0),
                        attention: (0xFFE08A, 0xFFC4A3), night: 0x22062A, nightAccent: 0xFF8EC0,
                        series: ((0xFFC4A3, 0x7DE3FF, 0xFFE08A), (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .lagoon:
            return Spec(canvas: (0x0E6B73, 0x0A5A68), canvasEnd: (0x0B5866, 0x0A1E46), onCanvasLight: white, secondary: (0.80, 0.72), track: (0.55, 0.55),
                        accent: (0xFFB59A, 0xFFB59A), onAccent: (ink, ink), panelAccent: (0x0E6B73, 0x6FD8D2),
                        attention: (0xFFE08A, 0xFFE08A), night: 0x02142A, nightAccent: 0x6FD8D2,
                        series: ((0xFFE08A, 0x7DE3FF, 0xC7B8FF), (0xFFE08A, 0x7DE3FF, 0xC7B8FF)))
        case .peach:
            return Spec(canvas: (0xFFB38A, 0x8A2438), canvasEnd: (0xFF8FC0, 0x2E0E32), onCanvasLight: ink, secondary: (0.66, 0.69), track: (0.50, 0.54),
                        accent: (ink, 0xFFB08A), onAccent: (white, ink), panelAccent: (0xC2410C, 0xFF9A62),
                        attention: (ink, 0xFFE08A), night: 0x1E0820, nightAccent: 0xFFB08A,
                        series: (deepSeries, (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .mint:
            return Spec(canvas: (0x6FEFB8, 0x07584C), canvasEnd: (0x7DD3FF, 0x0A2A5C), onCanvasLight: ink, secondary: (0.62, 0.69), track: (0.48, 0.54),
                        accent: (ink, 0x7DF0C0), onAccent: (white, ink), panelAccent: (0x0B7A50, 0x5BE3A9),
                        attention: (ink, 0xFFC4A3), night: 0x041C24, nightAccent: 0x7DF0C0,
                        series: (deepSeries, (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .lavender:
            return Spec(canvas: (0xB8A3FF, 0x3C1C8E), canvasEnd: (0x9DC2FF, 0x15125A), onCanvasLight: ink, secondary: (0.67, 0.59), track: (0.51, 0.47),
                        accent: (ink, 0xC7B8FF), onAccent: (white, ink), panelAccent: (0x5B3DF5, 0xC7B8FF),
                        attention: (ink, 0xFFC4A3), night: 0x0E0C2E, nightAccent: 0xC7B8FF,
                        series: (deepSeries, (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .sky:
            return Spec(canvas: (0x7FCBFF, 0x0A4C60), canvasEnd: (0xB3A3FF, 0x0B2468), onCanvasLight: ink, secondary: (0.67, 0.64), track: (0.51, 0.50),
                        accent: (ink, 0x8AB4FF), onAccent: (white, ink), panelAccent: (0x1A5FE0, 0x8AB4FF),
                        attention: (ink, 0xFFC4A3), night: 0x081830, nightAccent: 0x8AB4FF,
                        series: (deepSeries, (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .lemon:
            return Spec(canvas: (0xFFE84A, 0x8A5000), canvasEnd: (0xFFB566, 0x6A1440), onCanvasLight: ink, secondary: (0.62, 0.80), track: (0.48, 0.61),
                        accent: (ink, 0xFFD23F), onAccent: (white, ink), panelAccent: (0xA34500, 0xFFD23F),
                        attention: (ink, 0xFFE1CF), night: 0x20080E, nightAccent: 0xFFD23F,
                        series: (deepSeries, (0xFFE08A, 0x7DE3FF, 0xD9CCFF)))
        case .rose:
            return Spec(canvas: (0xFF98C2, 0x8A0E4C), canvasEnd: (0xD7A0FF, 0x3A1268), onCanvasLight: ink, secondary: (0.65, 0.68), track: (0.50, 0.55),
                        accent: (ink, 0xFF8EC0), onAccent: (white, ink), panelAccent: (0xC2106A, 0xFF8EC0),
                        attention: (ink, 0xFFE08A), night: 0x1E0828, nightAccent: 0xFF8EC0,
                        series: (deepSeries, (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .sage:
            return Spec(canvas: (0xB6E38A, 0x145430), canvasEnd: (0x74E0C2, 0x0A3A3E), onCanvasLight: ink, secondary: (0.61, 0.66), track: (0.47, 0.51),
                        accent: (ink, 0xB8E6A0), onAccent: (white, ink), panelAccent: (0x3F6B2A, 0xA8D890),
                        attention: (ink, 0xFFC4A3), night: 0x061C14, nightAccent: 0xB8E6A0,
                        series: (deepSeries, (0xFFE08A, 0x7DE3FF, 0xC7B8FF)))
        case .sorbet:
            return Spec(canvas: (0xFF9B7D, 0x952F22), canvasEnd: (0xFFD95E, 0x34102E), onCanvasLight: ink, secondary: (0.65, 0.73), track: (0.50, 0.57),
                        accent: (ink, 0xFF9A7A), onAccent: (white, ink), panelAccent: (0xC4321C, 0xFF9A7A),
                        attention: (ink, 0xFFE08A), night: 0x1E0A14, nightAccent: 0xFF9A7A,
                        series: (deepSeries, (0xFFE08A, 0x7DE3FF, 0xD9CCFF)))
        case .midnight:
            return Spec(canvas: (0x111114, 0x000000), canvasEnd: (0x15132A, 0x0E0B26), onCanvasLight: white, secondary: (0.46, 0.53), track: (0.34, 0.43),
                        accent: (0xEEFF3A, 0xEEFF3A), onAccent: (ink, ink), panelAccent: (0x3124F6, 0xEEFF3A),
                        attention: (0xFFC4A3, 0xFFC4A3), night: 0x000000, nightAccent: 0xC7B8FF,
                        series: (brightSeries, brightSeries))
        }
    }
}

/// Space Grotesk (OFL), bundled in the app and the widget extension.
enum FormFont {
    static let regular = "SpaceGrotesk-Regular"
    static let medium = "SpaceGrotesk-Medium"
    static let semibold = "SpaceGrotesk-SemiBold"
    static let bold = "SpaceGrotesk-Bold"

    static func name(for weight: Font.Weight) -> String {
        switch weight {
        case .bold, .heavy, .black: bold
        case .semibold: semibold
        case .medium: medium
        default: regular
        }
    }

    /// Dynamic Type scaled Space Grotesk.
    static func font(_ weight: Font.Weight = .regular, size: CGFloat, relativeTo: Font.TextStyle = .body) -> Font {
        .custom(name(for: weight), size: size, relativeTo: relativeTo)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32, alpha: CGFloat = 1) {
        self.init(light: light, lightAlpha: alpha, dark: dark, darkAlpha: alpha)
    }

    init(light: UInt32, lightAlpha: CGFloat, dark: UInt32, darkAlpha: CGFloat) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
        #else
        self.init(red: Double((light >> 16) & 0xFF) / 255, green: Double((light >> 8) & 0xFF) / 255,
                  blue: Double(light & 0xFF) / 255, opacity: lightAlpha)
        #endif
    }

    init(hex: UInt32) { self.init(light: hex, dark: hex) }
}

/// The two stickers the app icons carry (`AppIconChoice`). The "form.logo" setting from the
/// old sticker picker is only read by onboarding, to match a first Classic icon to the first theme.
enum AppLogo: String, CaseIterable, Identifiable, Sendable {
    case strength, habits
    var id: String { rawValue }

    var title: String {
        switch self {
        case .strength: "Strength"
        case .habits: "Small steps"
        }
    }

    static let storageKey = "form.logo"

    static var current: AppLogo {
        ThemeID.defaults?.string(forKey: storageKey).flatMap(AppLogo.init(rawValue:)) ?? .strength
    }
}
