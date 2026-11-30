import SwiftUI

/// FORM's coach mark: the coach character's face as a small die-cut sticker, in the app's
/// illustration style (flat colours, dark line, white outline). Long dark hair, a warm brown face,
/// dot eyes and a small smile, with a small orange spark beside her for "AI". A static drawing, so it costs
/// nothing to show in the always-visible Coach button.
struct CoachGlyph: View {
    var size: CGFloat = 24
    /// Kept for call sites; the mark is static.
    var animated = true

    private static let ink = Color(hex: 0x14121C)
    private static let hair = Color(hex: 0x1C1622)
    private static let skin = Color(hex: 0x8A4B2C)
    private static let spark = Color(hex: 0xFF6A2B)

    var body: some View {
        Canvas { ctx, canvas in
            let s = min(canvas.width, canvas.height)
            let c = CGPoint(x: canvas.width * 0.46, y: canvas.height * 0.54)
            let r = s * 0.3
            let line = max(1, s * 0.035)

            // White die-cut outline behind everything.
            let outline = Path(ellipseIn: CGRect(x: c.x - r * 1.32, y: c.y - r * 1.42, width: r * 2.64, height: r * 2.78))
            ctx.fill(outline, with: .color(.white))

            // Hair: a rounded cap that falls past the face on both sides.
            var hair = Path()
            hair.addRoundedRect(in: CGRect(x: c.x - r * 1.12, y: c.y - r * 1.18, width: r * 2.24, height: r * 2.3),
                                cornerSize: CGSize(width: r * 1.1, height: r * 1.1))
            ctx.fill(hair, with: .color(Self.hair))

            // Face.
            let face = Path(ellipseIn: CGRect(x: c.x - r * 0.78, y: c.y - r * 0.72, width: r * 1.56, height: r * 1.62))
            ctx.fill(face, with: .color(Self.skin))
            ctx.stroke(face, with: .color(Self.ink), lineWidth: line)

            // Fringe sweeping across the forehead.
            var fringe = Path()
            fringe.move(to: CGPoint(x: c.x - r * 0.82, y: c.y - r * 0.2))
            fringe.addQuadCurve(to: CGPoint(x: c.x + r * 0.7, y: c.y - r * 0.55),
                                control: CGPoint(x: c.x - r * 0.2, y: c.y - r * 1.05))
            fringe.addQuadCurve(to: CGPoint(x: c.x - r * 0.82, y: c.y - r * 0.2),
                                control: CGPoint(x: c.x - r * 0.1, y: c.y - r * 0.6))
            ctx.fill(fringe, with: .color(Self.hair))

            // Eyes and smile.
            let eye = r * 0.13
            for dx in [-0.32, 0.3] {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * dx - eye / 2, y: c.y + r * 0.02, width: eye, height: eye * 1.15)),
                         with: .color(Self.ink))
            }
            var smile = Path()
            smile.move(to: CGPoint(x: c.x - r * 0.26, y: c.y + r * 0.42))
            smile.addQuadCurve(to: CGPoint(x: c.x + r * 0.24, y: c.y + r * 0.42),
                               control: CGPoint(x: c.x, y: c.y + r * 0.66))
            ctx.stroke(smile, with: .color(Self.ink), style: StrokeStyle(lineWidth: line, lineCap: .round))

            // The AI spark, top right, with its own white edge.
            let sc = CGPoint(x: canvas.width * 0.82, y: canvas.height * 0.2)
            let sr = s * 0.11
            ctx.fill(Self.sparkPath(center: sc, radius: sr * 1.35), with: .color(.white))
            ctx.fill(Self.sparkPath(center: sc, radius: sr), with: .color(Self.spark))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// A four-point spark with curved sides.
    private static func sparkPath(center c: CGPoint, radius r: CGFloat) -> Path {
        let tips = [CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x + r, y: c.y),
                    CGPoint(x: c.x, y: c.y + r), CGPoint(x: c.x - r, y: c.y)]
        var p = Path()
        p.move(to: tips[0])
        for i in 0..<4 {
            let next = tips[(i + 1) % 4]
            let control = CGPoint(x: c.x + (tips[i].x - c.x + next.x - c.x) * 0.12,
                                  y: c.y + (tips[i].y - c.y + next.y - c.y) * 0.12)
            p.addQuadCurve(to: next, control: control)
        }
        p.closeSubpath()
        return p
    }
}
