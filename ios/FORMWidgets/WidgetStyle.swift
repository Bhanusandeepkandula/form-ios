import SwiftUI
import UIKit
import WidgetKit
import FormCore

// FORM v4 look for the extension: the theme's canvas, Space Grotesk numerals, tall capsules.
// DesignSystem lives in the app target, so the measured theme table (V4_BRIEF §2.1) is restated
// here, keyed by `ThemeID` (Platform/Shared/ThemeTokens.swift) so it follows the app's choice.

struct WidgetTheme {
    let canvas: Color
    let onCanvas: Color
    /// Accent drawn on the canvas, and the text on it.
    let accent: Color
    let onAccent: Color
    /// The accent for always-dark surfaces: the Dynamic Island, StandBy without a background.
    let accentOnDark: Color
    /// Measured minimum opacities of `onCanvas` for secondary text (4.5:1) and muted bars (3:1),
    /// the higher of light and dark.
    let secondary: Double
    let muted: Double
    let night: Color
    let nightAccent: Color

    static var current: WidgetTheme { ThemeID.current.widget }
}

extension ThemeID {
    var widget: WidgetTheme {
        let ink: UInt32 = 0x0B0A1F, white: UInt32 = 0xFFFFFF
        let d = WidgetPalette.dynamic, h = WidgetPalette.hex
        switch self {
        case .cobalt:
            return WidgetTheme(canvas: d(0x3124F6, 0x2419D6), onCanvas: h(white), accent: h(0xEEFF3A), onAccent: h(ink),
                               accentOnDark: h(0xEEFF3A), secondary: 0.72, muted: 0.52, night: h(0x100C52), nightAccent: h(0xC7B8FF))
        case .daylight:
            return WidgetTheme(canvas: d(0xEEF3FF, 0x0E1630), onCanvas: d(ink, white), accent: d(0x1A5FE0, 0x8AB4FF),
                               onAccent: d(white, ink), accentOnDark: h(0x8AB4FF), secondary: 0.57, muted: 0.45,
                               night: h(0x0E1630), nightAccent: h(0x8AB4FF))
        case .ember:
            return WidgetTheme(canvas: d(0xFF5A1F, 0xA8360B), onCanvas: d(ink, white), accent: d(ink, 0xFFE1CF),
                               onAccent: d(white, ink), accentOnDark: h(0xFFE1CF), secondary: 0.77, muted: 0.55,
                               night: h(0x2B0D04), nightAccent: h(0xFF8A5B))
        case .jade:
            return WidgetTheme(canvas: d(0x16C47F, 0x0B7A50), onCanvas: d(ink, white), accent: d(ink, 0xB8FFDC),
                               onAccent: d(white, ink), accentOnDark: h(0xB8FFDC), secondary: 0.88, muted: 0.61,
                               night: h(0x03281A), nightAccent: h(0x5BE3A9))
        case .berry:
            return WidgetTheme(canvas: d(0xC2106A, 0x8E0B4D), onCanvas: h(white), accent: h(0xFFD3E8), onAccent: h(ink),
                               accentOnDark: h(0xFFD3E8), secondary: 0.85, muted: 0.63, night: h(0x2E0619), nightAccent: h(0xFF8EC0))
        case .midnight:
            return WidgetTheme(canvas: d(0x111114, 0x000000), onCanvas: h(white), accent: h(0xEEFF3A), onAccent: h(ink),
                               accentOnDark: h(0xEEFF3A), secondary: 0.46, muted: 0.36, night: h(0x000000), nightAccent: h(0xC7B8FF))
        }
    }
}

enum WidgetPalette {
    /// The current theme's canvas, for container and activity backgrounds.
    static var canvas: Color { WidgetTheme.current.canvas }
    /// White on any night canvas: secondary text at 0.47 or more (measured).
    static let nightSecondary = 0.72

    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Colours that follow the rendering mode. Full colour uses the theme; accented and vibrant
/// modes hand content to the system (progress goes in the accent group). Without the container
/// background (StandBy) text turns white, because a light theme's ink would vanish on black.
struct WidgetColors {
    let mode: WidgetRenderingMode
    var hasBackground: Bool = true
    var theme: WidgetTheme = .current

