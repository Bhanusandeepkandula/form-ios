import SwiftUI
import FormCore

/// "Edit": the person types their own calories (and macros) for the amount on screen. Saved as
/// "your value" for the food, per 100 g, so it is used the next time the food is logged
/// anywhere: search, Describe it, a photo or a barcode. Reset goes back to the database.
struct NutrientEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let foodName: String
    /// "2 rotis, 80 g".
    let amountText: String
    let initial: Nutrients
    /// Photo scans only have calories and protein.
    var showsMacros = true
    /// False when the food has no stored value (an AI-only item), so the edit is for this log only.
    let canRemember: Bool
    /// Show the "use this every time" switch; without it a remembered edit is always kept.
    var asksToRemember = true
    let onSave: @MainActor (Nutrients, _ remember: Bool) -> Void

    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var remember = true
    @FocusState private var focused: Field?

    private enum Field { case kcal, protein, carbs, fat }

    private func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private var kcalValue: Double? { number(kcal).flatMap { (0...2500).contains($0) ? $0 : nil } }

    private var macros: (protein: Double, carbs: Double, fat: Double)? {
        guard let p = number(protein), let c = number(carbs), let f = number(fat),
              [p, c, f].allSatisfy({ (0...500).contains($0) }) else { return nil }
        return (p, c, f)
    }

    private var canSave: Bool { kcalValue != nil && (!showsMacros || macros != nil) }

    /// Calories that don't match the macros (4, 4 and 9 kcal per gram), as a gentle note.
    private var mismatch: String? {
        guard showsMacros, let kcal = kcalValue, let m = macros else { return nil }
        let atwater = 4 * m.protein + 4 * m.carbs + 9 * m.fat
        guard atwater > 30, abs(kcal - atwater) > 0.25 * atwater else { return nil }
        return "Protein, carbs and fat add up to about \(Format.number(atwater)) kcal. Check the numbers."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Calories", text: $kcal, unit: "kcal", focus: .kcal, id: "edit.kcal")
                    if showsMacros {
                        field("Protein", text: $protein, unit: "g", focus: .protein, id: "edit.protein")
                        field("Carbs", text: $carbs, unit: "g", focus: .carbs, id: "edit.carbs")
                        field("Fat", text: $fat, unit: "g", focus: .fat, id: "edit.fat")
                    } else {
                        field("Protein", text: $protein, unit: "g", focus: .protein, id: "edit.protein")
                    }
                } header: {
                    Text("\(foodName), \(amountText)")
                } footer: {
                    if let mismatch { Text(mismatch).foregroundStyle(Palette.attention) }
                }
                if canRemember {
                    Section {
                        if asksToRemember {
                            Toggle("Use this every time", isOn: $remember)
                                .accessibilityIdentifier("edit.remember")
                        }
                    } footer: {
                        Text("Next time you log \(foodName.lowercased()), anywhere in FORM, it uses your numbers. You can go back to the database value.")
                    }
                }
            }
            .navigationTitle("Edit numbers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { Haptics.tap(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let kcal = kcalValue else { return }
                        Haptics.success()
                        let m = macros
                        onSave(Nutrients(kcal: kcal.rounded(), proteinG: m?.protein ?? number(protein) ?? 0,
                                         carbsG: m?.carbs ?? 0, fatG: m?.fat ?? 0), canRemember && remember)
                        dismiss()
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("edit.save")
                }
            }
            .keyboardDoneButton()
            .onAppear {
                kcal = Format.number(initial.kcal)
                protein = Format.number(initial.proteinG, decimals: 1)
                carbs = Format.number(initial.carbsG, decimals: 1)
                fat = Format.number(initial.fatG, decimals: 1)
                focused = .kcal
            }
        }
        .formSheetStyle(detents: [.medium, .large])
    }

    private func field(_ title: String, text: Binding<String>, unit: String, focus: Field, id: String) -> some View {
        HStack {
            Text(title).textStyle(.body)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused, equals: focus)
                .frame(maxWidth: 110)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
            Text(unit).foregroundStyle(Palette.inkSecondary)
        }
    }
}
