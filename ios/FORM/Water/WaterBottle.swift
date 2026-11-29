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

/// The hero bottle: a glass body with a soft highlight, a ribbed cap, quarter ticks, and two
/// layers of water that spring up to `fraction` with a gentle wave. With Reduce Motion the
/// surface is flat and the fill fades instead of springing.
struct WaterBottle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double
    var waveAmplitude: CGFloat = 6

    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            let capH = geo.size.height * 0.08
            let bodyH = geo.size.height - capH - 2
            VStack(spacing: 2) {
                cap.frame(width: geo.size.width * 0.38, height: capH)
                ZStack {
                    BottleShape().fill(LinearGradient(colors: [Palette.onCanvas.opacity(0.24), Palette.onCanvas.opacity(0.08)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                    water(height: bodyH)
                        .clipShape(BottleShape())
                    // Glass highlight down the left wall.
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.onCanvas.opacity(0.5), Palette.onCanvas.opacity(0)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: geo.size.width * 0.07, height: bodyH * 0.6)
                        .offset(x: -geo.size.width * 0.3, y: bodyH * 0.06)
                    ticks
                    BottleShape().stroke(Palette.onCanvas.opacity(0.9), lineWidth: 3)
                }
                .frame(width: geo.size.width, height: bodyH)
            }
        }
        .aspectRatio(0.56, contentMode: .fit)
        .onAppear { fill(to: fraction) }
        .onChange(of: fraction) { _, value in fill(to: value) }
        .accessibilityHidden(true)
    }

    private var cap: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Palette.onVolt)
            .overlay {
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { _ in Capsule().fill(Palette.onCanvas.opacity(0.18)).frame(width: 1.5) }
                }
                .padding(.vertical, 4)
            }
    }

    /// The fill level animates the block's height; the timeline only moves the surface, so a
    /// running spring is never interrupted by the wave. A paler wave behind adds depth.
    private func water(height: CGFloat) -> some View {
        let amp = reduceMotion ? 0 : WaterWave.amplitude(waveAmplitude, level: fraction)
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let phase = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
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

    /// Quarter marks on the right wall.
    private var ticks: some View {
        GeometryReader { g in
            ForEach([0.25, 0.5, 0.75], id: \.self) { f in
                Capsule().fill(Palette.onCanvas.opacity(0.6))
                    .frame(width: 12, height: 2)
                    .position(x: g.size.width - max(16, g.size.width * 0.14), y: g.size.height * (1 - f))
            }
        }
    }

    private func fill(to value: Double) {
        let target = min(max(value, 0), 1)
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { shown = target }
    }
}
