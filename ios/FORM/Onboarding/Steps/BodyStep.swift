import SwiftUI
import FormCore

struct BodyStep: View {
    @Bindable var store: OnboardingStore
    @FocusState private var focus: Field?

    enum Field { case age, weight }

    var body: some View {
        OnboardingScaffold(store: store, title: "About you",
                           subtitle: "Used only to estimate your energy needs. You can change any of this later.") {
            VStack(alignment: .leading, spacing: Space.l) {
                Picker("Units", selection: unitsBinding) {
                    Text("ft · lb").tag(false)
                    Text("cm · kg").tag(true)
                }
                .pickerStyle(.segmented)

                BigField(label: "Age", text: $store.ageText, unit: "years", keyboard: .numberPad)
                    .focused($focus, equals: .age)
                    .onChange(of: store.ageText) { _, _ in store.commitAge() }
                    .accessibilityIdentifier("onboarding.age")

                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Height")
                    if store.draft.prefersMetric {
                        Stepper(value: Binding(get: { store.draft.heightCm ?? 170 }, set: { store.commitHeight(cm: $0) }),
                                in: 100...250, step: 1) {
                            Numeral(value: Format.number(store.draft.heightCm ?? 170), unit: "cm")
                        }
                    } else {
                        HStack(spacing: Space.l) {
                            Stepper(value: $store.heightFeet, in: 3...7) {
                                Numeral(value: "\(store.heightFeet)", unit: "ft")
                            }
                            Stepper(value: $store.heightInches, in: 0...11, step: 1) {
                                Numeral(value: Format.number(store.heightInches), unit: "in")
                            }
                        }
                        .onChange(of: store.heightFeet) { _, _ in store.commitHeight() }
                        .onChange(of: store.heightInches) { _, _ in store.commitHeight() }
                    }
                }
                .accessibilityIdentifier("onboarding.height")

                BigField(label: "Weight", text: $store.weightText, unit: store.draft.prefersMetric ? "kg" : "lb", keyboard: .decimalPad)
                    .focused($focus, equals: .weight)
                    .onChange(of: store.weightText) { _, _ in store.commitWeight() }
                    .accessibilityIdentifier("onboarding.weight")

                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Energy equation")
                    ForEach(EquationSex.allCases, id: \.self) { sex in
                        ChoiceRow(title: title(sex), detail: detail(sex), isSelected: store.draft.sex == sex) {
                            store.draft.sex = sex
                            if sex != .female { store.draft.isPregnantOrBreastfeeding = false }
                        }
                    }
                }

                if let bmi = store.plan.bmi {
                    Notice(text: "BMI \(Format.number(bmi, decimals: 1)). A screening number, not a verdict — waist and trends matter too.")
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(Motion.step, value: store.plan.bmi != nil)
        }
        .onAppear { store.commitHeight() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
    }

    private var unitsBinding: Binding<Bool> {
        Binding(get: { store.draft.prefersMetric }, set: { metric in
            if metric != store.draft.prefersMetric, let kg = store.draft.weightKg {
                store.weightText = Format.number(metric ? kg : Units.pounds(kilograms: kg), decimals: 1)
            }
            store.draft.prefersMetric = metric
            store.commitHeight(cm: metric ? (store.draft.heightCm ?? 170) : nil)
        })
    }

    private func title(_ sex: EquationSex) -> String {
        switch sex {
        case .male: "Male equation"
        case .female: "Female equation"
        case .unspecified: "Skip — show me a range"
        }
    }

    private func detail(_ sex: EquationSex) -> String? {
        sex == .unspecified ? "Uses both equations and widens the estimate" : nil
    }
}

/// Large numeral input with its unit.
struct BigField: View {
    let label: String
    @Binding var text: String
    let unit: String
    var keyboard: UIKeyboardType = .numberPad

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            FieldLabel(text: label)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                TextField("", text: $text, prompt: Text("—").foregroundStyle(Palette.inkTertiary))
                    .keyboardType(keyboard)
                    .textStyle(.numeralLarge)
                    .foregroundStyle(Palette.ink)
                    .fixedSize()
                    .frame(minWidth: 60, alignment: .leading)
                Text(unit).textStyle(TextStyle.numeralLarge.unit()).foregroundStyle(Palette.inkSecondary)
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
