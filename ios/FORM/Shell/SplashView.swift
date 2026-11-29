import SwiftUI

/// The animated part of the launch. It starts on the static launch screen's colour
/// (`LaunchBackground`, Cobalt) so the first frame matches exactly, eases to the active theme's
/// canvas, plays the brand mark, then fades away over the app, which has been loading underneath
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
            try? await Task.sleep(for: .milliseconds(260))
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
