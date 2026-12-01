import SwiftUI

struct WelcomeStep: View {
    @Environment(\.surfaceTone) private var tone
    let onStart: @MainActor () -> Void
    let onDemo: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var floating = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Image("Scenes/onboard-welcome")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 320)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.8)
                    .rotationEffect(.degrees(shown || reduceMotion ? 0 : -4))
                    .opacity(shown ? 1 : 0)
                    // A slow float once it has landed.
                    .offset(y: floating ? -6 : 0)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("FORM")
                        .textStyle(.largeTitle)
                        .foregroundStyle(tone.ink)
                        .accessibilityAddTraits(.isHeader)
                        .onboardReveal(1)
                    Text("Steps, water, food, exercise and sleep in one place, with a coach that does the maths.")
                        .textStyle(.subheadline)
                        .foregroundStyle(tone.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .onboardReveal(2)
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xl)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .bottomBar {
            VStack(spacing: Space.xxs) {
                PrimaryButton(title: "Get started", action: onStart)
                    .accessibilityIdentifier("onboarding.start")
                Button("Explore with sample data") {
                    Haptics.tap()
                    onDemo()
                }
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink)
                .frame(minHeight: Size.minTouch)
                .accessibilityIdentifier("onboarding.demo")
            }
            .onboardReveal(4, lift: 32)
        }
        .onAppear {
            withAnimation(reduceMotion ? .linear(duration: 0.2) : .spring(response: 0.8, dampingFraction: 0.6)) { shown = true }
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true).delay(0.8)) { floating = true }
        }
    }
}
