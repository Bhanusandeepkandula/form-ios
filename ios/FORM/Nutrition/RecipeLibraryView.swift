import SwiftUI
import SwiftData
import FormCore

/// Library filters: the meal and quick chips on the screen, sort and favourites in a bottom sheet.
struct RecipeFilter: Equatable {
    enum Sort: String, CaseIterable, Identifiable {
        case name = "Name", protein = "Protein", time = "Time"
        var id: String { rawValue }
    }

    var slot: MealSlot?
    var sort: Sort = .name
    var favouritesOnly = false
    var highProtein = false
    var vegetarian = false
    var quick = false
    /// Only the person's own recipes (saved from the coach or made with AI).
    var mine = false

    /// Filters set in the sheet, for the badge on the filter button.
    var extraCount: Int { [favouritesOnly, sort != .name].filter { $0 }.count }

    static let highProteinG: Double = 20
    static let quickMinutes = 30
    /// Meal chips in the order people eat them.
    static let slots: [MealSlot] = [.breakfast, .lunch, .dinner, .snack]
}

/// One card in the library grid: a built-in recipe or one of the person's own.
enum RecipeLibraryItem: Identifiable {
    case builtIn(Recipe)
    case mine(UserRecipe)

    var id: String {
        switch self {
        case .builtIn(let r): r.id
        case .mine(let r): "mine-\(r.id.uuidString)"
        }
    }
}

