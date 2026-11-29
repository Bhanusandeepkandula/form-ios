import SwiftUI
import FormCore

struct ActivityStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, title: "A normal day", subtitle: "Not your best day — your usual one.") {
            VStack(spacing: Space.xs) {
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    ChoiceRow(title: title(level), detail: detail(level), isSelected: store.draft.activity == level) {
                        store.draft.activity = level
                    }
                    .accessibilityIdentifier("onboarding.activity.\(level.rawValue)")
                }
            }
        }
    }

    private func title(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "Mostly sitting"
        case .light: "On my feet sometimes"
        case .moderate: "Active most days"
        case .active: "Hard training or physical job"
        case .veryActive: "Athlete level"
        }
    }

    private func detail(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "Desk job, few walks"
        case .light: "Some walking, light chores"
        case .moderate: "Exercise 3–5 days a week"
        case .active: "Hard exercise most days"
        case .veryActive: "Two sessions a day or heavy labour"
        }
    }
}

struct HealthStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, title: "Keep it safe",
                           subtitle: "This decides what FORM will and won't suggest. Health comes before deadlines.") {
            VStack(alignment: .leading, spacing: Space.l) {
                group("Cleared for exercise by a clinician?") {
                    row("Yes, cleared", selected: store.draft.clearance == .cleared) { store.draft.clearance = .cleared }
                    row("Not yet", detail: "Walking and gentle mobility until then", selected: store.draft.clearance == .notYet) { store.draft.clearance = .notYet }
                    row("Yes, with limits", detail: "FORM won't progress strength on its own", selected: store.draft.clearance == .restricted) { store.draft.clearance = .restricted }
                }
                group("Kidney function") {
                    row("Checked and normal", selected: store.draft.kidney == .normal) { store.draft.kidney = .normal }
                    row("Not sure", detail: "Protein stays provisional until confirmed", selected: store.draft.kidney == .unknown) { store.draft.kidney = .unknown }
                    row("I have kidney disease", detail: "Your clinician sets protein", selected: store.draft.kidney == .impaired) { store.draft.kidney = .impaired }
                }
                VStack(spacing: 0) {
                    toggle("Use South Asian BMI thresholds", $store.draft.useAsianThresholds)
                    if store.draft.sex == .female {
                        Divider().overlay(Palette.hairline)
                        toggle("Pregnant or breastfeeding", $store.draft.isPregnantOrBreastfeeding)
                    }
                    Divider().overlay(Palette.hairline)
                    toggle("History of disordered eating", $store.draft.hasEatingDisorderHistory)
                }
                .padding(.horizontal, Space.m)
                .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.surface))

                Notice(text: "Chest pain, fainting or severe breathlessness during activity means stop and get urgent care.",
                       systemImage: "cross.case", isAttention: true)
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            FieldLabel(text: title)
            content()
        }
    }

    private func row(_ title: String, detail: String? = nil, selected: Bool, action: @escaping @MainActor () -> Void) -> some View {
        ChoiceRow(title: title, detail: detail, isSelected: selected, action: action)
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .textStyle(.body)
            .foregroundStyle(Palette.ink)
            .tint(Palette.accent)
            .frame(minHeight: 52)
    }
}
