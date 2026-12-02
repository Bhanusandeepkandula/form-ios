import SwiftUI
import SwiftData
import FormCore

/// "Describe it": the person types or says what they ate, AI estimates each item (Apple's model
/// on this iPhone first, OpenAI only when it can't; see `estimateMeal`), and FORM
/// puts its food database value next to it (catalog values from the cited source, scaled to the
/// AI's grams). The person picks a value per item, fixes grams, removes items and logs the meal
/// through the usual write path. Without a key or consent it still offers the database alone.
struct MealDescribeView: View {
    @Environment(AIServices.self) private var ai
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var slot: MealSlot
    var initialText: String = ""
    let onLogged: @MainActor (LogReceipt) -> Void

    enum Phase: Equatable {
        case compose, working, failed(String), review
    }

    @State private var text = ""
    @State private var phase: Phase = .compose
    @State private var items: [MealReviewItem] = []
    @State private var usedAI = false
    @State private var dropped = 0
    @State private var task: Task<Void, Never>?
    /// The loader plays its finish (sparkle and check) before the review replaces it.
    @State private var cookingDone = false
    @State private var didSetUp = false
    @State private var showKey = false
    @State private var showConsent = false
    @State private var addText = ""
    @State private var addProblem: String?
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var totals: MealReviewTotals { MealReview.totals(items) }
    private var canLog: Bool { items.contains { $0.chosen != nil } && totals.chosen.kcal > 0 }

