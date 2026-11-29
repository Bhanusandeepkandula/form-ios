import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Theme tokens shared by the app and the widget extension (V4_BRIEF §2.1, §4.1).
// Every pair below was measured for WCAG contrast; keep the values and the minimum opacities.

enum ThemeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case cobalt, daylight, ember, jade, berry, midnight

    var id: String { rawValue }

    static let appGroup = "group.app.form.coach"
    static let storageKey = "form.theme"

    var displayName: String {
        switch self {
        case .cobalt: "Cobalt"
        case .daylight: "Daylight"
        case .ember: "Ember"
        case .jade: "Jade"
        case .berry: "Berry"
        case .midnight: "Midnight"
        }
    }

    /// nil means the primary icon (Cobalt, Strength).
    var alternateIconName: String? { alternateIconName(logo: .current) }

    func alternateIconName(logo: AppLogo) -> String? {
        switch logo {
        case .strength: self == .cobalt ? nil : "AppIcon-\(displayName)"
        case .habits: "AppIcon-Habits-\(displayName)"
        }
    }

    var previewImageName: String { previewImageName(logo: .current) }

    func previewImageName(logo: AppLogo) -> String {
        logo == .strength ? "IconPreview/\(displayName)" : "IconPreview/Habits-\(displayName)"
    }

    /// The persisted theme (App Group defaults, so widgets follow the app).
    static var current: ThemeID {
        defaults?.string(forKey: storageKey).flatMap(ThemeID.init(rawValue:)) ?? .cobalt
    }

    // UserDefaults is thread-safe; one instance avoids re-opening the suite on every Palette read.
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: appGroup)
}

/// Resolved colours for one theme. Every value is a light/dark dynamic colour.
struct ThemeColors: Sendable {
    // Canvas: the saturated theme screen.
    let canvas: Color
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
        switch self {
        case .cobalt:
            return Spec(canvas: (0x3124F6, 0x2419D6), onCanvasLight: white, secondary: (0.72, 0.64), track: (0.52, 0.47),
                        accent: (0xEEFF3A, 0xEEFF3A), onAccent: (ink, ink), panelAccent: (0x3124F6, 0xEEFF3A),
                        attention: (0xFFC4A3, 0xFFC4A3), night: 0x100C52, nightAccent: 0xC7B8FF,
                        series: (brightSeries, brightSeries))
        case .daylight:
            return Spec(canvas: (0xEEF3FF, 0x0E1630), onCanvasLight: ink, secondary: (0.57, 0.46), track: (0.45, 0.34),
                        accent: (0x1A5FE0, 0x8AB4FF), onAccent: (white, ink), panelAccent: (0x1A5FE0, 0x8AB4FF),
                        attention: (0xBF3F0A, 0xFFC4A3), night: 0x0E1630, nightAccent: 0x8AB4FF,
                        series: ((0xC2410C, 0x0B7A50, 0x5B21B6), brightSeries))
        case .ember:
            return Spec(canvas: (0xFF5A1F, 0xA8360B), onCanvasLight: ink, secondary: (0.75, 0.77), track: (0.55, 0.55),
                        accent: (ink, 0xFFE1CF), onAccent: (white, ink), panelAccent: (0xC2410C, 0xFF8A5B),
                        attention: (ink, 0xFFE1CF), night: 0x2B0D04, nightAccent: 0xFF8A5B,
                        series: ((white, 0x5A1A00, 0x2E0619), brightSeries))
        case .jade:
            return Spec(canvas: (0x16C47F, 0x0B7A50), onCanvasLight: ink, secondary: (0.66, 0.88), track: (0.50, 0.61),
                        accent: (ink, 0xB8FFDC), onAccent: (white, ink), panelAccent: (0x0B7A50, 0x5BE3A9),
                        attention: (ink, 0xFFFFFF), night: 0x03281A, nightAccent: 0x5BE3A9,
                        series: ((0x5A1A00, 0x03281A, 0x5B21B6), (0xFFE08A, 0x7DE3FF, 0xC7B8FF)))
        case .berry:
            return Spec(canvas: (0xC2106A, 0x8E0B4D), onCanvasLight: white, secondary: (0.85, 0.65), track: (0.63, 0.48),
                        accent: (0xFFD3E8, 0xFFD3E8), onAccent: (ink, ink), panelAccent: (0xC2106A, 0xFF8EC0),
                        attention: (0xFFE08A, 0xFFC4A3), night: 0x2E0619, nightAccent: 0xFF8EC0,
                        series: ((0xFFC4A3, 0x7DE3FF, 0xFFE08A), (0xFFC4A3, 0x7DE3FF, 0xFFE08A)))
        case .midnight:
            return Spec(canvas: (0x111114, 0x000000), onCanvasLight: white, secondary: (0.45, 0.46), track: (0.33, 0.36),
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

/// Which sticker the app icon shows; the theme picks its background colour.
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
