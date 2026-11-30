import SwiftUI

/// The animated part of the launch. It starts on the static launch screen's colour
/// (`LaunchBackground`, near-black, so no theme colour flashes before the person's own theme)
/// so the first frame matches exactly, eases to the active theme's canvas, plays the brand mark, then fades away over the app, which has been loading underneath
/// the whole time. Hidden from VoiceOver and never takes touches, so it delays nothing.
/// Shown once per cold launch by `FORMApp`; `onFinish` removes it.
struct SplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tinted = false
    @State private var started = false
    @State private var glow = false
    @State private var leaving = false

    var body: some View {
        ZStack {
            Color("LaunchBackground")
            Palette.canvas.opacity(tinted ? 1 : 0)
            if !reduceMotion {
                SplashMeshBackground()
                    .opacity(tinted ? 1 : 0)
                SplashObjects(started: started, leaving: leaving)
            }
            SplashGrain()
            if !reduceMotion {
                RadialGradient(colors: [Color.white.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 240)
                    .scaleEffect(started ? 1.08 : 0.85)
                    .opacity(started ? (glow ? 1 : 0.7) : 0)
                    .animation(.easeInOut(duration: 1.1), value: started)
                    .animation(.easeInOut(duration: 0.4), value: glow)
            }
            BrandMark(started: started, glow: glow, reduceMotion: reduceMotion)
                .scaleEffect(leaving && !reduceMotion ? 1.3 : 1)
                .opacity(leaving ? 0 : 1)
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { await run() }
    }

    private func run() async {
        withAnimation(.easeOut(duration: 0.25)) { tinted = true }
        if reduceMotion {
            // Just the mark, then a cross-fade.
            try? await Task.sleep(for: .milliseconds(700))
        } else {
            try? await Task.sleep(for: .milliseconds(80))
            started = true // letters and dot run their own staggered springs
            try? await Task.sleep(for: .milliseconds(640)) // the dot lands
            withAnimation(.easeOut(duration: 0.18)) { glow = true }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeInOut(duration: 0.4)) { glow = false }
            try? await Task.sleep(for: .milliseconds(560))
        }
        let fade = reduceMotion ? 0.3 : 0.45
        withAnimation(.easeInOut(duration: fade)) { leaving = true }
        try? await Task.sleep(for: .milliseconds(Int(fade * 1000)))
        onFinish()
    }
}

/// The FORM mark: lowercase "form" in Space Grotesk Bold on the canvas, with the theme accent dot
/// as the full stop. Swap the logo here only.
private struct BrandMark: View {
    let started: Bool
    let glow: Bool
    let reduceMotion: Bool

    private static let letters = ["f", "o", "r", "m"]
    private static let size: CGFloat = 76
    private static let stagger = 0.08

    private var visible: Bool { started || reduceMotion }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            ForEach(Self.letters.indices, id: \.self) { i in
                Text(Self.letters[i])
                    .font(.custom(FormFont.bold, fixedSize: Self.size))
                    .foregroundStyle(Palette.onCanvas)
                    .offset(y: visible ? 0 : 18)
                    .blur(radius: visible ? 0 : 6)
                    .opacity(visible ? 1 : 0)
                    .animation(reduceMotion ? nil : Animation.spring(duration: 0.55, bounce: 0.2).delay(Double(i) * Self.stagger), value: started)
            }
            Circle()
                .fill(Palette.volt)
                .frame(width: Self.size * 0.19, height: Self.size * 0.19)
                .shadow(color: Palette.volt.opacity(glow ? 0.85 : 0), radius: glow ? 14 : 2)
                .scaleEffect(glow ? 1.12 : 1)
                .padding(.leading, Self.size * 0.04)
                .alignmentGuide(.lastTextBaseline) { $0[.bottom] }
                .offset(y: visible ? 0 : -Self.size * 0.6)
                .scaleEffect(visible ? 1 : 0.4)
                .opacity(visible ? 1 : 0)
                .animation(reduceMotion ? nil : Animation.spring(duration: 0.45, bounce: 0.5).delay(Double(Self.letters.count) * Self.stagger + 0.12), value: started)
        }
    }
}

