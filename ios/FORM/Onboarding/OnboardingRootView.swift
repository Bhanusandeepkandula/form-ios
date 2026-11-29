import SwiftUI

/// Phase switch. Each step pushes in from the direction of travel.
struct OnboardingRootView: View {
    let onFinish: @MainActor (Profile, Bool) -> Void

    @State private var store = OnboardingStore()
    @State private var isDemo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
                .id(store.phase)
                .transition(stepTransition)
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: store.phase)
        .tone(.canvas)
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let edge: Edge = store.direction > 0 ? .trailing : .leading
        return .asymmetric(insertion: .push(from: edge), removal: .push(from: edge))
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

/// Shared frame for question steps: glass back button + progress, large title, content,
/// and the primary action pinned in a native bottom bar.
struct OnboardingScaffold<Content: View>: View {
    @Environment(\.surfaceTone) private var tone
    let store: OnboardingStore
    let title: String
    var subtitle: String? = nil
    var cta: LocalizedStringKey = "Continue"
    var secondary: (title: LocalizedStringKey, action: @MainActor () -> Void)? = nil
    var onContinue: (@MainActor () -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title)
                        .textStyle(.largeTitle)
                        .foregroundStyle(tone.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).textStyle(.body).foregroundStyle(tone.ink2)
                    }
                }
                content
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.s)
            .padding(.bottom, Space.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: Space.m) {
                GlassIconButton(systemImage: "chevron.left", accessibilityLabel: "Back") { store.back() }
                    .accessibilityIdentifier("onboarding.back")
                if let i = store.stepIndex {
                    StepCapsules(current: i, total: OnboardingPhase.questionSteps.count)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.xs)
            .background(Palette.canvas)
        }
        .bottomBar {
            VStack(spacing: Space.xxs) {
                PrimaryButton(title: cta, isEnabled: store.canContinue) {
                    if let onContinue { onContinue() } else { store.advance() }
                }
                .accessibilityIdentifier("onboarding.continue")
                if let secondary {
                    Button(secondary.title, action: secondary.action)
                        .textStyle(.callout)
                        .foregroundStyle(tone.ink2)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityIdentifier("onboarding.secondary")
                }
            }
        }
    }
}
