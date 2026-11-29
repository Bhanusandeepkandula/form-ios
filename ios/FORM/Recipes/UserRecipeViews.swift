import SwiftUI
import SwiftData
import FormCore

// The person's own recipes in the Recipes tab: the grid card, the recipe page (rename, servings,
// log, delete) and the log sheet. Numbers are the model's estimates per serving, always labelled.

/// Grid card that sits beside the built-in recipe cards.
struct UserRecipeGridCard: View {
    let recipe: UserRecipe

    var body: some View {
        let photo = RecipePhotoCache.image(recipe.imageFileName)
        RecipeTile<AnyView>(title: recipe.name,
                            meta: RecipeTileStyle.meta(kcal: recipe.kcal, proteinG: recipe.proteinG, minutes: recipe.cookMinutes),
                            pastel: RecipeTileStyle.pastel(for: recipe.name),
                            badge: "sparkles",
                            fillsArt: photo != nil) {
            if let photo {
                AnyView(Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 120)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .bottomLeading) { AIImageTag().padding(Space.xs) }
                    .accessibilityHidden(true))
            } else {
                AnyView(UserRecipeArt(recipe: recipe, size: 128, showsLabel: false))
            }
        }
        .accessibilityLabel(UserRecipeText.label(recipe))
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

/// One saved recipe as a white sheet. The name and servings can change; servings scale the
/// ingredients, the per-serving numbers stay. Delete asks first; the presenter deletes on dismiss.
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
        let conflict = RecipeDrafting.conflict(recipe.draft, diet: store.diet(model), allergies: store.allergies(model))
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                UserRecipeArt(recipe: recipe, size: 180)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.m)
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.xs) {
                        TextField("Recipe name", text: $name)
                            .textStyle(.title)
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
                    HStack(spacing: Space.xs) {
                        MetaChip(symbol: "clock", text: "\(recipe.cookMinutes) min")
                        MetaChip(symbol: "sun.horizon", text: recipe.mealType.title)
                        if !recipe.cuisine.isEmpty { MetaChip(symbol: "globe", text: recipe.cuisine) }
                    }
                    if !recipe.summary.isEmpty {
                        Text(recipe.summary).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    }
                    if let conflict { Notice(text: conflict, isAttention: true) }
                }
                nutrition
                servingsRow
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
            .padding(.horizontal, Space.gutter)
            .padding(.bottom, Space.xxl)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .dismissesKeyboardOnTap()
        // Same close as the built-in recipe page.
        .overlay(alignment: .topTrailing) {
            GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") {
                commitName()
                dismiss()
            }
            .padding(Space.m)
            .accessibilityIdentifier("userRecipe.close")
        }
        .bottomBar {
            PrimaryButton(title: "Log it") { logging = true }
                .accessibilityIdentifier("userRecipe.log")
        }
        .onAppear { name = recipe.name }
        .stepperFeedback(recipe.servings)
        .confirmationDialog("Delete \(recipe.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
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
        .confirmationDialog("Make an AI photo of this dish?", isPresented: $confirmPhoto, titleVisibility: .visible) {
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

    private var nutrition: some View {
        PastelCard(.lemon) {
            HStack(alignment: .firstTextBaseline) {
                Text("Per serving").textStyle(.headline)
                Spacer(minLength: Space.xs)
                ProvenanceTag(provenance: .estimated)
            }
            Numeral(value: Format.number(recipe.kcal), unit: "kcal", style: .numeralLarge)
            Text(UserRecipeText.macros(recipe.perServing)).textStyle(.footnote).foregroundStyle(.secondary)
            Text("AI estimate from typical ingredients, not measured.").textStyle(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("userRecipe.numbers")
    }

    private var servingsRow: some View {
        HStack(spacing: Space.m) {
            Text("Servings").textStyle(.headline).foregroundStyle(Palette.ink)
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
    }

    private var ingredients: some View {
        GroupedPanel("Ingredients") {
            ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, item in
                Text(item.line)
                    .textStyle(.body)
                    .foregroundStyle(Palette.ink)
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
                    Text(step).textStyle(.body).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.xs)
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
