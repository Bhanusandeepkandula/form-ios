import SwiftUI
import UIKit
import WidgetKit
import FormCore

// FORM's palette for the extension. DesignSystem lives in the app target, so the few colours
// widgets need are restated here (DESIGN.md v3 values).

enum WidgetPalette {
    static var canvas: Color { dynamic(light: 0x3124F6, dark: 0x2419D6) }
    static var canvasTrack: Color { dynamic(light: 0x5A63F6, dark: 0x4A4FE6) }
    static var volt: Color { hex(0xEEFF3A) }
    static var onVolt: Color { hex(0x0B0A1F) }
    static var attention: Color { hex(0xFFC4A3) }

    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Colours that follow the widget rendering mode. Full colour uses the palette; accented and
/// vibrant modes hand content to the system (progress goes in the accent group).
struct WidgetColors {
    let mode: WidgetRenderingMode

    var isFullColor: Bool { mode == .fullColor }
    var ink: Color { isFullColor ? .white : .primary }
    var ink2: Color { isFullColor ? .white.opacity(0.8) : .secondary }
    var ink3: Color { isFullColor ? .white.opacity(0.72) : .secondary }
    var progress: Color { isFullColor ? WidgetPalette.volt : .primary }
    var track: Color { isFullColor ? WidgetPalette.canvasTrack : Color.primary.opacity(0.22) }
    var attention: Color { isFullColor ? WidgetPalette.attention : .primary }
}

enum WidgetFormat {
    static func number(_ value: Double, decimals: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic))
    }

    static func compact(_ value: Double) -> String {
        value >= 1000 ? (value / 1000).formatted(.number.precision(.fractionLength(1))) + "k" : number(value)
    }

    /// En dash for ranges (2,200–2,400).
    static func range(_ r: ValueRange, decimals: Int = 0) -> String {
        r.lower == r.upper ? number(r.lower, decimals: decimals) : "\(number(r.lower, decimals: decimals))–\(number(r.upper, decimals: decimals))"
    }
}

extension Font {
    static var widgetNumeralLarge: Font { .system(.title, design: .rounded, weight: .semibold).monospacedDigit() }
    static var widgetNumeral: Font { .system(.title3, design: .rounded, weight: .semibold).monospacedDigit() }
    static var widgetUnit: Font { .system(.footnote, design: .rounded, weight: .medium) }
}

/// The RulerGauge idea at widget size: eaten (solid), estimated part (lighter), planned (outline),
/// target range brackets, and the part past the upper bound in the attention colour.
struct WidgetRuler: View {
    @Environment(\.widgetRenderingMode) private var mode
    let value: Double
    var estimated: Double = 0
    var planned: Double = 0
    let target: ValueRange
    var height: CGFloat = 10

    var body: some View {
        let colors = WidgetColors(mode: mode)
        GeometryReader { geo in
            let w = geo.size.width
            let scale = max(target.upper * 1.15, value + planned, 1)
            let x: (Double) -> CGFloat = { CGFloat(min(max($0 / scale, 0), 1)) * w }
            let solid = max(0, value - estimated)
            let within = min(value, target.upper)
            ZStack(alignment: .leading) {
                Capsule().fill(colors.track)
                if planned > 0 {
                    Capsule()
                        .strokeBorder(colors.ink3, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .frame(width: max(height, x(value + planned)))
                }
                Capsule().fill(colors.progress.opacity(0.55))
                    .frame(width: value > 0 ? max(height, x(within)) : 0)
                    .widgetAccentable()
                Capsule().fill(colors.progress)
                    .frame(width: solid > 0 ? max(height, x(min(solid, within))) : 0)
                    .widgetAccentable()
                if value > target.upper {
                    Capsule().fill(colors.attention)
                        .frame(width: max(height, x(value) - x(target.upper)))
                        .offset(x: x(target.upper))
                }
                bracket.offset(x: x(target.lower) - 1)
                bracket.offset(x: x(target.upper) - 1)
            }
        }
        .frame(height: height + 6)
        .accessibilityHidden(true)
    }

    private var bracket: some View {
        Rectangle().fill(WidgetColors(mode: mode).ink).frame(width: 2, height: height + 6)
    }
}

/// Labels sample data wherever it appears.
struct WidgetDemoTag: View {
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        Text("Sample data")
            .font(.caption2.weight(.medium))
            .foregroundStyle(WidgetColors(mode: mode).ink2)
    }
}

/// Shown when the app hasn't written a snapshot (first run, App Group missing) or the
/// snapshot is from an earlier day.
struct WidgetMessage: View {
    @Environment(\.widgetRenderingMode) private var mode
    let title: String
    let message: String

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).foregroundStyle(colors.ink)
            Text(message).font(.footnote).foregroundStyle(colors.ink2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