/// The Recipes tab (and the Food page's recipe sheet): a big title on the canvas, search, filter
/// chips and a grid of art cards for the recipes that fit the profile's diet and allergies, with
/// the person's own recipes first. Create with AI opens from the header.
struct RecipeLibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var context
    @Query private var saved: [SavedMeal]
    @Query(sort: \UserRecipe.createdAt, order: .reverse) private var ownRecipes: [UserRecipe]
    @State private var query = ""
    @State private var filter = RecipeFilter()
    @State private var showFilters = false
    @State private var open: NutritionSheet?
    @State private var openMine: UserRecipe?
    @State private var pendingDelete: UserRecipe?
    @State private var confirmDelete: UserRecipe?
    @State private var showCreate = false

    private var all: [Recipe] { store.library(model) }

    private var mine: [UserRecipe] { ownRecipes.filter { $0.isDemo == model.isDemo } }

    /// Own recipes that pass the same chips and search. They have no favourites yet.
    private var shownMine: [UserRecipe] {
        guard !filter.favouritesOnly else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let list = mine.filter { r in
            (filter.slot.map { r.mealType == $0 } ?? true)
                && (!filter.highProtein || r.proteinG >= RecipeFilter.highProteinG)
                && (!filter.vegetarian || RecipeDrafting.conflict(r.draft, diet: .vegetarian, allergies: []) == nil)
                && (!filter.quick || r.cookMinutes <= RecipeFilter.quickMinutes)
                && (trimmed.isEmpty || r.name.localizedStandardContains(trimmed) || r.summary.localizedStandardContains(trimmed))
        }
        switch filter.sort {
        case .name: return list.sorted { $0.name < $1.name }
        case .protein: return list.sorted { $0.proteinG > $1.proteinG }
        case .time: return list.sorted { $0.cookMinutes < $1.cookMinutes }
        }
    }

    private var items: [RecipeLibraryItem] {
        let own = shownMine.map(RecipeLibraryItem.mine)
        return filter.mine ? own : own + shown.map(RecipeLibraryItem.builtIn)
    }

    private var shown: [Recipe] {
        let catalog = store.catalog
        let nutrition: (Recipe) -> RecipeNutrition? = { RecipeEngine.nutrition($0, catalog: catalog) }
        let protein: (Recipe) -> Double = { nutrition($0)?.perServing.proteinG ?? 0 }
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let list = all.filter { r in
            (filter.slot.map { r.slots.contains($0) } ?? true)
                && (!filter.favouritesOnly || store.isFavourite(r.id, saved: saved, isDemo: model.isDemo))
                && (!filter.highProtein || protein(r) >= RecipeFilter.highProteinG)
                && (!filter.vegetarian || nutrition(r).map { [NutritionDiet.vegetarian, .vegan].contains($0.diet) } == true)
                && (!filter.quick || r.totalMinutes <= RecipeFilter.quickMinutes)
                && (trimmed.isEmpty || r.name.localizedStandardContains(trimmed) || r.summary.localizedStandardContains(trimmed))
        }
        switch filter.sort {
        case .name: return list.sorted { $0.name < $1.name }
        case .protein: return list.sorted { protein($0) > protein($1) }
        case .time: return list.sorted { $0.totalMinutes < $1.totalMinutes }
        }
    }

    /// Library recipes hidden by diet, allergies or a failed check.
    private var hiddenCount: Int { store.recipes.count - all.count }

    var body: some View {
        let list = items
        ScreenScroll(funFact: .food) {
            header(count: list.count)
        } content: {
            ContentStateView(state: list.isEmpty ? .empty : .loaded(list),
                             emptyTitle: emptyTitle,
                             emptyMessage: emptyMessage) { recipes in
                TileGrid {
                    ForEach(recipes) { item in
                        cell(item)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
            }
        }
        .dismissesKeyboardOnTap()
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: filter)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: query)
        .sheet(isPresented: $showFilters) {
            RecipeFilterSheet(filter: $filter).canvasSheet([.medium, .large])
        }
        .sheet(isPresented: $showCreate) {
            CreateRecipesSheet()
                .environment(store)
                .formSheetStyle()
        }
        .sheet(item: $openMine, onDismiss: {
            if let recipe = pendingDelete {
                pendingDelete = nil
                RecipeBook.delete(recipe, context: context)
            }
        }) { recipe in
            UserRecipeDetailView(recipe: recipe) { pendingDelete = recipe }
                .environment(store)
                .formSheetStyle()
        }
        .confirmationDialog("Delete \(confirmDelete?.name ?? "this recipe")?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible, presenting: confirmDelete) { recipe in
            Button("Delete", role: .destructive) {
                Haptics.warning()
                RecipeBook.delete(recipe, context: context)
            }
            Button("Keep it", role: .cancel) { Haptics.tap() }
        } message: { _ in
            Text("It leaves your recipe book. Meals you already logged stay.")
        }
        .sheet(item: $open) { sheet in
            if case .recipe(let id) = sheet {
                RecipeDetailView(recipeID: id)
                    .environment(store)
                    .canvasSheet([.large])
            }
        }
    }

    @ViewBuilder
    private func cell(_ item: RecipeLibraryItem) -> some View {
        switch item {
        case .builtIn(let recipe):
            Button {
                Haptics.tap()
                open = .recipe(recipe.id)
            } label: {
                RecipeGridCard(recipe: recipe, isFavourite: store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo))
            }
            .buttonStyle(.plain)
            .recipeActions(recipe) { open = .recipe($0) }
            .accessibilityIdentifier("recipes.\(recipe.id)")
        case .mine(let recipe):
            Button {
                Haptics.tap()
                openMine = recipe
            } label: { UserRecipeGridCard(recipe: recipe) }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Haptics.tap()
                        confirmDelete = recipe
                    }
                }
                .accessibilityIdentifier("recipes.mine.\(recipe.id.uuidString)")
        }
    }

    private var emptyTitle: String {
        if filter.mine && mine.isEmpty { return "No recipes of yours yet" }
        return all.isEmpty && mine.isEmpty ? "No recipes fit yet" : "No recipe matches"
    }

    private var emptyMessage: String {
        if filter.mine && mine.isEmpty { return "Create some with AI, or save one from the coach." }
        return all.isEmpty && mine.isEmpty ? "Check diet and allergies in your profile." : "Try fewer filters."
    }

    private func header(count: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center) {
                Text("Recipes").textStyle(.display).foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s)
                GlassIconButton(systemImage: filter.extraCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease",
                                accessibilityLabel: LocalizedStringKey(filter.extraCount > 0 ? "Filters, \(filter.extraCount) on" : "Filters")) {
                    showFilters = true
                }
                .contentTransition(.symbolEffect(.replace))
                .accessibilityIdentifier("recipes.filters")
            }
            HStack(spacing: Space.xs) {
                Text(count == 1 ? "1 recipe" : "\(count) recipes")
                    .contentTransition(.numericText())
                if hiddenCount > 0 {
                    Text("·").accessibilityHidden(true)
                    Label("\(hiddenCount) hidden", systemImage: "eye.slash")
                        .accessibilityLabel("\(hiddenCount) hidden for your diet or allergies")
                }
            }
            .textStyle(.subheadline)
            .foregroundStyle(Palette.onCanvasSecondary)
            RecipeSearchField(text: $query)
            PrimaryButton(title: "Create with AI", systemImage: "sparkles") { showCreate = true }
                .accessibilityHint("Describe a meal and get complete recipes to add")
                .accessibilityIdentifier("recipes.createAI")
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) {
                    chip("All", id: "all", isOn: filter.slot == nil && !filter.mine) { filter.slot = nil; filter.mine = false }
                    chip("My recipes", id: "mine", isOn: filter.mine) { filter.mine.toggle() }
                    ForEach(RecipeFilter.slots, id: \.self) { s in
                        chip(s == .snack ? "Snacks" : s.title, id: s.rawValue, isOn: filter.slot == s) {
                            filter.slot = filter.slot == s ? nil : s
                        }
                    }
                    chip("High protein", id: "highProtein", isOn: filter.highProtein) { filter.highProtein.toggle() }
                    chip("Vegetarian", id: "vegetarian", isOn: filter.vegetarian) { filter.vegetarian.toggle() }
                    chip("Quick", id: "quick", isOn: filter.quick) { filter.quick.toggle() }
                }
                .padding(.horizontal, Space.gutter)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Space.gutter)
        }
    }

    private func chip(_ title: String, id: String, isOn: Bool, action: @escaping @MainActor () -> Void) -> some View {
        ChoiceChip(title: title, isSelected: isOn, action: action)
            .accessibilityIdentifier("recipeFilter.\(id)")
    }
}

