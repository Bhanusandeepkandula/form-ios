import SwiftUI
import UIKit
import FormCore

/// One recognised food, as the user edits it.
struct ScanItemDraft: Identifiable, Equatable {
    let id: UUID
    let candidate: ScanCandidate
    var name: String
    var grams: Double
    var included = true
    /// The person picked the AI's number over the database's.
    var useAI = false
    /// The person typed their own numbers for this portion: one figure, not a range.
    var typed = false
    /// Their own value for this food, from earlier AI picks (`FoodValueMemory`).
    var yours: FoodValueMemory.Value?

    init(_ candidate: ScanCandidate) {
        id = candidate.id
        self.candidate = candidate
        name = candidate.name
        grams = (candidate.gramsMid / 5).rounded() * 5
    }

    var portionEdited: Bool { abs(grams - candidate.gramsMid) > 2.5 }

    var canChoose: Bool { candidate.aiPer100 != nil && candidate.databasePer100 != nil }

    /// The per-100 g value in use when it isn't the candidate's own range.
    private var chosenPer100: FoodValueMemory.Value? { useAI ? candidate.aiPer100 : yours }

    private func range(_ per100: Double) -> ValueRange {
        let exact = portionEdited || typed
        let low = exact ? grams : candidate.gramsLow, high = exact ? grams : candidate.gramsHigh
        return ValueRange(low * per100 / 100, high * per100 / 100)
    }

    /// Energy for the current portion with one source's value, for the picker.
    func kcal(using value: FoodValueMemory.Value) -> Double { (value.kcal * grams / 100).rounded() }

    /// Energy range, nil when the server had no food-data match. With the suggested portion it
    /// is the server's range; once the user sets the grams, the remaining uncertainty is energy
    /// density, so the range narrows but stays a range.
    var kcal: ValueRange? {
        if let value = chosenPer100 { return range(value.kcal) }
        guard let low = candidate.kcalLow, let high = candidate.kcalHigh else { return nil }
        guard portionEdited, candidate.gramsLow > 0, candidate.gramsHigh > 0 else { return ValueRange(low, high) }
        let d1 = low / candidate.gramsLow
        let d2 = high / candidate.gramsHigh
        return ValueRange(grams * min(d1, d2), grams * max(d1, d2))
    }

    var proteinG: Double? {
        if let protein = chosenPer100?.protein { return protein * grams / 100 }
        guard let protein = candidate.proteinMid else { return nil }
        return candidate.gramsMid > 0 ? protein * grams / candidate.gramsMid : protein
    }
}

enum ScanRounding {
    /// Ranges are rounded to 10 kcal so a photo estimate never looks precise.
    static func kcal(_ r: ValueRange) -> ValueRange {
        ValueRange(Units.round(r.lower, toNearest: 10), Units.round(r.upper, toNearest: 10))
    }

    static func kcalText(_ r: ValueRange) -> String {
        let rounded = kcal(r)
        return "About \(Format.range(rounded.lower, rounded.upper)) kcal"
    }
}

/// Editable review of a photo estimate. Saves only when the user taps Save, and what it hands
/// over is always labelled as an estimate.
struct ScanReviewView: View {
    let result: ScanResult
    let preview: UIImage?
    let onSave: @MainActor (ScannedMeal) -> Void
    let onRetake: @MainActor () -> Void

    @Environment(AppModel.self) private var model: AppModel?
    @State private var items: [ScanItemDraft] = []
    @State private var oil: OilAmount?
    @State private var sauce: SauceAmount?
    @State private var answers: [String: String] = [:]
    @State private var loaded = false
    @State private var initial: [ScanItemDraft] = []
    @State private var editing: ScanItemDraft?
    @State private var confirmRetake = false
    /// The grams field grows with Dynamic Type so the typed portion never clips.
    @ScaledMetric(relativeTo: .body) private var gramsFieldWidth: CGFloat = 64

    /// True once the person has changed anything, so Retake asks before throwing it away.
    private var edited: Bool {
        items != initial || oil != nil || sauce != nil || !answers.isEmpty
    }

    private var included: [ScanItemDraft] { items.filter(\.included) }

