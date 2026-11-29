import SwiftUI
import FormCore

struct BodyStep: View {
    @Bindable var store: OnboardingStore
    @FocusState private var focus: Field?

    enum Field { case age, weight }

    var body: some View {
        OnboardingScaffold(store: store, title: "about you.",
                           subtitle: "used only to estimate energy. you can edit any of this later.") {
            VStack(alignment: .leading, spacing: Space.l) {
                unitToggle

                BigField(label: "age", text: $store.ageText, unit: "years", keyboard: .numberPad)
                    .focused($focus, equals: .age)
                    .onChange(of: store.ageText) { _, _ in store.commitAge() }
                    .accessibilityIdentifier("onboarding.age")

                VStack(alignment: .leading, spacing: Space.xs) {
                    OnboardingLabel(text: "height")
                    if store.draft.prefersMetric {
                        Stepper(value: Binding(get: { store.draft.heightCm ?? 170 }, set: { store.commitHeight(cm: $0) }),
                                in: 100...250, step: 1) {
                            Numeral(value: Format.number(store.draft.heightCm ?? 170), unit: "cm",
                                    style: .numeralLarge, color: Palette.onHero)
                        }
                    } else {
                        HStack(spacing: Space.l) {
                            Stepper(value: $store.heightFeet, in: 3...7) {
                                Numeral(value: "\(store.heightFeet)", unit: "ft", style: .numeralLarge, color: Palette.onHero)
                            }
                            Stepper(value: $store.heightInches, in: 0...11, step: 1) {
                                Numeral(value: Format.number(store.heightInches), unit: "in", style: .numeralLarge, color: Palette.onHero)
                            }
                        }
                        .onChange(of: store.heightFeet) { _, _ in store.commitHeight() }
                        .onChange(of: store.heightInches) { _, _ in store.commitHeight() }
                    }
                }
                .tint(Palette.volt)
                .accessibilityIdentifier("onboarding.height")

                BigField(label: "weight", text: $store.weightText, unit: store.draft.prefersMetric ? "kg" : "lb", keyboard: .decimalPad)
                    .focused($focus, equals: .weight)
                    .onChange(of: store.weightText) { _, _ in store.commitWeight() }
                    .accessibilityIdentifier("onboarding.weight")

                VStack(alignment: .leading, spacing: Space.xs) {
                    OnboardingLabel(text: "energy equation")
                    ForEach(EquationSex.allCases, id: \.self) { sex in
                        ChoiceRow(title: title(sex), detail: detail(sex), isSelected: store.draft.sex == sex) {
                            store.draft.sex = sex
                            if sex != .female { store.draft.isPregnantOrBreastfeeding = false }
                        }
                    }
                }

                if let bmi = store.plan.bmi {
                    Text("BMI \(Format.number(bmi, decimals: 1)) — a screening number, not a verdict. we'll look at waist and trends too.")
                        .textStyle(.callout)
                        .foregroundStyle(Palette.onHeroSecondary)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(Motion.step, value: store.plan.bmi != nil)
        }
        .onAppear { store.commitHeight() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("done") { focus = nil }
            }
        }
    }

    private var unitToggle: some View {
        Picker("units", selection: Binding(get: { store.draft.prefersMetric }, set: { metric in
            if metric != store.draft.prefersMetric, let kg = store.draft.weightKg {
                store.weightText = Format.number(metric ? kg : Units.pounds(kilograms: kg), decimals: 1)
            }
            store.draft.prefersMetric = metric
            store.commitHeight(cm: metric ? (store.draft.heightCm ?? 170) : nil)
        })) {
            Text("ft · lb").tag(false)
            Text("cm · kg").tag(true)
        }
        .pickerStyle(.segmented)
    }

    private func title(_ sex: EquationSex) -> String {
        switch sex {
        case .male: "male equation"
        case .female: "female equation"
        case .unspecified: "skip — show me a range"
        }
    }

    private func detail(_ sex: EquationSex) -> String? {
        sex == .unspecified ? "we'll use both equations and widen the estimate" : nil
    }
}

/// Large numeral text field with unit, white on cobalt.
struct BigField: View {
    let label: String
    @Binding var text: String
    let unit: String
    var keyboard: UIKeyboardType = .numberPad

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            OnboardingLabel(text: label)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                TextField("", text: $text, prompt: Text("—").foregroundStyle(Palette.onHero.opacity(0.4)))
                    .keyboardType(keyboard)
                    .textStyle(.numeralLarge)
                    .foregroundStyle(Palette.onHero)
                    .fixedSize()
                    .frame(minWidth: 60, alignment: .leading)
                Text(unit).textStyle(TextStyle.numeralLarge.unit()).foregroundStyle(Palette.onHeroSecondary)
            }
            Rectangle().fill(Palette.onHero.opacity(0.25)).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
