import SwiftUI

struct FoodStep: View {
    @Bindable var store: OnboardingStore

    private let cuisines = ["andhra", "telugu", "south indian", "north indian", "chettinad", "hyderabadi", "kerala", "global"]
    private let allergens = ["peanut", "tree nuts", "milk", "egg", "wheat / gluten", "soy", "fish", "shellfish", "sesame"]

    var body: some View {
        OnboardingScaffold(store: store, title: "your kitchen.",
                           subtitle: "plans are built from food you already like and can afford.") {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    OnboardingLabel(text: "cuisines")
                    FlowLayout {
                        ForEach(cuisines, id: \.self) { c in
                            ChoiceChip(title: c, isSelected: store.draft.cuisines.contains(c)) { store.toggle(c, in: \.cuisines) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    OnboardingLabel(text: "diet")
                    FlowLayout {
                        ForEach(Profile.Diet.allCases, id: \.self) { d in
                            ChoiceChip(title: d.title, isSelected: store.draft.diet == d) { store.draft.diet = d }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    OnboardingLabel(text: "allergies — recipes with these are blocked")
                    FlowLayout {
                        ForEach(allergens, id: \.self) { a in
                            ChoiceChip(title: a, isSelected: store.draft.allergies.contains(a)) { store.toggle(a, in: \.allergies) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    OnboardingLabel(text: "weekly groceries")
                    Numeral(value: "$\(Format.number(store.draft.weeklyBudgetUSD))", unit: "/ week", style: .numeralLarge, color: Palette.onHero)
                    Slider(value: $store.draft.weeklyBudgetUSD, in: 25...200, step: 5)
                        .tint(Palette.volt)
                        .accessibilityValue("\(Format.number(store.draft.weeklyBudgetUSD)) dollars per week")
                    Text("prices are estimates until you edit them. if a plan can't meet nutrition on this budget, FORM will say so.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.onHeroSecondary)
                }
            }
        }
    }
}

struct SleepStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, title: "your nights.",
                           subtitle: "we noted 2 am to 9 am. fix it if that's not right.") {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.m) {
                    timeBlock("asleep", minutes: $store.draft.bedtimeMinutes)
                    timeBlock("awake", minutes: $store.draft.wakeMinutes)
                }
                let hours = Double((store.draft.wakeMinutes - store.draft.bedtimeMinutes + 1440) % 1440) / 60
                Numeral(value: Format.number(hours, decimals: 1), unit: "h in bed", style: .numeralLarge, color: Palette.onHero)
                    .animation(Motion.number, value: hours)
                Text("already use a sleep tracker like ShutEye? if it saves to Apple Health, FORM can read it on the next step. otherwise you can log sleep by hand.")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.onHeroSecondary)
            }
        }
    }

    private func timeBlock(_ label: String, minutes: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            OnboardingLabel(text: label)
            DatePicker(label, selection: Binding(
                get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes.wrappedValue) * 60) },
                set: { date in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                    minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                }), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.colorScheme, .dark)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.onHero.opacity(0.12)))
    }
}
