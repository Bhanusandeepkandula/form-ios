import SwiftUI
import WidgetKit
import FormCore

// FORM v4 look for the extension: the theme's canvas (`ThemeID.current.colors`, shared with the
// app through Platform/Shared/ThemeTokens.swift), Space Grotesk numerals, tall capsules.

/// The current theme, plus the dark-appearance accent for always-dark surfaces (the Dynamic
/// Island, StandBy without a background), where a light theme's ink accent would vanish.
struct WidgetTheme {
    let colors: ThemeColors

    static var current: WidgetTheme { WidgetTheme(colors: ThemeID.current.colors) }

    var canvas: Color { colors.canvas }
    var onCanvas: Color { colors.onCanvas }
    var accent: Color { colors.accent }
    var onAccent: Color { colors.onAccent }
    var night: Color { colors.night }
    var nightAccent: Color { colors.nightAccent }
    var accentOnDark: Color { Self.dark(colors.accent) }
    var onAccentOnDark: Color { Self.dark(colors.onAccent) }

    /// A dynamic colour pinned to its dark value.
    static func dark(_ color: Color) -> Color {
        var environment = EnvironmentValues()
        environment.colorScheme = .dark
        return Color(color.resolve(in: environment))
    }
}

enum WidgetPalette {
    /// The current theme's canvas, for container and activity backgrounds.
    static var canvas: Color { WidgetTheme.current.canvas }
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
    /// Measured minimum opacities (secondary text 4.5:1, muted bars 3:1) come with the theme.
    var ink2: Color { !isFullColor ? .secondary : hasBackground ? theme.colors.onCanvas2 : .white.opacity(0.72) }
    var ink3: Color { ink2 }
    var muted: Color { !isFullColor ? .primary.opacity(0.5) : hasBackground ? theme.colors.track : .white.opacity(0.5) }
    var track: Color { isFullColor ? ink.opacity(0.18) : .primary.opacity(0.2) }
    var accent: Color { !isFullColor ? .primary : hasBackground ? theme.accent : theme.accentOnDark }
    var onAccent: Color { hasBackground ? theme.onAccent : theme.onAccentOnDark }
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

/// Space Grotesk (`FormFont`, bundled with `UIAppFonts`), scaled with Dynamic Type. Falls back
/// to the system face if the font is missing from the extension.
enum WidgetFont {
    static func numeral(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        FormFont.font(.bold, size: size, relativeTo: style).monospacedDigit()
    }

    static func label(_ size: CGFloat = 13, weight: Font.Weight = .medium, relativeTo style: Font.TextStyle = .footnote) -> Font {
        FormFont.font(weight, size: size, relativeTo: style)
    }
}

extension Font {
    static var widgetNumeralLarge: Font { WidgetFont.numeral(34, relativeTo: .title) }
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
