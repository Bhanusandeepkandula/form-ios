import SwiftUI
import SwiftData
import FormCore

/// Recipes that fit the profile's diet and allergies, checked against the catalog.
struct RecipeLibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @State private var query = ""
    @State private var slot: MealSlot?

    private var all: [Recipe] { store.library(model) }

    private var shown: [Recipe] {
        all.filter { r in
            (slot.map { r.slots.contains($0) } ?? true)
                && (query.isEmpty || r.name.localizedStandardContains(query) || r.summary.localizedStandardContains(query))
        }
        .sorted { $0.name < $1.name }
    }

    /// Library recipes hidden by diet, allergies or a failed check, for one honest line.
    private var hiddenCount: Int { store.recipes.count - all.count }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.s) {
                Numeral(value: "\(all.count)", unit: all.count == 1 ? "recipe fits you" : "recipes fit you", style: .numeralLarge)
                if hiddenCount > 0 {
                    Text("\(hiddenCount) hidden for your diet or allergies.")
                        .textStyle(.footnote).foregroundStyle(.secondary)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: Space.xs) {
                        ChoiceChip(title: "All", isSelected: slot == nil) { slot = nil }
                        ForEach(MealSlot.allCases, id: \.self) { s in
                            ChoiceChip(title: s.title, isSelected: slot == s) { slot = s }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        } content: {
            Panel(title: slot?.title ?? "All recipes", subtitle: "Per serving, estimate") {
                ContentStateView(state: shown.isEmpty ? .empty : .loaded(shown),
                                 emptyTitle: all.isEmpty ? "No recipes fit yet" : "No recipe matches",
                                 emptyMessage: all.isEmpty ? "Check the diet and allergies in your profile." : "Clear the search or pick another meal.") { list in
                    VStack(spacing: 0) {
                        ForEach(list) { recipe in
                            NavigationLink(value: NutritionRoute.recipe(recipe.id)) {
                                RecipeRow(recipe: recipe)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("recipes.\(recipe.id)")
                            if recipe.id != list.last?.id { NutritionDivider() }
                        }
                    }
                }
            }
        }
        .navigationTitle("Recipes")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .searchable(text: $query, prompt: "Search recipes")
    }
}

struct RecipeRow: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe

    var body: some View {
        let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.name).textStyle(.headline).foregroundStyle(tone.ink)
                Text(detail(n)).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func detail(_ n: RecipeNutrition?) -> String {
        var parts: [String] = []
        if let n { parts.append("\(Format.number(n.perServing.kcal)) kcal, \(Format.number(n.perServing.proteinG)) g protein") }
        parts.append("\(recipe.totalMinutes) min")
        if let cost = RecipeEngine.costPerServing(recipe) { parts.append("about \(NutritionText.usd(cost))") }
        return parts.joined(separator: ", ")
    }
}