    private var serverQuestions: [ScanQuestion] { result.questions.filter { !$0.isAboutOilOrSauce && !$0.text.isEmpty } }

    private var total: ValueRange {
        let known = included.compactMap(\.kcal)
        var low = known.map(\.lower).reduce(0, +)
        var high = known.map(\.upper).reduce(0, +)
        if let extra = oil?.kcal { low += extra.lower; high += extra.upper }
        return ValueRange(low, high)
    }

    /// Included foods with no energy estimate. They are saved by name but add nothing.
    private var unknownEnergy: [ScanItemDraft] { included.filter { $0.kcal == nil } }

    private var canSave: Bool { included.contains { $0.kcal != nil } }

    private var hiddenFatLikely: Bool { included.contains { $0.candidate.mayContainHiddenFat } }

    private var totalProtein: Double? {
        let values = included.compactMap(\.proteinG)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    var body: some View {
        Form {
            summarySection

            ForEach($items) { $item in
                Section {
                    HStack(spacing: Space.xs) {
                        FoodArt(category: .picture(name: item.name, foodID: item.candidate.databaseKey.flatMap(Self.foodID)), size: 44)
                            .accessibilityHidden(true)
                        TextField("Food name", text: $item.name)
                            .accessibilityLabel("Food name")
                        VoiceInputButton(text: $item.name)
                            .accessibilityIdentifier("scan.item.mic")
                    }
                    LabeledContent("Looks like", value: "\(Format.range(item.candidate.gramsLow, item.candidate.gramsHigh)) g")
                    HStack {
                        Text("Your portion")
                        Spacer()
                        TextField("Grams", value: $item.grams, format: .number.precision(.fractionLength(0)))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: gramsFieldWidth)
                            .accessibilityLabel("Portion in grams")
                        Text("g").foregroundStyle(Palette.inkSecondary)
                        Stepper("Portion", value: $item.grams, in: 5...2000, step: 10)
                            .labelsHidden()
                            .stepperFeedback(item.grams)
                    }
                    HStack(spacing: Space.xs) {
                        if let kcal = item.kcal {
                            Text(ScanRounding.kcalText(kcal))
                            Spacer()
                            ProvenanceTag(provenance: .estimated)
                        } else {
                            Text("No energy estimate for this food")
                                .foregroundStyle(Palette.inkSecondary)
                            Spacer()
                            ProvenanceTag(provenance: .missing)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if item.canChoose, let db = item.candidate.databasePer100, let ai = item.candidate.aiPer100 {
                        Picker("Numbers from", selection: $item.useAI) {
                            Text("\(item.yours == nil ? "Database" : "Yours") \(Format.number(item.kcal(using: item.yours ?? db))) kcal").tag(false)
                            Text("AI \(Format.number(item.kcal(using: ai))) kcal").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: item.useAI) { Haptics.selection() }
                        .accessibilityIdentifier("scan.item.source")
                    }
                    if item.kcal != nil || item.candidate.kcalLow != nil {
                        Button {
                            Haptics.tap()
                            editing = item
                        } label: {
                            Label("Edit numbers", systemImage: "pencil")
                        }
                        .accessibilityIdentifier("scan.item.edit")
                    }
                    if item.yours != nil {
                        Button("Use database value") {
                            Haptics.warning()
                            if let key = item.candidate.databaseKey { AIMemory.shared.resetFoodValue(key) }
                            item.yours = nil
                            item.useAI = false
                        }
                        .accessibilityIdentifier("scan.item.resetValue")
                    }
                    if let preparation = item.candidate.preparation, !preparation.isEmpty {
                        LabeledContent("Looks", value: preparation.prefix(1).uppercased() + preparation.dropFirst())
                    }
                    if let protein = item.proteinG {
                        Text("About \(Format.number(protein)) g protein").foregroundStyle(Palette.inkSecondary)
                    }
                    Text(item.candidate.confidenceTitle).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    if item.useAI {
                        Text("Nutrition from the AI estimate").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    } else if item.yours != nil {
                        Text("Your value, from your AI picks").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    } else if let source = item.candidate.nutritionSource {
                        Text(item.candidate.nutritionVerified == true ? "Nutrition from \(source)" : "Nutrition from \(source), not verified live")
                            .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                    ForEach(item.candidate.assumptions, id: \.self) { assumption in
                        Text("Assumes \(assumption.prefix(1).lowercased() + assumption.dropFirst())")
                            .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                    Toggle("Include in this meal", isOn: $item.included)
                        .onChange(of: item.included) { Haptics.selection() }
                } header: {
                    Text(item.name.isEmpty ? "Food" : item.name)
                }
                .accessibilityIdentifier("scan.item")
            }

            Section {
                Picker("Oil or ghee", selection: $oil) {
                    Text("Not answered").tag(OilAmount?.none)
                    ForEach(OilAmount.allCases) { amount in
                        Text(amount.title).tag(Optional(amount))
                    }
                }
                .accessibilityIdentifier("scan.oil")
                .onChange(of: oil) { Haptics.selection() }
                Picker("Sauce, chutney or gravy", selection: $sauce) {
                    Text("Not answered").tag(SauceAmount?.none)
                    ForEach(SauceAmount.allCases) { amount in
                        Text(amount.title).tag(Optional(amount))
                    }
                }
                .accessibilityIdentifier("scan.sauce")
                .onChange(of: sauce) { Haptics.selection() }
            } header: {
                Text("Oil and sauces")
            } footer: {
                Text(hiddenFatLikely
                     ? "This dish often has oil or ghee you can't see. A tablespoon adds about 120 kcal."
                     : "Photos can't show cooking oil. A tablespoon adds about 120 kcal.")
            }

            if !serverQuestions.isEmpty {
                Section("A few questions") {
                    ForEach(serverQuestions) { question in
                        questionRow(question)
                    }
                }
            }

            Section {
                Button("Retake photo") {
                    Haptics.tap()
                    if edited { confirmRetake = true } else { onRetake() }
                }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("scan.retake")
            } footer: {
                Text(canSave ? "Saved to today's meals as an estimate." : "None of these foods has an energy estimate. Log this meal by hand.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.elevated)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        // Save stays in reach however many foods the photo found, like the other logging steps.
        .bottomBar {
            PrimaryButton(title: "Save estimate", isEnabled: canSave) { save() }
                .tone(.panel)
                .accessibilityIdentifier("scan.save")
        }
        .accessibilityIdentifier("scan.review")
        .sheet(item: $editing) { draft in
            let now = items.first { $0.id == draft.id } ?? draft
            let mid = now.kcal.map { ($0.lower + $0.upper) / 2 } ?? 0
            NutrientEditSheet(foodName: now.name, amountText: "\(Int(now.grams.rounded())) g",
                              initial: Nutrients(kcal: mid.rounded(), proteinG: now.proteinG ?? 0, carbsG: 0, fatG: 0),
                              showsMacros: false, canRemember: now.candidate.databaseKey != nil) { n, remember in
                applyEdit(draft.id, n, remember: remember)
            }
        }
        .alert("Retake the photo?", isPresented: $confirmRetake) {
            Button("Retake", role: .destructive) {
                Haptics.warning()
                onRetake()
            }
            Button("Keep editing", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Your changes to this estimate are lost.")
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let values = AIMemory.shared.foodValues
            items = result.candidates.map { candidate in
                var draft = ScanItemDraft(candidate)
                draft.yours = candidate.databaseKey.flatMap { values.yours($0) }
                return draft
            }
            initial = items
        }
    }

    private var summarySection: some View {
        Section {
            HStack(alignment: .top, spacing: Space.m) {
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                        .accessibilityLabel("Your meal photo")
                }
                VStack(alignment: .leading, spacing: Space.xxs) {
                    let rounded = ScanRounding.kcal(total)
                    Numeral(value: Format.range(rounded.lower, rounded.upper), unit: "kcal", style: .numeralMedium)
                    if let protein = totalProtein {
                        Text("About \(Format.number(protein)) g protein").textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    }
                    ProvenanceTag(provenance: .estimated)
                }
            }
            .accessibilityElement(children: .combine)
            Text("From a photo, so it's a rough range. Adjust the portions to match what you ate.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            if oil == nil {
                Text("Cooking oil isn't counted until you answer below.")
                    .textStyle(.footnote).foregroundStyle(Palette.attention)
            }
            if !unknownEnergy.isEmpty {
                Text(unknownEnergy.count == 1 ? "One food has no energy estimate and isn't counted."
                                              : "\(unknownEnergy.count) foods have no energy estimate and aren't counted.")
                    .textStyle(.footnote).foregroundStyle(Palette.attention)
            }
            if let notes = result.notes, !notes.isEmpty {
                Text(notes).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private func questionRow(_ question: ScanQuestion) -> some View {
        if question.options.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(question.text)
                let answer = Binding(get: { answers[question.id] ?? "" }, set: { answers[question.id] = $0 })
                HStack(spacing: Space.xs) {
                    TextField("Your answer", text: answer)
                    VoiceInputButton(text: answer)
                        .accessibilityIdentifier("scan.answer.mic")
                }
            }
        } else {
            Picker(question.text, selection: Binding(get: { answers[question.id] ?? "" },
                                                     set: { answers[question.id] = $0 })) {
                Text("Not answered").tag("")
                ForEach(question.options, id: \.self) { option in Text(option).tag(option) }
            }
            .onChange(of: answers[question.id]) { Haptics.selection() }
        }
    }

    /// The database food id inside a `FoodValueMemory` key ("food:db-123").
    private static func foodID(_ key: String) -> String? { key.hasPrefix("food:") ? String(key.dropFirst(5)) : nil }

    /// The typed numbers for this portion become the food's value per 100 g.
    private func applyEdit(_ id: UUID, _ n: Nutrients, remember: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].grams > 0 else { return }
        let grams = items[i].grams
        let per100 = FoodValueMemory.Value(kcal: n.kcal / grams * 100, protein: n.proteinG / grams * 100)
        items[i].yours = per100
        items[i].useAI = false
        items[i].typed = true
        if remember, model?.isDemo != true, let key = items[i].candidate.databaseKey, let db = items[i].candidate.databasePer100 {
            AIMemory.shared.setFoodValue(key, yours: per100, database: db)
        }
    }

    private func save() {
        let kept = included
        guard canSave else { return }
        // Sample mode never teaches the real food values.
        for item in kept where item.canChoose && model?.isDemo != true {
            guard let key = item.candidate.databaseKey, let ai = item.candidate.aiPer100,
                  let db = item.candidate.databasePer100 else { continue }
            AIMemory.shared.recordPick(key, pickedAI: item.useAI, ai: ai, database: db)
        }
        var notes: [String] = ["Estimated from a photo."]
        for item in kept {
            notes.append(contentsOf: item.candidate.assumptions.map { "\(item.name) assumes \($0)" })
        }
        switch oil {
        case .noExtra?: notes.append("No extra cooking oil.")
        case .unsure?: notes.append("Cooking oil unknown, not counted.")
        case let amount?:
            if let r = amount.kcal { notes.append("Cooking oil \(amount.title.lowercased()), \(Format.range(r.lower, r.upper)) kcal added.") }
        case nil: notes.append("Cooking oil not answered, not counted.")
        }
        if sauce == .notIncluded { notes.append("Sauce on the side not counted.") }
        for item in unknownEnergy { notes.append("\(item.name) has no energy estimate, not counted.") }
        for question in serverQuestions {
            if let answer = answers[question.id], !answer.isEmpty { notes.append("\(question.text) \(answer)") }
        }

        let names = kept.map { $0.name.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var name = names.prefix(3).joined(separator: ", ")
        if names.count > 3 { name += " and more" }
        if name.isEmpty { name = "Scanned meal" }

        let meal = ScannedMeal(
            name: name,
            items: kept.map { ScannedMeal.Item(name: $0.name, grams: $0.grams.rounded(), kcal: $0.kcal.map(ScanRounding.kcal),
                                               proteinG: $0.proteinG.map { $0.rounded() }) },
            kcal: ScanRounding.kcal(total),
            proteinG: totalProtein.map { $0.rounded() },
            notes: notes)
        onSave(meal)
    }
}
