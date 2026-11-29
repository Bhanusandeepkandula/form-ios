import SwiftUI

/// Phase switch. Cobalt canvas throughout; each step pushes in from the direction of travel.
struct OnboardingRootView: View {
    let onFinish: @MainActor (Profile, Bool) -> Void

    @State private var store = OnboardingStore()
    @State private var isDemo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.heroGradient.ignoresSafeArea()
            content
                .id(store.phase)
                .transition(stepTransition)
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: store.phase)
        .preferredColorScheme(.dark)   // white-on-cobalt status bar during onboarding
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let forward = store.direction > 0
        return .asymmetric(insertion: .push(from: forward ? .trailing : .leading),
                           removal: .push(from: forward ? .trailing : .leading))
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .welcome:
            WelcomeStep(onStart: { store.begin() },
                        onDemo: { isDemo = true; store.loadDemo(); store.begin() })
        case .body: BodyStep(store: store)
        case .activity: ActivityStep(store: store)
        case .health: HealthStep(store: store)
        case .food: FoodStep(store: store)
        case .sleep: SleepStep(store: store)
        case .connect: ConnectStep(store: store, isDemo: isDemo)
        case .reveal: PlanRevealView(store: store)
        case .start:
            StartStep(store: store) { onFinish(store.draft, isDemo) }
        }
    }
}

/// Shared frame for question steps: back + capsule progress, title, content, sticky CTA.
struct OnboardingScaffold<Content: View>: View {
    let store: OnboardingStore
    let title: String
    var subtitle: String? = nil
    var cta = "continue"
    var secondary: (title: String, action: @MainActor () -> Void)? = nil
    var onContinue: (@MainActor () -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.m) {
                Button { store.back() } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .foregroundStyle(Palette.onHero)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .background(Circle().fill(Palette.onHero.opacity(0.14)))
                }
                .accessibilityLabel("back")
                .accessibilityIdentifier("onboarding.back")
                if let i = store.stepIndex {
                    StepCapsules(current: i, total: OnboardingPhase.questionSteps.count)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)

            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(title)
                            .textStyle(.display)
                            .foregroundStyle(Palette.onHero)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle).textStyle(.body).foregroundStyle(Palette.onHeroSecondary)
                        }
                    }
                    content
                }
                .padding(.horizontal, Space.gutter)
                .padding(.top, Space.l)
                .padding(.bottom, Space.xxl)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)

            VStack(spacing: Space.xs) {
                Button(cta) {
                    if let onContinue { onContinue() } else { store.advance() }
                }
                    .buttonStyle(.primary)
                    .disabled(!store.canContinue)
                    .accessibilityIdentifier("onboarding.continue")
                if let secondary {
                    Button(secondary.title, action: secondary.action)
                        .textStyle(.callout)
                        .foregroundStyle(Palette.onHeroSecondary)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityIdentifier("onboarding.secondary")
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.bottom, Space.s)
        }
    }
}

/// White-on-cobalt section label inside onboarding.
struct OnboardingLabel: View {
    let text: String
    var body: some View {
        Text(text).textStyle(.label).foregroundStyle(Palette.onHeroSecondary)
    }
}
