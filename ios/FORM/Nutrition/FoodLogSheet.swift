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

/// Steps inside the log sheet. Everything is pushed on one NavigationStack, never a sheet on a sheet.
enum LogRoute: Hashable {
    case item(LoggableItem)
    /// A planned `MealLog`, eaten in another amount.
    case planned(UUID)
}

/// "Log meal": pick the slot, tap "Ate as planned" or find something else, then size it.
/// Present with `.environment(NutritionStore)` and `.formSheet(detents: [.large])`.
struct FoodLogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedMeal.lastUsedAt, order: .reverse) private var saved: [SavedMeal]
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @State private var query = ""
    @State private var scope: Scope = .recipes
    @State private var path: [LogRoute] = []
    @State private var slot: MealSlot
    @State private var library: [Recipe] = []
    @State private var perServing: [String: Nutrients] = [:]
    @State private var didSetUp = false
    @FocusState private var searchFocused: Bool

    let initialSlot: MealSlot?
    /// The planned meal that opened the sheet (Today's next meal or a planned row).
    let plannedMealID: UUID?

    init(initialSlot: MealSlot? = nil, plannedMealID: UUID? = nil) {
        self.initialSlot = initialSlot
        self.plannedMealID = plannedMealID
        _slot = State(initialValue: initialSlot ?? MealLogging.defaultSlot(for: .now))
    }

    enum Scope: String, CaseIterable, Identifiable {
        case recents = "Recents", favourites = "Favourites", recipes = "Recipes", foods = "Foods"
        var id: String { rawValue }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var mine: [SavedMeal] { saved.filter { $0.isDemo == model.isDemo } }

    private var todays: [MealLog] {
        allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }
    }

    /// The slot's still-planned meal, preferring the one that opened the sheet.
    private var planned: MealLog? {
        if let id = plannedMealID, let meal = todays.first(where: { $0.id == id }),
           meal.status == .planned, meal.slot == slot.order || MealLogging.slot(order: meal.slot) == nil { return meal }
        return todays.first { $0.slot == slot.order && $0.status == .planned }
    }

    private func matches(_ name: String) -> Bool {
        trimmed.isEmpty || name.localizedStandardContains(trimmed)
    }

    private var recents: [SavedMeal] { Array(mine.filter { matches($0.name) }.prefix(12)) }
    private var favourites: [SavedMeal] { mine.filter { $0.isFavourite && matches($0.name) } }

    private var recipes: [Recipe] {
        guard !trimmed.isEmpty else { return library }
        return library.filter { $0.name.localizedStandardContains(trimmed) || $0.summary.localizedStandardContains(trimmed) }
    }

    private var foods: [Food] {
        store.catalog.search(query, diet: store.diet(model), allergies: store.allergies(model)).filter { !$0.isSeasoning }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScreenScroll {
                MealSlotPicker(selection: $slot)
            } content: {
                if let planned { plannedCard(planned) }
                Picker("Search in", selection: $scope) {
                    ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("foodLog.scope")
                results
            }
            .animation(Motion.step, value: slot)
            .navigationTitle("Log meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Pesarattu, perugu, chicken")
            .searchFocused($searchFocused)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("logMeal.cancel")
                }
            }
            .navigationDestination(for: LogRoute.self) { route in
                switch route {
                case .item(let item):
                    PortionEditorView(item: item, initialSlot: slot) { dismiss() }
                case .planned(let id):
                    PlannedPortionView(mealID: id) { dismiss() }
                }
            }
        }
        .task { setUp() }
    }

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        if let id = plannedMealID, let meal = todays.first(where: { $0.id == id }),
           let s = MealLogging.slot(order: meal.slot) {
            slot = s
        }
        scope = mine.isEmpty ? .recipes : .recents
        library = store.library(model).sorted { $0.name < $1.name }
        var map: [String: Nutrients] = [:]
        for recipe in library {
            if let n = RecipeEngine.nutrition(recipe, catalog: store.catalog) { map[recipe.id] = n.perServing }
        }
        perServing = map
    }

    // MARK: Planned

    private func plannedCard(_ meal: MealLog) -> some View {
        VStack(spacing: Space.s) {
            Button { ateAsPlanned(meal) } label: {
                HeroCard(symbol: "checkmark", title: "Ate as planned",
                         subtitle: "\(meal.name), \(Format.number(meal.kcal)) kcal") {
                    Image(systemName: slot.symbol)
                        .font(.title2.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Logs \(meal.name) for \(slot.title.lowercased())")
            .accessibilityIdentifier("meal.status.eaten")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s) { plannedActions(meal) }
                VStack(spacing: Space.s) { plannedActions(meal) }
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func plannedActions(_ meal: MealLog) -> some View {
        SecondaryButton(title: "Something else", systemImage: "magnifyingglass") {
            searchFocused = true
        }
        .accessibilityIdentifier("logMeal.somethingElse")
        SecondaryButton(title: "Adjust portion", systemImage: "slider.horizontal.3") {
            path.append(.planned(meal.id))
        }
        .accessibilityIdentifier("logMeal.adjust")
    }

    private func ateAsPlanned(_ meal: MealLog) {
        let receipt = MealLogWriter.markPlanned(meal, context: context)
        LogToastCenter.shared.show(receipt)
        dismiss()
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        switch scope {
        case .recents: savedPanel(recents, empty: "No recent meals")
        case .favourites: savedPanel(favourites, empty: "No favourites yet")
        case .recipes: recipesPanel
        case .foods: foodsPanel
        }
    }

    private func savedPanel(_ meals: [SavedMeal], empty: String) -> some View {
        Panel(title: scope.rawValue) {
            ContentStateView(state: meals.isEmpty ? .empty : .loaded(meals), emptyTitle: empty,
                             emptyMessage: trimmed.isEmpty ? "Logged meals show up here." : "Try Recipes or Foods.") { list in
                LazyVStack(spacing: 0) {
                    ForEach(list) { meal in
                        NavigationLink(value: LogRoute.item(.saved(meal.id))) {
                            LogItemRow(title: meal.name, art: art(for: meal), symbol: meal.recipeID == nil ? "fork.knife" : nil,
                                       kcal: meal.kcal, proteinG: meal.proteinG, isFavourite: meal.isFavourite)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("foodLog.saved.\(meal.id.uuidString)")
                        if meal.id != list.last?.id { NutritionDivider() }
                    }
                }
            }
        }
    }

    private func art(for meal: SavedMeal) -> FoodArtCategory? {
        if let id = meal.recipeID, let recipe = library.first(where: { $0.id == id }) {
            return FoodArtCategory.category(for: recipe)
        }
        return meal.foodID == nil ? FoodArtCategory.category(name: meal.name) : nil
    }

    private var recipesPanel: some View {
        Panel(title: "Recipes", subtitle: "Per serving") {
            ContentStateView(state: recipes.isEmpty ? .empty : .loaded(recipes), emptyTitle: "No recipe matches",
                             emptyMessage: "Try Foods instead.") { list in
                LazyVStack(spacing: 0) {
                    ForEach(list) { recipe in
                        let n = perServing[recipe.id]
                        NavigationLink(value: LogRoute.item(.recipe(recipe.id))) {
                            LogItemRow(title: recipe.name, art: FoodArtCategory.category(for: recipe),
                                       kcal: n?.kcal, proteinG: n?.proteinG)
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
        Panel(title: "Foods") {
            ContentStateView(state: foods.isEmpty ? .empty : .loaded(foods), emptyTitle: "No food matches",
                             emptyMessage: "Try the Telugu name, like perugu.") { list in
                LazyVStack(spacing: 0) {
                    ForEach(list) { food in
                        let measure = MealLogging.measures(for: food).first
                        let n = measure.flatMap { MealLogging.nutrients(food, $0, quantity: $0.defaultQuantity) }
                        NavigationLink(value: LogRoute.item(.food(food.id))) {
                            LogItemRow(title: food.plainName, symbol: food.category.symbol, kcal: n?.kcal, proteinG: n?.proteinG,
                                       portion: measure.map { "\(MealLogging.quantityText($0.defaultQuantity)) \($0.unitText($0.defaultQuantity))" })
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("foodLog.food.\(food.id)")
                        if food.id != list.last?.id { NutritionDivider() }
                    }
                }
            }
        }
    }
}

// MARK: - Portion

/// The thing being sized, resolved once so steps and chips stay fast.
struct PortionSubject {
    var name: String
    var art: FoodArtCategory?
    var symbol: String
    var food: Food?
    var recipe: Recipe?
    var recipeNutrition: RecipeNutrition?
    /// A saved meal with no catalog food or recipe: its values per serving.
    var fixedPerServing: Nutrients?
    var measures: [PortionMeasure]
    var sourceLine: String

    func nutrients(_ measure: PortionMeasure, quantity: Double) -> Nutrients? {
        if let recipeNutrition { return MealLogging.nutrients(recipeNutrition, measure, quantity: quantity) }
        if let food { return MealLogging.nutrients(food, measure, quantity: quantity) }
        return fixedPerServing?.scaled(by: quantity)
    }

    @MainActor
    static func resolve(_ item: LoggableItem, store: NutritionStore, model: AppModel, saved: [SavedMeal]) -> PortionSubject? {
        var food: Food?
        var recipe: Recipe?
        var meal: SavedMeal?
        switch item {
        case .food(let id): food = store.catalog.food(id)
        case .recipe(let id): recipe = store.recipe(id, model: model)
        case .saved(let id):
            meal = saved.first { $0.id == id }
            if let rid = meal?.recipeID { recipe = store.recipe(rid, model: model) }
            if recipe == nil, let fid = meal?.foodID { food = store.catalog.food(fid) }
        }
        if let recipe {
            let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
            let ids = (n?.fdcIds ?? []).prefix(3).map(String.init).joined(separator: ", ")
            return PortionSubject(name: recipe.name, art: FoodArtCategory.category(for: recipe), symbol: "fork.knife",
                                  recipe: recipe, recipeNutrition: n, measures: MealLogging.measures(for: recipe),
                                  sourceLine: ids.isEmpty ? "Computed from catalog values" : "USDA FoodData Central \(ids), not yet verified")
        }
        if let food {
            return PortionSubject(name: food.plainName, art: nil, symbol: food.category.symbol, food: food,
                                  measures: MealLogging.measures(for: food), sourceLine: NutritionText.source(food))
        }
        guard let meal else { return nil }
        // Saved values describe the whole earlier portion; divide back to one serving so a
        // repeat log is not scaled twice.
        let servings = max(meal.servings ?? 1, 0.25)
        let total = Nutrients(kcal: meal.kcal, proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG)
        let serving = PortionMeasure(kind: .serving, title: "Serving", detail: "As logged before", gramsPerUnit: 0,
                                     weighed: .asSold, step: 0.5, range: 0.5...10, defaultQuantity: servings)
        return PortionSubject(name: meal.name, art: FoodArtCategory.category(name: meal.name), symbol: "fork.knife",
                              fixedPerServing: total.scaled(by: 1 / servings), measures: [serving],
                              sourceLine: "Saved values from an earlier log")
    }
}

/// Size a portion with household measures and watch the numbers update, then log it.
/// Used inside the log sheet and from a recipe's "Log it".
struct PortionEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SavedMeal.lastUsedAt, order: .reverse) private var saved: [SavedMeal]
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    let item: LoggableItem
    var initialSlot: MealSlot? = nil
    let onSaved: @MainActor () -> Void

    @State private var subject: PortionSubject?
    @State private var kind: PortionMeasure.Kind = .serving
    @State private var quantity: Double = 1
    @State private var slot: MealSlot = .dinner
    @State private var favourite = false
    @State private var didSetUp = false

    private var measure: PortionMeasure? {
        subject?.measures.first { $0.kind == kind } ?? subject?.measures.first
    }

    private var nutrients: Nutrients? {
        guard let subject, let measure else { return nil }
        return subject.nutrients(measure, quantity: quantity)
    }

    private var todays: [MealEntry] {
        allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }.map(\.entry)
    }

    /// Eaten today before this portion. A planned meal in this slot is replaced, so it never counts.
    private var eatenBefore: Double { DayLedger(entries: todays).eatenKcal }

    var body: some View {
        ScreenScroll {
            header
        } content: {
            if let subject, let measure {
                Panel(title: "Portion") {
                    if subject.measures.count > 1 {
                        UnitChips(measures: subject.measures, selection: kindBinding)
                    }
                    QuantityStepper(value: $quantity, step: measure.step, range: measure.range,
                                    unit: measure.unitText(quantity))
                    if let detail = portionDetail(measure) {
                        Text(detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .contentTransition(.numericText())
                    }
                }
                Panel(title: "This portion") {
                    if let nutrients {
                        PortionPreview(kcal: nutrients.kcal, proteinG: nutrients.proteinG, macros: nutrients,
                                       eatenBefore: eatenBefore, target: model.plan?.calories?.lower)
                    } else {
                        Notice(text: "No cooked weight for this food. Pick raw grams or a serving.")
                    }
                    HStack(spacing: Space.xs) {
                        ProvenanceTag(provenance: .estimated)
                        Text(subject.sourceLine).textStyle(.footnote).foregroundStyle(Palette.inkTertiary).lineLimit(2)
                    }
                }
            } else if didSetUp {
                Notice(text: "This item is no longer available.")
            }
        }
        .navigationTitle("Portion")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { favourite.toggle() } label: {
                    Image(systemName: favourite ? "heart.fill" : "heart")
                        .symbolEffect(.bounce, value: favourite)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(favourite ? "Remove from favourites" : "Save as favourite")
                .accessibilityAddTraits(favourite ? [.isSelected] : [])
                .accessibilityIdentifier("portion.favourite")
            }
        }
        .sensoryFeedback(.selection, trigger: favourite)
        .bottomBar {
            PrimaryButton(title: "Log \(slot.title.lowercased())", isEnabled: nutrients != nil) { save() }
                .tone(.canvas)
                .accessibilityIdentifier("portion.save")
        }
        .animation(Motion.resolve(Motion.number, reduceMotion: reduceMotion), value: quantity)
        .onAppear(perform: setUp)
    }

    private var header: some View {
        VStack(spacing: Space.m) {
            if let art = subject?.art {
                FoodArt(category: art, size: 132)
            } else {
                Image(systemName: subject?.symbol ?? "fork.knife")
                    .font(.system(size: 48, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Palette.volt)
                    .frame(width: 132, height: 132)
                    .background(Circle().fill(Palette.onCanvas.opacity(0.12)))
                    .accessibilityHidden(true)
            }
            Text(subject?.name ?? "")
                .textStyle(.title)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            MealSlotPicker(selection: $slot, compact: true)
        }
        .frame(maxWidth: .infinity)
    }

    /// Changing the measure keeps roughly the same amount of food.
    private var kindBinding: Binding<PortionMeasure.Kind> {
        Binding {
            kind
        } set: { newKind in
            guard let subject, let old = measure, let new = subject.measures.first(where: { $0.kind == newKind }) else {
                kind = newKind
                return
            }
            kind = newKind
            quantity = convert(quantity, from: old, to: new)
        }
    }

    private func convert(_ q: Double, from old: PortionMeasure, to new: PortionMeasure) -> Double {
        guard old.weighed == new.weighed, old.gramsPerUnit > 0, new.gramsPerUnit > 0 else { return new.defaultQuantity }
        let raw = old.grams(q) / new.gramsPerUnit
        let snapped = (raw / new.step).rounded() * new.step
        return min(new.range.upperBound, max(new.range.lowerBound, snapped))
    }

    private func portionDetail(_ m: PortionMeasure) -> String? {
        switch m.kind {
        case .grams, .cookedGrams: return nil
        case .serving: return m.detail
        default:
            let g = m.grams(quantity)
            guard g > 0 else { return m.detail }
            let state = m.weighed == .cooked ? " cooked" : (m.weighed == .raw ? " raw" : "")
            return "About \(Format.number(g)) g\(state)"
        }
    }

    private func setUp() {
        guard !didSetUp else { return }
        subject = PortionSubject.resolve(item, store: store, model: model, saved: saved)
        didSetUp = true
        slot = initialSlot ?? MealLogging.defaultSlot(for: .now)
        guard let subject, let first = subject.measures.first else { return }
        kind = first.kind
        quantity = first.defaultQuantity
        let mineSaved = saved.filter { $0.isDemo == model.isDemo }
        var match: SavedMeal?
        if case .saved(let id) = item { match = mineSaved.first { $0.id == id } }
        if match == nil, let r = subject.recipe { match = mineSaved.first { $0.recipeID == r.id } }
        if match == nil, let f = subject.food { match = mineSaved.first { $0.foodID == f.id && $0.recipeID == nil } }
        favourite = match?.isFavourite ?? false
        // Start from the last logged amount.
        guard let match, case .saved = item else { return }
        restore(match, in: subject)
    }

    private func restore(_ meal: SavedMeal, in subject: PortionSubject) {
        if let servings = meal.servings, meal.unit == .serving {
            if let m = subject.measures.first(where: { !$0.isWeight }) {
                kind = m.kind
                quantity = servings
            }
        } else if let grams = meal.grams {
            let wantCooked = meal.unit == .cooked
            if let m = subject.measures.first(where: { $0.isWeight && ($0.weighed == .cooked) == wantCooked }) {
                kind = m.kind
                quantity = grams.rounded()
            }
        }
    }

    private func save() {
        guard let nutrients, let measure, let subject else { return }
        let draft: FoodLogDraft
        if subject.recipe != nil, measure.kind == .serving {
            draft = FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, recipeID: subject.recipe?.id,
                                 servings: quantity, unit: .serving, source: .recipe, isFavourite: favourite)
        } else if let recipe = subject.recipe {
            draft = FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, recipeID: recipe.id,
                                 grams: measure.grams(quantity), unit: .cooked, source: .recipe, isFavourite: favourite)
        } else if let food = subject.food {
            let isServing = measure.gramsPerUnit == food.servingGrams && !measure.isWeight
            let unit: PortionUnit = isServing ? .serving : (measure.weighed == .cooked ? .cooked : (measure.weighed == .raw ? .raw : .asSold))
            draft = FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, foodID: food.id,
                                 grams: isServing ? nil : measure.grams(quantity), servings: isServing ? quantity : nil,
                                 unit: unit, source: .catalog, isFavourite: favourite)
        } else {
            draft = FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, servings: quantity, unit: .serving,
                                 source: .manual, isFavourite: favourite)
        }
        store.log(draft, context: context, isDemo: model.isDemo)
        onSaved()
    }
}

// MARK: - Planned portion

/// A planned meal eaten in another amount: half a plate, one and a half.
struct PlannedPortionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    let mealID: UUID
    let onSaved: @MainActor () -> Void
    @State private var portion: Double = 1

    private var meal: MealLog? { allMeals.first { $0.id == mealID } }
    private var slot: MealSlot { meal.flatMap { MealLogging.slot(order: $0.slot) } ?? MealLogging.defaultSlot(for: .now) }

    private var eatenBefore: Double {
        DayLedger(entries: allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }.map(\.entry))
            .eatenKcal
    }

    var body: some View {
        ScreenScroll {
            VStack(spacing: Space.m) {
                FoodArt(category: meal.flatMap { FoodArtCategory.category(name: $0.name) }, size: 132)
                Text(meal?.name ?? "").textStyle(.title).multilineTextAlignment(.center)
                    .foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                ProvenanceTag(provenance: .planned)
            }
            .frame(maxWidth: .infinity)
        } content: {
            if let meal {
                let adjusted = MealLogging.adjusted(meal.entry, portion: portion)
                Panel(title: "Portion") {
                    QuantityStepper(value: $portion, step: 0.25, range: 0.25...3, unit: portion == 1 ? "plate" : "plates")
                    Text("Plan is \(Format.number(meal.kcal)) kcal").textStyle(.footnote)
                        .foregroundStyle(Palette.inkSecondary).frame(maxWidth: .infinity)
                }
                Panel(title: "This portion") {
                    PortionPreview(kcal: adjusted.kcal, proteinG: adjusted.proteinG, eatenBefore: eatenBefore,
                                   target: model.plan?.calories?.lower)
                }
            } else {
                Notice(text: "This meal is no longer planned.")
            }
        }
        .navigationTitle("Portion")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .bottomBar {
            PrimaryButton(title: "Log \(slot.title.lowercased())", isEnabled: meal?.status == .planned) { save() }
                .tone(.canvas)
                .accessibilityIdentifier("portion.save")
        }
    }

    private func save() {
        guard let meal else { return }
        LogToastCenter.shared.show(MealLogWriter.markPlanned(meal, portion: portion, context: context))
        onSaved()
    }
}
