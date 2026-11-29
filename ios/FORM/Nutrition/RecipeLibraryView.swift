import SwiftUI
import SwiftData
import FormCore

/// Library filters set in a bottom sheet.
struct RecipeFilter: Equatable {
    enum Sort: String, CaseIterable, Identifiable {
        case name = "Name", protein = "Protein", time = "Time"
        var id: String { rawValue }
    }

    var slot: MealSlot?
    var sort: Sort = .name
    var favouritesOnly = false
    var highProtein = false
    var quick = false

    /// Filters beyond the meal chip, for the badge on the filter button.
    var extraCount: Int { [favouritesOnly, highProtein, quick, sort != .name].filter { $0 }.count }

    static let highProteinG: Double = 20
    static let quickMinutes = 30
}

/// Recipes that fit the profile's diet and allergies, as a grid of art cards.
struct RecipeLibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Query private var saved: [SavedMeal]
    @State private var query = ""
    @State private var filter = RecipeFilter()
    @State private var showFilters = false
    @State private var open: NutritionSheet?

    private var all: [Recipe] { store.library(model) }

    private var shown: [Recipe] {
        let catalog = store.catalog
        let protein: (Recipe) -> Double = { RecipeEngine.nutrition($0, catalog: catalog)?.perServing.proteinG ?? 0 }
        let list = all.filter { r in
            (filter.slot.map { r.slots.contains($0) } ?? true)
                && (!filter.favouritesOnly || store.isFavourite(r.id, saved: saved, isDemo: model.isDemo))
                && (!filter.highProtein || protein(r) >= RecipeFilter.highProteinG)
                && (!filter.quick || r.totalMinutes <= RecipeFilter.quickMinutes)
                && (query.isEmpty || r.name.localizedStandardContains(query) || r.summary.localizedStandardContains(query))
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
        ScreenScroll(funFact: .food) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: "\(shown.count)", unit: shown.count == 1 ? "recipe" : "recipes", style: .numeralLarge)
                    Spacer()
                    if hiddenCount > 0 {
                        Label("\(hiddenCount) hidden", systemImage: "eye.slash")
                            .textStyle(.footnote).foregroundStyle(.secondary)
                            .accessibilityLabel("\(hiddenCount) hidden for your diet or allergies")
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: Space.xs) {
                        ChoiceChip(title: "All", isSelected: filter.slot == nil) { filter.slot = nil }
                        ForEach(MealSlot.allCases, id: \.self) { s in
                            ChoiceChip(title: s.title, isSelected: filter.slot == s) { filter.slot = s }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        } content: {
            ContentStateView(state: shown.isEmpty ? .empty : .loaded(shown),
                             emptyTitle: all.isEmpty ? "No recipes fit yet" : "No recipe matches",
                             emptyMessage: all.isEmpty ? "Check diet and allergies in your profile." : "") { list in
                TileGrid {
                    ForEach(list) { recipe in
                        Button { open = .recipe(recipe.id) } label: {
                            RecipeGridCard(recipe: recipe, isFavourite: store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo))
                        }
                        .buttonStyle(.plain)
                        .recipeActions(recipe) { open = .recipe($0) }
                        .accessibilityIdentifier("recipes.\(recipe.id)")
                    }
                }
            }
        }
        .navigationTitle("Recipes")
        .searchable(text: $query, prompt: "Search recipes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showFilters = true } label: {
                    Image(systemName: filter.extraCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(filter.extraCount > 0 ? "Filters, \(filter.extraCount) on" : "Filters")
                .accessibilityIdentifier("recipes.filters")
            }
        }
        .animation(Motion.step, value: filter)
        .sheet(isPresented: $showFilters) {
            RecipeFilterSheet(filter: $filter).canvasSheet([.large])
        }
        .sheet(item: $open) { sheet in
            if case .recipe(let id) = sheet {
                RecipeDetailView(recipeID: id)
                    .environment(store)
                    .canvasSheet([.large])
            }
        }
    }
}

/// Sort and narrow the library.
struct RecipeFilterSheet: View {
    @Binding var filter: RecipeFilter

