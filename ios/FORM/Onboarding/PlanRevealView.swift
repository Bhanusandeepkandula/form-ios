import SwiftUI
import FormCore

/// The value moment: the user sees *their* safe plan, explained, built from their answers.
struct PlanRevealView: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var store: OnboardingStore
    let onFinish: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = 0          // 0 building · 1 number · 2 gauges · 3 details
    @State private var shownCalories: Double = 0
    /// The goal outline starts on the current body and shrinks to the milestone once.
    @State private var showGoal = false

    private var plan: EnergyPlan { store.plan }

    private var milestone: Milestone? {
        plan.milestones.first { $0.percent == store.draft.milestonePercent } ?? plan.milestones.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Image("Scenes/onboard-ready")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 160)
                    .accessibilityHidden(true)
                hero
                if stage >= 1, let nowKg = store.draft.weightKg {
                    nowToGoal(nowKg).transition(.opacity)
                }
                if stage >= 2 {
                    sheet.transition(rise)
                }
            }
            .padding(.top, Space.l)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                GlassIconButton(systemImage: "chevron.left", accessibilityLabel: "Back") { store.back() }
                    .accessibilityIdentifier("onboarding.back")
                Spacer()
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.xs)
            .background(Palette.canvas)
        }
        .bottomBar {
            PrimaryButton(title: "Start my plan", isEnabled: stage >= 3, action: onFinish)
                .opacity(stage >= 3 ? 1 : 0)
                .accessibilityIdentifier("onboarding.reveal.continue")
        }
        .task { await play() }
    }

    private var rise: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    private func play() async {
        guard stage == 0 else { return }
        if reduceMotion {
            shownCalories = plan.calories?.upper ?? 0
            showGoal = true
            stage = 3
            Haptics.success()
            return
        }
        try? await Task.sleep(for: .milliseconds(900))
        withAnimation(.smooth(duration: 0.5)) { stage = 1 }
        withAnimation(.smooth(duration: 1.1)) { shownCalories = plan.calories?.upper ?? 0 }
        try? await Task.sleep(for: .milliseconds(500))
        showGoal = true
        try? await Task.sleep(for: .milliseconds(400))
        withAnimation(Motion.fill) { stage = 2 }
        try? await Task.sleep(for: .milliseconds(700))
        withAnimation(.smooth(duration: 0.6)) { stage = 3 }
        if !Task.isCancelled { Haptics.success() }
    }

    // MARK: Sections

    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(stage == 0 ? "Building your plan" : "Your plan")
                .textStyle(.largeTitle)
                .minimumScaleFactor(0.6)
                .foregroundStyle(tone.ink)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            if stage == 0 {
                HStack(spacing: Space.xs) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(tone.accent).frame(width: 10, height: 28)
                            .phaseAnimator([0.35, 1]) { v, p in v.scaleEffect(y: p, anchor: .bottom) } animation: { _ in
                                .easeInOut(duration: 0.45).delay(Double(i) * 0.12)
                            }
                    }
                }
                .accessibilityLabel("Calculating")
            } else if let c = plan.calories {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                        Text("\(Format.number(c.lower))–")
                            .textStyle(.numeralHero)
                            .foregroundStyle(tone.ink)
                        Text(Format.number(shownCalories))
                            .textStyle(.numeralHero)
                            .foregroundStyle(tone.ink)
                            .contentTransition(.numericText(value: shownCalories))
                        Text("kcal").textStyle(TextStyle.numeralHero.unit()).foregroundStyle(tone.ink2)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Daily energy \(Format.range(c.lower, c.upper)) kilocalories")
                    HStack(spacing: Space.xs) {
                        Text("per day").textStyle(.subheadline).foregroundStyle(tone.ink2)
                        ProvenanceTag(provenance: .estimated)
                    }
                }
            } else {
                Notice(text: plan.blockers.first?.message ?? "We need a little more before suggesting calories.", isAttention: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.gutter)
    }

    /// The figure now, with the first milestone as a dotted outline inside it.
    private func nowToGoal(_ nowKg: Double) -> some View {
        let height = store.draft.heightCm
        let metric = store.draft.prefersMetric
        return HStack(alignment: .center, spacing: Space.l) {
            BodyFigure(start: nil, current: BodySize(heightCm: height, weightKg: nowKg),
                       goal: milestone.map { BodySize(heightCm: height, weightKg: showGoal ? $0.targetKg : nowKg) },
                       metric: metric)
                .frame(height: 180)
                .accessibilityIdentifier("onboarding.reveal.bodyFigure")
            VStack(alignment: .leading, spacing: Space.m) {
                BodyFigureKey(.current, label: "Now", value: AccountFormat.weight(nowKg, metric: metric))
                if let milestone {
                    BodyFigureKey(.goal, label: "First milestone", value: AccountFormat.weight(milestone.targetKg, metric: metric))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.gutter)
    }

    /// The white sheet: targets, where you are, week one and the engine's notes.
    private var sheet: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            targets
            if stage >= 3 {
                DashedHairline()
                whereYouAre.transition(rise)
                firstWeek.transition(rise)
                notes.transition(rise)
            }
        }
        .padding(Space.gutter)
        .padding(.bottom, Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tone(.panel)
        .background(UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
            .fill(Palette.surface)
            .ignoresSafeArea(edges: .bottom))
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let c = plan.calories { RulerGauge(title: "Energy", value: 0, target: c, unit: "kcal") }
            if let p = plan.protein { RulerGauge(title: "Protein", value: 0, target: p, unit: "g") }
        }
    }

    private var whereYouAre: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: plan.bmi.map { Format.number($0, decimals: 1) } ?? Format.missing, unit: "BMI", style: .numeralMedium)
                Spacer()
                Text(plan.bmiBand?.title ?? "").textStyle(.headline)
                    .foregroundStyle(plan.bmiBand == .healthy ? tone.ink : tone.attention)
            }
            Text("A screening number, not the goal.")
                .textStyle(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var firstWeek: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Week one").textStyle(.sectionTitle).foregroundStyle(tone.ink)
            VStack(spacing: 0) {
                ForEach(Array(WeekOne.plan(cleared: store.draft.clearance == .cleared).enumerated()), id: \.offset) { i, item in
                    if i > 0 { DashedHairline() }
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.day).textStyle(.headline).frame(width: 52, alignment: .leading)
                        Text(item.plan).textStyle(.body).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Size.minTouch)
                }
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(plan.blockers, id: \.self) { Notice(text: $0.message, isAttention: true) }
            ForEach(plan.notes, id: \.self) { Notice(text: $0.message) }
        }
    }
}

/// First week of movement. Strength appears only after clinician clearance.
enum WeekOne {
    struct Item { let id: String; let day: String; let plan: String }

    static func plan(cleared: Bool) -> [Item] {
        [
            Item(id: "mon", day: "Mon", plan: cleared ? "Upper body, 1–2 light sets" : "Easy walk, 10–15 min"),
            Item(id: "tue", day: "Tue", plan: "Easy walk, 15–20 min"),
            Item(id: "wed", day: "Wed", plan: cleared ? "Lower body, 1–2 light sets" : "Gentle mobility, 10 min"),
            Item(id: "thu", day: "Thu", plan: "Stretching"),
            Item(id: "fri", day: "Fri", plan: cleared ? "Light full body" : "Easy walk, 15–20 min"),
            Item(id: "sat", day: "Sat", plan: "Easy walk or cycle"),
            Item(id: "sun", day: "Sun", plan: "Rest and meal prep"),
        ]
    }
}
