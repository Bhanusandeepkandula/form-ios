import Foundation
import SwiftData
import FormCore

/// Nutrition state shared by the Nutrition tab's screens. Pure planning lives in FormCore; this
/// class only loads, saves and hands values to views.
@MainActor
@Observable
final class NutritionStore {
    enum PlanState: Equatable {
        case idle, loading, ready, blocked(String), failed
    }

    private(set) var plan: NutritionWeekPlan?
    private(set) var planState: PlanState = .idle
    private(set) var record: NutritionPlanRecord?
    let catalog = FoodCatalog.standard
    let recipes = RecipeLibrary.all

    // MARK: Profile mapping

    func diet(_ model: AppModel) -> NutritionDiet {
        model.profile.flatMap { NutritionDiet(rawValue: $0.diet.rawValue) } ?? .nonVegetarian
    }

    func allergies(_ model: AppModel) -> Set<FoodAllergen> {
        FoodAllergen.from(profileLabels: model.profile?.allergies ?? [])
    }

    func budget(_ model: AppModel) -> Double? { model.profile?.weeklyBudgetUSD }

    /// Recipes that fit the profile right now. Allergy changes apply immediately.
    func library(_ model: AppModel) -> [Recipe] {
        RecipeEngine.library(recipes, diet: diet(model), allergies: allergies(model), catalog: catalog,
                             preferred: plan?.request.foodSwaps ?? [])
    }

    func recipe(_ id: String, model: AppModel) -> Recipe? {
        library(model).first { $0.id == id } ?? recipes.first { $0.id == id }
    }

    /// Monday of this week. On Sunday, the prep day, it is tomorrow: the plan looks ahead.
    static func weekStart(for date: Date = .now, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let offset = weekday == 1 ? 1 : -((weekday + 5) % 7)
        return calendar.date(byAdding: .day, value: offset, to: day) ?? day
    }

    func request(_ model: AppModel, swaps: [FoodSubstitution] = []) -> NutritionPlanRequest? {
        guard let calories = model.plan?.calories else { return nil }
        return NutritionPlanRequest(calories: calories, protein: model.plan?.protein, diet: diet(model),
                                    allergies: allergies(model), startDate: Self.weekStart(), days: 7, foodSwaps: swaps)
    }

    // MARK: Plan

    /// Loads this week's plan, or makes one. A stored plan made for other targets, diet or
    /// allergies is replaced, keeping accepted swaps.
    func loadPlan(context: ModelContext, model: AppModel) async {
        guard let fresh = request(model) else {
            plan = nil
            planState = .blocked(model.plan?.blockers.first?.message ?? "Finish your profile to plan meals.")
            return
        }
        let start = fresh.startDate
        let demo = model.isDemo
        let descriptor = FetchDescriptor<NutritionPlanRecord>(
            predicate: #Predicate { $0.weekStart == start && $0.isDemo == demo },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        if let stored = try? context.fetch(descriptor).first {
            record = stored
            // A plan from an older app version that no longer decodes is simply rebuilt.
            if let decoded = try? JSONDecoder().decode(NutritionWeekPlan.self, from: stored.planData) {
                var expected = fresh
                expected.foodSwaps = decoded.request.foodSwaps
                expected.excludedRecipeIDs = decoded.request.excludedRecipeIDs
                if decoded.request == expected {
                    plan = decoded
                    planState = .ready
                    return
                }
                await generate(expected, context: context, model: model)
                return
            }
        } else {
            record = nil
        }
        await generate(fresh, context: context, model: model)
    }

    func regenerate(context: ModelContext, model: AppModel) async {
        guard var r = request(model) else { return }
        r.foodSwaps = plan?.request.foodSwaps ?? []
        r.excludedRecipeIDs = plan?.request.excludedRecipeIDs ?? []
        await generate(r, context: context, model: model)
    }