/// Sort and favourites for the library. The meal, protein, diet and time chips sit on the screen.
struct RecipeFilterSheet: View {
    @Binding var filter: RecipeFilter

    private var sheetDefaults: RecipeFilter {
        var f = filter
        f.sort = .name
        f.favouritesOnly = false
        return f
    }

    var body: some View {
        SheetStack {
            ScreenScroll(funFact: .food) {
                Picker("Sort", selection: $filter.sort) {
                    ForEach(RecipeFilter.Sort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .readableSystemControls()
                .onChange(of: filter.sort) { _, _ in Haptics.selection() }
                .accessibilityIdentifier("recipes.sort")
            } content: {
                VStack(spacing: Space.xs) {
                    ChoiceRow(title: "Favourites", isSelected: filter.favouritesOnly) { filter.favouritesOnly.toggle() }
                }
                if filter != sheetDefaults {
                    SecondaryButton(title: "Clear", systemImage: "xmark") { filter = sheetDefaults }
                }
            }
            .navigationTitle("Filters")
        }
    }
}

/// One recipe as a bottom sheet. Medium shows art, numbers and the main action; large adds
/// ingredients, steps and storage.
struct RecipeDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var pantryItems: [PantryItem]
    @Query private var saved: [SavedMeal]
    @State private var currentID: String
    @State private var servings: Double = 0
    @State private var sheet: RecipeActionSheet?
    @State private var showServings = false
    @State private var confirmCooked = false
    @State private var addedToGroceries = false
    @State private var cooked = false

    init(recipeID: String) {
        _currentID = State(initialValue: recipeID)
    }

    private var recipe: Recipe? { store.recipe(currentID, model: model) }

    private var blockReason: String? {
        guard let base = store.recipes.first(where: { $0.id == currentID }) else { return nil }
        let adapted = RecipeEngine.adapted(base, diet: store.diet(model), allergies: store.allergies(model)) ?? base
        return RecipeEngine.blockReason(adapted, diet: store.diet(model), allergies: store.allergies(model))
    }

    var body: some View {
        Group {
            if let recipe {
                page(recipe)
            } else {
                ContentUnavailableView("Recipe not found", systemImage: "fork.knife")
                    .tone(.canvas)
            }
        }
        .onChange(of: currentID) { _, _ in
            servings = recipe?.servings ?? 1
            addedToGroceries = false
            cooked = false
        }
    }

    @ViewBuilder
    private func page(_ recipe: Recipe) -> some View {
        let evaluation = RecipeEngine.evaluate(recipe, catalog: store.catalog)
        let count = servings > 0 ? servings : recipe.servings
        let scaled = recipe.scaled(toServings: count)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                hero(recipe)
                header(recipe)
                actionRow(recipe, scaled: scaled)
                numbersPanel(recipe, evaluation)
                ingredientsPanel(scaled)
                stepsPanel(recipe)
                storagePanel(recipe)
                infoPanel(recipe, evaluation)
            }
            .padding(.horizontal, Space.gutter)
        }
        .scrollIndicators(.hidden)
        .tone(.canvas)
        .background(Palette.canvas)
        .overlay(alignment: .topTrailing) {
            GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                .tone(.canvas)
                .padding(Space.m)
                .accessibilityIdentifier("recipe.close")
        }
        .bottomBar {
            PrimaryButton(title: "Log it", isEnabled: evaluation.isValid && blockReason == nil) { sheet = .log }
                .tone(.canvas)
                .accessibilityIdentifier("recipe.log")
        }
        .tone(.canvas)
        .onAppear { if servings == 0 { servings = recipe.servings } }
        .sheet(item: $sheet) { which in
            RecipeActionSheetContent(which: which, recipe: recipe) { id in
                sheet = nil
                withAnimation(Motion.step) { currentID = id }
            }
            .environment(store)
        }
        .sheet(isPresented: $showServings) { ServingsSheet(servings: $servings).formSheet() }
        .confirmationDialog("Take \(NutritionText.servings(scaled.servings)) of ingredients out of the pantry?",
                            isPresented: $confirmCooked, titleVisibility: .visible) {
            Button("Update pantry") {
                Haptics.success()
                store.useFromPantry(recipe, servings: scaled.servings,
                                    pantryItems: pantryItems.filter { $0.isDemo == model.isDemo }, context: context)
                cooked = true
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        }
    }

