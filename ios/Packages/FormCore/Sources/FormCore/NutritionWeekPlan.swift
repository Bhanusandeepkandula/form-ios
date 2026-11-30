import Foundation

public struct NutritionPlanRequest: Codable, Sendable, Equatable {
    public var calories: ValueRange
    /// nil when protein is withheld (kidney disease without a clinician's range).
    public var protein: ValueRange?
    public var diet: NutritionDiet
    public var allergies: Set<FoodAllergen>
    public var startDate: Date
    public var days: Int
    /// Disliked or unavailable recipes.
    public var excludedRecipeIDs: Set<String>
    /// Ingredient swaps the user accepted, such as a cheaper protein from the budget check.
    public var foodSwaps: [FoodSubstitution]
    /// Recipe preferences beyond diet and allergies (meats never, own allergy words). nil in
    /// plans saved before preferences existed, and when there are none.
    public var rules: RecipeHardRules?

    public init(calories: ValueRange, protein: ValueRange?, diet: NutritionDiet = .nonVegetarian,
                allergies: Set<FoodAllergen> = [], startDate: Date, days: Int = 7, excludedRecipeIDs: Set<String> = [],
                foodSwaps: [FoodSubstitution] = [], rules: RecipeHardRules? = nil) {
        self.foodSwaps = foodSwaps
        self.rules = rules
        self.calories = calories
        self.protein = protein
        self.diet = diet
        self.allergies = allergies
        self.startDate = startDate
        self.days = max(1, days)
        self.excludedRecipeIDs = excludedRecipeIDs
    }
}

public struct PlannedComponent: Codable, Sendable, Equatable, Hashable {
    public var recipeID: String
    public var servings: Double
    /// Added by the planner to reach protein or energy.
    public var isAddition: Bool

    public init(_ recipeID: String, _ servings: Double = 1, isAddition: Bool = false) {
        self.recipeID = recipeID
        self.servings = servings
        self.isAddition = isAddition
    }
}

/// A familiar plate: a main with its usual sides.
public struct NutritionPlate: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var slot: MealSlot
    public var title: String
    public var components: [PlannedComponent]
    public var weekendOnly: Bool

    public init(_ id: String, _ slot: MealSlot, _ title: String, _ components: [PlannedComponent], weekendOnly: Bool = false) {
        self.id = id
        self.slot = slot
        self.title = title
        self.components = components
        self.weekendOnly = weekendOnly
    }

    public var recipeIDs: [String] { components.map(\.recipeID) }

    public static var standard: [NutritionPlate] {
        typealias C = PlannedComponent
        return [
            NutritionPlate("b-oats", .breakfast, "Oats with milk and banana", [C("oats-milk-banana")]),
            NutritionPlate("b-pesarattu", .breakfast, "Pesarattu", [C("pesarattu")]),
            NutritionPlate("b-bhurji", .breakfast, "Egg bhurji and roti", [C("egg-bhurji"), C("roti")]),
            NutritionPlate("b-idli", .breakfast, "Idli with sambar", [C("idli-sambar")]),
            NutritionPlate("b-dosa", .breakfast, "Dosa with coconut chutney", [C("dosa")]),
            NutritionPlate("b-upma", .breakfast, "Upma", [C("upma")]),
            NutritionPlate("b-paneer", .breakfast, "Paneer bhurji and roti", [C("paneer-bhurji"), C("roti")]),

            NutritionPlate("l-chicken-curry", .lunch, "Chicken curry, rice and poriyal",
                           [C("andhra-chicken-curry"), C("steamed-rice"), C("cabbage-poriyal")]),
            NutritionPlate("l-egg-curry", .lunch, "Egg curry, rice and poriyal",
                           [C("egg-curry"), C("steamed-rice"), C("beans-poriyal")]),
            NutritionPlate("l-fish-curry", .lunch, "Fish curry, rice and poriyal",
                           [C("fish-curry"), C("steamed-rice"), C("cabbage-poriyal")]),
            NutritionPlate("l-pepper-curd-rice", .lunch, "Pepper chicken and curd rice",
                           [C("pepper-chicken"), C("curd-rice")]),
            NutritionPlate("l-pulao", .lunch, "Chicken pulao and curd", [C("chicken-pulao"), C("curd-bowl")]),
            NutritionPlate("l-chana", .lunch, "Chana masala, rice and poriyal",
                           [C("chana-masala"), C("steamed-rice"), C("beans-poriyal")]),
            NutritionPlate("l-biryani", .lunch, "Chicken biryani and curd", [C("chicken-biryani"), C("curd-bowl")],
                           weekendOnly: true),

            NutritionPlate("s-chana-guava", .snack, "Roasted chana and guava", [C("roasted-chana-guava")]),
            NutritionPlate("s-chana-banana", .snack, "Roasted chana and banana", [C("roasted-chana-banana")]),
            NutritionPlate("s-eggs", .snack, "Boiled eggs", [C("boiled-eggs")]),
            NutritionPlate("s-curd", .snack, "Bowl of curd", [C("curd-bowl")]),

            NutritionPlate("d-pepper-chicken", .dinner, "Pepper chicken, roti, moong dal and poriyal",
                           [C("pepper-chicken"), C("roti"), C("moong-dal"), C("cabbage-poriyal")]),
            NutritionPlate("d-chicken-curry", .dinner, "Chicken curry, roti and palak dal",
                           [C("andhra-chicken-curry"), C("roti"), C("palak-dal")]),
            NutritionPlate("d-egg-curry", .dinner, "Egg curry, roti and moong dal",
                           [C("egg-curry"), C("roti"), C("moong-dal")]),
            NutritionPlate("d-fish-curry", .dinner, "Fish curry, rice and poriyal",
                           [C("fish-curry"), C("steamed-rice"), C("beans-poriyal")]),
            NutritionPlate("d-chana", .dinner, "Chana masala, roti and poriyal",
                           [C("chana-masala"), C("roti"), C("cabbage-poriyal")]),
            NutritionPlate("d-paneer", .dinner, "Paneer bhurji, roti and palak dal",
                           [C("paneer-bhurji"), C("roti"), C("palak-dal")]),
            NutritionPlate("d-pesarattu", .dinner, "Pesarattu and moong dal", [C("pesarattu"), C("moong-dal")]),
            NutritionPlate("d-biryani", .dinner, "Chicken biryani and curd", [C("chicken-biryani"), C("curd-bowl")],
                           weekendOnly: true),
        ]
    }
}

