import SwiftUI
import FormCore

enum Surface { case hero, sheet }

/// FORM's core metric bar (DESIGN.md §5.2): volt capsule for the actual value, hairline ticks
/// for what's left to the target, hatched for estimates, flare for anything past the upper target.
struct RulerGauge: View {
    let title: String
    let value: Double
    var estimatedPortion: Double = 0
    var planned: Double = 0
    let target: ValueRange
    let unit: String
    var surface: Surface = .sheet

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: Double = 0

    private var scaleMax: Double { max(target.upper * 1.15, value + planned, 1) }
    private var ink: Color { surface == .hero ? Palette.onHero : Palette.ink }
    private var subtle: Color { surface == .hero ? Palette.onHeroSecondary : Palette.inkTertiary }
    private var track: Color { surface == .hero ? Palette.heroTrack : Palette.hairline }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).textStyle(.label).foregroundStyle(subtle)
                Spacer()
                Text(statusText).textStyle(.caption).foregroundStyle(value > target.upper ? Palette.flare : subtle)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Numeral(value: Format.number(value), unit: unit, style: .numeralMedium, color: ink)
                Text("of \(Format.range(target.lower, target.upper))").textStyle(.caption).foregroundStyle(subtle)
            }
            scaleLabels
            GeometryReader { geo in bar(width: geo.size.width) }
                .frame(height: 26)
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
        if value > target.upper { return "\(Format.number(value - target.upper)) over" }
        if value >= target.lower { return "in range" }
        return "\(Format.number(target.lower - value)) to go"
    }

    private var accessibilityText: String {
        var parts = ["\(Format.number(value)) \(unit) of \(Format.range(target.lower, target.upper)) \(unit)", statusText]
        if estimatedPortion > 0 { parts.append("\(Format.number(estimatedPortion)) \(unit) estimated") }
        if planned > 0 { parts.append("\(Format.number(planned)) \(unit) planned, not eaten yet") }
        return parts.joined(separator: ", ")
    }

    private var scaleLabels: some View {
        let steps = 4
        return HStack {
            ForEach(0...steps, id: \.self) { i in
                Text(Format.compact(scaleMax * Double(i) / Double(steps)))
                    .textStyle(.caption)
                    .foregroundStyle(subtle)
                if i < steps { Spacer(minLength: 0) }
            }
        }
        .accessibilityHidden(true)
    }

    private func x(_ v: Double, _ width: CGFloat) -> CGFloat { CGFloat(min(v, scaleMax) / scaleMax) * width }

    @ViewBuilder
    private func bar(width: CGFloat) -> some View {
        let measured = max(0, value - estimatedPortion)
        let inRange = min(value, target.upper)
        ZStack(alignment: .leading) {
            // Ticks for the remaining distance.
            Canvas { ctx, size in
                let start = x(value, size.width) + 6
                var px = start
                while px < size.width {
                    let tall = Int((px - start) / 7) % 5 == 0
                    let h: CGFloat = tall ? size.height : size.height * 0.55
                    ctx.fill(Path(CGRect(x: px, y: (size.height - h) / 2, width: 2, height: h)), with: .color(track))
                    px += 7
                }
            }
            // Planned-but-not-eaten ghost.
            if planned > 0 {
                Capsule()
                    .strokeBorder(ink.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: x(value + planned, width))
            }
            // Volt fill (measured), hatched estimate, flare overflow.
            Capsule().fill(Palette.volt)
                .frame(width: max(0, x(min(measured, inRange), width) * progress))
            if estimatedPortion > 0 {
                Hatch(color: Palette.volt)
                    .clipShape(Capsule())
                    .frame(width: max(0, (x(inRange, width) - x(min(measured, inRange), width)) * progress))
                    .offset(x: x(min(measured, inRange), width) * progress)
            }
            if value > target.upper {
                Capsule().fill(Palette.flare)
                    .frame(width: max(0, (x(value, width) - x(target.upper, width)) * progress))
                    .offset(x: x(target.upper, width))
            }
            // Target bracket.
            targetMark.offset(x: x(target.lower, width) - 1)
            targetMark.offset(x: x(target.upper, width) - 1)
        }
    }

    private var targetMark: some View {
        Capsule().fill(ink).frame(width: 3, height: 34).offset(y: 0)
    }
}

/// 45° hatch used for estimated values (DESIGN.md §2 `estimate`).
struct Hatch: View {
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.opacity(0.35)))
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
        RulerGauge(title: "energy", value: 1420, estimatedPortion: 900, planned: 650, target: ValueRange(2200, 2400), unit: "kcal", surface: .hero)
            .padding().background(Palette.heroCanvas)
        RulerGauge(title: "protein", value: 96, target: ValueRange(120, 140), unit: "g")
        RulerGauge(title: "energy", value: 2610, target: ValueRange(2200, 2400), unit: "kcal")
    }
    .padding()
}
