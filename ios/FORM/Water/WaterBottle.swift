import SwiftUI

/// Water on the blue canvas reads as water: the move series colour (light cyan, 3:1 on canvas).
enum WaterTint {
    static var fill: Color { Palette.seriesMove }
    /// The bottom of the water, a deeper cyan for the gradient.
    static var deep: Color { Color(hex: 0x38B6E8) }
}

/// A block of water whose top edge is a gentle wave; the surface sits `amplitude` below the top
/// of the rect. The height of the block (set outside) is the fill level.
struct WaterWave: Shape {
    var phase: Double
    var amplitude: CGFloat

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let surface = r.minY + amplitude
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: surface))
        let steps = max(Int(r.width / 3), 8)
        for i in 0...steps {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(steps)
            let angle = Double(i) / Double(steps) * 2 * .pi * 1.2 + phase
            p.addLine(to: CGPoint(x: x, y: surface + amplitude * CGFloat(sin(angle))))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }

    /// Flattens the wave near empty and full, so it never spills past the bottle.
    static func amplitude(_ base: CGFloat, level: Double) -> CGFloat {
        base * CGFloat(min(max(min(level, 1 - level) * 4, 0), 1))
    }
}

/// The hero bottle in the chosen shape: a glass body with a soft highlight, a cap or lid, quarter
/// ticks, and two layers of water that spring up to `fraction` with a gentle wave. With Reduce
/// Motion the surface is flat and the fill fades instead of springing. Works on the canvas and on
/// white (strokes follow `tone.ink`).
struct WaterBottle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.surfaceTone) private var tone
    var style: WaterBottleStyle = .squareBottle
    let fraction: Double
    var waveAmplitude: CGFloat = 6

    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let span = style.waterSpan, xs = style.bodySpanX
            let outline = WaterBottlePart(style: style, part: .body)
            ZStack(alignment: .topLeading) {
                outline.fill(LinearGradient(colors: [tone.ink.opacity(0.24), tone.ink.opacity(0.08)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                water(height: h * (span.upperBound - span.lowerBound))
                    .padding(.bottom, h * (1 - span.upperBound))
                    .frame(width: w, height: h)
                    .clipShape(outline)
                // Glass highlight down the left wall.
                Capsule()
                    .fill(LinearGradient(colors: [tone.ink.opacity(0.5), tone.ink.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: max(w * 0.05, 3), height: h * (span.upperBound - span.lowerBound) * 0.55)
                    .offset(x: w * (xs.lowerBound + 0.06), y: h * (span.lowerBound + 0.08))
                // Quarter marks on the right wall.
                ForEach([0.25, 0.5, 0.75], id: \.self) { f in
                    Capsule().fill(tone.ink.opacity(0.6))
                        .frame(width: max(w * 0.08, 6), height: 2)
                        .position(x: w * (xs.upperBound - 0.1),
                                  y: h * (span.upperBound - (span.upperBound - span.lowerBound) * f))
                }
                WaterBottlePart(style: style, part: .handle)
                    .stroke(tone.ink.opacity(0.9), style: StrokeStyle(lineWidth: max(w * 0.05, 2), lineCap: .round))
                WaterBottlePart(style: style, part: .cap).fill(tone == .panel ? tone.ink : Palette.onVolt)
                WaterBottlePart(style: style, part: .cap).stroke(tone.ink.opacity(0.9), lineWidth: max(w * 0.012, 1.5))
                outline.stroke(tone.ink.opacity(0.9), lineWidth: max(w * 0.02, 1.5))
            }
        }
        .aspectRatio(style.aspect, contentMode: .fit)
        .onAppear { fill(to: fraction) }
        .onChange(of: fraction) { _, value in fill(to: value) }
        .accessibilityHidden(true)
    }

    /// The fill level animates the block's height; the timeline only moves the surface, so a
    /// running spring is never interrupted by the wave. A paler wave behind adds depth.
    private func water(height: CGFloat) -> some View {
        let still = reduceMotion || waveAmplitude == 0
        let amp = still ? 0 : WaterWave.amplitude(waveAmplitude, level: fraction)
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { context in
            let phase = still ? 0 : context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 2 * .pi / 1.4) * 1.4
            ZStack {
                WaterWave(phase: -phase * 0.8 + 1.7, amplitude: amp)
                    .fill(WaterTint.fill.opacity(0.5))
                WaterWave(phase: phase, amplitude: amp)
                    .fill(LinearGradient(colors: [WaterTint.fill, WaterTint.deep], startPoint: .top, endPoint: .bottom))
                    .padding(.top, amp * 0.6)
            }
        }
        .frame(height: shown > 0 ? height * shown + amp : 0)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func fill(to value: Double) {
        let target = min(max(value, 0), 1)
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { shown = target }
    }
}
