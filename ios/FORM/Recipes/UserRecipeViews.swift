import SwiftUI
import SwiftData
import FormCore

// The person's own recipes in the Recipes tab: the grid card, the recipe page (rename, servings,
// log, delete) and the log sheet. Numbers are the model's estimates per serving, always labelled.

/// Grid card that sits beside the built-in recipe cards. A recipe that breaks the person's
/// preferences (saved before they changed) carries a warning badge, never the usual one.
struct UserRecipeGridCard: View {
    @Environment(AppModel.self) private var model
    let recipe: UserRecipe

    var body: some View {
        let photo = RecipePhotoCache.image(recipe.imageFileName)
        let conflict = RecipeGuard.check(recipe.draft, rules: model.recipePreferences.hardRules)
        RecipeTile(title: recipe.name,
                            meta: RecipeTileStyle.meta(kcal: recipe.kcal, proteinG: recipe.proteinG, minutes: recipe.cookMinutes),
                            pastel: RecipeTileStyle.pastel(for: recipe.name),
                            badge: conflict == nil ? "sparkles" : "exclamationmark.triangle.fill",
                            fillsArt: photo != nil) {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 120)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .bottomLeading) { AIImageTag().padding(Space.xs) }
                    .accessibilityHidden(true)
            } else {
                UserRecipeArt(recipe: recipe, size: 128, showsLabel: false)
            }
        }
        .accessibilityLabel(UserRecipeText.label(recipe) + (conflict.map { ". Breaks your preferences. " + $0 } ?? ""))
    }
}

enum UserRecipeText {
    static func label(_ r: UserRecipe) -> String {
        "\(r.name), your recipe, about \(Format.number(r.kcal)) kcal and \(Format.number(r.proteinG)) grams protein a serving, \(r.cookMinutes) minutes"
    }

    static func macros(_ n: Nutrients) -> String {
        "\(Format.number(n.proteinG)) g protein · \(Format.number(n.carbsG)) g carbs · \(Format.number(n.fatG)) g fat"
    }
}

