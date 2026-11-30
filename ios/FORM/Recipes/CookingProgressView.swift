import SwiftUI

/// Waiting state while the AI works: a sticker-style pot with ingredients springing in, steam curling
/// up and a spoon stirring, over a slow rotating glow in the theme accent. Status lines cross-fade on a
/// clock (the request reports no real progress), and the capsule eases toward 90 % without ever
/// claiming to finish. Pass `isDone` to play the finish: a sparkle burst, a check and a full capsule.
/// Reduce Motion shows a calm still pot and the status without animation.
struct CookingProgressView: View {
    let title: String
    var subtitle: String = "This takes about half a minute."
    var isDone: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var doneAt: Date?

    private static let stages: [(name: String, at: TimeInterval)] = [
        ("Reading your preferences", 0),
        ("Picking ingredients", 4),
        ("Balancing protein", 10),
        ("Plating up", 18),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion && doneAt == nil)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            let sinceDone = doneAt.map { timeline.date.timeIntervalSince($0) }
            let stage = currentStage(elapsed)
            VStack(spacing: Space.l) {
                ZStack {
                    GlowRing(t: reduceMotion ? 0 : elapsed, accent: Palette.panelAccent)
                    Canvas { ctx, size in
                        CookingScene.draw(in: &ctx, size: size, t: elapsed, still: reduceMotion,
                                          sinceDone: sinceDone, accent: Palette.panelAccent, ink: Palette.ink)
                    }
                }
                .frame(width: 220, height: 200)
                .accessibilityHidden(true)
                VStack(spacing: Space.xxs) {
                    Text(title).textStyle(.headline).foregroundStyle(Palette.ink)
                    Text(subtitle).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
                .multilineTextAlignment(.center)
                status(stage: stage, progress: progress(elapsed))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.l)
        .onChange(of: isDone, initial: true) { _, done in
            if done, doneAt == nil { doneAt = .now }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? "\(title). Done" : "\(title). \(Self.stages[currentStage(Date.now.timeIntervalSince(start))].name)")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func currentStage(_ elapsed: TimeInterval) -> Int {
        Self.stages.lastIndex { elapsed >= $0.at } ?? 0
    }

    /// Eases toward 0.9 and holds there; only `isDone` fills it.
    private func progress(_ elapsed: TimeInterval) -> Double {
        isDone ? 1 : 0.9 * (1 - exp(-elapsed / 10))
    }

    private func status(stage: Int, progress: Double) -> some View {
        VStack(spacing: Space.s) {
            ZStack {
                Text(isDone ? "Ready" : Self.stages[stage].name)
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .id(isDone ? -1 : stage)
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)),
                                              removal: .opacity.combined(with: .offset(y: -8))))
            }
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: isDone ? -1 : stage)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.hairline)
                    Capsule().fill(Palette.panelAccent)
                        .frame(width: max(8, geo.size.width * progress))
                        .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8), value: isDone)
                }
            }
            .frame(width: 200, height: 6)
        }
    }
}

/// Apple Intelligence-style aura: an angular gradient ring in accent tones, stacked sharp and blurred,
/// rotating slowly and breathing on the same clock.
private struct GlowRing: View {
    let t: TimeInterval
    let accent: Color

    var body: some View {
        let gradient = AngularGradient(colors: [accent, accent.opacity(0.25), Color(hex: 0xFF9A3D).opacity(0.7), accent.opacity(0.5), accent],
                                       center: .center, angle: .degrees(t * 24))
        let breathe = 1 + sin(t * 1.4) * 0.03
        ZStack {
            Circle().stroke(gradient, lineWidth: 18).blur(radius: 22).opacity(0.55)
            Circle().stroke(gradient, lineWidth: 8).blur(radius: 8).opacity(0.5)
            Circle().stroke(gradient, lineWidth: 2).opacity(0.35)
        }
        .frame(width: 170, height: 170)
        .scaleEffect(breathe)
    }
}