    var isFullColor: Bool { mode == .fullColor }
    var ink: Color { !isFullColor ? .primary : hasBackground ? theme.onCanvas : .white }
    var ink2: Color { isFullColor ? ink.opacity(theme.secondary) : .secondary }
    var ink3: Color { ink2 }
    var muted: Color { isFullColor ? ink.opacity(theme.muted) : .primary.opacity(0.5) }
    var track: Color { isFullColor ? ink.opacity(0.18) : .primary.opacity(0.2) }
    var accent: Color { !isFullColor ? .primary : hasBackground ? theme.accent : theme.accentOnDark }
    var onAccent: Color { isFullColor && hasBackground ? theme.onAccent : .black }
    var progress: Color { accent }
}

/// Reads the two environment values every widget view needs.
struct WidgetColorReader<Content: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasBackground
    @ViewBuilder let content: (WidgetColors) -> Content

    var body: some View { content(WidgetColors(mode: mode, hasBackground: hasBackground)) }
}

enum WidgetFormat {
    /// Missing values show this, never a zero.
    static let dash = "\u{2013}"

    static func number(_ value: Double, decimals: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic))
    }

    static func compact(_ value: Double) -> String {
        value >= 10_000 ? (value / 1000).formatted(.number.precision(.fractionLength(1))) + "k" : number(value)
    }

    /// En dash for ranges (2,200–2,400).
    static func range(_ r: ValueRange, decimals: Int = 0) -> String {
        r.lower == r.upper ? number(r.lower, decimals: decimals) : "\(number(r.lower, decimals: decimals))–\(number(r.upper, decimals: decimals))"
    }

    /// "7h 22m".
    static func duration(minutes: Double) -> String {
        Duration.seconds(max(0, minutes) * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// Locale units: km or mi.
    static func distance(meters: Double) -> String {
        Measurement(value: max(0, meters), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}

/// Space Grotesk (bundled, `UIAppFonts`), scaled with Dynamic Type. Falls back to the system
/// face if the font is missing from the extension.
enum WidgetFont {
    static func numeral(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .custom("SpaceGrotesk-Bold", size: size, relativeTo: style).monospacedDigit()
    }

    static func label(_ size: CGFloat = 13, weight: Font.Weight = .medium, relativeTo style: Font.TextStyle = .footnote) -> Font {
        let name = switch weight {
        case .bold, .heavy, .black: "SpaceGrotesk-Bold"
        case .semibold: "SpaceGrotesk-SemiBold"
        case .medium: "SpaceGrotesk-Medium"
        default: "SpaceGrotesk-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }
}

extension Font {
    static var widgetNumeralLarge: Font { WidgetFont.numeral(34, relativeTo: .title) }
    static var widgetNumeral: Font { WidgetFont.numeral(22, relativeTo: .title3) }
    static var widgetUnit: Font { WidgetFont.label(13, weight: .medium) }
}

/// A capsule filled from the leading edge, accent on a faint track.
struct CapsuleProgress: View {
    let fraction: Double?
    let colors: WidgetColors
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(colors.track)
                if let f = fraction, f > 0 {
                    Capsule().fill(colors.accent)
                        .frame(width: max(height, geo.size.width * CGFloat(min(f, 1))))
                        .widgetAccentable()
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A tall capsule filled from the bottom: GO-style bar. A nil value shows the empty track.
struct TallCapsule: View {
    let fraction: Double?
    let fill: Color
    let colors: WidgetColors

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().fill(colors.track)
                if let f = fraction, f > 0 {
                    Capsule().fill(fill)
                        .frame(height: max(geo.size.width, geo.size.height * CGFloat(min(f, 1))))
                        .widgetAccentable()
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Symbol and name in the corner of every tracker widget.
struct WidgetHeader: View {
    let symbol: String
    let title: String
    var isDemo = false
    let colors: WidgetColors

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(colors.accent)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(title).font(WidgetFont.label(14, weight: .semibold, relativeTo: .subheadline)).foregroundStyle(colors.ink)
            Spacer(minLength: 0)
            if isDemo { WidgetDemoTag() }
        }
        .lineLimit(1)
    }
}

/// Labels sample data wherever it appears.
struct WidgetDemoTag: View {
    var body: some View {
        WidgetColorReader { colors in
            Text("Sample")
                .font(WidgetFont.label(11))
                .foregroundStyle(colors.ink2)
                .accessibilityLabel("Sample data")
        }
    }
}

/// Shown when the app hasn't written a snapshot (first run, App Group missing).
struct WidgetMessage: View {
    var symbol: String = "sparkles"
    let title: String
    let message: String

    var body: some View {
        WidgetColorReader { colors in
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(colors.accent)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(title).font(WidgetFont.label(17, weight: .semibold, relativeTo: .headline)).foregroundStyle(colors.ink)
                Text(message).font(WidgetFont.label(13, weight: .regular)).foregroundStyle(colors.ink2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
