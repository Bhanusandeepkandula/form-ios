import SwiftUI
import SwiftData
import FormCore

/// What the portion editor is sizing.
enum LoggableItem: Hashable, Identifiable {
    case food(String)
    case recipe(String)
    case saved(UUID)

    var id: String {
        switch self {
        case .food(let id): "food-\(id)"
        case .recipe(let id): "recipe-\(id)"
        case .saved(let id): "saved-\(id.uuidString)"
        }
    }
}

/// Search the catalog and recipes, or pick a recent or favourite meal, then size the portion.
struct FoodLogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedMeal.lastUsedAt, order: .reverse) private var saved: [SavedMeal]
    @State private var query = ""
    @State private var scope: Scope = .recipes
    @State private var path: [LoggableItem] = []
    var initialSlot: MealSlot? = nil

    enum Scope: String, CaseIterable, Identifiable {
        case recipes = "Recipes", foods = "Foods"
        var id: String { rawValue }
    }

    private var mine: [SavedMeal] { saved.filter { $0.isDemo == model.isDemo } }
    private var favourites: [SavedMeal] { mine.filter(\.isFavourite) }
    private var recents: [SavedMeal] { Array(mine.filter { !$0.isFavourite }.prefix(6)) }

    private var foods: [Food] {
        store.catalog.search(query, diet: store.diet(model), allergies: store.allergies(model))
    }

    private var recipes: [Recipe] {
        let all = store.library(model)
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all.sorted { $0.name < $1.name } }
        return all.filter { $0.name.localizedStandardContains(q) || $0.summary.localizedStandardContains(q) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScreenScroll {
                Picker("Search in", selection: $scope) {
                    ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("foodLog.scope")
            } content: {
                if query.isEmpty, !favourites.isEmpty { savedPanel("Favourites", favourites) }
                if query.isEmpty, !recents.isEmpty { savedPanel("Recent", recents) }
                switch scope {
                case .recipes: recipesPanel
                case .foods: foodsPanel
                }
            }
            .navigationTitle("Log food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Chicken, perugu, pesarattu")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .navigationDestination(for: LoggableItem.self) { item in
                PortionEditorView(item: item, initialSlot: initialSlot) { dismiss() }
            }
        }
    }

    private func savedPanel(_ title: String, _ meals: [SavedMeal]) -> some View {
        Panel(title: title) {
            VStack(spacing: 0) {
                ForEach(meals) { meal in
                    NavigationLink(value: LoggableItem.saved(meal.id)) {
                        NutritionNavRow(title: meal.name, detail: "\(Format.number(meal.kcal)) kcal, \(Format.number(meal.proteinG)) g protein")
                    }
                    .buttonStyle(.plain)
                    if meal.id != meals.last?.id { NutritionDivider() }
                }
            }
        }
    }

    private var recipesPanel: some View {
        Panel(title: "Recipes", subtitle: "Per serving, from USDA-based catalog values") {
            ContentStateView(state: recipes.isEmpty ? .empty : .loaded(recipes),
                             emptyTitle: "No recipe matches",
                             emptyMessage: "Try a food name, or switch to Foods.") { list in
                VStack(spacing: 0) {
                    ForEach(list) { recipe in
                        NavigationLink(value: LoggableItem.recipe(recipe.id)) {
                            NutritionNavRow(title: recipe.name, detail: detail(recipe))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("foodLog.recipe.\(recipe.id)")
                        if recipe.id != list.last?.id { NutritionDivider() }
                    }
                }
            }
        }
    }

    private var foodsPanel: some View {
        Panel(title: "Foods", subtitle: "Per 100 g") {
            ContentStateView(state: foods.isEmpty ? .empty : .loaded(foods),
                             emptyTitle: "No food matches",
                             emptyMessage: "Try the English or Telugu name, like perugu for curd.") { list in
                VStack(spacing: 0) {
                    ForEach(list) { food in
                        NavigationLink(value: LoggableItem.food(food.id)) {
                            NutritionNavRow(title: food.name,
                                            detail: "\(Format.number(food.per100g.kcal)) kcal, \(Format.number(food.per100g.proteinG, decimals: 1)) g protein")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("foodLog.food.\(food.id)")
                        if food.id != list.last?.id { NutritionDivider() }
                    }
                }
            }
        }
    }

    private func detail(_ recipe: Recipe) -> String {
        guard let n = RecipeEngine.nutrition(recipe, catalog: store.catalog) else { return recipe.servingLabel }
        return "\(Format.number(n.perServing.kcal)) kcal, \(Format.number(n.perServing.proteinG)) g protein, \(recipe.servingLabel)"
    }
}

/// Size a portion in grams (raw or cooked) or servings and see the nutrition update live.
struct PortionEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query private var saved: [SavedMeal]
    let item: LoggableItem
    var initialSlot: MealSlot? = nil
    let onSaved: @MainActor () -> Void

    @State private var unit: PortionUnit = .serving
    @State private var grams: Double = 100
    @State private var servings: Double = 1
    @State private var slot: MealSlot = .lunch
    @State private var favourite = false
    @State private var didSetUp = false

    private var food: Food? {
        if case .food(let id) = item { return store.catalog.food(id) }
        if case .saved(let id) = item, let meal = saved.first(where: { $0.id == id }), let fid = meal.foodID { return store.catalog.food(fid) }
        return nil
    }

    private var recipe: Recipe? {
        if case .recipe(let id) = item { return store.recipe(id, model: model) }
        if case .saved(let id) = item, let meal = saved.first(where: { $0.id == id }), let rid = meal.recipeID { return store.recipe(rid, model: model) }
        return nil
    }

    private var savedMeal: SavedMeal? {
        if case .saved(let id) = item { return saved.first { $0.id == id } }
        return nil
    }

    private var title: String { recipe?.name ?? food?.name ?? savedMeal?.name ?? "Portion" }

    private var units: [PortionUnit] {
        if let recipe {
            return recipe.cookedYieldG > 0 ? [.serving, .cooked] : [.serving]
        }
        guard let food else { return [.serving] }
        var out: [PortionUnit] = [food.state == .raw ? .raw : .asSold]
        if food.state == .raw, food.cookedYield != nil { out.append(.cooked) }
        if food.servingGrams != nil { out.append(.serving) }
        return out
    }

    /// nil when the portion cannot be computed honestly.
    private var nutrients: Nutrients? {
        if let recipe, let n = RecipeEngine.nutrition(recipe, catalog: store.catalog) {
            return unit == .cooked ? n.nutrients(cookedGrams: grams) : n.nutrients(servings: servings)
        }
        if let food {
            switch unit {
            case .serving: return food.servingGrams.map { food.nutrients(grams: $0 * servings) }
            case .cooked: return food.nutrients(grams: grams, weighed: .cooked)
            case .raw, .asSold: return food.nutrients(grams: grams)
            }
        }
        if let meal = savedMeal {
            return Nutrients(kcal: meal.kcal, proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG).scaled(by: servings)
        }
        return nil
    }

    private var sourceLine: String {
        if let recipe {
            let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
            let ids = (n?.fdcIds ?? []).prefix(4).map(String.init).joined(separator: ", ")
            return ids.isEmpty ? "Computed from catalog values, not yet verified."
                : "Computed from USDA FoodData Central records \(ids), not yet verified."
        }
        if let food { return NutritionText.source(food) }
        return "Saved values from an earlier log."
    }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.s) {
                if let nutrients {
                    NutrientPreview(nutrients: nutrients, provenance: .estimated, sourceLine: sourceLine)
                } else {
                    Notice(text: "There is no cooked weight for this food. Weigh it raw, or pick servings.")
                }
            }
        } content: {
            Panel(title: "Portion") {
                if units.count > 1 {
                    Picker("Measure", selection: $unit) {
                        ForEach(units, id: \.self) { u in Text(unitTitle(u)).tag(u) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("portion.unit")
                }
                switch unit {
                case .serving:
                    NutritionAmountField(title: servingTitle, value: $servings, step: 0.5, range: 0.25...10, unit: servingUnit, decimals: 2)
                        .accessibilityIdentifier("portion.servings")
                case .raw, .cooked, .asSold:
                    NutritionAmountField(title: unit == .cooked ? "Cooked weight" : "Weight", value: $grams, step: 10, range: 1...3000)
                        .accessibilityIdentifier("portion.grams")
                }
                Text(hint).textStyle(.footnote).foregroundStyle(.secondary)
            }
            Panel(title: "Meal") {
                Picker("Meal", selection: $slot) {
                    ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Save as favourite", isOn: $favourite)
                    .textStyle(.body)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("portion.favourite")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .bottomBar {
            PrimaryButton(title: "Log \(slot.title.lowercased())", isEnabled: nutrients != nil) { save() }
                .accessibilityIdentifier("portion.save")
        }
        .onAppear(perform: setUp)
    }

    private var servingTitle: String {
        if let recipe { return recipe.servingLabel }
        if let food, let label = food.servingLabel { return label }
        if let food, let g = food.servingGrams { return "Serving of \(Format.number(g)) g" }
        return "Servings"
    }

    private var servingUnit: String { servings == 1 ? "serving" : "servings" }

    private var hint: String {
        switch unit {
        case .cooked where recipe != nil:
            return "Weigh your plate. One serving is about \(Format.number(recipe?.cookedGramsPerServing ?? 0)) g cooked."
        case .cooked:
            return food?.cookedYield.map { "Converted to raw with \(Format.number($0.cookedPerRaw, decimals: 2))× yield. \($0.source)." } ?? ""
        case .raw: return "Raw weight, before cooking."
        case .asSold: return "Weight as sold."
        case .serving: return recipe == nil ? "A typical portion." : "Oil in the recipe is included."
        }
    }

    private func unitTitle(_ u: PortionUnit) -> String {
        switch u {
        case .raw: "Grams raw"
        case .cooked: "Grams cooked"
        case .asSold: "Grams"
        case .serving: "Servings"
        }
    }

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        slot = initialSlot ?? NutritionText.slot()
        if let meal = savedMeal {
            unit = meal.unit
            if let g = meal.grams { grams = g }
            servings = meal.servings ?? 1
            favourite = meal.isFavourite
            if meal.recipeID == nil, meal.foodID == nil { unit = .serving }
        } else if recipe != nil {
            unit = .serving
            grams = recipe?.cookedGramsPerServing.rounded() ?? 200
        } else if let food {
            unit = units.first ?? .raw
            grams = food.servingGrams ?? 100
        }
        if !units.contains(unit) { unit = units.first ?? .serving }
    }

    private func save() {
        guard let nutrients else { return }
        let isServing = unit == .serving
        let draft = FoodLogDraft(
            name: title, slot: slot, nutrients: nutrients, foodID: food?.id, recipeID: recipe?.id,
            grams: isServing ? nil : grams, servings: isServing ? servings : nil, unit: unit,
            source: recipe != nil ? .recipe : (food != nil ? .catalog : .manual), provenance: .estimated,
            isFavourite: favourite)
        store.log(draft, context: context, isDemo: model.isDemo)
        onSaved()
    }
}