/// The pot scene, drawn in one Canvas pass. Everything is a function of `t`, so it never drifts.
private enum CookingScene {
    static let outline = Color.white
    static let tomato = Color(hex: 0xFF5A4E), leaf = Color(hex: 0x2FB36B), chili = Color(hex: 0xE8322B)
    static let egg = Color(hex: 0xFFF4DC), yolk = Color(hex: 0xFFC83D), grain = Color(hex: 0xE3B66B)
    static let potBody = Color(hex: 0x2B2F3A)
    static let cycle: TimeInterval = 3.2
    static let kinds = 5

    static func draw(in ctx: inout GraphicsContext, size: CGSize, t: TimeInterval, still: Bool,
                     sinceDone: TimeInterval?, accent: Color, ink: Color) {
        let w = size.width, h = size.height
        let rim = CGPoint(x: w / 2, y: h * 0.56)
        let potW = w * 0.56, potH = h * 0.3

        if !still { steam(&ctx, rim: rim, t: t) }

        // Pot body, sticker style: white outline under a bold fill.
        let body = Path(roundedRect: CGRect(x: rim.x - potW / 2, y: rim.y, width: potW, height: potH), cornerRadius: potH * 0.4)
        let handles = Path { p in
            p.addRoundedRect(in: CGRect(x: rim.x - potW / 2 - 14, y: rim.y + 8, width: 22, height: 10), cornerSize: CGSize(width: 5, height: 5))
            p.addRoundedRect(in: CGRect(x: rim.x + potW / 2 - 8, y: rim.y + 8, width: 22, height: 10), cornerSize: CGSize(width: 5, height: 5))
        }
        sticker(&ctx, handles, fill: potBody)
        sticker(&ctx, body, fill: potBody)
        ctx.fill(Path(roundedRect: CGRect(x: rim.x - potW * 0.3, y: rim.y + potH * 0.45, width: potW * 0.6, height: 5), cornerRadius: 2.5),
                 with: .color(accent.opacity(0.9)))

        // Soup surface, with ingredients that have landed bobbing in it.
        let soup = Path(ellipseIn: CGRect(x: rim.x - potW / 2, y: rim.y - 9, width: potW, height: 18))
        sticker(&ctx, soup, fill: accent)
        ctx.fill(Path(ellipseIn: CGRect(x: rim.x - potW * 0.36, y: rim.y - 5, width: potW * 0.4, height: 6)), with: .color(.white.opacity(0.35)))

        if still {
            ingredient(&ctx, kind: 0, at: CGPoint(x: rim.x - 18, y: rim.y - 4), angle: 0, scale: 0.8)
            ingredient(&ctx, kind: 1, at: CGPoint(x: rim.x + 16, y: rim.y - 3), angle: .pi / 5, scale: 0.8)
        } else {
            for i in 0..<kinds { flyingIngredient(&ctx, index: i, t: t, rim: rim, potW: potW) }
        }

        spoon(&ctx, rim: rim, potW: potW, t: still ? 0.6 : t, ink: ink)

        if let s = sinceDone { finish(&ctx, center: CGPoint(x: w / 2, y: h * 0.24), s: still ? 2 : s, accent: accent) }
    }

    /// Bold fill over a thick white outline: FORM's sticker look.
    private static func sticker(_ ctx: inout GraphicsContext, _ path: Path, fill: Color, line: CGFloat = 5) {
        ctx.stroke(path, with: .color(outline), style: StrokeStyle(lineWidth: line, lineJoin: .round))
        ctx.fill(path, with: .color(fill))
    }

    /// Damped spring, 0 at rest: the overshoot used for landings, squash and the check.
    private static func spring(_ s: Double, stiffness: Double = 18, damping: Double = 5) -> Double {
        s < 0 ? 0 : exp(-damping * s) * sin(stiffness * s)
    }