public struct NutritionPlannedMeal: Codable, Sendable, Equatable, Identifiable {
    public var dayIndex: Int
    public var slot: MealSlot
    public var plateID: String
    public var title: String
    public var components: [PlannedComponent]
    public var nutrition: Nutrients

    public var id: String { "\(dayIndex)-\(slot.rawValue)" }
}

public struct NutritionPlannedDay: Codable, Sendable, Equatable, Identifiable {
    public var index: Int
    public var date: Date
    public var meals: [NutritionPlannedMeal]
    public var totals: Nutrients
    public var kcalStatus: NutritionRangeStatus
    public var proteinStatus: NutritionRangeStatus
    public var notes: [String]

    public var id: Int { index }
    public var fitsTargets: Bool { kcalStatus == .within && proteinStatus == .within }
    public func meal(_ slot: MealSlot) -> NutritionPlannedMeal? { meals.first { $0.slot == slot } }
}

public struct NutritionPlanFeasibility: Codable, Sendable, Equatable {
    /// True only when every day fits both ranges and every slot has a meal.
    public var isFeasible: Bool
    public var daysInRange: Int
    public var messages: [String]
}

/// A week of planned meals. Planned values are never counted as eaten.
public struct NutritionWeekPlan: Codable, Sendable, Equatable {
    public var request: NutritionPlanRequest
    public var days: [NutritionPlannedDay]
    public var feasibility: NutritionPlanFeasibility
    public var provenance: Provenance { .planned }

    public func meal(day: Int, slot: MealSlot) -> NutritionPlannedMeal? {
        days.first { $0.index == day }?.meal(slot)
    }

    /// Every recipe serving in the week, for groceries and prep.
    public var components: [(meal: NutritionPlannedMeal, component: PlannedComponent)] {
        days.flatMap { day in day.meals.flatMap { meal in meal.components.map { (meal, $0) } } }
    }
}

