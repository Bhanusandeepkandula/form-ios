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
                    whereYouAre.transition(rise)
                    milestones.transition(rise)
                    firstWeek.transition(rise)
                    notes.transition(rise)
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xl)
            .padding(.bottom, Space.l)
        }
        .scrollIndicators(.hidden)
        .bottomBar {
            PrimaryButton(title: "Looks Good", isEnabled: stage >= 3) { store.advance() }
                .opacity(stage >= 3 ? 1 : 0)
                .accessibilityIdentifier("onboarding.reveal.continue")
        }
        .sensoryFeedback(.success, trigger: stage == 3)
        .task { await play() }
    }

    private var rise: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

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
            Text(stage == 0 ? "Building your plan" : "Your plan is ready")
                .textStyle(.largeTitle)
                .foregroundStyle(Palette.ink)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            if stage == 0 {
                HStack(spacing: Space.xs) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(Palette.accent).frame(width: 10, height: 28)
                            .phaseAnimator([0.35, 1]) { v, p in v.scaleEffect(y: p, anchor: .bottom) } animation: { _ in
                                .easeInOut(duration: 0.45).delay(Double(i) * 0.12)
                            }
                    }
                }
                .accessibilityLabel("Calculating")
            } else if let c = plan.calories {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Format.number(c.lower))–")
                            .textStyle(.numeralHero)
                            .foregroundStyle(Palette.ink)
                        Text(Format.number(shownCalories))
                            .textStyle(.numeralHero)
                            .foregroundStyle(Palette.accent)
                            .contentTransition(.numericText(value: shownCalories))
                        Text("kcal").textStyle(TextStyle.numeralHero.unit()).foregroundStyle(Palette.inkSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Daily energy \(Format.range(c.lower, c.upper)) kilocalories")
                    HStack(spacing: Space.xs) {
                        Text("A day, to start").textStyle(.callout).foregroundStyle(Palette.inkSecondary)
                        ProvenanceTag(provenance: .estimated)
                    }
                }
            } else {
                Notice(text: plan.blockers.first?.message ?? "We need a little more before suggesting calories.", isAttention: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let c = plan.calories { RulerGauge(title: "Energy", value: 0, target: c, unit: "kcal") }
            if let p = plan.protein { RulerGauge(title: "Protein", value: 0, target: p, unit: "g") }
            if let f = plan.fat, let carbs = plan.carbs {
                HStack(alignment: .top) {
                    BigStat(label: "Carbs", value: carbs.midpoint, unit: "g", provenance: .estimated)
                    BigStat(label: "Fat", value: f.midpoint, unit: "g", provenance: .estimated)
                    BigStat(label: "Weekly change", value: plan.expectedWeeklyLossKg.map { -$0.midpoint }, decimals: 1,
                            unit: "kg", provenance: .projected)
                }
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
    }

    private var whereYouAre: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Where you are").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: plan.bmi.map { Format.number($0, decimals: 1) } ?? "—", unit: "BMI")
                Spacer()
                Text(plan.bmiBand?.title ?? "").textStyle(.headline).foregroundStyle(Palette.attention)
            }
            Text(store.draft.useAsianThresholds
                 ? "Using South Asian action points (23 and 27.5). BMI screens for risk; it isn't the goal. Waist-to-height and how you feel matter more."
                 : "BMI screens for risk; it isn't the goal. Waist-to-height and how you feel matter more.")
                .textStyle(.callout)
                .foregroundStyle(Palette.inkSecondary)
        }
    }

    private var milestones: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("First milestone").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
            ForEach(plan.milestones) { m in
                let selected = m.percent == store.draft.milestonePercent
                Button {
                    withAnimation(Motion.tap) { store.draft.milestonePercent = m.percent }
                } label: {
                    HStack {
                        Text("−\(Format.number(m.percent, decimals: m.percent == m.percent.rounded() ? 0 : 1))%")
                            .textStyle(.headline)
                        Spacer()
                        Text("\(Format.number(m.targetKg, decimals: 1)) kg")
                            .textStyle(.numeralMedium)
                    }
                    .foregroundStyle(selected ? Palette.onAccent : Palette.ink)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 56)
                    .background(Capsule().fill(selected ? Palette.accent : Palette.surface))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: selected)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Text("Losing 5–10% is a meaningful first step for health. Later goals are optional, never a promise.")
                .textStyle(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
    }

    private var firstWeek: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Week one").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
            VStack(spacing: 0) {
                ForEach(Array(WeekOne.plan(cleared: store.draft.clearance == .cleared).enumerated()), id: \.offset) { i, item in
                    if i > 0 { Divider().overlay(Palette.hairline) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.day).textStyle(.headline).foregroundStyle(Palette.ink).frame(width: 52, alignment: .leading)
                        Text(item.plan).textStyle(.body).foregroundStyle(Palette.inkSecondary)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, Space.m)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(plan.blockers, id: \.self) { Notice(text: $0.message, systemImage: "exclamationmark.circle", isAttention: true) }
            ForEach(plan.notes, id: \.self) { Notice(text: $0.message) }
        }
    }
}

/// First week of movement. Strength appears only after clinician clearance.
enum WeekOne {
    struct Item { let id: String; let day: String; let plan: String }

    static func plan(cleared: Bool) -> [Item] {
        [
            Item(id: "mon", day: "Mon", plan: cleared ? "Upper body · 1–2 light sets" : "Easy walk · 10–15 min"),
            Item(id: "tue", day: "Tue", plan: "Easy walk · 15–20 min"),
            Item(id: "wed", day: "Wed", plan: cleared ? "Lower body · 1–2 light sets" : "Gentle mobility · 10 min"),
            Item(id: "thu", day: "Thu", plan: "Recovery · stretching"),
            Item(id: "fri", day: "Fri", plan: cleared ? "Full body · light" : "Easy walk · 15–20 min"),
            Item(id: "sat", day: "Sat", plan: "Easy walk or cycle"),
            Item(id: "sun", day: "Sun", plan: "Rest · meal prep"),
        ]
    }
}
