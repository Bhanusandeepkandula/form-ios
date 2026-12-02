import SwiftUI

/// The walk card's live weather, filling the card's right side: a hill with two trees under the sky of the moment (sun,
/// moon and stars, clouds, rain, snow, fog or a storm). The trees always sway a little and lean
/// and swing harder as the wind picks up, with wind streaks and leaves blowing across. Drawn in
/// one Canvas on a 30 fps timeline that moves for a few seconds each time the scene comes into
/// view and then holds its frame, paused off screen and still with Reduce Motion or Low Power
/// Mode on.
struct WeatherScene: View {
    enum Sky: Equatable {
        case clear, partly, cloudy, fog, rain, snow, storm

        /// From Open-Meteo's WMO weather code.
        init(code: Int) {
            switch code {
            case 0: self = .clear
            case 1, 2: self = .partly
            case 3: self = .cloudy
            case 45, 48: self = .fog
            case 51...67, 80...82: self = .rain
            case 71...77, 85, 86: self = .snow
            case 95...99: self = .storm
            default: self = .partly
            }
        }

        var words: String {
            switch self {
            case .clear: "clear sky"
            case .partly: "a few clouds"
            case .cloudy: "cloudy"
            case .fog: "fog"
            case .rain: "rain"
            case .snow: "snow"
            case .storm: "a thunderstorm"
            }
        }
    }

    let sky: Sky
    let isDay: Bool
    /// km/h. Calm under about 10, a strong wind from 50.
    let windKmh: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = true
    @State private var onScreen = false
    /// The moment the scene stopped moving, while it rests.
    @State private var restingAt: Double?

    /// How long the scene moves each time it comes into view. A picture that never stops keeps
    /// the main thread, GPU and display busy 30 times a second for as long as the home page is
    /// open, which warms the phone.
    private static let movesFor: Duration = .seconds(10)

