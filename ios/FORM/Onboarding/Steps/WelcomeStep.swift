import SwiftUI

struct WelcomeStep: View {
    @Environment(\.surfaceTone) private var tone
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
                        .fill(i == 2 ? tone.accent : tone.ink)
                        .frame(width: 40, height: 140 * (shown ? h : 0.12))
                        .animation(reduceMotion ? nil : Motion.fill.delay(0.15 + Double(i) * 0.12), value: shown)
                }
            }
            .frame(height: 140, alignment: .bottom)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.s) {
                Text("FORM")
                    .textStyle(TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 52))
                    .foregroundStyle(tone.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("A safe plan built from how you live.")
                    .textStyle(.body)
                    .foregroundStyle(tone.ink2)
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
                PrimaryButton(title: "Build my plan", action: onStart)
                    .accessibilityIdentifier("onboarding.start")
                Button("Explore with sample data", action: onDemo)
                    .textStyle(.callout)
                    .foregroundStyle(tone.ink2)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("onboarding.demo")
            }
        }
        .onAppear { shown = true }
    }
}
