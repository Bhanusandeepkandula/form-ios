import SwiftUI

struct FoodStep: View {
    @Bindable var store: OnboardingStore

    private let cuisines = ["Andhra", "Telugu", "South Indian", "North Indian", "Chettinad", "Hyderabadi", "Kerala", "Global"]
    private let allergens = ["Peanut", "Tree nuts", "Milk", "Egg", "Wheat / gluten", "Soy", "Fish", "Shellfish", "Sesame"]

    var body: some View {
        OnboardingScaffold(store: store, title: "Your kitchen",
                           subtitle: "Plans are built from food you already like and can afford.") {
            VStack(alignment: .leading, spacing: Space.l) {
                chips("Cuisines", cuisines, in: \.cuisines)
                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Diet")
                    FlowLayout {
                        ForEach(Profile.Diet.allCases, id: \.self) { d in
                            ChoiceChip(title: d.title, isSelected: store.draft.diet == d) { store.draft.diet = d }
                        }
                    }
                }
                chips("Allergies — recipes with these are blocked", allergens, in: \.allergies)
                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Weekly groceries")
                    Numeral(value: "$\(Format.number(store.draft.weeklyBudgetUSD))", unit: "per week")
                    Slider(value: $store.draft.weeklyBudgetUSD, in: 25...200, step: 5)
                        .tint(Palette.accent)
                        .accessibilityValue("\(Format.number(store.draft.weeklyBudgetUSD)) dollars per week")
                    Text("Prices are estimates until you edit them. If a plan can't meet your nutrition on this budget, FORM will tell you.")
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }

    private func chips(_ label: String, _ values: [String], in keyPath: WritableKeyPath<Profile, [String]>) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            FieldLabel(text: label)
            FlowLayout {
                ForEach(values, id: \.self) { v in
                    ChoiceChip(title: v, isSelected: store.draft[keyPath: keyPath].contains(v)) { store.toggle(v, in: keyPath) }
                }
            }
        }
    }
}

struct SleepStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, title: "Your nights",
                           subtitle: "We noted 2:00 AM to 9:00 AM. Change it if that's not right.") {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.m) {
                    timeBlock("Asleep", minutes: $store.draft.bedtimeMinutes)
                    timeBlock("Awake", minutes: $store.draft.wakeMinutes)
                }
                let hours = Double((store.draft.wakeMinutes - store.draft.bedtimeMinutes + 1440) % 1440) / 60
                Numeral(value: Format.number(hours, decimals: 1), unit: "hours in bed")
                    .animation(Motion.number, value: hours)
                Text("Already use a sleep tracker like ShutEye? If it saves to Apple Health, FORM can read it on the next step. Otherwise you can log sleep yourself.")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    private func timeBlock(_ label: String, minutes: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            FieldLabel(text: label)
            DatePicker(label, selection: Binding(
                get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes.wrappedValue) * 60) },
                set: { date in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                    minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                }), displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.surface))
    }
}