/// Deterministic weekly planner. It rotates familiar plates, reuses ingredients, fits each day
/// to the energy range and pushes protein toward its range by adjusting portions. It never cuts
/// below a target to make a day "fit", and it says plainly when a day cannot reach a range.
public enum NutritionWeekPlanner {
    static let step = 0.5

    struct Context {
        let request: NutritionPlanRequest
        let recipes: [String: Recipe]
        let perServing: [String: Nutrients]
        let plates: [NutritionPlate]
        let catalog: FoodCatalog
        let calendar: Calendar

        init(request: NutritionPlanRequest, recipes: [Recipe], plates: [NutritionPlate], catalog: FoodCatalog, calendar: Calendar) {
            self.request = request
            self.catalog = catalog
            self.calendar = calendar
            var map: [String: Recipe] = [:]
            var nutrition: [String: Nutrients] = [:]
            for r in RecipeEngine.library(recipes, diet: request.diet, allergies: request.allergies, catalog: catalog,
                                          preferred: request.foodSwaps, rules: request.rules)
            where !request.excludedRecipeIDs.contains(r.id) {
                guard let n = RecipeEngine.nutrition(r, catalog: catalog) else { continue }
                map[r.id] = r
                nutrition[r.id] = n.perServing
            }
            self.recipes = map
            self.perServing = nutrition
            self.plates = plates.filter { plate in plate.recipeIDs.allSatisfy { map[$0] != nil } }
        }

        func plates(for slot: MealSlot) -> [NutritionPlate] { plates.filter { $0.slot == slot } }

        func nutrition(_ components: [PlannedComponent]) -> Nutrients {
            components.reduce(Nutrients.zero) { $0 + (perServing[$1.recipeID] ?? .zero).scaled(by: $1.servings) }
        }

