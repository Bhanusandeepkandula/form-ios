import SwiftUI

/// Phase switch. Each step slides in from the direction of travel and comes into focus while the
/// old one sinks back and blurs (a fade with Reduce Motion).
struct OnboardingRootView: View {
    let onFinish: @MainActor (Profile, Bool) -> Void

    @State private var store = OnboardingStore()
    @State private var isDemo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ThemeCanvasBackground()
            content
                .id(store.phase)
                .transition(stepTransition)
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: store.phase)
        .tone(.canvas)
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        // The new step slides in a little and comes into focus; the old one sinks back and blurs.
        let x: CGFloat = store.direction > 0 ? 60 : -60
        return .asymmetric(
            insertion: .modifier(active: StepFocus(x: x, scale: 1, blur: 12, opacity: 0),
                                 identity: StepFocus(x: 0, scale: 1, blur: 0, opacity: 1)),
            removal: .modifier(active: StepFocus(x: -x * 0.4, scale: 0.94, blur: 12, opacity: 0),
                               identity: StepFocus(x: 0, scale: 1, blur: 0, opacity: 1)))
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

private struct StepFocus: ViewModifier {
    let x: CGFloat
    let scale: CGFloat
    let blur: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x).scaleEffect(scale).blur(radius: blur).opacity(opacity)
    }
}

/// Entrance for one piece of an onboarding step: it rises 24 pt out of a blur, one after
/// another by `order` (80 ms apart), on a soft spring. A plain fade with Reduce Motion.
private struct OnboardReveal: ViewModifier {
    let order: Int
    var lift: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : lift)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .onAppear {
                let delay = 0.12 + Double(order) * 0.08
                withAnimation(reduceMotion ? .easeOut(duration: 0.2)
                              : .spring(response: 0.6, dampingFraction: 0.82).delay(delay)) { shown = true }
            }
    }
}

extension View {
    func onboardReveal(_ order: Int, lift: CGFloat = 24) -> some View {
        modifier(OnboardReveal(order: order, lift: lift))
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
                    .onboardReveal(0, lift: 40)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title)
                        .textStyle(.largeTitle)
                        .foregroundStyle(tone.ink)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .onboardReveal(1)
                    if let subtitle {
                        Text(subtitle).textStyle(.subheadline).foregroundStyle(tone.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .onboardReveal(2)
                    }
                }
                content
                    .onboardReveal(3)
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