    var body: some View {
        FoodStepScroll {
            switch phase {
            case .compose, .failed: compose
            case .working: working
            case .review: review
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: phase)
        .bottomBar { bottomButton }
        .navigationDestination(isPresented: $showKey) { OpenAIKeySettingsView() }
        .navigationDestination(isPresented: $showConsent) { ConsentSettingsView() }
        .onAppear {
            guard !didSetUp else { return }
            didSetUp = true
            text = String(initialText.prefix(MealDescribing.maxDescriptionCharacters))
            focused = text.isEmpty
        }
        .onDisappear {
            // Pushing key or consent settings doesn't run a request, so only a real leave cancels.
            if phase == .working { task?.cancel() }
        }
    }

    // MARK: Compose

    @ViewBuilder
    private var compose: some View {
        FoodStepHeader(step: 1, title: "Describe your meal")
        MealSlotPicker(selection: $slot, compact: true)
        HStack(alignment: .bottom, spacing: 0) {
            TextField(MealDescribing.example, text: $text, axis: .vertical)
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
                .lineLimit(3...6)
                .focused($focused)
                .padding(Space.m)
                .accessibilityLabel("What did you eat")
                .accessibilityIdentifier("describe.text")
            VoiceInputButton(text: $text)
                .padding(.trailing, Space.xxs)
                .padding(.bottom, Space.xxs)
                .accessibilityIdentifier("describe.mic")
        }
        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
        .onChange(of: text) { _, new in
            if new.count > MealDescribing.maxDescriptionCharacters { text = String(new.prefix(MealDescribing.maxDescriptionCharacters)) }
        }
        if case .failed(let message) = phase {
            Notice(text: message, isAttention: true).accessibilityIdentifier("describe.error")
        }
        if let problem = ai.describeAIProblem {
            Notice(text: problem.message)
            switch problem {
            case .needsKey:
                SecondaryButton(title: "Add your OpenAI key", systemImage: "key") { showKey = true }
                    .accessibilityIdentifier("describe.addKey")
            case .needsConsent:
                SecondaryButton(title: "Open AI sharing", systemImage: "hand.raised") { showConsent = true }
                    .accessibilityIdentifier("describe.consent")
            case .offline:
                EmptyView()
            }
        } else {
            Text(ai.cloudBlocker == nil
                 ? "What you write goes to OpenAI with your key. The numbers come from FORM's food database wherever it has the food."
                 : "Read on this iPhone, nothing leaves it. The numbers come from FORM's food database wherever it has the food.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            if !ai.hasOnDeviceModel, ai.openAI.status == .rejected {
                SecondaryButton(title: "Check your OpenAI key", systemImage: "key") { showKey = true }
                    .accessibilityIdentifier("describe.checkKey")
            }
        }
    }

    // MARK: Working

    private var working: some View {
        CookingProgressView(title: "Estimating your meal", subtitle: "This takes a few seconds.", isDone: cookingDone)
            .frame(maxWidth: .infinity, minHeight: 280)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("describe.working")
    }

    // MARK: Review

    @ViewBuilder
    private var review: some View {
        FoodStepHeader(step: 2, title: "Look right?")
        if !usedAI {
            Notice(text: "Food database only, no AI. Items it doesn't know have no value.")
        }
        if dropped > 0 {
            Text(dropped == 1 ? "1 item couldn't be read and was left out." : "\(dropped) items couldn't be read and were left out.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        MealDescribeTotal(totals: totals, usedAI: usedAI, hasYourValues: items.contains { $0.yours != nil })
        if items.isEmpty {
            Text("No items left. Add one below or go back.").textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
        } else {
            GroupedPanel(nil) {
                ForEach($items) { $item in
                    MealDescribeItemRow(item: $item) { remove(item.id) }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .leading)))
                }
            }
        }
        addRow
        Button {
            Haptics.tap()
            phase = .compose
        } label: {
            Text("Edit what you wrote")
                .textStyle(.headline)
                .foregroundStyle(Palette.panelAccent)
                .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("describe.edit")
        Text("All values are estimates. Database values are the cited source's values scaled to the grams shown.")
            .textStyle(.footnote).foregroundStyle(Palette.inkTertiary)
    }

    /// Adds a food from the database by name ("1 banana", "a bowl of curd").
    private var addRow: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                TextField("Add an item, like 1 banana", text: $addText)
                    .textStyle(.body)
                    .foregroundStyle(Palette.ink)
                    .submitLabel(.done)
                    .onSubmit(add)
                    .accessibilityIdentifier("describe.add.text")
                VoiceInputButton(text: $addText)
                    .accessibilityIdentifier("describe.add.mic")
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Palette.onPanelAccent)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Palette.panelAccent))
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(addText.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("Add item")
                .accessibilityIdentifier("describe.add")
            }
            .padding(.leading, Space.m)
            .frame(minHeight: 56)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
            if let addProblem {
                Text(addProblem).textStyle(.footnote).foregroundStyle(Palette.attention)
                    .accessibilityIdentifier("describe.add.problem")
            }
        }
    }

    // MARK: Bottom

    @ViewBuilder
    private var bottomButton: some View {
        switch phase {
        case .compose, .failed:
            if ai.describeAIProblem == nil {
                PrimaryButton(title: LocalizedStringKey(phase == .compose ? "Estimate" : "Try again"), systemImage: "sparkles",
                              isEnabled: !trimmed.isEmpty) { estimate() }
                    .tone(.panel)
                    .accessibilityIdentifier("describe.estimate")
            } else {
                PrimaryButton(title: "Check the food database", isEnabled: !trimmed.isEmpty, haptic: false) { databaseOnly() }
                    .tone(.panel)
                    .accessibilityIdentifier("describe.databaseOnly")
            }
        case .working:
            SecondaryButton(title: "Cancel") {
                task?.cancel()
                phase = .compose
            }
            .tone(.panel)
            .accessibilityIdentifier("describe.cancel")
        case .review:
            PrimaryButton(title: "Log \(slot.title.lowercased())", isEnabled: canLog) { log() }
                .tone(.panel)
                .accessibilityIdentifier("describe.log")
        }
    }

    // MARK: Actions

    private func estimate() {
        let description = trimmed
        guard !description.isEmpty else { return }
        focused = false
        phase = .working
        cookingDone = false
        task?.cancel()
        task = Task {
            do {
                let estimate = try await ai.estimateMeal(description)
                try Task.checkCancellation()
                guard !estimate.items.isEmpty else {
                    phase = .failed(estimate.note ?? "No food found in that. Try naming each dish.")
                    Haptics.error()
                    return
                }
                // Let the loader's finish play (about 0.9 s) before the review swaps in.
                cookingDone = true
                if !reduceMotion {
                    try await Task.sleep(for: .seconds(0.9))
                }
                items = withYourValues(MealReview.items(from: estimate, fallback: FoodDatabase.match))
                dropped = estimate.dropped
                usedAI = true
                addProblem = nil
                phase = .review
                Haptics.success()
            } catch is CancellationError {
                phase = .compose
            } catch let problem as AIServices.DescribeAIProblem {
                phase = .failed(problem.message)
                Haptics.error()
            } catch let failure as DirectAIFailure {
                phase = .failed(failure.userMessage)
                Haptics.error()
            } catch {
                phase = .failed(DirectAIFailure.network.userMessage)
                Haptics.error()
            }
        }
    }

    /// Research values only, no AI: split the words, match each part, typical portions.
    private func databaseOnly() {
        focused = false
        let rows = withYourValues(MealReview.databaseOnly(trimmed, fallback: FoodDatabase.match))
        guard rows.contains(where: { $0.match != nil }) else {
            Haptics.error()
            phase = .failed("None of that is in the food database yet. Try simpler names, like rice or dal, or add it by hand.")
            return
        }
        Haptics.press()
        items = rows
        dropped = 0
        usedAI = false
        addProblem = nil
        phase = .review
    }

    private func add() {
        let words = addText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let rows = withYourValues(MealReview.databaseOnly(words, fallback: FoodDatabase.match))
        let found = rows.filter { $0.match != nil }
        guard !found.isEmpty else {
            Haptics.error()
            addProblem = "\(words.prefix(1).uppercased() + words.dropFirst()) isn't in the food database. Add it by hand after logging."
            return
        }
        Haptics.press()
        withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { items.append(contentsOf: found) }
        let missed = rows.filter { $0.match == nil }.map(\.name)
        addProblem = missed.isEmpty ? nil : "Not in the food database: \(missed.joined(separator: ", "))."
        addText = ""
    }

    private func remove(_ id: UUID) {
        Haptics.warning()
        withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { items.removeAll { $0.id == id } }
    }

    /// Foods the person keeps picking the AI's number for show their own value.
    private func withYourValues(_ rows: [MealReviewItem]) -> [MealReviewItem] {
        let values = AIMemory.shared.foodValues
        return rows.map { row in
            var row = row
            row.yours = row.memoryKey.flatMap { values.yours($0) }
            return row
        }
    }

    /// Where both numbers were on screen, which one was logged counts towards `FoodValueMemory`.
    private func rememberPicks() {
        guard !model.isDemo else { return }
        for item in items {
            guard let key = item.memoryKey, let ai = item.aiPer100, let match = item.match, item.amount > 0 else { continue }
            AIMemory.shared.recordPick(key, pickedAI: !item.usesDatabase, ai: ai, database: .init(match.per100g))
        }
    }

    /// One meal through the shared write path, so the day, widgets, snapshot and Health see it
    /// like any other log. `onLogged` plays the success haptic and shows the done screen.
    private func log() {
        guard canLog else { return }
        rememberPicks()
        let draft = FoodLogDraft(name: MealReview.mealName(items), slot: slot, nutrients: totals.chosen,
                                 servings: 1, unit: .serving, source: .described, provenance: .estimated)
        onLogged(MealLogWriter.log(draft, context: context, isDemo: model.isDemo).receipt)
    }
}

