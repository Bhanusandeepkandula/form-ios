import SwiftUI
import WidgetKit

// The widget collection's tile look: near-black tiles with a soft gradient and a faint glossy
// edge (one white variant), huge Space Grotesk numerals, small letter-spaced labels, one accent
// per widget and a faded poster numeral or symbol behind the content. Every view takes `GOColors`
// so accented and vibrant rendering hand colour back to the system.

/// One accent per widget, plus the small stat icon colours.
enum GOAccent {
    static let steps = Color(red: 1.00, green: 0.54, blue: 0.24)
    static let water = Color(red: 0.36, green: 0.56, blue: 1.00)
    static let food = Color(red: 0.24, green: 0.86, blue: 0.52)
    static let exercise = Color(red: 1.00, green: 0.36, blue: 0.54)
    static let sleep = Color(red: 0.64, green: 0.56, blue: 1.00)
    static let distance = Color(red: 1.00, green: 0.42, blue: 0.24)
    static let active = Color(red: 1.00, green: 0.80, blue: 0.24)
    static let energy = Color(red: 0.24, green: 0.85, blue: 0.96)

    /// The staircase chart: orange to pink to purple.
    static let stairs: [Color] = [Color(red: 1.00, green: 0.54, blue: 0.24),
                                  Color(red: 1.00, green: 0.31, blue: 0.60),
                                  Color(red: 0.61, green: 0.36, blue: 1.00)]

    static func of(_ tracker: WidgetTracker) -> Color {
        switch tracker {
        case .steps: steps
        case .water: water
        case .food: food
        case .exercise: exercise
        case .sleep: sleep
        }
    }
}

/// Colours that follow the rendering mode and the tile (dark by default, one white variant).
struct GOColors {
    let mode: WidgetRenderingMode
    var light = false

    var isFullColor: Bool { mode == .fullColor }
    var ink: Color { !isFullColor ? .primary : light ? Color(white: 0.07) : .white }
    /// White at 62 % on the darkest tile stop is about 7:1; black at 62 % on white about 6:1.
    var ink2: Color { !isFullColor ? .secondary : light ? Color(white: 0.07).opacity(0.62) : .white.opacity(0.62) }
    var track: Color { !isFullColor ? .primary.opacity(0.2) : light ? .black.opacity(0.08) : .white.opacity(0.13) }
    var poster: Color { !isFullColor ? .primary.opacity(0.08) : light ? .black.opacity(0.05) : .white.opacity(0.06) }

    /// An accent in full colour, the system's accent group otherwise (pair with `widgetAccentable`).
    func tint(_ color: Color) -> Color { isFullColor ? color : .primary }
}

struct GOColorReader<Content: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    var light = false
    @ViewBuilder let content: (GOColors) -> Content

    var body: some View { content(GOColors(mode: mode, light: light)) }
}

/// The container background: a soft dark gradient, a glow of the widget's accent and a faint
/// glossy edge. `light` is the white variant.
struct GOTile: View {
    var glow: Color? = nil
    var light = false

