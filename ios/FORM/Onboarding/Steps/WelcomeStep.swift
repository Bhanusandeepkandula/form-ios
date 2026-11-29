import SwiftUI

struct WelcomeStep: View {
    let onStart: @MainActor () -> Void
    let onDemo: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: Space.l)

            // The mark: three rising capsules that fill in sequence.
            HStack(alignment: .bottom, spacing: Space.s) {
                ForEach(Array([0.42, 0.66, 1.0].enumerated()), id: \.offset) { i, h in
                    Capsule()
                        .fill(i == 2 ? Palette.accent : Palette.ink)
                        .frame(width: 40, height: 140 * (shown ? h : 0.12))
                        .animation(reduceMotion ? nil : Motion.fill.delay(0.15 + Double(i) * 0.12), value: shown)
                }
            }
            .frame(height: 140, alignment: .bottom)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.s) {
                Text("FORM")
                    .textStyle(.title)
                    .foregroundStyle(Palette.ink)
                Text("Small steps.\n\(Text("Real change.").foregroundStyle(Palette.accent))")
                    .textStyle(TextStyle(textStyle: .largeTitle, weight: .heavy, displaySize: 46))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("A plan built from what you actually eat, move and sleep — kept safe, and adjusted as you go.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .padding(.top, Space.xl)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .animation(Motion.resolve(.smooth(duration: 0.6).delay(0.45), reduceMotion: reduceMotion), value: shown)

            Spacer(minLength: Space.xl)
        }
        .padding(.horizontal, Space.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .bottomBar {
            VStack(spacing: Space.xxs) {
                PrimaryButton(title: "Build My Plan", action: onStart)
                    .accessibilityIdentifier("onboarding.start")
                Button("Explore with Sample Data", action: onDemo)
                    .textStyle(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("onboarding.demo")
            }
        }
        .onAppear { shown = true }
    }
}
