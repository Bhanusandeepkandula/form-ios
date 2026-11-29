import SwiftUI
import FormCore

/// The value moment: the user sees *their* safe plan, explained, built from their answers.
struct PlanRevealView: View {
    @Environment(\.surfaceTone) private var tone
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
            PrimaryButton(title: "Looks good", isEnabled: stage >= 3) { store.advance() }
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
            Text(stage == 0 ? "Building your plan" : "Your plan")
                .textStyle(.largeTitle)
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
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Format.number(c.lower))–")
                            .textStyle(.numeralHero)
                            .foregroundStyle(tone.ink)
                        Text(Format.number(shownCalories))
                            .textStyle(.numeralHero)
                            .foregroundStyle(tone.accent)
                            .contentTransition(.numericText(value: shownCalories))
                        Text("kcal").textStyle(TextStyle.numeralHero.unit()).foregroundStyle(tone.ink2)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Daily energy \(Format.range(c.lower, c.upper)) kilocalories")
                    HStack(spacing: Space.xs) {
                        Text("per day").textStyle(.callout).foregroundStyle(tone.ink2)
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
        }
        .padding(Space.m)
        .tone(.panel)
        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
    }

    private var whereYouAre: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: plan.bmi.map { Format.number($0, decimals: 1) } ?? "—", unit: "BMI")
                Spacer()
                Text(plan.bmiBand?.title ?? "").textStyle(.headline).foregroundStyle(tone.attention)
            }
            Text("A screening number, not the goal.")
                .textStyle(.footnote)
                .foregroundStyle(tone.ink2)
        }
    }

    private var milestones: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("First milestone").textStyle(.sectionTitle).foregroundStyle(tone.ink)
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
                    .foregroundStyle(selected ? tone.onAccent : tone.ink)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 56)
                    .background(Capsule().fill(selected ? tone.accent : tone.unselected))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: selected)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var firstWeek: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Week one").textStyle(.sectionTitle).foregroundStyle(tone.ink)
            VStack(spacing: 0) {
                ForEach(Array(WeekOne.plan(cleared: store.draft.clearance == .cleared).enumerated()), id: \.offset) { i, item in
                    if i > 0 { Divider().overlay(Palette.hairline) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.day).textStyle(.headline).frame(width: 52, alignment: .leading)
                        Text(item.plan).textStyle(.body).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, Space.m)
            .tone(.panel)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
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