    private func generate(_ request: NutritionPlanRequest, context: ModelContext, model: AppModel) async {
        planState = .loading
        let calendar = Calendar.current
        let made = await Task.detached(priority: .userInitiated) {
            NutritionWeekPlanner.generate(request, calendar: calendar)
        }.value
        save(made, context: context, isDemo: model.isDemo)
    }

    func swap(day: Int, slot: MealSlot, to plateID: String, context: ModelContext, model: AppModel) {
        guard let plan else { return }
        let updated = NutritionWeekPlanner.swap(plan, day: day, slot: slot, to: plateID, calendar: .current)
        save(updated, context: context, isDemo: model.isDemo)
    }

    /// Stores a grocery swap the user accepted and replans with it.
    func accept(_ swap: GrocerySwap, context: ModelContext, model: AppModel) async {
        guard var r = plan?.request ?? request(model) else { return }
        r.foodSwaps.removeAll { $0.fromFoodID == swap.fromFoodID }
        r.foodSwaps.append(swap.substitution)
        await generate(r, context: context, model: model)
    }

    func clearSwaps(context: ModelContext, model: AppModel) async {
        guard var r = plan?.request ?? request(model) else { return }
        r.foodSwaps = []
        await generate(r, context: context, model: model)
    }

    private func save(_ newPlan: NutritionWeekPlan, context: ModelContext, isDemo: Bool) {
        do {
            let data = try JSONEncoder().encode(newPlan)
            if let record, record.weekStart == newPlan.request.startDate, record.isDemo == isDemo {
                record.planData = data
                record.updatedAt = .now
            } else {
                let fresh = NutritionPlanRecord(weekStart: newPlan.request.startDate, planData: data, isDemo: isDemo)
                context.insert(fresh)
                record = fresh
            }
            try context.save()
            plan = newPlan
            planState = .ready
        } catch {
            plan = newPlan
            planState = .failed
        }
    }

    // MARK: Prep progress

    var prepDone: Set<String> { record?.prepDone ?? [] }

    func setPrepDone(_ ids: Set<String>, context: ModelContext) {
        record?.prepDone = ids
        try? context.save()
    }

    // MARK: Prices and pantry