// MARK: - Total

/// What will be logged, the two sources side by side, and how far apart they are.
struct MealDescribeTotal: View {
    @Environment(\.surfaceTone) private var tone
    let totals: MealReviewTotals
    let usedAI: Bool
    var hasYourValues = false

    private var databaseTitle: String { hasYourValues ? "Database and your values" : "Food database" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: Format.number(totals.chosen.kcal), unit: "kcal", style: .numeralLarge)
                    .contentTransition(.numericText())
                Spacer(minLength: Space.xs)
                ProvenanceTag(provenance: .estimated)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Meal total, \(Format.number(totals.chosen.kcal)) kcal, estimate")
            TrackerStats([
                TrackerStatItem(value: Format.number(totals.chosen.proteinG), unit: "g", label: "Protein"),
                TrackerStatItem(value: Format.number(totals.chosen.carbsG), unit: "g", label: "Carbs"),
                TrackerStatItem(value: Format.number(totals.chosen.fatG), unit: "g", label: "Fat"),
            ])
            VStack(alignment: .leading, spacing: Space.xxs) {
                if usedAI, let ai = totals.ai {
                    Text("AI estimate \(Format.number(ai.kcal)) kcal").textStyle(.footnote).foregroundStyle(tone.ink2)
                }
                if let db = totals.database {
                    Text(totals.matched == totals.count
                         ? "\(databaseTitle) \(Format.number(db.kcal)) kcal"
                         : "\(databaseTitle) \(Format.number(db.kcal)) kcal for \(totals.matched) of \(totals.count) items")
                        .textStyle(.footnote).foregroundStyle(tone.ink2)
                } else {
                    Text("Nothing here is in the food database").textStyle(.footnote).foregroundStyle(tone.ink2)
                }
                if usedAI, let diff = totals.differenceText {
                    Text("\(diff) on the matched items").textStyle(.footnote).foregroundStyle(tone.attention)
                }
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("describe.total")
    }
}

// MARK: - Item row

