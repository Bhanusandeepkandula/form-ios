import SwiftUI

/// FORM's AI mark for the coach: a sleek four-point spark with two small companions, filled with
/// a cyan, violet and pink gradient that slowly turns, a soft glow of the same colours behind it,
/// and a white highlight across the top, like light on glass. Original drawing (not an SF Symbol),
/// so it reads as "the coach" everywhere it appears. Still with Reduce Motion.
struct CoachGlyph: View {
    var size: CGFloat = 24
    /// Slow gradient turn and a gentle breathing glow; off with Reduce Motion.
    var animated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colors = [Color(hex: 0x3FD8FF), Color(hex: 0x6B5BFF), Color(hex: 0xC14BFF),
                                 Color(hex: 0xFF5FA8), Color(hex: 0xFFB35C), Color(hex: 0x3FD8FF)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated || reduceMotion)) { timeline in
            let moving = animated && !reduceMotion
            let t = moving ? timeline.date.timeIntervalSinceReferenceDate : 0
            let angle = Angle.degrees((t * 45).truncatingRemainder(dividingBy: 360))
            let breathe = moving ? 0.5 + 0.5 * sin(t * 2) : 0.5
            let fill = AngularGradient(colors: Self.colors, center: .center, angle: angle)
            ZStack {
                // Glow: the same stars, blurred, behind.
                stars
                    .foregroundStyle(fill)
                    .blur(radius: size * 0.12)
                    .opacity(0.35 + 0.25 * breathe)
                    .scaleEffect(1.08)
                stars
                    .foregroundStyle(fill)
                // Glass highlight: white fading down, only inside the shapes.
                stars
                    .foregroundStyle(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0)],
                                                    startPoint: .top, endPoint: .center))
                    .blendMode(.plusLighter)
                    .opacity(0.8)
            }
            .frame(width: size, height: size)
            .scaleEffect(moving ? 0.97 + 0.03 * breathe : 1)
        }
        .accessibilityHidden(true)
    }

    /// One big spark and two small ones, placed in the glyph's square.
    private var stars: some View {
        ZStack {
            AIStar()
                .frame(width: size * 0.8, height: size * 0.8)
                .offset(x: -size * 0.07, y: size * 0.07)
            AIStar()
                .frame(width: size * 0.3, height: size * 0.3)
                .offset(x: size * 0.33, y: -size * 0.3)
            AIStar()
                .frame(width: size * 0.16, height: size * 0.16)
                .offset(x: size * 0.36, y: size * 0.04)
        }
    }
}

/// A slim four-point spark: deeply curved sides that meet in sharp, slightly rounded tips.
private struct AIStar: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let rx = r.width / 2, ry = r.height / 2
        let pinch: CGFloat = 0.08 // closer to the centre: a slimmer, sharper spark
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
