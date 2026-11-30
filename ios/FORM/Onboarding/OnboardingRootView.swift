import SwiftUI

/// Phase switch. Each step pushes in from the direction of travel (a fade with Reduce Motion).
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
        case .health: HealthStep(store: store, isDemo: isDemo)
        case .body: BodyStep(store: store)
        case .goal: GoalStep(store: store)
        case .reminders: RemindersStep(store: store, isDemo: isDemo)
        case .theme: ThemeStep(store: store)
        case .reveal: PlanRevealView(store: store, onFinish: finish)
        }
    }

    private func finish() {
        store.draft.startDate = .now
        let theme = store.theme
        Task { await ThemeStore.shared.select(theme, matchingIcon: true) }
        onFinish(store.draft, isDemo)
    }
}

/// Shared frame for question steps: glass back button and progress capsules, an illustration,
/// a display title, the content, and the primary action pinned above the keyboard.
struct OnboardingScaffold<Content: View>: View {
    @Environment(\.surfaceTone) private var tone
    let store: OnboardingStore
    let scene: String
    let title: String
    var subtitle: String? = nil
    var cta: LocalizedStringKey = "Continue"
    var isBusy = false
    var secondary: (title: LocalizedStringKey, action: @MainActor () -> Void)? = nil
    var onContinue: (@MainActor () -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Image("Scenes/\(scene)")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 180)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title)
                        .textStyle(.largeTitle)
                        .foregroundStyle(tone.ink)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).textStyle(.subheadline).foregroundStyle(tone.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.s)
            .padding(.bottom, Space.l)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .dismissesKeyboardOnTap()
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
                PrimaryButton(title: cta, isEnabled: store.canContinue && !isBusy) {
                    if let onContinue { onContinue() } else { store.advance() }
                }
                .overlay { if isBusy { ProgressView().tint(tone.onAccent) } }
                .accessibilityIdentifier("onboarding.continue")
                if let secondary {
                    Button(secondary.title) {
                        Haptics.tap()
                        secondary.action()
                    }
                    .textStyle(.subheadline)
                    .foregroundStyle(tone.ink)
                    .frame(minHeight: Size.minTouch)
                    .disabled(isBusy)
                    .accessibilityIdentifier("onboarding.secondary")
                }
            }
        }
    }
}

/// A grouped white card for toggles and short lists inside a canvas step.
struct OnboardingCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                    if index > 0 { DashedHairline() }
                    subview
                }
            }
        }
        .padding(.horizontal, Space.m)
        .tone(.panel)
        .tint(Palette.panelAccent)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.surface))
    }
}