    func prices(context: ModelContext, isDemo: Bool) -> GroceryPriceTable {
        var table = GroceryPriceTable.standard
        let entries = (try? context.fetch(FetchDescriptor<GroceryPriceEntry>(predicate: #Predicate { $0.isDemo == isDemo }))) ?? []
        for e in entries {
            table.set(e.foodID, priceUSD: e.priceUSD, packageGrams: e.packageG, label: e.packageLabel, isEstimate: false)
        }
        return table
    }

    func savePrice(foodID: String, priceUSD: Double, packageG: Double, label: String, context: ModelContext, isDemo: Bool) {
        let existing = try? context.fetch(FetchDescriptor<GroceryPriceEntry>(
            predicate: #Predicate { $0.foodID == foodID && $0.isDemo == isDemo })).first
        if let existing {
            existing.priceUSD = priceUSD
            existing.packageG = packageG
            existing.packageLabel = label
            existing.updatedAt = .now
        } else {
            context.insert(GroceryPriceEntry(foodID: foodID, priceUSD: priceUSD, packageG: packageG, packageLabel: label, isDemo: isDemo))
        }
        try? context.save()
    }

    func pantry(_ items: [PantryItem]) -> PantryStock {
        var stock = PantryStock()
        for item in items { stock.add(item.foodID, item.grams) }
        return stock
    }

    func groceryReport(pantryItems: [PantryItem], context: ModelContext, model: AppModel) -> GroceryReport? {
        guard let plan else { return nil }
        return GroceryEngine.report(for: plan, pantry: pantry(pantryItems), prices: prices(context: context, isDemo: model.isDemo),
                                    budgetUSD: budget(model), recipes: recipes, catalog: catalog)
    }

    /// Rebuilds this week's list from the plan. Checked items and edited prices are kept.
    func syncGroceries(_ report: GroceryReport, existing: [GroceryItem], context: ModelContext, isDemo: Bool) {
        let week = plan?.request.startDate ?? Self.weekStart()
        let current = existing.filter { $0.weekStart == week && $0.isDemo == isDemo && $0.addedFromRecipe == nil }
        var byFood: [String: GroceryItem] = [:]
        for item in current { byFood[item.foodID] = item }
        let wanted = report.toBuy
        for (i, line) in wanted.enumerated() {
            if let item = byFood[line.foodID] {
                item.neededG = line.neededG
                item.fromPantryG = line.fromPantryG
                if !item.addedToPantry { item.packages = line.packages }
                item.sortIndex = i
                byFood[line.foodID] = nil
            } else {
                let price = (line.checkoutUSD ?? 0) / Double(max(line.packages, 1))
                context.insert(GroceryItem(weekStart: week, line: line, priceUSD: price, sortIndex: i, isDemo: isDemo))
            }
        }
        for leftover in byFood.values where !leftover.isChecked { context.delete(leftover) }
        try? context.save()
    }

    /// Adds checked, not yet stored items to the pantry. Called only after the user confirms.
    func addCheckedToPantry(_ items: [GroceryItem], pantryItems: [PantryItem], context: ModelContext, isDemo: Bool) {
        for item in items where item.isChecked && !item.addedToPantry {
            let grams = Double(item.packages) * item.packageG
            if let existing = pantryItems.first(where: { $0.foodID == item.foodID && $0.isDemo == isDemo }) {
                existing.grams += grams
                existing.updatedAt = .now
            } else {
                context.insert(PantryItem(foodID: item.foodID, name: item.name, grams: grams, isDemo: isDemo))
            }
            item.addedToPantry = true
        }
        try? context.save()
    }

    /// Takes a cooked batch out of the pantry. Stock never goes below zero.
    func useFromPantry(_ recipe: Recipe, servings: Double, pantryItems: [PantryItem], context: ModelContext) {
        for ingredient in recipe.ingredients(forServings: servings) {
            guard let item = pantryItems.first(where: { $0.foodID == ingredient.foodID }) else { continue }
            item.grams = max(0, item.grams - ingredient.rawGrams)
            item.updatedAt = .now
        }
        try? context.save()
    }

    // MARK: Recipe actions

    /// Favourites live on `SavedMeal`, the same record the log sheet shows as favourites.
    func isFavourite(_ recipeID: String, saved: [SavedMeal], isDemo: Bool) -> Bool {
        saved.contains { $0.recipeID == recipeID && $0.isDemo == isDemo && $0.isFavourite }
    }

    func toggleFavourite(_ recipe: Recipe, saved: [SavedMeal], context: ModelContext, isDemo: Bool) {
        if let match = saved.first(where: { $0.recipeID == recipe.id && $0.isDemo == isDemo }) {
            match.isFavourite.toggle()
        } else if let n = RecipeEngine.nutrition(recipe, catalog: catalog) {
            context.insert(SavedMeal(name: recipe.name, recipeID: recipe.id, servings: 1, unit: .serving,
                                     nutrients: n.perServing, isFavourite: true, isDemo: isDemo))
        }
        try? context.save()
    }

    /// Adds what a recipe needs, minus the pantry, to this week's grocery list. Returns the line count.
    @discardableResult
    func addToGroceries(_ recipe: Recipe, servings: Double, pantryItems: [PantryItem], context: ModelContext,
                        isDemo: Bool) -> Int {
        let stock = pantry(pantryItems.filter { $0.isDemo == isDemo })
        let needs = RecipeActions.groceryNeeds(recipe, servings: servings, pantry: stock,
                                               prices: prices(context: context, isDemo: isDemo), catalog: catalog)
        let week = plan?.request.startDate ?? Self.weekStart()
        let existing = (try? context.fetch(FetchDescriptor<GroceryItem>(
            predicate: #Predicate { $0.weekStart == week && $0.isDemo == isDemo }))) ?? []
        let nextIndex = (existing.map(\.sortIndex).max() ?? 0) + 1
        for (i, need) in needs.enumerated() {
            if let item = existing.first(where: { $0.foodID == need.foodID && $0.addedFromRecipe != nil && !$0.isChecked }) {
                item.neededG += need.neededG
                item.packages = max(1, Int((item.neededG / max(item.packageG, 1)).rounded(.up)))
            } else {
                context.insert(GroceryItem(weekStart: week, need: need, recipeName: recipe.name,
                                           sortIndex: nextIndex + i, isDemo: isDemo))
            }
        }
        try? context.save()
        return needs.count
    }

    /// Meals this week a recipe could take over.
    func planSlots(for recipeID: String, now: Date = .now) -> [RecipePlanSlot] {
        guard let plan else { return [] }
        return RecipeActions.planSlots(for: recipeID, in: plan, from: now, recipes: recipes, calendar: .current)
    }

    // MARK: Logging

    /// Saves a food log entry and a matching `MealLog` so Today's gauges include it.
    @discardableResult
    func log(_ draft: FoodLogDraft, day: Date = .now, context: ModelContext, isDemo: Bool) -> FoodLogEntry {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? day
        let todays = (try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= start && $0.day < end }))) ?? []
        let nextSlot = (todays.map(\.slot).max() ?? -1) + 1
        let isEstimate = draft.provenance != .measured
        let meal = MealLog(day: day, slot: nextSlot, name: draft.name, status: .eaten, kcal: draft.nutrients.kcal.rounded(),
                           proteinG: draft.nutrients.proteinG.rounded(), isEstimate: isEstimate, isDemo: isDemo)
        context.insert(meal)
        let entry = FoodLogEntry(day: day, slot: draft.slot, name: draft.name, foodID: draft.foodID, recipeID: draft.recipeID,
                                 restaurantDishID: draft.restaurantDishID, grams: draft.grams, servings: draft.servings,
                                 unit: draft.unit, nutrients: draft.nutrients, kcalRange: draft.kcalRange, source: draft.source,
                                 provenance: draft.provenance, mealLogID: meal.id, isDemo: isDemo)
        context.insert(entry)
        remember(draft, context: context, isDemo: isDemo)
        try? context.save()
        return entry
    }

    /// Puts today's planned meals on Today as planned entries. They count as eaten only when
    /// marked so; a skip keeps the plan and adds nothing.
    func addPlannedMealsToToday(context: ModelContext, isDemo: Bool, now: Date = .now) -> Int {
        guard let day = plan?.days.first(where: { Calendar.current.isDate($0.date, inSameDayAs: now) }) else { return 0 }
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now
        let todays = (try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= start && $0.day < end }))) ?? []
        var next = (todays.map(\.slot).max() ?? -1) + 1
        var added = 0
        for meal in day.meals where !todays.contains(where: { $0.name == meal.title }) {
            context.insert(MealLog(day: now, slot: next, name: meal.title, status: .planned, kcal: meal.nutrition.kcal.rounded(),
                                   proteinG: meal.nutrition.proteinG.rounded(), isEstimate: true, isDemo: isDemo))
            next += 1
            added += 1
        }
        try? context.save()
        return added
    }

    func delete(_ entry: FoodLogEntry, context: ModelContext) {
        if let id = entry.mealLogID {
            try? context.delete(model: MealLog.self, where: #Predicate { $0.id == id })
        }
        context.delete(entry)
        try? context.save()
    }

    /// Recent meals are kept automatically so they can be logged again in one tap.
    private func remember(_ draft: FoodLogDraft, context: ModelContext, isDemo: Bool) {
        guard draft.source != .restaurant else { return }
        let name = draft.name
        let saved = (try? context.fetch(FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.name == name && $0.isDemo == isDemo }))) ?? []
        if let match = saved.first {
            match.useCount += 1
            match.lastUsedAt = .now
            if draft.isFavourite { match.isFavourite = true }
        } else {
            context.insert(SavedMeal(name: draft.name, foodID: draft.foodID, recipeID: draft.recipeID, grams: draft.grams,
                                     servings: draft.servings, unit: draft.unit, nutrients: draft.nutrients,
                                     isFavourite: draft.isFavourite, isDemo: isDemo))
        }
    }
}

/// Everything needed to log one portion.
struct FoodLogDraft {
    var name: String
    var slot: MealSlot
    var nutrients: Nutrients
    var kcalRange: ValueRange? = nil
    var foodID: String? = nil
    var recipeID: String? = nil
    var restaurantDishID: String? = nil
    var grams: Double? = nil
    var servings: Double? = nil
    var unit: PortionUnit
    var source: FoodLogSource
    var provenance: Provenance = .estimated
    var isFavourite = false
}

enum NutritionText {
    static func servings(_ s: Double) -> String {
        let n = s.rounded() == s ? Format.number(s) : Format.number(s, decimals: 1)
        return s == 1 ? "1 serving" : "\(n) servings"
    }