    private static func flyingIngredient(_ ctx: inout GraphicsContext, index i: Int, t: TimeInterval, rim: CGPoint, potW: CGFloat) {
        let local = (t + Double(i) * cycle / Double(kinds)).truncatingRemainder(dividingBy: cycle)
        let flight = 0.9
        let fromLeft = i % 2 == 0
        let startX = rim.x + (fromLeft ? -1 : 1) * potW * 0.85
        let landX = rim.x + CGFloat(i - 2) * potW * 0.12
        if local < flight {
            // Arc in: a parabola with a spin, easing out of the throw.
            let p = local / flight
            let x = startX + (landX - startX) * p
            let y = rim.y - 20 - 70 * 4 * p * (1 - p) * 1.1 + 14 * p
            ingredient(&ctx, kind: i, at: CGPoint(x: x, y: y), angle: (fromLeft ? 1 : -1) * p * .pi * 1.6, scale: 0.7 + 0.3 * p)
        } else {
            let s = local - flight
            // Land with a spring squash, bob, then sink away before the next throw.
            let squash = spring(s) * 0.35
            let sink = max(0, s - 1.4) / 0.8
            if sink < 1 {
                var c = ctx
                c.opacity = 1 - sink
                ingredient(&c, kind: i, at: CGPoint(x: landX, y: rim.y - 6 + sink * 10 + sin(s * 5) * 1.2), angle: 0,
                           scale: 1, squash: squash)
            }
            splash(&ctx, at: CGPoint(x: landX, y: rim.y - 6), s: s)
        }
    }