        func date(_ day: Int) -> Date {
            calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: request.startDate)) ?? request.startDate
        }

        func isWeekend(_ day: Int) -> Bool {
            let weekday = calendar.component(.weekday, from: date(day))
            return weekday == 1 || weekday == 7
        }

        func foods(_ plate: NutritionPlate) -> Set<String> {
            Set(plate.recipeIDs.flatMap { id in
                (recipes[id]?.ingredients ?? []).filter { catalog.food($0.foodID)?.isSeasoning == false }.map(\.foodID)
            })
        }

        func limits(_ recipeID: String) -> ClosedRange<Double>? {
            switch recipes[recipeID]?.role {
            case .carb: 0.5...2
            case .main: 0.5...2
            case .complete: 1...1.5
            default: nil
            }
        }

        /// Small additions the planner may use, in order of preference per slot.
        func additions(for slot: MealSlot) -> [String] {
            let ids: [String]
            switch slot {
            case .breakfast: ids = ["boiled-eggs", "curd-bowl"]
            case .lunch, .dinner: ids = ["curd-bowl", "boiled-eggs"]
            case .snack: ids = ["boiled-eggs", "roasted-chana-banana", "curd-bowl"]
            }
            return ids.filter { recipes[$0] != nil }
        }
    }

    /// Distinct plates per slot in one week, weekend specials aside.
    static func maxDistinctPlates(_ slot: MealSlot) -> Int { slot == .snack ? 2 : 3 }

    public static func generate(_ request: NutritionPlanRequest, recipes: [Recipe] = RecipeLibrary.all,
                                plates: [NutritionPlate] = NutritionPlate.standard, catalog: FoodCatalog = .standard,
                                calendar: Calendar = .gregorianUTC) -> NutritionWeekPlan {
        let ctx = Context(request: request, recipes: recipes, plates: plates, catalog: catalog, calendar: calendar)
        var usedCount: [String: Int] = [:]
        var previous: [MealSlot: String] = [:]
        var weekFoods = Set<String>()
        var rotation: [MealSlot: [String]] = [:]
        let targetDensity = request.protein.map { $0.midpoint / max(request.calories.midpoint, 1) * 100 }
        var days: [NutritionPlannedDay] = []

        for day in 0..<request.days {
            var chosen: [(MealSlot, NutritionPlate)] = []
            var missing: [MealSlot] = []
            var mainsToday = Set<String>()
            for slot in MealSlot.allCases {
                var candidates = ctx.plates(for: slot).filter { !$0.weekendOnly || ctx.isWeekend(day) }
                // Rotate a small set of familiar plates so the week reuses ingredients.
                let used = Set(rotation[slot] ?? [])
                if used.count >= maxDistinctPlates(slot) {
                    let limited = candidates.filter { used.contains($0.id) || $0.weekendOnly }
                    if !limited.isEmpty { candidates = limited }
                }
                guard !candidates.isEmpty else { missing.append(slot); continue }
                let n = candidates.count
                var best: (plate: NutritionPlate, score: Double, order: Int)?
                for (i, plate) in candidates.enumerated() {
                    var score = -10 * Double(usedCount[plate.id] ?? 0)
                    if previous[slot] == plate.id { score -= 25 }
                    if let main = plate.recipeIDs.first, mainsToday.contains(main) { score -= 6 }
                    let foods = ctx.foods(plate)
                    if !foods.isEmpty, !weekFoods.isEmpty {
                        score += 3 * Double(foods.intersection(weekFoods).count) / Double(foods.count)
                    }
                    // Favour protein-dense plates when the protein target asks for it.
                    let nutrition = ctx.nutrition(plate.components)
                    if let targetDensity, nutrition.kcal > 0 {
                        let density = nutrition.proteinG / nutrition.kcal * 100
                        score += 3 * min(1, max(-2, density - targetDensity))
                    }
                    let order = ((i - day) % n + n) % n
                    if best == nil || score > best!.score || (score == best!.score && order < best!.order) {
                        best = (plate, score, order)
                    }
                }
                guard let pick = best?.plate else { continue }
                chosen.append((slot, pick))
                if !pick.weekendOnly, !(rotation[slot] ?? []).contains(pick.id) { rotation[slot, default: []].append(pick.id) }
                usedCount[pick.id, default: 0] += 1
                previous[slot] = pick.id
                if let main = pick.recipeIDs.first { mainsToday.insert(main) }
                weekFoods.formUnion(ctx.foods(pick))
            }
            let meals = chosen.map { slot, plate in
                NutritionPlannedMeal(dayIndex: day, slot: slot, plateID: plate.id, title: plate.title,
                                     components: plate.components, nutrition: ctx.nutrition(plate.components))
            }
            days.append(makeDay(day, meals: fit(meals, ctx: ctx), missing: missing, ctx: ctx))
        }
        return NutritionWeekPlan(request: request, days: days, feasibility: feasibility(days, request: request))
    }

    /// Plates that could replace the meal in `slot` on `day`.
    public static func alternatives(in plan: NutritionWeekPlan, day: Int, slot: MealSlot,
                                    recipes: [Recipe] = RecipeLibrary.all, plates: [NutritionPlate] = NutritionPlate.standard,
                                    catalog: FoodCatalog = .standard) -> [NutritionPlate] {
        let ctx = Context(request: plan.request, recipes: recipes, plates: plates, catalog: catalog, calendar: .gregorianUTC)
        let current = plan.meal(day: day, slot: slot)?.plateID
        return ctx.plates(for: slot).filter { $0.id != current }
    }

    /// Replaces one meal and refits that day only. Other days keep their plan.
    public static func swap(_ plan: NutritionWeekPlan, day: Int, slot: MealSlot, to plateID: String,
                            recipes: [Recipe] = RecipeLibrary.all, plates: [NutritionPlate] = NutritionPlate.standard,
                            catalog: FoodCatalog = .standard, calendar: Calendar = .gregorianUTC) -> NutritionWeekPlan {
        let ctx = Context(request: plan.request, recipes: recipes, plates: plates, catalog: catalog, calendar: calendar)
        guard let plate = ctx.plates.first(where: { $0.id == plateID && $0.slot == slot }),
              let dayIndex = plan.days.firstIndex(where: { $0.index == day }) else { return plan }
        var result = plan
        let old = plan.days[dayIndex]
        var meals = old.meals.map { meal -> NutritionPlannedMeal in
            // Reset additions and portions so the refit starts from the familiar plates.
            let base = ctx.plates.first { $0.id == meal.plateID }?.components ?? meal.components.filter { !$0.isAddition }
            return NutritionPlannedMeal(dayIndex: day, slot: meal.slot, plateID: meal.plateID, title: meal.title,
                                        components: base, nutrition: ctx.nutrition(base))
        }
        let replacement = NutritionPlannedMeal(dayIndex: day, slot: slot, plateID: plate.id, title: plate.title,
                                               components: plate.components, nutrition: ctx.nutrition(plate.components))
        if let i = meals.firstIndex(where: { $0.slot == slot }) { meals[i] = replacement } else {
            meals.append(replacement)
            meals.sort { $0.slot < $1.slot }
        }
        let missing = MealSlot.allCases.filter { s in !meals.contains { $0.slot == s } }
        result.days[dayIndex] = makeDay(day, meals: fit(meals, ctx: ctx), missing: missing, ctx: ctx)
        result.feasibility = feasibility(result.days, request: plan.request)
        return result
    }

    // MARK: Fitting

    enum Action {
        case scale(meal: Int, component: Int, delta: Double)
        case add(meal: Int, recipeID: String)
    }

    static func apply(_ action: Action, to meals: [NutritionPlannedMeal], ctx: Context) -> [NutritionPlannedMeal]? {
        var meals = meals
        switch action {
        case let .scale(m, c, delta):
            let comp = meals[m].components[c]
            if comp.isAddition {
                let next = comp.servings + delta
                guard next >= 0 else { return nil }
                if next == 0 { meals[m].components.remove(at: c) } else { meals[m].components[c].servings = next }
            } else {
                guard let limits = ctx.limits(comp.recipeID), limits.contains(comp.servings + delta) else { return nil }
                meals[m].components[c].servings += delta
            }
        case let .add(m, id):
            guard !meals[m].components.contains(where: { $0.recipeID == id }) else { return nil }
            meals[m].components.append(PlannedComponent(id, 1, isAddition: true))
        }
        let index = mealIndex(of: action)
        meals[index].nutrition = ctx.nutrition(meals[index].components)
        return meals
    }

    private static func mealIndex(of action: Action) -> Int {
        switch action {
        case let .scale(m, _, _): m
        case let .add(m, _): m
        }
    }

    /// At most this many planner additions per day, each recipe once, so a day never turns
    /// into a stack of boiled eggs.
    static let maxAdditionsPerDay = 2

    static func actions(_ meals: [NutritionPlannedMeal], ctx: Context) -> [Action] {
        var out: [Action] = []
        let added = meals.flatMap { $0.components.filter(\.isAddition).map(\.recipeID) }
        let canAdd = added.count < maxAdditionsPerDay
        for (mi, meal) in meals.enumerated() {
            for (ci, comp) in meal.components.enumerated() {
                if comp.isAddition {
                    out.append(.scale(meal: mi, component: ci, delta: -1))
                } else if ctx.limits(comp.recipeID) != nil {
                    out.append(.scale(meal: mi, component: ci, delta: step))
                    out.append(.scale(meal: mi, component: ci, delta: -step))
                }
            }
            guard canAdd else { continue }
            for id in ctx.additions(for: meal.slot) where !added.contains(id) {
                out.append(.add(meal: mi, recipeID: id))
            }
        }
        return out
    }

    static func total(_ meals: [NutritionPlannedMeal]) -> Nutrients { meals.reduce(.zero) { $0 + $1.nutrition } }

    /// Lower is better. Energy comes first: 2 kcal outside the range weighs like 1 g of missing protein.
    static func score(_ meals: [NutritionPlannedMeal], ctx: Context) -> Double {
        let t = total(meals)
        let cal = ctx.request.calories, pro = ctx.request.protein
        let kcalGap = max(0, cal.lower - t.kcal) + max(0, t.kcal - cal.upper)
        let proteinGap = pro.map { max(0, $0.lower - t.proteinG) + max(0, t.proteinG - $0.upper) } ?? 0
        let additions = meals.reduce(0) { $0 + $1.components.filter(\.isAddition).count }
        return kcalGap / 2 + proteinGap + 0.002 * abs(t.kcal - cal.midpoint) + 0.05 * Double(additions)
    }

    static func fit(_ meals: [NutritionPlannedMeal], ctx: Context) -> [NutritionPlannedMeal] {
        var current = meals
        var currentScore = score(current, ctx: ctx)
        for _ in 0..<40 {
            var best: ([NutritionPlannedMeal], Double)?
            let single = actions(current, ctx: ctx)
            var candidates: [[NutritionPlannedMeal]] = single.compactMap { apply($0, to: current, ctx: ctx) }
            // Paired moves: trade one portion for another (less rice, more chicken) when a single
            // step cannot help.
            for a in single {
                guard case let .scale(_, _, delta) = a, delta < 0, let reduced = apply(a, to: current, ctx: ctx) else { continue }
                for b in actions(reduced, ctx: ctx) {
                    if case let .scale(_, _, d) = b, d < 0 { continue }
                    if let both = apply(b, to: reduced, ctx: ctx) { candidates.append(both) }
                }
            }
            for candidate in candidates {
                let s = score(candidate, ctx: ctx)
                if s < currentScore - 1e-9, best == nil || s < best!.1 - 1e-9 { best = (candidate, s) }
            }
            guard let best else { break }
            current = best.0
            currentScore = best.1
        }
        return current
    }

    static func makeDay(_ index: Int, meals: [NutritionPlannedMeal], missing: [MealSlot], ctx: Context) -> NutritionPlannedDay {
        let t = total(meals)
        let cal = ctx.request.calories, pro = ctx.request.protein
        let k = NutritionRangeStatus.of(t.kcal, in: cal)
        let p = pro.map { NutritionRangeStatus.of(t.proteinG, in: $0) } ?? .within
        var notes: [String] = []
        for slot in missing { notes.append("No \(slot.title.lowercased()) fits your diet and allergies.") }
        switch k {
        case .below: notes.append("Plans \(NutritionFormat.number(t.kcal)) kcal, under your \(NutritionFormat.range(cal)) kcal range.")
        case .above: notes.append("Plans \(NutritionFormat.number(t.kcal)) kcal, over your \(NutritionFormat.range(cal)) kcal range.")
        case .within: break
        }
        if let pro {
            switch p {
            case .below: notes.append("Reaches \(NutritionFormat.number(t.proteinG)) g protein of \(NutritionFormat.range(pro)) g with these recipes.")
            case .above: notes.append("Plans \(NutritionFormat.number(t.proteinG)) g protein, above \(NutritionFormat.range(pro)) g.")
            case .within: break
            }
        }
        return NutritionPlannedDay(index: index, date: ctx.date(index), meals: meals, totals: t,
                                   kcalStatus: k,
                                   proteinStatus: p, notes: notes)
    }

    static func feasibility(_ days: [NutritionPlannedDay], request: NutritionPlanRequest) -> NutritionPlanFeasibility {
        let inRange = days.filter(\.fitsTargets).count
        let kcalLow = days.filter { $0.kcalStatus == .below }.count
        let kcalHigh = days.filter { $0.kcalStatus == .above }.count
        let proteinLow = days.filter { $0.proteinStatus == .below }.count
        let missingSlots = days.contains { $0.meals.count < MealSlot.allCases.count }
        var messages: [String] = []
        let targets = "\(NutritionFormat.range(request.calories)) kcal"
            + (request.protein.map { " and \(NutritionFormat.range($0)) g protein" } ?? "")
        if inRange == days.count, !missingSlots {
            messages.append("All \(days.count) days fit \(targets).")
        } else {
            messages.append("\(inRange) of \(days.count) days fit \(targets).")
            if proteinLow > 0, let protein = request.protein {
                let best = days.map(\.totals.proteinG).max() ?? 0
                messages.append("Protein stays under \(NutritionFormat.number(protein.lower)) g on \(proteinLow) \(proteinLow == 1 ? "day" : "days"). The most these recipes reach is \(NutritionFormat.number(best)) g.")
            }
            if kcalLow > 0 { messages.append("Energy stays under \(NutritionFormat.number(request.calories.lower)) kcal on \(kcalLow) \(kcalLow == 1 ? "day" : "days").") }
            if kcalHigh > 0 { messages.append("Energy goes over \(NutritionFormat.number(request.calories.upper)) kcal on \(kcalHigh) \(kcalHigh == 1 ? "day" : "days").") }
            if missingSlots { messages.append("Some meals have no recipe that fits your diet and allergies.") }
        }
        messages.append("Planned values are estimates from catalog data not yet verified against USDA.")
        return NutritionPlanFeasibility(isFeasible: inRange == days.count && !missingSlots, daysInRange: inRange, messages: messages)
    }
}