    static func usd(_ v: Double) -> String { v.formatted(.currency(code: "USD")) }

    static func weekday(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated)) }

    static func slot(for date: Date = .now) -> MealSlot {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 4..<11: return .breakfast
        case 11..<16: return .lunch
        case 16..<19: return .snack
        default: return .dinner
        }
    }

    static func source(_ food: Food) -> String {
        if let id = food.fdcId { return "USDA FoodData Central \(id), not yet verified" }
        return food.source
    }
}

/// Sample nutrition data for demo mode. Everything is flagged `isDemo` and removed on exit.
enum NutritionDemoData {
    static let pantry: [(String, Double)] = [
        ("salt", 700), ("spice-powders", 300), ("mustard-seeds", 150), ("black-pepper", 80), ("tamarind", 300),
        ("peanut-oil", 1000), ("ghee", 300), ("rice-sona-masoori", 1500), ("rice-basmati", 600), ("atta", 1500),
        ("moong-dal", 600), ("toor-dal", 500), ("urad-dal", 500), ("chana-dal", 400), ("oats", 800), ("semolina", 500),
    ]

    @MainActor
    static func seedIfNeeded(in context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<PantryItem>(predicate: #Predicate { $0.isDemo == true }))) ?? 0
        guard count == 0 else { return }
        let catalog = FoodCatalog.standard
        for (id, grams) in pantry {
            guard let food = catalog.food(id) else { continue }
            context.insert(PantryItem(foodID: id, name: food.name, grams: grams, isDemo: true))
        }
        if let oats = RecipeLibrary.recipe("oats-milk-banana"), let n = RecipeEngine.nutrition(oats) {
            context.insert(SavedMeal(name: oats.name, recipeID: oats.id, servings: 1, unit: .serving,
                                     nutrients: n.perServing, isFavourite: true, isDemo: true))
        }
        if let pepper = RecipeLibrary.recipe("pepper-chicken"), let n = RecipeEngine.nutrition(pepper) {
            context.insert(SavedMeal(name: pepper.name, recipeID: pepper.id, servings: 1, unit: .serving,
                                     nutrients: n.perServing, isFavourite: true, isDemo: true,
                                     lastUsedAt: .now.addingTimeInterval(-86_400)))
        }
        try? context.save()
    }

    /// Call from `Store.clearDemo` so sample nutrition data never mixes with real history.
    @MainActor
    static func clear(in context: ModelContext) {
        try? context.delete(model: FoodLogEntry.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: PantryItem.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: GroceryItem.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: GroceryPriceEntry.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: SavedMeal.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: NutritionPlanRecord.self, where: #Predicate { $0.isDemo == true })
        try? context.save()
    }
}
