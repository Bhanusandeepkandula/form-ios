import SwiftUI

/// FORM's AI mark for the coach: a soft four-point star with a small companion star, filled with
/// a cyan to violet to pink gradient that slowly turns, like light moving through glass.
/// Original drawing (not an SF Symbol), so it reads as "the coach" everywhere it appears.
struct CoachGlyph: View {
    var size: CGFloat = 24
    /// Slow gradient turn; off with Reduce Motion.
    var animated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated || reduceMotion)) { timeline in
            let t = (animated && !reduceMotion) ? timeline.date.timeIntervalSinceReferenceDate : 0
            let angle = Angle.degrees((t * 40).truncatingRemainder(dividingBy: 360))
            ZStack {
                AIStar()
                    .frame(width: size * 0.78, height: size * 0.78)
                    .offset(x: -size * 0.06, y: size * 0.06)
                AIStar()
                    .frame(width: size * 0.32, height: size * 0.32)
                    .offset(x: size * 0.32, y: -size * 0.3)
            }
            .frame(width: size, height: size)
            .foregroundStyle(
                AngularGradient(colors: [Color(hex: 0x3FD8FF), Color(hex: 0x6B5BFF), Color(hex: 0xC14BFF),
                                         Color(hex: 0xFF5FA8), Color(hex: 0x3FD8FF)],
                                center: .center, angle: angle)
            )
        }
        .accessibilityHidden(true)
    }
}

/// A four-point star with softly curved sides and rounded tips.
private struct AIStar: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let rx = r.width / 2, ry = r.height / 2
        let pinch: CGFloat = 0.18 // how far the sides curve in toward the centre
        let tips = [CGPoint(x: c.x, y: c.y - ry), CGPoint(x: c.x + rx, y: c.y),
                    CGPoint(x: c.x, y: c.y + ry), CGPoint(x: c.x - rx, y: c.y)]
        var p = Path()
        p.move(to: tips[0])
        for i in 0..<4 {
            let next = tips[(i + 1) % 4]
            let control = CGPoint(x: c.x + (tips[i].x - c.x + next.x - c.x) * pinch,
                                  y: c.y + (tips[i].y - c.y + next.y - c.y) * pinch)
            p.addQuadCurve(to: next, control: control)
        }
        p.closeSubpath()
        return p
    }
}
