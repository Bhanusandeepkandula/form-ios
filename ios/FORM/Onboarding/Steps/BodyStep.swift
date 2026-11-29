import SwiftUI
import FormCore

/// About you: the energy equation inputs, the usual day and food rules. Apple Health may have
/// filled some of it already.
struct BodyStep: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var store: OnboardingStore
    @FocusState private var focus: Field?
    @State private var settledSize: BodySize?
    @State private var settleTick = 0

    enum Field: Hashable { case age, weight }

    private let allergens = ["Peanut", "Tree nuts", "Milk", "Egg", "Wheat / gluten", "Soy", "Fish", "Shellfish", "Sesame"]

    var body: some View {
        OnboardingScaffold(store: store, scene: "onboard-body", title: "About you",
                           subtitle: "Used only for your energy estimate.") {
            VStack(alignment: .leading, spacing: Space.l) {
                Picker("Units", selection: unitsBinding) {
                    Text("cm · kg").tag(true)
                    Text("ft · lb").tag(false)
                }
                .pickerStyle(.segmented)
                .readableSystemControls()

                section("Energy equation") {
                    HStack(spacing: Space.xs) {
                        ForEach(EquationSex.allCases, id: \.self) { sex in
                            ChoiceChip(title: title(sex), isSelected: store.draft.sex == sex) {
                                store.draft.sex = sex
                                if sex != .female { store.draft.isPregnantOrBreastfeeding = false }
                            }
                        }
                    }
                }

                HStack(alignment: .center, spacing: Space.l) {
                    // Follows the weight and height as they are typed; neutral until both are known.
                    BodyFigure(start: nil, current: figureSize, metric: store.draft.prefersMetric)
                        .frame(height: 180)
                        .accessibilityIdentifier("onboarding.bodyFigure")
                    VStack(alignment: .leading, spacing: Space.l) {
                        BigField(label: "Age", text: $store.ageText, unit: "years", keyboard: .numberPad)
                            .focused($focus, equals: .age)
                            .submitLabel(.next)
                            .onSubmit { focus = .weight }
                            .onChange(of: store.ageText) { _, _ in store.commitAge() }
                            .accessibilityIdentifier("onboarding.age")
                        BigField(label: "Weight", text: $store.weightText, unit: store.draft.prefersMetric ? "kg" : "lb",
                                 keyboard: .decimalPad)
                            .focused($focus, equals: .weight)
                            .submitLabel(.done)
                            .onChange(of: store.weightText) { _, _ in store.commitWeight() }
                            .accessibilityIdentifier("onboarding.weight")
                    }
                }
                .sensoryFeedback(.impact(weight: .light), trigger: settleTick)
                .task(id: figureSize) { await settle() }

                section("Height") {
                    if store.draft.prefersMetric {
                        Stepper(value: Binding(get: { store.draft.heightCm ?? 170 }, set: { store.commitHeight(cm: $0) }),
                                in: 100...250, step: 1) {
                            Numeral(value: Format.number(store.draft.heightCm ?? 170), unit: "cm")
                        }
                        .sensoryFeedback(trigger: store.draft.heightCm) { old, new in Self.stepFeedback(old, new) }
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
                        .sensoryFeedback(trigger: store.heightFeet) { old, new in Self.stepFeedback(Double(old), Double(new)) }
                        .sensoryFeedback(trigger: store.heightInches) { old, new in Self.stepFeedback(old, new) }
                    }
                }
                .accessibilityIdentifier("onboarding.height")

                section("A normal day") {
                    ForEach(ActivityLevel.allCases, id: \.self) { level in
                        ChoiceRow(title: Self.title(level), detail: Self.detail(level), isSelected: store.draft.activity == level) {
                            store.draft.activity = level
                        }
                        .accessibilityIdentifier("onboarding.activity.\(level.rawValue)")
                    }
                }

                section("Diet") {
                    FlowLayout {
                        ForEach(Profile.Diet.allCases, id: \.self) { d in
                            ChoiceChip(title: d.title, isSelected: store.draft.diet == d) { store.draft.diet = d }
                        }
                    }
                }

                section("Allergies") {
                    FlowLayout {
                        ForEach(allergens, id: \.self) { a in
                            ChoiceChip(title: a, isSelected: store.draft.allergies.contains(a)) { store.toggle(a, in: \.allergies) }
                        }
                    }
                }

                if let bmi = store.plan.bmi {
                    Notice(text: "BMI \(Format.number(bmi, decimals: 1)), a screening number only.")
                        .transition(.opacity)
                }
            }
            .animation(Motion.step, value: store.plan.bmi != nil)
        }
        .onAppear { store.commitHeight(cm: store.draft.prefersMetric ? store.draft.heightCm : nil) }
        .keyboardDoneButton(previous: focus == .weight ? { focus = .age } : nil,
                            next: focus == .age ? { focus = .weight } : nil)
    }

    private var figureSize: BodySize {
        BodySize(heightCm: store.draft.heightCm, weightKg: store.draft.weightKg)
    }

    /// A light tick once the figure has settled after an edit, not on every keystroke.
    private func settle() async {
        guard let settled = settledSize else { settledSize = figureSize; return }
        guard settled != figureSize, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
        settledSize = figureSize
        settleTick += 1
    }

    nonisolated static func stepFeedback(_ old: Double?, _ new: Double?) -> SensoryFeedback? {
        guard let old, let new, old != new else { return nil }
        return new > old ? .increase : .decrease
    }

    private func section<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            FieldLabel(text: label)
            content()
        }
    }

    private var unitsBinding: Binding<Bool> {
        Binding(get: { store.draft.prefersMetric }, set: { metric in
            if metric != store.draft.prefersMetric { Haptics.selection() }
            if metric != store.draft.prefersMetric, let kg = store.draft.weightKg {
                store.weightText = Format.number(metric ? kg : Units.pounds(kilograms: kg), decimals: 1)
            }
            store.draft.prefersMetric = metric
            store.commitHeight(cm: metric ? (store.draft.heightCm ?? 170) : nil)
        })
    }

    private func title(_ sex: EquationSex) -> String {
        switch sex {
        case .male: "Male"
        case .female: "Female"
        case .unspecified: "Skip"
        }
    }

    static func title(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "Mostly sitting"
        case .light: "On my feet sometimes"
        case .moderate: "Active most days"
        case .active: "Hard training or physical job"
        case .veryActive: "Athlete level"
        }
    }

    static func detail(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "Desk job, few walks"
        case .light: "Some walking, light chores"
        case .moderate: "Exercise 3–5 days a week"
        case .active: "Hard exercise most days"
        case .veryActive: "Two sessions a day or heavy labour"
        }
    }
}

/// Large numeral input with its unit.
struct BigField: View {
    @Environment(\.surfaceTone) private var tone
    let label: String
    @Binding var text: String
    let unit: String
    var keyboard: UIKeyboardType = .numberPad

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            FieldLabel(text: label)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                TextField("", text: $text, prompt: Text("–").foregroundStyle(tone.ink2))
                    .keyboardType(keyboard)
                    .textStyle(.numeralLarge)
                    .foregroundStyle(tone.ink)
                    .frame(minWidth: 60, maxWidth: 140, alignment: .leading)
                Text(unit).textStyle(TextStyle.numeralLarge.unit()).foregroundStyle(tone.ink2)
            }
            Rectangle().fill(tone.ink2).frame(height: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
