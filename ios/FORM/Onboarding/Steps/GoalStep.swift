import SwiftUI
import FormCore

/// Goal and pace: the first milestone, plus the safety answers that cap the pace. The engine's
/// rules are unchanged (never faster than 1 % of body weight a week).
struct GoalStep: View {
    @Bindable var store: OnboardingStore

    private var plan: EnergyPlan { store.plan }

    var body: some View {
        OnboardingScaffold(store: store, scene: "onboard-goal", title: "Goal and pace",
                           subtitle: "A first milestone you can reach, at a pace you can keep.") {
            VStack(alignment: .leading, spacing: Space.l) {
                if !plan.milestones.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        FieldLabel(text: "First milestone")
                        ForEach(plan.milestones) { m in
                            ChoiceRow(title: "Lose \(Format.number(m.percent, decimals: m.percent == m.percent.rounded() ? 0 : 1)) %",
                                      detail: AccountFormat.weight(m.targetKg, metric: store.draft.prefersMetric),
                                      isSelected: m.percent == store.draft.milestonePercent) {
                                store.draft.milestonePercent = m.percent
                            }
                            .accessibilityIdentifier("onboarding.milestone.\(Format.number(m.percent))")
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Cleared for exercise by a clinician?")
                    row("Yes, cleared", nil, store.draft.clearance == .cleared) { store.draft.clearance = .cleared }
                    row("Not yet", "Walking and mobility for now", store.draft.clearance == .notYet) { store.draft.clearance = .notYet }
                    row("Yes, with limits", "FORM follows your limits", store.draft.clearance == .restricted) { store.draft.clearance = .restricted }
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Kidney function")
                    row("Checked and normal", nil, store.draft.kidney == .normal) { store.draft.kidney = .normal }
                    row("Not sure", "Protein stays provisional", store.draft.kidney == .unknown) { store.draft.kidney = .unknown }
                    row("I have kidney disease", "Your clinician sets protein", store.draft.kidney == .impaired) { store.draft.kidney = .impaired }
                }

                OnboardingCard {
                    toggle("Use South Asian BMI thresholds", $store.draft.useAsianThresholds)
                    if store.draft.sex == .female {
                        toggle("Pregnant or breastfeeding", $store.draft.isPregnantOrBreastfeeding)
                    }
                    toggle("History of disordered eating", $store.draft.hasEatingDisorderHistory)
                }

                Notice(text: "Stop and get urgent care if you have chest pain, fainting or severe breathlessness.",
                       isAttention: true)
            }
        }
    }

    private func row(_ title: String, _ detail: String?, _ selected: Bool, action: @escaping @MainActor () -> Void) -> some View {
        ChoiceRow(title: title, detail: detail, isSelected: selected, action: action)
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .textStyle(.body)
            .foregroundStyle(Palette.ink)
            .frame(minHeight: Size.choiceRow)
            .onChange(of: isOn.wrappedValue) { _, _ in Haptics.selection() }
    }
}