/// One item: name and amount, the AI and database values side by side (stacked at
/// accessibility sizes), which one is used, the grams and Remove.
struct MealDescribeItemRow: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var item: MealReviewItem
    let onDelete: @MainActor () -> Void

    private var canChoose: Bool { item.aiNutrients != nil && item.databaseNutrients != nil }
    @State private var editing = false

    /// The database food behind the item, so its picture can come from its category.
    private var databaseFoodID: String? {
        if case .food(let id)? = item.match?.kind { return id }
        return nil
    }

    /// Pieces or helpings: +1 adds another roti. Steps a whole one; the grams stepper below is for fine tuning.
    private var quantity: Binding<Double>? {
        guard let piece = item.pieceGrams, piece > 0, item.quantity != nil else { return nil }
        return Binding(get: { max((item.amount / piece * 2).rounded() / 2, 0.5) },
                       set: { item.amount = min(max(($0 * piece).rounded(), 5), 3000) })
    }

    /// What the amount on screen is made of, for the edit sheet.
    private var shownNutrients: Nutrients? { item.chosen }

    /// The typed numbers: stored as the food's own value when it is in the database, else they
    /// replace the AI's numbers for this log.
    private func applyEdit(_ n: Nutrients, remember: Bool) {
        guard item.amount > 0 else { return }
        if let match = item.match {
            let per100 = FoodValueMemory.Value(n.scaled(by: 100 / item.amount))
            item.yours = per100
            item.choice = .database
            if remember, let key = item.memoryKey {
                AIMemory.shared.setFoodValue(key, yours: per100, database: .init(match.per100g))
            }
        } else if var ai = item.ai {
            ai.nutrients = n
            ai.amount = item.amount
            ai.assumption = "You edited these numbers."
            item.ai = ai
            item.choice = .ai
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.xs) {
                FoodArt(category: .picture(name: item.name, foodID: databaseFoodID), size: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(item.name).textStyle(.headline).foregroundStyle(tone.ink)
                    if !detail.isEmpty {
                        Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary)
                Spacer(minLength: Space.xs)
                if shownNutrients != nil {
                    Button {
                        Haptics.tap()
                        editing = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.body)
                            .foregroundStyle(tone.ink2)
                            .frame(width: Size.minTouch, height: Size.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit numbers for \(item.name)")
                    .accessibilityIdentifier("describe.item.edit")
                }
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.body)
                        .foregroundStyle(tone.ink2)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(item.name)")
                .accessibilityIdentifier("describe.item.remove")
            }
            if let assumption = item.ai?.assumption, !assumption.isEmpty {
                Text(assumption).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            if let note = item.amountNote {
                Text(note).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            if let n = item.ai?.nutrients,
               FoodChecks.caloriesDoubtful(kcal: n.kcal, protein: n.proteinG, carbs: n.carbsG, fat: n.fatG) {
                Text(FoodChecks.caloriesNote).textStyle(.footnote).foregroundStyle(tone.attention)
                    .accessibilityIdentifier("describe.item.kcalCheck")
            }
            if item.ai == nil && item.match == nil {
                Text("Not in the food database. Remove it, or add it by hand after logging.")
                    .textStyle(.footnote).foregroundStyle(tone.attention)
            } else {
                values
                if item.yours == nil, let diff = item.differenceText {
                    Text(diff).textStyle(.footnote).foregroundStyle(tone.attention)
                }
                if let match = item.match {
                    if item.yours == nil {
                        Text("\(match.basis). \(match.sourceLine).").textStyle(.footnote).foregroundStyle(tone.ink3)
                    } else {
                        Text("Your value. \(match.basis) says \(Format.number(match.nutrients(grams: item.amount).kcal)) kcal for this amount.")
                            .textStyle(.footnote).foregroundStyle(tone.ink3)
                        Button("Use database value") {
                            Haptics.warning()
                            if let key = item.memoryKey { AIMemory.shared.resetFoodValue(key) }
                            item.yours = nil
                            item.choice = .database
                        }
                        .textStyle(.footnote)
                        .frame(minHeight: Size.minTouch)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("describe.item.resetValue")
                    }
                }
                if let quantity, let piece = item.pieceGrams {
                    Stepper(value: quantity, in: 0.5...30, step: 1) {
                        HStack(spacing: Space.xs) {
                            Text("Quantity").textStyle(.body).foregroundStyle(tone.ink)
                            Text("\(MealLogging.quantityText(quantity.wrappedValue)) × \(Int(piece.rounded())) \(item.unit.rawValue)")
                                .textStyle(.body).foregroundStyle(tone.ink2).monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    }
                    .stepperFeedback(item.amount)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityLabel("Quantity for \(item.name)")
                    .accessibilityValue("\(MealLogging.quantityText(quantity.wrappedValue))")
                    .accessibilityIdentifier("describe.item.quantity")
                }
                Stepper(value: $item.amount, in: 5...3000, step: 10) {
                    Text(item.amountText).textStyle(.body).foregroundStyle(tone.ink).monospacedDigit()
                        .contentTransition(.numericText())
                }
                .stepperFeedback(item.amount)
                .frame(minHeight: Size.minTouch)
                .accessibilityLabel("Amount for \(item.name)")
                .accessibilityValue(item.amountText)
                .accessibilityIdentifier("describe.item.amount")
            }
        }
        .padding(.vertical, Space.s)
        .sheet(isPresented: $editing) {
            if let n = shownNutrients {
                NutrientEditSheet(foodName: item.name, amountText: "\(item.portion.isEmpty ? "" : item.portion + ", ")\(item.amountText)",
                                  initial: n, canRemember: item.match != nil && item.memoryKey != nil, onSave: applyEdit)
            }
        }
    }

    @ViewBuilder
    private var values: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.xs))
                                                  : AnyLayout(HStackLayout(alignment: .top, spacing: Space.xs))
        layout {
            if let ai = item.aiNutrients {
                MealValueTile(title: "AI estimate", nutrients: ai, isSelected: !item.usesDatabase, canChoose: canChoose) {
                    item.choice = .ai
                }
                .accessibilityIdentifier("describe.item.ai")
            }
            if let db = item.databaseNutrients {
                MealValueTile(title: item.yours == nil ? "Food database" : "Your value", nutrients: db,
                              isSelected: item.usesDatabase, canChoose: canChoose) {
                    item.choice = .database
                }
                .accessibilityIdentifier("describe.item.database")
            } else {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Food database").textStyle(.footnote).foregroundStyle(tone.ink2)
                    Text("Not in the food database").textStyle(.headline).foregroundStyle(tone.ink)
                }
                .padding(Space.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                    .strokeBorder(tone.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var detail: String {
        var parts: [String] = []
        if !item.portion.isEmpty { parts.append(item.portion) }
        // "100 g · 100 g" says it twice.
        if item.amount > 0, !MealReviewItem.isMeasure(item.portion) { parts.append(item.amountText) }
        if let ai = item.ai { parts.append(ai.confidence.title) }
        return parts.joined(separator: " · ")
    }

    /// "Dal, 1 bowl, AI 230 kcal, database 198 kcal, using database"
    private var summary: String {
        var parts = [item.name]
        if !item.portion.isEmpty { parts.append(item.portion) }
        if let ai = item.aiNutrients { parts.append("AI \(Format.number(ai.kcal)) kcal") }
        if let db = item.databaseNutrients {
            parts.append("database \(Format.number(db.kcal)) kcal")
        } else {
            parts.append("not in the food database")
        }
        if let diff = item.differenceText { parts.append(diff.lowercased()) }
        if item.chosen != nil { parts.append(item.usesDatabase ? "using database" : "using AI estimate") }
        return parts.joined(separator: ", ")
    }
}

/// One source's value for an item. A button when both values exist, so the person can pick.
struct MealValueTile: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let nutrients: Nutrients
    let isSelected: Bool
    let canChoose: Bool
    let select: @MainActor () -> Void

    private var hint: String { canChoose && !isSelected ? "Use this value" : "" }

    var body: some View {
        Button {
            guard !isSelected else { return }
            Haptics.selection()
            select()
        } label: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xxs) {
                    Text(title).textStyle(.footnote).foregroundStyle(tone.ink2)
                    Spacer(minLength: 0)
                    if isSelected && canChoose {
                        Image(systemName: "checkmark.circle.fill").font(.footnote).foregroundStyle(tone.accent)
                            .accessibilityHidden(true)
                    }
                }
                Numeral(value: Format.number(nutrients.kcal), unit: "kcal", style: .numeralMedium)
                    .contentTransition(.numericText())
                Text("Protein \(Format.number(nutrients.proteinG)) g, carbs \(Format.number(nutrients.carbsG)) g, fat \(Format.number(nutrients.fatG)) g")
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .monospacedDigit()
            .padding(Space.s)
            .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(tone.unselected))
            .overlay(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                .strokeBorder(isSelected && canChoose ? tone.accent : Color.clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(canChoose)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(Format.number(nutrients.kcal)) kcal, protein \(Format.number(nutrients.proteinG)) grams")
        .accessibilityAddTraits(isSelected && canChoose ? [.isSelected] : [])
        .accessibilityRemoveTraits(canChoose ? [] : [.isButton])
        .accessibilityHint(hint)
    }
}
