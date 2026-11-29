import SwiftUI

struct WelcomeStep: View {
    @Environment(\.surfaceTone) private var tone
    let onStart: @MainActor () -> Void
    let onDemo: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Image("Scenes/onboard-welcome")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 320)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.94)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("FORM")
                        .textStyle(.largeTitle)
                        .foregroundStyle(tone.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Steps, water, food, exercise and sleep in one place, with a coach that does the maths.")
                        .textStyle(.subheadline)
                        .foregroundStyle(tone.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .offset(y: shown || reduceMotion ? 0 : 16)
            }
            .opacity(shown ? 1 : 0)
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
        }
        .onAppear {
            withAnimation(reduceMotion ? .linear(duration: 0.2) : .smooth(duration: 0.6)) { shown = true }
        }
    }
}