/// One saved recipe, laid out like the built-in recipe page: the tile's pastel with the AI photo
/// or the illustration, then the name, numbers, ingredients and steps on white. The name and
/// servings can change; servings scale the ingredients, the per-serving numbers stay. Delete asks
/// first; the presenter deletes on dismiss.
struct UserRecipeDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var recipe: UserRecipe
    /// Deletes after this sheet is gone, so nothing draws a deleted record.
    let onDelete: @MainActor () -> Void
    @State private var name = ""
    @State private var confirmDelete = false
    @State private var logging = false
    @State private var confirmPhoto = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        let maker = RecipePhotoMaker.shared
        let conflict = RecipeGuard.check(recipe.draft, rules: model.recipePreferences.hardRules)
        RecipePageFrame(pastel: RecipeTileStyle.pastel(for: recipe.name), closeID: "userRecipe.close",
                        onClose: {
                            commitName()
                            dismiss()
                        }) {
            hero(making: maker.pending.contains(recipe.id))
        } content: {
            header(conflict: conflict)
            nutrition
            ingredients
            steps
            photoRow(maker)
            Label(recipe.source.title + ", " + recipe.createdAt.formatted(date: .abbreviated, time: .omitted),
                  systemImage: "sparkles")
                .textStyle(.footnote).foregroundStyle(Palette.inkTertiary)
            Button(role: .destructive) {
                Haptics.tap()
                confirmDelete = true
            } label: {
                Label("Delete recipe", systemImage: "trash").textStyle(.headline).frame(maxWidth: .infinity, minHeight: Size.minTouch)
            }
            .tint(Palette.attention)
            .accessibilityIdentifier("userRecipe.delete")
        }
        .scrollDismissesKeyboard(.interactively)
        .dismissesKeyboardOnTap()
        .bottomBar {
            PrimaryButton(title: "Log it") { logging = true }
                .tone(.panel)
                .accessibilityIdentifier("userRecipe.log")
        }
        .tone(.panel)
        .onAppear { name = recipe.name }
        .stepperFeedback(recipe.servings)
        .alert("Delete \(recipe.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                Haptics.warning()
                onDelete()
                dismiss()
            }
            .accessibilityIdentifier("userRecipe.delete.confirm")
            Button("Keep it", role: .cancel) { Haptics.tap() }
        } message: {
            Text("It leaves your recipe book. Meals you already logged stay.")
        }
        .alert("Make an AI photo of this dish?", isPresented: $confirmPhoto) {
            Button("Make photo") {
                Haptics.press()
                maker.make(for: recipe, ai: ai, context: context)
            }
            Button("Not now", role: .cancel) { Haptics.tap() }
        } message: {
            Text("It costs a few cents and takes about a minute. The illustration stays until it's ready.")
        }
        .sheet(isPresented: $logging) {
            UserRecipeLogSheet(recipe: recipe)
                .environment(store)
                .formSheetStyle(detents: [.medium, .large])
        }
    }

    /// The AI photo full-bleed with its "AI image" tag, or the illustration large on the pastel.
    @ViewBuilder
    private func hero(making: Bool) -> some View {
        if let photo = RecipePhotoCache.image(recipe.imageFileName) {
            Color.clear
                .overlay {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .accessibilityHidden(true)
                }
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    AIImageTag()
                        .padding(.leading, Space.gutter)
                        .padding(.bottom, Radius.sheet + Space.xs)
                }
        } else {
            FoodArt(category: FoodArtCategory(rawValue: recipe.draft.artKey), size: 220, backdrop: false)
                .overlay {
                    if making {
                        ProgressView()
                            .padding(Space.xs)
                            .background(Circle().fill(Palette.surface.opacity(0.9)))
                            .accessibilityLabel("Making the photo")
                    }
                }
                .padding(.top, Space.l)
                .padding(.bottom, Radius.sheet)
        }
    }

    private func header(conflict: String?) -> some View {
        let portions = NutritionText.servings(Double(recipe.servings))
        var meta = ["\(recipe.cookMinutes) min", recipe.mealType.title]
        if !recipe.cuisine.isEmpty { meta.append(recipe.cuisine) }
        meta.append(portions)
        let spoken = (["\(recipe.cookMinutes) minutes"] + meta.dropFirst()).joined(separator: ", ")
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                TextField("Recipe name", text: $name)
                    .textStyle(.largeTitle)
                    .foregroundStyle(Palette.ink)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit(commitName)
                    .onChange(of: nameFocused) { _, focused in if !focused { commitName() } }
                    .accessibilityLabel("Recipe name")
                    .accessibilityHint("Edit to rename")
                    .accessibilityIdentifier("userRecipe.name")
                VoiceInputButton(text: $name)
                    .accessibilityIdentifier("userRecipe.name.mic")
            }
            // Dictation without the keyboard up saves as it lands.
            .onChange(of: name) { if !nameFocused { commitName() } }
            Text(meta.joined(separator: " · "))
                .textStyle(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSecondary)
                .contentTransition(.numericText())
                .accessibilityLabel(spoken)
            if !recipe.summary.isEmpty {
                Text(recipe.summary).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    .padding(.top, Space.xs)
            }
            if let conflict {
                Notice(text: conflict, isAttention: true)
                    .padding(.top, Space.xs)
            }
        }
    }

    private var nutrition: some View {
        GroupedPanel("Per serving") {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: Format.number(recipe.kcal), unit: "kcal", style: .numeralLarge)
                    Spacer(minLength: Space.xs)
                    ProvenanceTag(provenance: .estimated)
                }
                MacroBars(nutrients: recipe.perServing)
                Text("AI estimate from typical ingredients, not measured.")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            .padding(.vertical, Space.m)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("userRecipe.numbers")
    }

    private var ingredients: some View {
        GroupedPanel("Ingredients") {
            HStack(spacing: Space.m) {
                Text("Servings").textStyle(.body).foregroundStyle(Palette.ink)
                Spacer()
                Stepper(value: Binding(get: { recipe.servings }, set: { recipe.setServings($0); try? context.save() }), in: 1...12) {
                    Text(NutritionText.servings(Double(recipe.servings)))
                        .textStyle(.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Palette.ink)
                }
                .fixedSize()
                .accessibilityIdentifier("userRecipe.servings")
            }
            .padding(.vertical, Space.s)
            .frame(minHeight: Size.minTouch)
            ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, item in
                Text(item.line)
                    .textStyle(.body)
                    .foregroundStyle(Palette.ink)
                    .padding(.vertical, Space.s)
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
                    .contentTransition(.numericText())
            }
        }
        .animation(Motion.number, value: recipe.servings)
    }

    private var steps: some View {
        GroupedPanel("Steps") {
            ForEach(Array(recipe.steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("\(i + 1)")
                        .textStyle(.headline)
                        .monospacedDigit()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minWidth: Space.gutter, alignment: .leading)
                    Text(step).textStyle(.body).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.s)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Step \(i + 1). \(step)")
            }
        }
    }

    @ViewBuilder
    private func photoRow(_ maker: RecipePhotoMaker) -> some View {
        if recipe.imageFileName == nil {
            if maker.pending.contains(recipe.id) {
                Label("Making the photo. You can close this.", systemImage: "hourglass")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            } else {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    SecondaryButton(title: "Make an AI photo", systemImage: "photo") { confirmPhoto = true }
                        .disabled(ai.recipeAIProblem != nil)
                        .accessibilityIdentifier("userRecipe.photo")
                    if maker.failed.contains(recipe.id) {
                        Text("The photo didn't work this time. The illustration stays.")
                            .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
        }
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { name = recipe.name; return }
        guard trimmed != recipe.name else { return }
        recipe.name = String(trimmed.prefix(80))
        name = recipe.name
        try? context.save()
    }
}

/// Meal and portion, then log. Logged as an estimate with the recipe's per-serving numbers.
struct UserRecipeLogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let recipe: UserRecipe
    @State private var slot: MealSlot = NutritionText.slot()
    @State private var servings = 1.0

    var body: some View {
        let n = recipe.perServing.scaled(by: servings)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Log \(recipe.name)").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                FlowLayout(spacing: Space.xs) {
                    ForEach(MealSlot.allCases, id: \.self) { s in
                        ChoiceChip(title: s.title, isSelected: slot == s) { slot = s }
                            .accessibilityIdentifier("userRecipeLog.slot.\(s.rawValue)")
                    }
                }
                HStack {
                    Text("Portion").textStyle(.headline).foregroundStyle(Palette.ink)
                    Spacer()
                    Stepper(value: $servings, in: 0.5...6, step: 0.5) {
                        Text(NutritionText.servings(servings)).textStyle(.headline).monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(Palette.ink)
                    }
                    .fixedSize()
                    .accessibilityIdentifier("userRecipeLog.servings")
                }
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: Format.number(n.kcal), unit: "kcal", style: .numeralLarge)
                        .contentTransition(.numericText())
                    Spacer()
                    ProvenanceTag(provenance: .estimated)
                }
                Text(UserRecipeText.macros(n)).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            .padding(Space.gutter)
            .animation(Motion.number, value: servings)
        }
        .bottomBar {
            PrimaryButton(title: "Log it") { log(n) }
                .accessibilityIdentifier("userRecipeLog.save")
        }
        .stepperFeedback(servings)
    }

    private func log(_ n: Nutrients) {
        let draft = FoodLogDraft(name: recipe.name, slot: slot, nutrients: n, servings: servings, unit: .serving,
                                 source: .recipe, provenance: .estimated)
        store.log(draft, context: context, isDemo: model.isDemo)
        Haptics.success()
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            dismiss()
        }
    }
}
