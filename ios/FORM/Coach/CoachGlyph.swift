import SwiftUI

/// FORM's coach mark: one bold four-point spark in the current foreground colour (no gradient).
/// A single chunky shape to match the nav bar's filled icons. Static, so it costs nothing in the
/// always-visible Coach button.
struct CoachGlyph: View {
    var size: CGFloat = 24
    /// Kept for call sites; the mark is static.
    var animated = true

    var body: some View {
        Spark()
            // Plain, in the surrounding text colour, like the other nav icons.
            .fill(.primary)
            .frame(width: size * 0.92, height: size * 0.92)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A chunky four-point spark: curved sides that meet in full, slightly blunt tips.
private struct Spark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let rx = r.width / 2, ry = r.height / 2
        let pinch: CGFloat = 0.22 // fuller body than a hairline sparkle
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
