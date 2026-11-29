import SwiftUI
import FormCore

/// The value moment: the user sees *their* safe plan, explained, built from their answers.
struct PlanRevealView: View {
    @Bindable var store: OnboardingStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = 0          // 0 building · 1 number · 2 gauges · 3 details
    @State private var shownCalories: Double = 0

    private var plan: EnergyPlan { store.plan }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                hero
                if stage >= 2 { targets.transition(rise) }
                if stage >= 3 {
                    bodyCard.transition(rise)
                    milestones.transition(rise)
                    firstWeek.transition(rise)
                    notes.transition(rise)
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.l)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button("looks good") { store.advance() }
                .buttonStyle(.primary)
                .padding(.horizontal, Space.gutter)
                .padding(.bottom, Space.s)
                .opacity(stage >= 3 ? 1 : 0)
                .disabled(stage < 3)
                .accessibilityIdentifier("onboarding.reveal.continue")
        }
        .sensoryFeedback(.success, trigger: stage == 3)
        .task { await play() }
    }

    private var rise: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    // MARK: Sequence

    private func play() async {
        guard stage == 0 else { return }
        if reduceMotion {
            shownCalories = plan.calories?.upper ?? 0
            stage = 3
            return
        }
        try? await Task.sleep(for: .milliseconds(900))
        withAnimation(.smooth(duration: 0.5)) { stage = 1 }
        withAnimation(.smooth(duration: 1.1)) { shownCalories = plan.calories?.upper ?? 0 }
        try? await Task.sleep(for: .milliseconds(900))
        withAnimation(Motion.fill) { stage = 2 }
        try? await Task.sleep(for: .milliseconds(700))
        withAnimation(.smooth(duration: 0.6)) { stage = 3 }
    }

    // MARK: Sections

    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(stage == 0 ? "building your plan." : "your plan is ready.")
                .textStyle(.display)
                .foregroundStyle(Palette.onHero)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            if stage == 0 {
                HStack(spacing: Space.xs) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(Palette.volt).frame(width: 10, height: 28)
                            .phaseAnimator([0.35, 1]) { v, p in v.scaleEffect(y: p, anchor: .bottom) } animation: { _ in
                                .easeInOut(duration: 0.45).delay(Double(i) * 0.12)
                            }
                    }
                }
                .accessibilityLabel("calculating")
            } else if let c = plan.calories {
                VStack(alignment: .leading, spacing: 2) {
                    OnboardingLabel(text: "daily energy, to start")
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Format.number(c.lower))
                            .textStyle(.numeralHero)
                            .foregroundStyle(Palette.onHero)
                        Text("–\(Format.number(shownCalories))")
                            .textStyle(.numeralHero)
                            .foregroundStyle(Palette.volt)
                            .contentTransition(.numericText(value: shownCalories))
                        Text("kcal").textStyle(TextStyle.numeralHero.unit()).foregroundStyle(Palette.onHeroSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("daily energy \(Format.range(c.lower, c.upper)) kilocalories")
                    ProvenanceTag(provenance: .estimated, onHero: true)
                }
            } else {
                Text("we need a bit more before suggesting calories.")
                    .textStyle(.title)
                    .foregroundStyle(Palette.onHero)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let c = plan.calories {
                RulerGauge(title: "energy", value: 0, target: c, unit: "kcal", surface: .hero)
            }
            if let p = plan.protein {
                RulerGauge(title: "protein", value: 0, target: p, unit: "g", surface: .hero)
            }
            if let f = plan.fat, let carbs = plan.carbs {
                HStack {
                    BigStat(label: "carbs", value: carbs.midpoint, unit: "g", provenance: .estimated, onHero: true)
                    BigStat(label: "fat", value: f.midpoint, unit: "g", provenance: .estimated, onHero: true)
                    BigStat(label: "weekly change", value: plan.expectedWeeklyLossKg.map { -$0.midpoint }, decimals: 1,
                            unit: "kg", provenance: .projected, onHero: true)
                }
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.onHero.opacity(0.08)))
    }

    private var bodyCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            OnboardingLabel(text: "where you are")
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: plan.bmi.map { Format.number($0, decimals: 1) } ?? "—", unit: "BMI", style: .numeralLarge, color: Palette.onHero)
                Spacer()
                Text(plan.bmiBand?.title ?? "").textStyle(.headline).foregroundStyle(Palette.volt)
            }
            Text(store.draft.useAsianThresholds
                 ? "using South Asian action points (23 / 27.5). BMI screens risk — it isn't the goal. waist-to-height and how you feel matter more."
                 : "BMI screens risk — it isn't the goal. waist-to-height and how you feel matter more.")
                .textStyle(.callout)
                .foregroundStyle(Palette.onHeroSecondary)
        }
    }

    private var milestones: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            OnboardingLabel(text: "first milestones")
            ForEach(plan.milestones) { m in
                HStack {
                    Text("−\(Format.number(m.percent, decimals: m.percent == m.percent.rounded() ? 0 : 1))%")
                        .textStyle(.headline)
                        .foregroundStyle(m.percent == store.draft.milestonePercent ? Palette.onVolt : Palette.onHero)
                    Spacer()
                    Numeral(value: Format.number(m.targetKg, decimals: 1), unit: "kg", style: .numeralMedium,
                            color: m.percent == store.draft.milestonePercent ? Palette.onVolt : Palette.onHero)
                }
                .padding(.horizontal, Space.m)
                .frame(minHeight: 56)
                .background(Capsule().fill(m.percent == store.draft.milestonePercent ? Palette.volt : Palette.onHero.opacity(0.12)))
                .onTapGesture { withAnimation(Motion.tap) { store.draft.milestonePercent = m.percent } }
                .accessibilityAddTraits(.isButton)
            }
            Text("5–10% is a meaningful first step for health. later goals are optional, never a promise.")
                .textStyle(.caption)
                .foregroundStyle(Palette.onHeroSecondary)
        }
    }

    private var firstWeek: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            OnboardingLabel(text: "week one")
            ForEach(weekOne, id: \.0) { day, plan in
                HStack(alignment: .firstTextBaseline) {
                    Text(day).textStyle(.label).foregroundStyle(Palette.onHeroSecondary).frame(width: 44, alignment: .leading)
                    Text(plan).textStyle(.body).foregroundStyle(Palette.onHero)
                }
            }
        }
    }

    private var weekOne: [(String, String)] {
        let cleared = store.draft.clearance == .cleared
        return [
            ("mon", cleared ? "upper body · 1–2 light sets" : "easy walk · 10–15 min"),
            ("tue", "easy walk · 15–20 min"),
            ("wed", cleared ? "lower body · 1–2 light sets" : "gentle mobility · 10 min"),
            ("thu", "recovery · stretch"),
            ("fri", cleared ? "full body · light" : "easy walk · 15–20 min"),
            ("sat", "easy walk or cycle"),
            ("sun", "rest · meal prep"),
        ]
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(plan.blockers, id: \.self) { b in
                Label(b.message, systemImage: "exclamationmark.circle").textStyle(.callout).foregroundStyle(Palette.onHero)
                    .padding(Space.s)
                    .background(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).fill(Palette.flare.opacity(0.3)))
            }
            ForEach(plan.notes, id: \.self) { n in
                Label(n.message, systemImage: "info.circle").textStyle(.callout).foregroundStyle(Palette.onHeroSecondary)
            }
        }
    }
}