    var body: some View {
        SheetStack {
            ScreenScroll(funFact: .food) {
                Picker("Sort", selection: $filter.sort) {
                    ForEach(RecipeFilter.Sort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("recipes.sort")
            } content: {
                VStack(spacing: Space.xs) {
                    ChoiceRow(title: "Favourites", isSelected: filter.favouritesOnly) { filter.favouritesOnly.toggle() }
                    ChoiceRow(title: "High protein", detail: "\(Format.number(RecipeFilter.highProteinG)) g or more",
                              isSelected: filter.highProtein) { filter.highProtein.toggle() }
                    ChoiceRow(title: "Quick", detail: "\(RecipeFilter.quickMinutes) min or less", isSelected: filter.quick) {
                        filter.quick.toggle()
                    }
                }
                if filter != RecipeFilter(slot: filter.slot) {
                    SecondaryButton(title: "Clear", systemImage: "xmark") { filter = RecipeFilter(slot: filter.slot) }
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
    @State private var addedToGroceries = 0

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
        .onChange(of: currentID) { _, _ in servings = recipe?.servings ?? 1 }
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
            .padding(.bottom, Space.xxl)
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
        .onAppear { if servings == 0 { servings = recipe.servings } }
        .sensoryFeedback(.success, trigger: addedToGroceries)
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
                store.useFromPantry(recipe, servings: scaled.servings,
                                    pantryItems: pantryItems.filter { $0.isDemo == model.isDemo }, context: context)
            }
            Button("Cancel", role: .cancel) {}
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
                ActionTile(symbol: "calendar.badge.plus", title: "Plan") { sheet = .plan }
                    .accessibilityIdentifier("recipe.plan")
            }
            ActionTile(symbol: "arrow.triangle.2.circlepath", title: "Swap") { sheet = .swap }
                .accessibilityIdentifier("recipe.swap")
            ActionTile(symbol: favourite ? "heart.fill" : "heart", title: "Save",
                       tint: favourite ? Palette.attentionOnCanvas : nil, isOn: favourite) {
                store.toggleFavourite(recipe, saved: saved, context: context, isDemo: model.isDemo)
            }
            .accessibilityLabel(favourite ? "Remove favourite" : "Favourite")
            .accessibilityIdentifier("recipe.favourite")
            ActionTile(symbol: addedToGroceries > 0 ? "checkmark" : "cart.badge.plus", title: "Shop") {
                store.addToGroceries(recipe, servings: scaled.servings, pantryItems: pantryItems, context: context,
                                     isDemo: model.isDemo)
                addedToGroceries += 1
            }
            .accessibilityLabel(addedToGroceries > 0 ? "Added to groceries" : "Add ingredients to groceries")
            .accessibilityIdentifier("recipe.groceries")
            ShareLink(item: RecipeActions.shareText(scaled, servings: scaled.servings, catalog: store.catalog)) {
                ActionTileLabel(symbol: "square.and.arrow.up", title: "Share")
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            ActionTile(symbol: "frying.pan", title: "Cooked") { confirmCooked = true }
                .accessibilityLabel("I cooked this")
                .accessibilityIdentifier("recipe.cooked")
        }
    }

    // MARK: Detail

    private func ingredientsPanel(_ scaled: Recipe) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("Ingredients").textStyle(.sectionTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showServings = true } label: {
                    MetaChip(symbol: "person.2.fill", text: NutritionText.servings(scaled.servings))
                }
                .buttonStyle(.plain)
                .frame(minHeight: Size.minTouch)
                .accessibilityLabel("\(NutritionText.servings(scaled.servings)), change")
                .accessibilityIdentifier("recipe.servings")
            }
            Label(scaled.servingLabel, systemImage: "scalemass")
                .textStyle(.footnote).foregroundStyle(.secondary)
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
                            .textStyle(TextStyle(textStyle: .body, weight: .semibold, design: .rounded, monospacedDigits: true))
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
                        .textStyle(.numeralLarge)
                        .foregroundStyle(Palette.panelAccent)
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
                    FactRow(symbol: "frying.pan", label: "Kit", value: recipe.equipment.joined(separator: ", "))
                }
            }
            if !recipe.substitutions.isEmpty {
                ForEach(recipe.substitutions, id: \.self) { swap in
                    Label(swap, systemImage: "arrow.left.arrow.right")
                        .textStyle(.callout).foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }
}

/// Symbol tile over a one-word label, for the recipe action row.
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
            Text(value).textStyle(.callout).foregroundStyle(tone.ink2).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }
}