    var body: some View {
        ZStack {
            LinearGradient(colors: light ? [.white, Color(white: 0.93)]
                                         : [Color(red: 0.15, green: 0.15, blue: 0.17), Color(red: 0.04, green: 0.04, blue: 0.05)],
                           startPoint: .top, endPoint: .bottom)
            if let glow, !light {
                RadialGradient(colors: [glow.opacity(0.32), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 260)
            }
            ContainerRelativeShape()
                .strokeBorder(LinearGradient(colors: [.white.opacity(light ? 0.9 : 0.22), .white.opacity(0.02), .white.opacity(light ? 0.4 : 0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
    }
}

/// Small letter-spaced uppercase label: "STEPS", "STEPS • WEEK".
struct GOLabel: View {
    let text: String
    let colors: GOColors
    var size: CGFloat = 10

    var body: some View {
        Text(text.uppercased())
            .font(WidgetFont.label(size, weight: .semibold, relativeTo: .caption2))
            .tracking(size * 0.22)
            .foregroundStyle(colors.ink2)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// The huge chunky numeral.
struct GONumeral: View {
    let text: String
    let size: CGFloat
    let colors: GOColors

    var body: some View {
        Text(text)
            .font(WidgetFont.numeral(size))
            .kerning(-size * 0.02)
            .foregroundStyle(colors.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .contentTransition(.numericText())
    }
}

/// A faded numeral or symbol behind the content, for the poster feel. Never read aloud.
struct GOPoster: View {
    var text: String? = nil
    var symbol: String? = nil
    var size: CGFloat = 150
    let colors: GOColors

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.8, weight: .black))
            } else {
                Text(text ?? "").font(WidgetFont.numeral(size)).kerning(-size * 0.04)
            }
        }
        .foregroundStyle(colors.poster)
        .lineLimit(1)
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// A small coloured icon with a value and a label, for the stat rows.
struct GOStat: View {
    let symbol: String
    let value: String
    var unit: String = ""
    let label: String
    let color: Color
    let colors: GOColors

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(colors.tint(color))
                    .widgetAccentable()
                Text(value)
                    .font(WidgetFont.numeral(16, relativeTo: .subheadline))
                    .foregroundStyle(colors.light ? colors.ink : colors.tint(color))
                if !unit.isEmpty {
                    Text(unit).font(WidgetFont.label(11, weight: .semibold)).foregroundStyle(colors.light ? colors.ink2 : colors.tint(color))
                }
            }
            Text(label).font(WidgetFont.label(10, relativeTo: .caption2)).foregroundStyle(colors.ink2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value) \(unit)")
    }
}

/// A progress ring on a faint track.
struct GORing: View {
    let fraction: Double?
    let color: Color
    let colors: GOColors
    var width: CGFloat = 9

    var body: some View {
        ZStack {
            Circle().stroke(colors.track, lineWidth: width)
            if let f = fraction, f > 0 {
                Circle()
                    .trim(from: 0, to: min(f, 1))
                    .stroke(colors.tint(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
        }
        .padding(width / 2)
        .accessibilityHidden(true)
    }
}

/// A tall capsule filled from the bottom: the fill gauge.
struct GOCapsuleGauge: View {
    let fraction: Double?
    let color: Color
    let colors: GOColors

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().fill(colors.track)
                if let f = fraction, f > 0 {
                    Capsule()
                        .fill(colors.tint(color))
                        .frame(height: max(geo.size.width, geo.size.height * CGFloat(min(f, 1))))
                        .widgetAccentable()
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A short horizontal capsule bar.
struct GOBar: View {
    let fraction: Double?
    let color: Color
    let colors: GOColors
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(colors.track)
                if let f = fraction, f > 0 {
                    Capsule()
                        .fill(colors.tint(color))
                        .frame(width: max(height, geo.size.width * CGFloat(min(f, 1))))
                        .widgetAccentable()
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A bar whose top slopes up to the right, so a row of them reads as a staircase.
struct StairShape: Shape {
    /// Height of the left edge as a share of the right edge.
    var lean: CGFloat = 0.55

    func path(in rect: CGRect) -> Path {
        let r = min(4, rect.width / 4, rect.height / 4)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - rect.height * lean + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY - rect.height * lean),
                       control: CGPoint(x: rect.minX, y: rect.maxY - rect.height * lean))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Seven days as a staircase in the orange-pink-purple gradient. Missing days are dashed stubs.
struct StaircaseBars: View {
    let values: [Double?]
    /// The top of the scale (usually the goal or the best day).
    let top: Double
    let colors: GOColors
    var spacing: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            ZStack(alignment: .bottom) {
                bars(height: height, missing: false)
                    .foregroundStyle(colors.isFullColor
                                     ? AnyShapeStyle(LinearGradient(colors: GOAccent.stairs, startPoint: .leading, endPoint: .trailing))
                                     : AnyShapeStyle(Color.primary))
                    .widgetAccentable()
                bars(height: height, missing: true)
                    .foregroundStyle(colors.track)
            }
        }
        .accessibilityHidden(true)
    }

    private func bars(height: CGFloat, missing: Bool) -> some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                if let value, !missing {
                    StairShape().frame(height: max(10, height * CGFloat(min(value / max(top, 1), 1))))
                } else if value == nil, missing {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .frame(height: 10)
                } else {
                    Color.clear.frame(height: 10)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

/// A tick ruler from 0 to the goal; ticks up to the value stand tall and bright.
struct TickRuler: View {
    let fraction: Double?
    let goal: Double
    let color: Color
    let colors: GOColors
    var ticks = 48

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(0...4, id: \.self) { i in
                    Text(i == 0 ? "0" : WidgetFormat.compactThousands(goal * Double(i) / 4))
                        .font(WidgetFont.label(9, weight: .semibold, relativeTo: .caption2))
                        .foregroundStyle(colors.ink2)
                        .frame(maxWidth: .infinity, alignment: i == 0 ? .leading : i == 4 ? .trailing : .center)
                }
            }
            GeometryReader { geo in
                let filled = Int((Double(ticks) * min(max(fraction ?? 0, 0), 1)).rounded())
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<ticks, id: \.self) { i in
                        let on = i < filled
                        Capsule()
                            .fill(on ? colors.tint(color) : colors.track)
                            .frame(width: 2, height: on ? geo.size.height : (i % 6 == 0 ? geo.size.height * 0.45 : geo.size.height * 0.25))
                            .frame(maxWidth: .infinity)
                            .widgetAccentable(on)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A grid of dots filling in order: glasses of water, streak days, goal percent.
struct DotGrid: View {
    let filled: Int
    let total: Int
    let columns: Int
    let color: Color
    let colors: GOColors
    var dot: CGFloat = 14
    var spacing: CGFloat = 6

    var body: some View {
        let rows = max(1, Int((Double(total) / Double(columns)).rounded(.up)))
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(0..<columns, id: \.self) { col in
                        let i = row * columns + col
                        if i < total {
                            Circle()
                                .fill(i < filled ? colors.tint(color) : colors.track)
                                .frame(width: dot, height: dot)
                                .widgetAccentable(i < filled)
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Missing data, still on a designed tile: the faded symbol, the label, a big dash and "Open FORM".
struct GOEmpty: View {
    let symbol: String
    let label: String
    let color: Color
    var light = false

    var body: some View {
        GOColorReader(light: light) { colors in
            ZStack(alignment: .bottomTrailing) {
                GOPoster(symbol: symbol, size: 110, colors: colors).offset(x: 18, y: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: symbol)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(colors.tint(color))
                            .widgetAccentable()
                        GOLabel(text: label, colors: colors)
                    }
                    Spacer(minLength: 0)
                    GONumeral(text: WidgetFormat.dash, size: 52, colors: colors)
                    Text("Open FORM").font(WidgetFont.label(13, weight: .semibold)).foregroundStyle(colors.ink2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label.capitalized), no data yet. Open FORM.")
        }
    }
}

extension WidgetFormat {
    /// "2K", "7.5K" for ruler labels.
    static func compactThousands(_ value: Double) -> String {
        value >= 1000 ? (value / 1000).formatted(.number.precision(.fractionLength(0...1))) + "K" : number(value)
    }
}

extension View {
    /// Labels sample data wherever it appears.
    func goSampleTag(_ isDemo: Bool, light: Bool = false, alignment: Alignment = .topTrailing) -> some View {
        overlay(alignment: alignment) {
            if isDemo {
                GOColorReader(light: light) { colors in
                    Text("Sample")
                        .font(WidgetFont.label(10, weight: .semibold, relativeTo: .caption2))
                        .foregroundStyle(colors.ink2)
                        .accessibilityLabel("Sample data")
                }
            }
        }
    }
}
