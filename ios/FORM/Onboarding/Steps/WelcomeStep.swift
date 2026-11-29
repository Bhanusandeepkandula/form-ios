import SwiftUI

struct WelcomeStep: View {
    let onStart: @MainActor () -> Void
    let onDemo: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("FORM")
                .textStyle(.label)
                .foregroundStyle(Palette.onHeroSecondary)
                .padding(.top, Space.l)

            Spacer(minLength: Space.l)

            // Three rising capsules — the mark — fill in sequence.
            HStack(alignment: .bottom, spacing: Space.s) {
                ForEach(Array([0.42, 0.66, 1.0].enumerated()), id: \.offset) { i, h in
                    Capsule()
                        .fill(i == 2 ? Palette.volt : Palette.onHero)
                        .frame(width: 44, height: 150 * (shown ? h : 0.12))
                        .animation(reduceMotion ? nil : Motion.fill.delay(0.15 + Double(i) * 0.12), value: shown)
                }
            }
            .frame(height: 150, alignment: .bottom)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.s) {
                Text("small steps.\n\(Text("real change.").foregroundStyle(Palette.volt))")
                    .textStyle(.display)
                    .foregroundStyle(Palette.onHero)
                    .fixedSize(horizontal: false, vertical: true)
                Text("FORM turns what you actually eat, move and sleep into a plan that stays safe — and changes with you.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.onHeroSecondary)
            }
            .padding(.top, Space.xl)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .animation(Motion.resolve(.smooth(duration: 0.6).delay(0.45), reduceMotion: reduceMotion), value: shown)

            Spacer(minLength: Space.xl)

            VStack(spacing: Space.xs) {
                Button("build my plan", action: onStart)
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("onboarding.start")
                Button("look around with sample data", action: onDemo)
                    .textStyle(.callout)
                    .foregroundStyle(Palette.onHeroSecondary)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("onboarding.demo")
                Text("built by you.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.onHeroSecondary)
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.bottom, Space.s)
        .onAppear { shown = true }
    }
}
