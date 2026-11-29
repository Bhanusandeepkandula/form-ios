import SwiftUI

// Compiled into both the app (water screen) and FORMWidgets (water widget).

/// A rounded bottle: narrow neck, soft shoulders, rounded base. Drawn in the given rect.
struct BottleShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let neckW = w * 0.46
        let neckH = h * 0.08
        let shoulderH = h * 0.14
        let lip = min(neckW * 0.18, 8)
        let corner = w * 0.26
        let neckL = r.midX - neckW / 2, neckR = r.midX + neckW / 2
        let neckBottom = r.minY + neckH
        let bodyTop = neckBottom + shoulderH

        var p = Path()
        p.move(to: CGPoint(x: neckL, y: r.minY + lip))
        p.addQuadCurve(to: CGPoint(x: neckL + lip, y: r.minY), control: CGPoint(x: neckL, y: r.minY))
        p.addLine(to: CGPoint(x: neckR - lip, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: neckR, y: r.minY + lip), control: CGPoint(x: neckR, y: r.minY))
        p.addLine(to: CGPoint(x: neckR, y: neckBottom))
        p.addCurve(to: CGPoint(x: r.maxX, y: bodyTop),
                   control1: CGPoint(x: neckR, y: neckBottom + shoulderH * 0.55),
                   control2: CGPoint(x: r.maxX, y: neckBottom + shoulderH * 0.35))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - corner))
        p.addQuadCurve(to: CGPoint(x: r.maxX - corner, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + corner, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - corner), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: bodyTop))
        p.addCurve(to: CGPoint(x: neckL, y: neckBottom),
                   control1: CGPoint(x: r.minX, y: neckBottom + shoulderH * 0.35),
                   control2: CGPoint(x: neckL, y: neckBottom + shoulderH * 0.55))
        p.closeSubpath()
        return p
    }
}