    // MARK: Top

    private func hero(_ recipe: Recipe) -> some View {
        FoodArt(recipe: recipe, size: 140)
            .frame(maxWidth: .infinity)
            .padding(.top, Space.s)
            .visualEffect { content, proxy in
                // Stretches when pulled down.
                let pull = max(0, proxy.frame(in: .scrollView).minY)
                return content.scaleEffect(1 + pull / 500, anchor: .bottom)
            }
            .overlay(alignment: .bottomLeading) { IllustrationTag() }
            .id(recipe.id)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    private func header(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(recipe.name).textStyle(.title).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.xs) {
                MetaChip(symbol: "clock", text: "\(recipe.totalMinutes) min")
                MetaChip(symbol: "sun.horizon", text: recipe.slots.map(\.title).joined(separator: ", "))
            }
            if let reason = blockReason {
                Notice(text: reason, isAttention: true)
            }
        }
    }

    private func numbersPanel(_ recipe: Recipe, _ evaluation: RecipeEvaluation) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let n = evaluation.nutrition {
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: Format.number(n.perServing.kcal), unit: "kcal", style: .numeralLarge)
                    Spacer()
                    ProvenanceTag(provenance: n.provenance)
                }
                MacroBars(nutrients: n.perServing)
            } else {
                Notice(text: evaluation.issues.first?.message ?? "Nutrition check failed.", isAttention: true)
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recipe.numbers")
    }

    private func actionRow(_ recipe: Recipe, scaled: Recipe) -> some View {
        let favourite = store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo)
        return HStack(alignment: .top, spacing: 0) {
            if store.plan != nil {
                ActionTile(symbol: "calendar.badge.plus", title: "Plan") {
                    Haptics.tap()
                    sheet = .plan
                }
                    .accessibilityIdentifier("recipe.plan")
            }
            ActionTile(symbol: "arrow.triangle.2.circlepath", title: "Swap") {
                Haptics.tap()
                sheet = .swap
            }
                .accessibilityIdentifier("recipe.swap")
            ActionTile(symbol: favourite ? "heart.fill" : "heart", title: "Save",
                       tint: favourite ? Palette.attentionOnCanvas : nil, isOn: favourite) {
                Haptics.selection()
                store.toggleFavourite(recipe, saved: saved, context: context, isDemo: model.isDemo)
            }
            .accessibilityLabel(favourite ? "Remove favourite" : "Favourite")
            .accessibilityIdentifier("recipe.favourite")
            ActionTile(symbol: addedToGroceries ? "checkmark" : "cart.badge.plus", title: "Shop") {
                store.addToGroceries(recipe, servings: scaled.servings, pantryItems: pantryItems, context: context,
                                     isDemo: model.isDemo)
                addedToGroceries = true
                Haptics.success()
            }
            .accessibilityLabel(addedToGroceries ? "Added to groceries" : "Add ingredients to groceries")
            .accessibilityIdentifier("recipe.groceries")
            ShareLink(item: RecipeActions.shareText(scaled, servings: scaled.servings, catalog: store.catalog)) {
                ActionTileLabel(symbol: "square.and.arrow.up", title: "Share")
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            .frame(maxWidth: .infinity)
            ActionTile(symbol: cooked ? "checkmark" : "frying.pan", title: "Cooked") {
                Haptics.tap()
                confirmCooked = true
            }
                .accessibilityLabel(cooked ? "Pantry updated" : "I cooked this")
                .accessibilityIdentifier("recipe.cooked")
        }
    }

    // MARK: Detail

    private func ingredientsPanel(_ scaled: Recipe) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("Ingredients").textStyle(.sectionTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    Haptics.tap()
                    showServings = true
                } label: {
                    MetaChip(symbol: "person.2.fill", text: NutritionText.servings(scaled.servings))
                }
                .buttonStyle(.plain)
                .frame(minHeight: Size.minTouch)
                .accessibilityLabel("\(NutritionText.servings(scaled.servings)), change")
                .accessibilityIdentifier("recipe.servings")
            }
            Label(scaled.servingLabel, systemImage: "scalemass")
                .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
            VStack(spacing: 0) {
                ForEach(Array(scaled.ingredients.enumerated()), id: \.offset) { i, item in
                    let food = store.catalog.food(item.foodID)
                    HStack(spacing: Space.s) {
                        SymbolTile(symbol: food?.category.symbol ?? "fork.knife", size: 32)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(food?.plainName ?? item.foodID).textStyle(.body).foregroundStyle(Palette.ink)
                            if let note = item.note {
                                Text(note).textStyle(.footnote).foregroundStyle(Palette.inkSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: Space.s)
                        Text("\(Format.number(item.rawGrams)) g")
                            .textStyle(.headline)
                            .monospacedDigit()
                            .foregroundStyle(Palette.ink)
                            .contentTransition(.numericText())
                    }
                    .frame(minHeight: Size.minTouch)
                    .accessibilityElement(children: .combine)
                    if i < scaled.ingredients.count - 1 { NutritionDivider() }
                }
            }
            .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
            .tone(.panel)
            .animation(Motion.number, value: scaled.servings)
        }
    }

    private func stepsPanel(_ recipe: Recipe) -> some View {
        Panel(title: "Steps") {
            ForEach(Array(recipe.steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .top, spacing: Space.s) {
                    Text("\(i + 1)")
                        .textStyle(.numeralMedium)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(step.text).textStyle(.body).foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Label("\(step.minutes) min", systemImage: "clock")
                            .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
                .padding(.vertical, Space.xxs)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Step \(i + 1). \(step.text) \(step.minutes) minutes")
            }
        }
    }

    private func storagePanel(_ recipe: Recipe) -> some View {
        let s = recipe.storage
        return Panel(title: "Storage") {
            VStack(spacing: 0) {
                FactRow(symbol: "refrigerator", label: "Fridge", value: "\(s.fridgeDaysMin)–\(s.fridgeDaysMax) days")
                NutritionDivider()
                FactRow(symbol: "snowflake", label: "Freezer",
                        value: s.freezerMonths.map { "\($0) \($0 == 1 ? "month" : "months")" } ?? "No")
                if let f = s.cookToF, let c = s.cookToC {
                    NutritionDivider()
                    FactRow(symbol: "thermometer.medium", label: "Cook to", value: "\(f) °F (\(c) °C)")
                }
                NutritionDivider()
                FactRow(symbol: "flame", label: "Reheat to", value: "\(NutritionRules.reheatF) °F (\(NutritionRules.reheatC) °C)")
            }
            Text(s.source).textStyle(.footnote).foregroundStyle(Palette.inkTertiary)
        }
    }

    @ViewBuilder
    private func infoPanel(_ recipe: Recipe, _ evaluation: RecipeEvaluation) -> some View {
        Panel(title: "Good to know") {
            VStack(spacing: 0) {
                if let n = evaluation.nutrition {
                    FactRow(symbol: "allergens", label: "Allergens",
                            value: n.allergens.isEmpty ? "None" : n.allergens.sorted().map(\.title).joined(separator: ", "))
                    NutritionDivider()
                    FactRow(symbol: "leaf", label: "Diet", value: n.diet.title)
                }
                if let cost = RecipeEngine.costPerServing(recipe, prices: store.prices(context: context, isDemo: model.isDemo)) {
                    NutritionDivider()
                    FactRow(symbol: "dollarsign", label: "Per serving", value: "~\(NutritionText.usd(cost))")
                }
                if !recipe.equipment.isEmpty {
                    NutritionDivider()
                    FactRow(symbol: "frying.pan", label: "Equipment", value: recipe.equipment.joined(separator: ", "))
                }
            }
            if !recipe.substitutions.isEmpty {
                ForEach(recipe.substitutions, id: \.self) { swap in
                    Label(swap, systemImage: "arrow.left.arrow.right")
                        .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }
}

/// Symbol tile over a one-word label, for the recipe action row. Each caller plays its own haptic
/// (tap, selection for Save, success for Shop), so a tap never plays two.
struct ActionTile: View {
    let symbol: String
    let title: String
    var tint: Color? = nil
    var isOn = false
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            ActionTileLabel(symbol: symbol, title: title, tint: tint, isOn: isOn)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

struct ActionTileLabel: View {
    let symbol: String
    let title: String
    var tint: Color? = nil
    var isOn = false

    var body: some View {
        VStack(spacing: Space.xxs) {
            SymbolTile(symbol: symbol, tint: tint, size: 46)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isOn)
            Text(title).textStyle(.caption).foregroundStyle(Palette.onCanvas).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minWidth: Size.minTouch, minHeight: Size.minTouch)
        .contentShape(Rectangle())
    }
}

/// Symbol, label and value on one row.
struct FactRow: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tone.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(label).textStyle(.body).foregroundStyle(tone.ink)
            Spacer(minLength: Space.s)
            Text(value).textStyle(.subheadline).foregroundStyle(tone.ink2).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }
}