/// One recipe: per-serving nutrition with its source, ingredients, steps and storage.
struct RecipeDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query private var pantryItems: [PantryItem]
    let recipeID: String
    @State private var servings: Double = 0
    @State private var showLog = false
    @State private var confirmCooked = false

    private var recipe: Recipe? { store.recipe(recipeID, model: model) }
    private var blockReason: String? {
        guard let base = store.recipes.first(where: { $0.id == recipeID }) else { return nil }
        let adapted = RecipeEngine.adapted(base, diet: store.diet(model), allergies: store.allergies(model)) ?? base
        return RecipeEngine.blockReason(adapted, diet: store.diet(model), allergies: store.allergies(model))
    }

    var body: some View {
        Group {
            if let recipe {
                content(recipe)
            } else {
                ScreenScroll {
                    EmptyView()
                } content: {
                    Panel(title: "Recipe") {
                        ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "Recipe not found",
                                                         emptyMessage: "Go back and pick another.") { _ in EmptyView() }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func content(_ recipe: Recipe) -> some View {
        let evaluation = RecipeEngine.evaluate(recipe, catalog: store.catalog)
        let scaled = recipe.scaled(toServings: servings > 0 ? servings : recipe.servings)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(recipe.summary).textStyle(.body).foregroundStyle(.secondary)
                if let reason = blockReason {
                    Notice(text: reason, isAttention: true)
                }
                if let n = evaluation.nutrition {
                    NutrientPreview(nutrients: n.perServing, provenance: n.provenance,
                                    sourceLine: "Per serving, \(recipe.servingLabel). USDA FoodData Central values, not yet verified.")
                } else {
                    Notice(text: evaluation.issues.first?.message ?? "This recipe failed its nutrition check.", isAttention: true)
                }
            }
        } content: {
            Panel(title: "Ingredients", subtitle: "Raw weights for \(NutritionText.servings(scaled.servings)), oil included") {
                NutritionAmountField(title: "Servings", value: $servings, step: 1, range: 1...20, unit: servings == 1 ? "serving" : "servings")
                    .accessibilityIdentifier("recipe.servings")
                VStack(spacing: 0) {
                    ForEach(Array(scaled.ingredients.enumerated()), id: \.offset) { i, item in
                        NutritionValueRow(label: ingredientName(item), value: "\(Format.number(item.rawGrams)) g")
                        if i < scaled.ingredients.count - 1 { NutritionDivider() }
                    }
                }
                Text("Makes about \(Format.number(scaled.cookedYieldG)) g cooked, \(Format.number(recipe.cookedGramsPerServing)) g a serving.")
                    .textStyle(.footnote).foregroundStyle(.secondary)
                if let cost = RecipeEngine.costPerServing(recipe, prices: store.prices(context: context, isDemo: model.isDemo)) {
                    Text("About \(NutritionText.usd(cost)) a serving, estimated prices.")
                        .textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
            Panel(title: "Steps", subtitle: "\(recipe.prepMinutes) min prep, \(recipe.cookMinutes) min cooking") {
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text("\(i + 1)").textStyle(.numeralMedium).foregroundStyle(Palette.panelAccent).frame(width: 28, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.text).textStyle(.body)
                            Text("\(step.minutes) min").textStyle(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if !recipe.equipment.isEmpty {
                    Text("You need \(recipe.equipment.joined(separator: ", ").lowercased()).")
                        .textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
            Panel(title: "Storage and reheating") {
                Text(recipe.storage.note).textStyle(.body)
                Text(recipe.storage.reheat).textStyle(.body)
                Text(storageLine(recipe)).textStyle(.footnote).foregroundStyle(.secondary)
                Text(recipe.storage.source).textStyle(.footnote).foregroundStyle(.tertiary)
            }
            if !recipe.substitutions.isEmpty {
                Panel(title: "Swaps") {
                    ForEach(recipe.substitutions, id: \.self) { Text($0).textStyle(.body) }
                }
            }
            if let n = evaluation.nutrition {
                Panel(title: "Allergens and diet") {
                    Text(n.allergens.isEmpty ? "None of the nine major allergens." : n.allergens.sorted().map(\.title).joined(separator: ", "))
                        .textStyle(.body)
                    Text(n.diet.title).textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(recipe.name)
        .bottomBar {
            HStack(spacing: Space.s) {
                SecondaryButton(title: "I cooked this") { confirmCooked = true }
                    .accessibilityIdentifier("recipe.cooked")
                PrimaryButton(title: "Log a serving", isEnabled: evaluation.isValid && blockReason == nil) { showLog = true }
                    .accessibilityIdentifier("recipe.log")
            }
        }
        .onAppear { if servings == 0 { servings = recipe.servings } }
        .sheet(isPresented: $showLog) {
            NavigationStack {
                PortionEditorView(item: .recipe(recipe.id)) { showLog = false }
            }
            .environment(store)
        }
        .confirmationDialog("Take \(NutritionText.servings(scaled.servings)) of ingredients out of the pantry?",
                            isPresented: $confirmCooked, titleVisibility: .visible) {
            Button("Update pantry") {
                store.useFromPantry(recipe, servings: scaled.servings,
                                    pantryItems: pantryItems.filter { $0.isDemo == model.isDemo }, context: context)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func ingredientName(_ item: RecipeIngredient) -> String {
        let name = store.catalog.food(item.foodID)?.plainName ?? item.foodID
        return item.note.map { "\(name), \($0)" } ?? name
    }

    private func storageLine(_ recipe: Recipe) -> String {
        let s = recipe.storage
        var line = "Fridge \(s.fridgeDaysMin)–\(s.fridgeDaysMax) days"
        if let months = s.freezerMonths { line += ", freezer up to \(months) \(months == 1 ? "month" : "months")" } else { line += ", don't freeze" }
        if let f = s.cookToF, let c = s.cookToC { line += ". Cook to \(f) °F (\(c) °C)" }
        return line + "."
    }
}
