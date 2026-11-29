import SwiftUI

/// Water on the blue canvas reads as water: the move series colour (light cyan, 3:1 on canvas).
enum WaterTint {
    static var fill: Color { Palette.seriesMove }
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

/// The hero bottle: outline, quarter ticks, and water that springs up to `fraction`. The surface
/// moves gently; with Reduce Motion the surface is flat and the fill fades instead of springing.
struct WaterBottle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double
    var lineWidth: CGFloat = 3
    var showsTicks = true
    var waveAmplitude: CGFloat = 5

    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            let capH = geo.size.height * 0.07
            let bottleRect = CGSize(width: geo.size.width, height: geo.size.height - capH - 3)
            VStack(spacing: 3) {
                Capsule()
                    .fill(Palette.onCanvas.opacity(0.9))
                    .frame(width: geo.size.width * 0.36, height: capH)
                ZStack {
                    BottleShape().fill(Palette.canvasTrack.opacity(0.55))
                    water(height: bottleRect.height)
                        .clipShape(BottleShape())
                    if showsTicks { ticks }
                    BottleShape().stroke(Palette.onCanvas.opacity(0.85), lineWidth: lineWidth)
                }
                .frame(width: bottleRect.width, height: bottleRect.height)
            }
        }
        .aspectRatio(0.56, contentMode: .fit)
        .onAppear { fill(to: fraction) }
        .onChange(of: fraction) { _, value in fill(to: value) }
        .accessibilityHidden(true)
    }

    /// The fill level animates the block's height; the timeline only moves the surface, so a
    /// running spring is never interrupted by the wave.
    private func water(height: CGFloat) -> some View {
        let amp = reduceMotion ? 0 : WaterWave.amplitude(waveAmplitude, level: fraction)
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let phase = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 2 * .pi / 1.6) * 1.6
            WaterWave(phase: phase, amplitude: amp)
                .fill(WaterTint.fill)
        }
        .frame(height: shown > 0 ? height * shown + amp : 0)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    /// Quarter marks on the left wall.
    private var ticks: some View {
        GeometryReader { g in
            ForEach([0.25, 0.5, 0.75], id: \.self) { f in
                Capsule().fill(Palette.onCanvas.opacity(0.55))
                    .frame(width: 10, height: 2)
                    .position(x: max(14, g.size.width * 0.14), y: g.size.height * (1 - f))
            }
        }
    }

    private func fill(to value: Double) {
        let target = min(max(value, 0), 1)
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { shown = target }
    }
}

/// Small progress ring with a drop, for the Today card and compact places.
struct WaterRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double
    var lineWidth: CGFloat = 7
    var tint: Color = Palette.panelAccent
    var track: Color = Palette.elevated

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: fraction)
            Image(systemName: "drop.fill")
                .font(.system(size: 16, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: fraction)
        }
        .accessibilityHidden(true)
    }
}
