import SwiftData
import SwiftUI
import FormCore

/// Edit a logged meal: its name, meal time and the numbers the person gave (calories, protein,
/// and carbs and fat when the log has them). Saves to the meal and its food log entry, so today's
/// totals, widgets and the coach all see the change.
struct MealEditSheet: View {
    let meal: MealLog
    let entry: FoodLogEntry?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var slot: MealSlot = .lunch
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Meal") {
                    HStack {
                        TextField("Name", text: $name)
                            .textInputAutocapitalization(.sentences)
                            .accessibilityIdentifier("mealEdit.name")
                        VoiceInputButton(text: $name, size: 36)
                    }
                    Picker("Meal time", selection: $slot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .onChange(of: slot) { Haptics.selection() }
                }
                Section("Numbers") {
                    number("Calories", unit: "kcal", text: $kcal, id: "mealEdit.kcal")
                    number("Protein", unit: "g", text: $protein, id: "mealEdit.protein")
                    if entry != nil {
                        number("Carbs", unit: "g", text: $carbs, id: "mealEdit.carbs")
                        number("Fat", unit: "g", text: $fat, id: "mealEdit.fat")
                    }
                }
            }
            .navigationTitle("Edit meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { Haptics.tap(); dismiss() }
                }
            }
            .bottomBar {
                PrimaryButton(title: "Save", systemImage: "checkmark", isEnabled: canSave) { save() }
                    .accessibilityIdentifier("mealEdit.save")
            }
        }
        .onAppear(perform: load)
    }

    private func number(_ title: String, unit: String, text: Binding<String>, id: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 120)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && value(kcal) != nil
    }

    private func value(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(cleaned), v >= 0, v < 20_000 else { return nil }
        return v
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        name = meal.name
        slot = MealLogging.slot(order: meal.slot) ?? .lunch
        kcal = Format.number(meal.kcal)
        protein = Format.number(meal.proteinG)
        if let entry {
            carbs = Format.number(entry.carbsG)
            fat = Format.number(entry.fatG)
        }
    }

    private func save() {
        guard let k = value(kcal) else { Haptics.error(); return }
        let p = value(protein) ?? meal.proteinG
        let title = name.trimmingCharacters(in: .whitespaces)
        meal.name = title
        meal.slot = MealSlot.allCases.firstIndex(of: slot) ?? meal.slot
        meal.kcal = k
        meal.proteinG = p
        meal.updatedAt = .now
        if let entry {
            entry.name = title
            entry.slotRaw = slot.rawValue
            entry.kcal = k
            entry.proteinG = p
            if let c = value(carbs) { entry.carbsG = c }
            if let f = value(fat) { entry.fatG = f }
        }
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