    private static func splash(_ ctx: inout GraphicsContext, at p: CGPoint, s: Double) {
        guard s < 0.5 else { return }
        let k = s / 0.5
        for d in 0..<5 {
            let a = Double.pi * (1.1 + 0.2 * Double(d))
            let r = 6 + 22 * k
            let pt = CGPoint(x: p.x + cos(a) * r, y: p.y + sin(a) * r * 0.8 + 30 * k * k)
            let size = 4.5 * (1 - k)
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - size / 2, y: pt.y - size / 2, width: size, height: size)),
                     with: .color(.white.opacity(0.9 * (1 - k))))
        }
    }

    private static func ingredient(_ ctx: inout GraphicsContext, kind: Int, at p: CGPoint, angle: Double, scale: CGFloat, squash: Double = 0) {
        var c = ctx
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .radians(angle))
        c.scaleBy(x: scale * (1 + squash), y: scale * (1 - squash))
        switch kind {
        case 0: // Tomato
            sticker(&c, Path(ellipseIn: CGRect(x: -11, y: -10, width: 22, height: 20)), fill: tomato, line: 4)
            for a in stride(from: 0.0, to: 2 * .pi, by: 2 * .pi / 5) {
                c.fill(Path(ellipseIn: CGRect(x: -2 + cos(a) * 3.5, y: -12 + sin(a) * 2, width: 4, height: 4)), with: .color(leaf))
            }
        case 1: // Leaf
            let l = Path { q in
                q.move(to: CGPoint(x: -12, y: 4))
                q.addQuadCurve(to: CGPoint(x: 12, y: -4), control: CGPoint(x: -4, y: -14))
                q.addQuadCurve(to: CGPoint(x: -12, y: 4), control: CGPoint(x: 4, y: 12))
            }
            sticker(&c, l, fill: leaf, line: 4)
            var vein = Path(); vein.move(to: CGPoint(x: -10, y: 3)); vein.addLine(to: CGPoint(x: 10, y: -3))
            c.stroke(vein, with: .color(.white.opacity(0.7)), lineWidth: 1.5)
        case 2: // Chili
            let ch = Path { q in
                q.move(to: CGPoint(x: -10, y: -6))
                q.addQuadCurve(to: CGPoint(x: 13, y: 7), control: CGPoint(x: 6, y: -6))
                q.addQuadCurve(to: CGPoint(x: -10, y: 2), control: CGPoint(x: 2, y: 6))
                q.closeSubpath()
            }
            sticker(&c, ch, fill: chili, line: 4)
            c.fill(Path(roundedRect: CGRect(x: -15, y: -6, width: 7, height: 7), cornerRadius: 2), with: .color(leaf))
        case 3: // Egg, fried
            sticker(&c, Path(ellipseIn: CGRect(x: -13, y: -10, width: 26, height: 20)), fill: egg, line: 4)
            c.fill(Path(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10)), with: .color(yolk))
        default: // Grains
            for (dx, dy) in [(-6.0, 0.0), (0.0, -4.0), (6.0, 1.0)] {
                var g = c
                g.translateBy(x: dx, y: dy)
                g.rotate(by: .radians(dx / 10))
                sticker(&g, Path(ellipseIn: CGRect(x: -3, y: -5, width: 6, height: 10)), fill: grain, line: 3)
            }
        }
    }

    private static func steam(_ ctx: inout GraphicsContext, rim: CGPoint, t: TimeInterval) {
        for i in 0..<3 {
            let phase = (t / 2.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let baseX = rim.x + CGFloat(i - 1) * 26
            let baseY = rim.y - 18 - phase * 46
            var curl = Path()
            for step in 0...12 {
                let k = Double(step) / 12
                let pt = CGPoint(x: baseX + sin(k * .pi * 2 + t * 2 + Double(i)) * (4 + 5 * phase), y: baseY - k * 34)
                step == 0 ? curl.move(to: pt) : curl.addLine(to: pt)
            }
            let fade = sin(phase * .pi)
            ctx.stroke(curl, with: .color(.white.opacity(0.85 * fade)), style: StrokeStyle(lineWidth: 5 * (1 - phase * 0.5), lineCap: .round))
        }
    }

    private static func spoon(_ ctx: inout GraphicsContext, rim: CGPoint, potW: CGFloat, t: TimeInterval, ink: Color) {
        // The bowl circles an ellipse in the pot; the handle leans out from it.
        let a = t * 2.4
        let bowl = CGPoint(x: rim.x + cos(a) * potW * 0.22, y: rim.y - 2 + sin(a) * 4)
        let tip = CGPoint(x: bowl.x + 26 + cos(a) * 6, y: bowl.y - 64)
        var handle = Path(); handle.move(to: bowl); handle.addLine(to: tip)
        ctx.stroke(handle, with: .color(outline), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        ctx.stroke(handle, with: .color(Color(hex: 0xC98A4B)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        sticker(&ctx, Path(ellipseIn: CGRect(x: bowl.x - 8, y: bowl.y - 5, width: 16, height: 10)), fill: Color(hex: 0xC98A4B), line: 4)
    }

    private static func finish(_ ctx: inout GraphicsContext, center: CGPoint, s: Double, accent: Color) {
        // Sparkle burst: twelve four-point stars flung out and fading over 0.9 s.
        if s < 0.9 {
            let k = s / 0.9
            let ease = 1 - pow(1 - k, 3)
            let colors: [Color] = [accent, tomato, yolk, leaf]
            for i in 0..<12 {
                let a = Double(i) / 12 * 2 * .pi + 0.2
                let r = 20 + 62 * ease
                let p = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r + 18 * k * k)
                let size = 7 * (1 - k * 0.6)
                var c = ctx
                c.opacity = 1 - k
                c.translateBy(x: p.x, y: p.y)
                c.rotate(by: .radians(k * 3 + a))
                c.fill(sparkle(size), with: .color(colors[i % colors.count]))
            }
        }
        // Check badge springs in.
        let pop = min(1, s / 0.25) * (1 + spring(s, stiffness: 16, damping: 6) * 0.4)
        var c = ctx
        c.translateBy(x: center.x, y: center.y)
        c.scaleBy(x: pop, y: pop)
        sticker(&c, Path(ellipseIn: CGRect(x: -20, y: -20, width: 40, height: 40)), fill: accent, line: 6)
        var check = Path()
        check.move(to: CGPoint(x: -8, y: 0)); check.addLine(to: CGPoint(x: -2, y: 7)); check.addLine(to: CGPoint(x: 9, y: -6))
        c.stroke(check, with: .color(.white), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
    }

    private static func sparkle(_ r: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: -r))
            p.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero)
            p.addQuadCurve(to: CGPoint(x: 0, y: r), control: .zero)
            p.addQuadCurve(to: CGPoint(x: -r, y: 0), control: .zero)
            p.addQuadCurve(to: CGPoint(x: 0, y: -r), control: .zero)
        }
    }
}