/// A slow, breathing mesh of the canvas colour with a lighter top glow and a warm corner, so the
/// background moves gently behind the mark instead of sitting flat.
private struct SplashMeshBackground: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: LowPowerMode.shared.isOn)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let a = Float(sin(t * 1.3) * 0.08), b = Float(cos(t * 1.1) * 0.08)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5 + a, 0], [1, 0],
                [0, 0.5 + b], [0.5 - a, 0.48 + b], [1, 0.5 - b],
                [0, 1], [0.5 + b, 1], [1, 1],
            ], colors: [
                Palette.canvas, Color.white.opacity(0.35).blend(over: Palette.canvas), Palette.canvas,
                Palette.canvas, Palette.canvas, Palette.glowWarm.opacity(0.55).blend(over: Palette.canvas),
                Color.black.opacity(0.25).blend(over: Palette.canvas), Palette.canvas, Palette.canvas,
            ])
        }
    }
}

private extension Color {
    /// This colour at its own opacity, composited over `base` (MeshGradient takes opaque colours best).
    func blend(over base: Color) -> Color { base.mix(with: self.opacity(1), by: 0.35) }
}

/// Fine film grain over everything, drawn once from a fixed seed.
private struct SplashGrain: View {
    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func next() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Double(seed >> 11) / Double(1 << 53)
            }
            let count = Int(size.width * size.height / 90)
            for _ in 0..<count {
                let rect = CGRect(x: next() * size.width, y: next() * size.height, width: 1.2, height: 1.2)
                context.fill(Path(rect), with: .color(.white.opacity(0.05 + next() * 0.07)))
            }
        }
        .blendMode(.overlay)
        .allowsHitTesting(false)
    }
}

/// FORM's own illustrations (Objects folder) floating in a loose ring around the mark: they pop
/// in one after another, drift a little, and fly outwards as the splash leaves.
private struct SplashObjects: View {
    let started: Bool
    let leaving: Bool

    private struct Item {
        let name: String
        let angle: Double
        let radius: CGFloat
        let size: CGFloat
        let tilt: Double
    }

    // Eight evenly spaced angles (45 degrees apart), so no two stickers ever overlap.
    private static let items: [Item] = [
        Item(name: "Objects/sneaker", angle: -158, radius: 170, size: 96, tilt: -12),
        Item(name: "Objects/water-bottle", angle: -113, radius: 210, size: 84, tilt: 8),
        Item(name: "Objects/flame", angle: -68, radius: 205, size: 80, tilt: 10),
        Item(name: "Objects/moon-pillow", angle: -23, radius: 170, size: 92, tilt: -6),
        Item(name: "Objects/trophy", angle: 22, radius: 175, size: 82, tilt: 12),
        Item(name: "Objects/map-pin", angle: 67, radius: 210, size: 80, tilt: -10),
        Item(name: "Objects/paper-plane", angle: 112, radius: 210, size: 86, tilt: 14),
        Item(name: "Objects/sparkle-chat", angle: 157, radius: 175, size: 84, tilt: -8),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: LowPowerMode.shared.isOn)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                ForEach(Self.items.indices, id: \.self) { i in
                    let item = Self.items[i]
                    let rad = item.angle * .pi / 180
                    let push: CGFloat = leaving ? 1.6 : (started ? 1 : 0.55)
                    let bob = CGFloat(sin(t * 1.6 + Double(i))) * 6
                    StickerImage(name: item.name, size: item.size)
                        .rotationEffect(.degrees(item.tilt + sin(t + Double(i)) * 4))
                        .scaleEffect(started ? 1 : 0.2)
                        .opacity(started && !leaving ? 1 : 0)
                        .position(x: center.x + cos(rad) * item.radius * push,
                                  y: center.y + sin(rad) * item.radius * push + bob)
                        .animation(.spring(duration: 0.6, bounce: 0.35).delay(Double(i) * 0.05), value: started)
                        .animation(.easeIn(duration: 0.4), value: leaving)
                }
            }
        }
    }
}

/// An illustration as a die-cut sticker: a white outline traced around its shape (eight white
/// silhouettes nudged outwards), a soft drop shadow, then the art on top.
/// An illustration as a die-cut sticker: the art with a white outline built from eight offset
/// silhouettes. Used by the splash and the pull to refresh mark.
struct StickerImage: View {
    let name: String
    let size: CGFloat

    var body: some View {
        let stroke = size * 0.06
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let angle = Double(i) * .pi / 4
                Image(name)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .offset(x: cos(angle) * stroke, y: sin(angle) * stroke)
            }
            Image(name)
                .resizable()
                .scaledToFit()
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
    }
}
