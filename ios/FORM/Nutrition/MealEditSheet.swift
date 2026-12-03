import SwiftData
import SwiftUI
import FormCore

/// A logged meal's details, opened by tapping it: when it was logged, whether the numbers are
/// measured or an estimate, the amount and extra nutrients, then its name, meal time and numbers
/// to edit (calories, protein, and carbs and fat when the log has them), and Delete. Saves to the
/// meal and its food log entry, so today's totals, widgets and the coach all see the change.
struct MealEditSheet: View {
    let meal: MealLog
    let entry: FoodLogEntry?
    /// The recipe for a logged dish, for "Split into ingredients"; nil hides it.
    var recipe: ((String) -> Recipe?)? = nil
    /// Deletes the meal once the sheet has closed; nil hides Delete.
    var onDelete: (@MainActor () -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var slot: MealSlot = .lunch
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var loaded = false
    @State private var confirmDelete = false

    /// The dish's ingredients at the share that was eaten; empty when it isn't a FORM recipe.
    private var unpacked: [UnpackedIngredient] {
        guard let entry, let id = entry.recipeID, let recipe = recipe?(id),
              let share = RecipeEngine.share(of: recipe, servings: entry.servings, cookedGrams: entry.grams) else { return [] }
        return RecipeEngine.unpack(recipe, share: share)
    }

    /// Logs each ingredient on the same day and meal, then removes the dish.
    private func split() {
        let parts = unpacked
        guard !parts.isEmpty else { return }
        Haptics.success()
        let slot = MealLogging.slot(order: meal.slot) ?? MealLogging.defaultSlot(for: meal.day)
        for part in parts {
            let draft = FoodLogDraft(name: part.name, slot: slot, nutrients: part.nutrients, foodID: part.foodID,
                                     grams: part.rawGrams, unit: .raw, source: .catalog,
                                     provenance: entry?.provenance ?? .estimated)
            _ = MealLogWriter.log(draft, day: meal.day, replacePlanned: false, context: context, isDemo: meal.isDemo)
        }
        try? context.save()
        onDelete?()
        dismiss()
    }

    /// A new log of the same food and portion today; the original stays as it was.
    private func logAgain() {
        Haptics.success()
        let nutrients = entry?.nutrients ?? Nutrients(kcal: meal.kcal, proteinG: meal.proteinG, carbsG: 0, fatG: 0)
        let draft = FoodLogDraft(name: meal.name, slot: MealLogging.defaultSlot(for: .now), nutrients: nutrients,
                                 foodID: entry?.foodID, recipeID: entry?.recipeID, restaurantDishID: entry?.restaurantDishID,
                                 grams: entry?.grams, servings: entry?.servings, unit: entry?.unit ?? .serving,
                                 source: entry?.source ?? .manual, provenance: entry?.provenance ?? (meal.isEstimate ? .estimated : .measured))
        _ = MealLogWriter.log(draft, context: context, isDemo: meal.isDemo)
        try? context.save()
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                details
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
                Section {
                    // Copy to today (OpenNutriTracker's "copy entry to today"): the same food and
                    // portion as a new log now, in the meal for this time of day.
                    Button(Calendar.current.isDateInToday(meal.day) ? "Log again" : "Log again today",
                           systemImage: "arrow.uturn.forward") { logAgain() }
                        .accessibilityIdentifier("mealEdit.logAgain")
                    // FoodYou's "Unpack": a logged dish becomes the ingredients that went into it,
                    // so one can be changed or removed.
                    if onDelete != nil, !unpacked.isEmpty {
                        Button("Split into \(unpacked.count) ingredients", systemImage: "square.split.2x2") { split() }
                            .accessibilityIdentifier("mealEdit.split")
                    }
                }
                if onDelete != nil {
                    Section {
                        Button("Delete meal", systemImage: "trash", role: .destructive) {
                            Haptics.tap()
                            confirmDelete = true
                        }
                        .foregroundStyle(Palette.attention)
                        .accessibilityIdentifier("mealEdit.delete")
                    }
                }
            }
            .navigationTitle(meal.name)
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
        .alert("Delete \(meal.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                Haptics.warning()
                onDelete?()
                dismiss()
            }
            Button("Keep it", role: .cancel) { Haptics.tap() }
        } message: {
            Text("It comes off today's total.")
        }
    }

    /// What was logged: the time, measured or estimate, the amount and the extra nutrients.
    private var details: some View {
        Section("Details") {
            LabeledContent("Logged", value: (entry?.createdAt ?? meal.updatedAt).formatted(date: .omitted, time: .shortened))
            LabeledContent("Values") {
                ProvenanceTag(provenance: meal.isEstimate ? .estimated : .measured)
            }
            if let entry {
                if let grams = entry.grams, grams > 0 {
                    LabeledContent("Amount", value: "\(Format.number(grams)) g")
                } else if let servings = entry.servings, servings > 0 {
                    LabeledContent("Amount", value: servings == 1 ? "1 serving" : "\(Format.number(servings, decimals: 1)) servings")
                }
                if entry.fiberG > 0 { LabeledContent("Fibre", value: "\(Format.number(entry.fiberG, decimals: 1)) g") }
                if entry.sugarsG > 0 { LabeledContent("Sugars", value: "\(Format.number(entry.sugarsG, decimals: 1)) g") }
                if entry.sodiumMg > 0 { LabeledContent("Sodium", value: "\(Format.number(entry.sodiumMg)) mg") }
            }
        }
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
        // No thousands separator: `value` reads a comma as a decimal point, so "1,200" would
        // come back as 1.2.
        kcal = Self.field(meal.kcal)
        protein = Self.field(meal.proteinG)
        if let entry {
            carbs = Self.field(entry.carbsG)
            fat = Self.field(entry.fatG)
        }
    }

    private static func field(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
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