    var body: some View {
        let still = reduceMotion || LowPowerMode.shared.isOn
        let live = visible && onScreen && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still || !live || restingAt != nil)) { timeline in
            // A fixed moment when still, so the picture is the same each time.
            let t = still ? 2.0 : restingAt ?? timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                draw(&context, size: size, t: t)
            }
        }
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .task(id: live) {
            restingAt = nil
            guard live, !still else { return }
            try? await Task.sleep(for: Self.movesFor)
            if !Task.isCancelled { restingAt = Date.now.timeIntervalSinceReferenceDate }
        }
        .accessibilityElement()
        .accessibilityLabel("Weather now, \(sky.words)\(windKmh >= 20 ? ", windy" : "")")
    }

    /// 0 when calm, 1 for a strong wind.
    private var windy: Double { min(max((windKmh - 8) / 42, 0), 1) }

    private var showsSun: Bool { isDay && (sky == .clear || sky == .partly) }
    private var showsMoon: Bool { !isDay && (sky == .clear || sky == .partly || sky == .cloudy) }

    /// Clouds are white by day and a dusky blue at night, so they sit on a dark sky.
    private func cloudColor(day: UInt32, night: UInt32) -> Color { Color(hex: isDay ? day : night) }

    // MARK: Drawing

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width, h = size.height
        // Clouds and weather grow with the space they have (drawn for 116 by 100 points).
        let k = max(min(w / 116, h / 100), 1)
        if showsMoon { stars(ctx, w: w, h: h, t: t) }
        if showsSun { sun(ctx, center: CGPoint(x: w * 0.68, y: h * 0.20), r: min(w, h) * 0.12, t: t) }
        if showsMoon { moon(ctx, center: CGPoint(x: w * 0.68, y: h * 0.19), r: min(w, h) * 0.11) }
        switch sky {
        case .clear:
            break
        case .partly:
            cloud(ctx, at: CGPoint(x: drift(t, speed: 5 + windy * 16, offset: 0.35, w: w), y: h * 0.26), scale: 0.85 * k,
                  color: cloudColor(day: 0xFFFFFF, night: 0x5A6196))
        case .cloudy:
            cloud(ctx, at: CGPoint(x: drift(t, speed: 4 + windy * 14, offset: 0.7, w: w), y: h * 0.12), scale: 0.75 * k,
                  color: cloudColor(day: 0xF4F6FA, night: 0x474D86))
            cloud(ctx, at: CGPoint(x: drift(t, speed: 6 + windy * 16, offset: 0.2, w: w), y: h * 0.27), scale: 1.0 * k,
                  color: cloudColor(day: 0xFFFFFF, night: 0x5A6196))
        case .fog:
            fog(ctx, w: w, h: h, t: t)
        case .rain, .snow, .storm:
            let c = CGPoint(x: w * 0.60 + sin(t * 0.8) * 3, y: h * 0.18)
            if sky == .storm { cloud(ctx, at: CGPoint(x: c.x - w * 0.22, y: c.y - 6), scale: 0.8 * k, color: cloudColor(day: 0x6F7590, night: 0x3A3F66)) }
            fall(ctx, from: c, scale: 1.2 * k, h: h, t: t)
            cloud(ctx, at: c, scale: 1.2 * k,
                  color: sky == .storm ? cloudColor(day: 0x8D93A8, night: 0x4C5388) : cloudColor(day: 0xEEF1F6, night: 0x5A6196))
            if sky == .storm { lightning(ctx, under: c, t: t) }
        }
        if windy > 0.2 { windStreaks(ctx, w: w, h: h, t: t) }
        hills(ctx, w: w, h: h)
        let sway = { (phase: Double) -> Angle in
            let amp = 1.2 + windy * 9
            let lean = windy * 5
            let freq = 0.45 + windy * 0.9
            let gust = windy * 2 * sin(2 * .pi * 0.17 * t)
            return .degrees(lean + gust + amp * sin(2 * .pi * freq * t + phase))
        }
        let tall = min(h * 0.30, w * 0.36), crown = min(h * 0.12, w * 0.125)
        tree(ctx, base: CGPoint(x: w * 0.50, y: h * 0.87), height: tall, radius: crown, angle: sway(0))
        tree(ctx, base: CGPoint(x: w * 0.80, y: h * 0.84), height: tall * 0.78, radius: crown * 0.82, angle: sway(1.3))
        if windy > 0.45 { leaves(ctx, w: w, h: h, t: t) }
    }

    /// x of something drifting left to right across the scene and coming round again.
    private func drift(_ t: Double, speed: Double, offset: Double, w: CGFloat) -> CGFloat {
        let span = Double(w) + 60
        return CGFloat((t * speed + offset * span).truncatingRemainder(dividingBy: span)) - 30
    }

    private func sun(_ ctx: GraphicsContext, center c: CGPoint, r: CGFloat, t: Double) {
        var rays = ctx
        rays.translateBy(x: c.x, y: c.y)
        rays.rotate(by: .degrees(t * 18))
        for i in 0..<8 {
            let a = Double(i) * .pi / 4
            var p = Path()
            p.move(to: CGPoint(x: cos(a) * (r + 4), y: sin(a) * (r + 4)))
            p.addLine(to: CGPoint(x: cos(a) * (r + 10), y: sin(a) * (r + 10)))
            rays.stroke(p, with: .color(Color(hex: 0xFFB020)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        let pulse = r * (1 + 0.03 * sin(t * 2))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - pulse, y: c.y - pulse, width: pulse * 2, height: pulse * 2)),
                 with: .linearGradient(Gradient(colors: [Color(hex: 0xFFE14D), Color(hex: 0xFF9F1C)]),
                                       startPoint: CGPoint(x: c.x, y: c.y - pulse), endPoint: CGPoint(x: c.x, y: c.y + pulse)))
    }

    private func moon(_ ctx: GraphicsContext, center c: CGPoint, r: CGFloat) {
        var m = ctx
        m.clip(to: Path(ellipseIn: CGRect(x: c.x - r * 0.35, y: c.y - r * 1.25, width: r * 2, height: r * 2)), options: .inverse)
        m.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(hex: 0xFFE680)))
    }

    private func stars(_ ctx: GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        let spots: [(CGFloat, CGFloat)] = [(0.14, 0.16), (0.34, 0.08), (0.46, 0.30), (0.88, 0.10), (0.94, 0.40), (0.24, 0.38)]
        for (i, s) in spots.enumerated() {
            let glow = 0.35 + 0.65 * abs(sin(t * 1.3 + Double(i) * 1.7))
            let r: CGFloat = i % 3 == 0 ? 2 : 1.4
            ctx.fill(Path(ellipseIn: CGRect(x: w * s.0 - r, y: h * s.1 - r, width: r * 2, height: r * 2)),
                     with: .color(.white.opacity(glow)))
        }
    }

    private func cloudPath(at c: CGPoint, scale s: CGFloat) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - 18 * s, y: c.y - 6 * s, width: 20 * s, height: 16 * s))
        p.addEllipse(in: CGRect(x: c.x - 8 * s, y: c.y - 14 * s, width: 22 * s, height: 22 * s))
        p.addEllipse(in: CGRect(x: c.x + 6 * s, y: c.y - 7 * s, width: 16 * s, height: 15 * s))
        p.addRoundedRect(in: CGRect(x: c.x - 18 * s, y: c.y, width: 40 * s, height: 9 * s),
                         cornerSize: CGSize(width: 4.5 * s, height: 4.5 * s))
        return p
    }

    private func cloud(_ ctx: GraphicsContext, at c: CGPoint, scale s: CGFloat, color: Color) {
        // A soft underside first, so the cloud reads on a pale card.
        ctx.fill(cloudPath(at: CGPoint(x: c.x, y: c.y + 2), scale: s), with: .color(.black.opacity(0.08)))
        ctx.fill(cloudPath(at: c, scale: s), with: .color(color))
    }

    /// Rain or snow falling from under the cloud at `c`, slanting with the wind.
    private func fall(_ ctx: GraphicsContext, from c: CGPoint, scale s: CGFloat, h: CGFloat, t: Double) {
        let top = c.y + 8 * s
        let length = h * 0.86 - top
        let slant = CGFloat(windy) * 0.5
        let snow = sky == .snow
        let count = snow ? 9 : 11
        for i in 0..<count {
            let progress = CGFloat((t * (snow ? 0.35 : 1.3) + Double(i) * 0.37).truncatingRemainder(dividingBy: 1))
            let baseX = c.x - 16 * s + CGFloat(i) * 3.6 * s
            let y = top + progress * length
            let x = baseX + slant * progress * length
            if snow {
                let wobble = CGFloat(sin(t * 2 + Double(i))) * 3
                let rect = CGRect(x: x + wobble - 2, y: y - 2, width: 4, height: 4)
                ctx.fill(Path(ellipseIn: rect), with: .color(.white))
                ctx.stroke(Path(ellipseIn: rect), with: .color(Color(hex: 0x9DB8E8)), lineWidth: 0.6)
            } else {
                var drop = Path()
                drop.move(to: CGPoint(x: x, y: y))
                drop.addLine(to: CGPoint(x: x - slant * 7, y: y - 7))
                ctx.stroke(drop, with: .color(Color(hex: 0x2E7CF6).opacity(0.85)),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
        }
    }

    private func lightning(_ ctx: GraphicsContext, under c: CGPoint, t: Double) {
        guard t.truncatingRemainder(dividingBy: 4) < 0.14 else { return }
        var bolt = Path()
        bolt.move(to: CGPoint(x: c.x + 2, y: c.y + 10))
        bolt.addLine(to: CGPoint(x: c.x - 5, y: c.y + 22))
        bolt.addLine(to: CGPoint(x: c.x + 1, y: c.y + 22))
        bolt.addLine(to: CGPoint(x: c.x - 6, y: c.y + 36))
        bolt.addLine(to: CGPoint(x: c.x + 6, y: c.y + 19))
        bolt.addLine(to: CGPoint(x: c.x, y: c.y + 19))
        bolt.addLine(to: CGPoint(x: c.x + 6, y: c.y + 10))
        bolt.closeSubpath()
        ctx.fill(bolt, with: .color(Color(hex: 0xFFD23F)))
    }

    private func fog(_ ctx: GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        for i in 0..<3 {
            let y = h * (0.26 + CGFloat(i) * 0.12)
            let shift = CGFloat(sin(t * 0.4 + Double(i) * 1.4)) * w * 0.08
            let bar = CGRect(x: w * 0.12 + shift + CGFloat(i % 2) * w * 0.1, y: y, width: w * 0.66, height: 6)
            ctx.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(.white.opacity(isDay ? 0.8 : 0.3)))
        }
    }

    private func windStreaks(_ ctx: GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        let rows: [CGFloat] = [0.44, 0.56, 0.32]
        let count = windy > 0.6 ? 3 : 2
        for i in 0..<count {
            let x = drift(t, speed: 40 + 70 * windy, offset: Double(i) * 0.37, w: w)
            let y = h * rows[i]
            var p = Path()
            p.move(to: CGPoint(x: x - 30, y: y))
            p.addQuadCurve(to: CGPoint(x: x, y: y - 3), control: CGPoint(x: x - 14, y: y + 4))
            p.addArc(center: CGPoint(x: x, y: y - 6), radius: 3, startAngle: .degrees(90), endAngle: .degrees(-120), clockwise: true)
            ctx.stroke(p, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }

    private func hills(_ ctx: GraphicsContext, w: CGFloat, h: CGFloat) {
        var back = Path()
        // Both hills rise from the bottom edge, so they never start on a hard line.
        back.move(to: CGPoint(x: 0, y: h))
        back.addQuadCurve(to: CGPoint(x: w, y: h * 0.66), control: CGPoint(x: w * 0.42, y: h * 0.66))
        back.addLine(to: CGPoint(x: w, y: h))
        back.closeSubpath()
        ctx.fill(back, with: .color(Color(hex: isDay ? 0x46B36B : 0x276B47)))
        var front = Path()
        front.move(to: CGPoint(x: w * 0.14, y: h))
        front.addQuadCurve(to: CGPoint(x: w, y: h * 0.80), control: CGPoint(x: w * 0.52, y: h * 0.76))
        front.addLine(to: CGPoint(x: w, y: h))
        front.closeSubpath()
        ctx.fill(front, with: .color(Color(hex: isDay ? 0x5CC47E : 0x31805A)))
    }

    /// A round tree that bends from its foot.
    private func tree(_ ctx: GraphicsContext, base: CGPoint, height: CGFloat, radius: CGFloat, angle: Angle) {
        var c = ctx
        c.translateBy(x: base.x, y: base.y)
        c.rotate(by: angle)
        c.fill(Path(roundedRect: CGRect(x: -2.2, y: -height, width: 4.4, height: height + 2), cornerRadius: 2),
               with: .color(Color(hex: isDay ? 0x8A5A36 : 0x5E3D24)))
        var crown = Path()
        crown.addEllipse(in: CGRect(x: -radius, y: -height - radius * 1.4, width: radius * 2, height: radius * 2))
        crown.addEllipse(in: CGRect(x: -radius * 1.15, y: -height - radius * 0.7, width: radius * 1.3, height: radius * 1.2))
        crown.addEllipse(in: CGRect(x: -radius * 0.15, y: -height - radius * 0.75, width: radius * 1.3, height: radius * 1.2))
        c.fill(crown, with: .color(Color(hex: isDay ? 0x2F9E57 : 0x23704A)))
        c.fill(Path(ellipseIn: CGRect(x: -radius * 0.55, y: -height - radius * 1.15, width: radius * 0.8, height: radius * 0.6)),
               with: .color(.white.opacity(isDay ? 0.2 : 0.08)))
    }

    private func leaves(_ ctx: GraphicsContext, w: CGFloat, h: CGFloat, t: Double) {
        for i in 0..<2 {
            let x = drift(t, speed: 50 + 40 * windy, offset: 0.2 + Double(i) * 0.5, w: w)
            let y = h * 0.55 + CGFloat(sin(t * 3 + Double(i) * 2)) * 6
            var leaf = ctx
            leaf.translateBy(x: x, y: y)
            leaf.rotate(by: .degrees(t * 200 + Double(i) * 90))
            leaf.fill(Path(ellipseIn: CGRect(x: -3, y: -1.5, width: 6, height: 3)), with: .color(Color(hex: 0x3FAE66)))
        }
    }
}
