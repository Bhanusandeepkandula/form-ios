import SwiftUI
import FormCore

struct ActivityStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, title: "a normal day.", subtitle: "not your best day — your usual one.") {
            VStack(spacing: Space.xs) {
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    ChoiceRow(title: level.title, detail: detail(level), isSelected: store.draft.activity == level) {
                        store.draft.activity = level
                    }
                    .accessibilityIdentifier("onboarding.activity.\(level.rawValue)")
                }
            }
        }
    }

    private func detail(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "desk job, few walks"
        case .light: "some walking, light chores"
        case .moderate: "exercise 3–5 days a week"
        case .active: "hard exercise most days"
        case .veryActive: "two-a-days or heavy labour"
        }
    }
}

struct HealthStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, title: "keep it safe.",
                           subtitle: "this decides what FORM will and won't suggest. health beats deadlines.") {
            VStack(alignment: .leading, spacing: Space.l) {
                group("cleared for exercise by a clinician?") {
                    row("yes, cleared", selected: store.draft.clearance == .cleared) { store.draft.clearance = .cleared }
                    row("not yet", detail: "walking and gentle mobility until then", selected: store.draft.clearance == .notYet) { store.draft.clearance = .notYet }
                    row("yes, with limits", detail: "FORM won't progress strength on its own", selected: store.draft.clearance == .restricted) { store.draft.clearance = .restricted }
                }
                group("kidney function") {
                    row("checked and normal", selected: store.draft.kidney == .normal) { store.draft.kidney = .normal }
                    row("not sure", detail: "protein stays provisional until confirmed", selected: store.draft.kidney == .unknown) { store.draft.kidney = .unknown }
                    row("I have kidney disease", detail: "your clinician sets protein", selected: store.draft.kidney == .impaired) { store.draft.kidney = .impaired }
                }
                group("a few more") {
                    Toggle("use South Asian BMI thresholds", isOn: $store.draft.useAsianThresholds)
                    if store.draft.sex == .female {
                        Toggle("pregnant or breastfeeding", isOn: $store.draft.isPregnantOrBreastfeeding)
                    }
                    Toggle("history of disordered eating", isOn: $store.draft.hasEatingDisorderHistory)
                }
                .toggleStyle(VoltToggleStyle())

                Label {
                    Text("chest pain, fainting or severe breathlessness during activity means stop and get urgent care.")
                } icon: {
                    Image(systemName: "cross.case")
                }
                .textStyle(.callout)
                .foregroundStyle(Palette.onHero)
                .padding(Space.m)
                .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.flare.opacity(0.28)))
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            OnboardingLabel(text: title)
            content()
        }
    }

    private func row(_ title: String, detail: String? = nil, selected: Bool, action: @escaping @MainActor () -> Void) -> some View {
        ChoiceRow(title: title, detail: detail, isSelected: selected, action: action)
    }
}

struct VoltToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label.textStyle(.headline).foregroundStyle(Palette.onHero)
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? Palette.volt : Palette.onHero.opacity(0.2))
                    .frame(width: 52, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Palette.onVolt : Palette.onHero).padding(4)
                    }
                    .animation(Motion.tap, value: configuration.isOn)
            }
            .frame(minHeight: Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
