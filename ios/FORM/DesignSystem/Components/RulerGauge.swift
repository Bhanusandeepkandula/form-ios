import SwiftUI
import FormCore

/// FORM's core metric bar (DESIGN.md §5.2): accent capsule for what's eaten, hatched for the
/// estimated part, dashed outline for what's planned, ticks for what's left, brackets for the
/// target range, attention colour past the upper bound.
struct RulerGauge: View {
    let title: String
    let value: Double
    var estimatedPortion: Double = 0
    var planned: Double = 0
    let target: ValueRange
    let unit: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: Double = 0

    private var scaleMax: Double { max(target.upper * 1.15, value + planned, 1) }
    private var isOver: Bool { value > target.upper }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).textStyle(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Text(statusText)
                    .textStyle(.footnote)
                    .foregroundStyle(isOver ? Palette.attention : Palette.inkSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Numeral(value: Format.number(value), unit: unit, style: .numeralMedium)
                Text("of \(Format.range(target.lower, target.upper))")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            GeometryReader { geo in bar(width: geo.size.width) }
                .frame(height: 22)
                .padding(.vertical, 5)
        }
        .onAppear { withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { progress = 1 } }
        .onChange(of: value) { _, _ in
            progress = reduceMotion ? 1 : 0.92
            withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { progress = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityText)
    }

    private var statusText: String {
        if isOver { return "\(Format.number(value - target.upper)) over" }
        if value >= target.lower { return "In range" }
        return "\(Format.number(target.lower - value)) to go"
    }

    private var accessibilityText: String {
        var parts = ["\(Format.number(value)) \(unit) of \(Format.range(target.lower, target.upper)) \(unit)", statusText]
        if estimatedPortion > 0 { parts.append("\(Format.number(estimatedPortion)) \(unit) estimated") }
        if planned > 0 { parts.append("\(Format.number(planned)) \(unit) planned, not eaten yet") }
        return parts.joined(separator: ", ")
    }

    private func x(_ v: Double, _ width: CGFloat) -> CGFloat { CGFloat(min(v, scaleMax) / scaleMax) * width }

    @ViewBuilder
    private func bar(width: CGFloat) -> some View {
        let measured = max(0, value - estimatedPortion)
        let inRange = min(value, target.upper)
        ZStack(alignment: .leading) {
            Canvas { ctx, size in
                let start = x(value, size.width) + 6
                var px = start
                var i = 0
                while px < size.width {
                    let h: CGFloat = i % 5 == 0 ? size.height : size.height * 0.5
                    ctx.fill(Path(roundedRect: CGRect(x: px, y: (size.height - h) / 2, width: 2, height: h), cornerRadius: 1),
                             with: .color(Palette.hairline))
                    px += 7
                    i += 1
                }
            }
            if planned > 0 {
                Capsule()
                    .strokeBorder(Palette.inkTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: x(value + planned, width))
            }
            Capsule().fill(Palette.accent)
                .frame(width: max(0, x(min(measured, inRange), width) * progress))
            if estimatedPortion > 0 {
                Hatch(color: Palette.accent)
                    .clipShape(Capsule())
                    .frame(width: max(0, (x(inRange, width) - x(min(measured, inRange), width)) * progress))
                    .offset(x: x(min(measured, inRange), width) * progress)
            }
            if isOver {
                Capsule().fill(Palette.attention)
                    .frame(width: max(0, (x(value, width) - x(target.upper, width)) * progress))
                    .offset(x: x(target.upper, width))
            }
            targetMark.offset(x: x(target.lower, width) - 1.5)
            targetMark.offset(x: x(target.upper, width) - 1.5)
        }
    }

    private var targetMark: some View {
        Capsule().fill(Palette.ink).frame(width: 3, height: 32)
    }
}

/// 45° hatch used for estimated values.
struct Hatch: View {
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.opacity(0.3)))
            var x: CGFloat = -size.height
            while x < size.width {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                ctx.stroke(p, with: .color(color), lineWidth: 2.5)
                x += 7
            }
        }
    }
}

#Preview("RulerGauge") {
    VStack(spacing: 32) {
        RulerGauge(title: "Energy", value: 1420, estimatedPortion: 210, planned: 620, target: ValueRange(2200, 2400), unit: "kcal")
        RulerGauge(title: "Protein", value: 96, target: ValueRange(120, 140), unit: "g")
        RulerGauge(title: "Energy", value: 2610, target: ValueRange(2200, 2400), unit: "kcal")
    }
    .padding()
    .background(Palette.canvas)
}
