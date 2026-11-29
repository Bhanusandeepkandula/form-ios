import Foundation

// Data-driven decisions for the Nutrition landing, plus the pure helpers behind recipe actions
// (food art, plan slots, similar recipes, grocery additions). Foundation only.

// MARK: - Inputs

/// One meal as stored on Today (`MealLog`), with its day.
public struct NutritionMealRecord: Sendable, Equatable {
    public var day: Date
    public var name: String
    public var status: MealEntry.Status
    public var kcal: Double
    public var proteinG: Double

    public init(day: Date, name: String, status: MealEntry.Status, kcal: Double, proteinG: Double) {
        self.day = day
        self.name = name
        self.status = status
        self.kcal = kcal
        self.proteinG = proteinG
    }

    var counts: Bool { [.eaten, .partial, .replaced].contains(status) }
}

/// A coming batch-cooking session.
public struct NutritionPrepDay: Sendable, Equatable {
    public var date: Date
    public var minutes: Int

    public init(date: Date, minutes: Int) {
        self.date = date
        self.minutes = minutes
    }
}

public struct NutritionInsightInput: Sendable {
    public var meals: [NutritionMealRecord]
    public var now: Date
    public var kcalTarget: ValueRange?
    public var proteinTarget: ValueRange?
    public var budgetUSD: Double?
    /// This week's estimated grocery spend (checkout) in USD.
    public var weekSpendUSD: Double?
    public var prepDays: [NutritionPrepDay]

    public init(meals: [NutritionMealRecord], now: Date, kcalTarget: ValueRange? = nil, proteinTarget: ValueRange? = nil,
                budgetUSD: Double? = nil, weekSpendUSD: Double? = nil, prepDays: [NutritionPrepDay] = []) {
        self.meals = meals
        self.now = now
        self.kcalTarget = kcalTarget
        self.proteinTarget = proteinTarget
        self.budgetUSD = budgetUSD
        self.weekSpendUSD = weekSpendUSD
        self.prepDays = prepDays
    }
}

// MARK: - Outputs

/// Eaten totals for one day. `isLogged` is false when nothing was eaten or logged, so charts
/// show a gap instead of a zero.
public struct NutritionDayTotal: Sendable, Equatable, Identifiable {
    public var date: Date
    public var kcal: Double
    public var proteinG: Double
    public var isLogged: Bool
    public var id: Date { date }

    public init(date: Date, kcal: Double, proteinG: Double, isLogged: Bool) {
        self.date = date
        self.kcal = kcal
        self.proteinG = proteinG
        self.isLogged = isLogged
    }
}

public struct NutritionInsight: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable { case good, watch, info }
    public enum Action: Sendable, Equatable { case log, plan, groceries, prep }

    public var id: String
    public var kind: Kind
    /// SF Symbol name.
    public var symbol: String
    /// What to do, six words or fewer.
    public var headline: String
    /// The number behind it.
    public var evidence: String
    /// Oldest first, for a sparkline.
    public var series: [Double]
    public var action: Action?

    public init(id: String, kind: Kind, symbol: String, headline: String, evidence: String, series: [Double] = [],
                action: Action? = nil) {
        self.id = id
        self.kind = kind
        self.symbol = symbol
        self.headline = headline
        self.evidence = evidence
        self.series = series
        self.action = action
    }
}

// MARK: - Rules

public enum NutritionInsights {
    /// Completed, logged days needed before a trend is shown.
    public static let minimumDays = 3

    /// Eaten totals for the `days` days ending on `now` (today last).
    public static func dailyTotals(_ meals: [NutritionMealRecord], days: Int = 7, endingOn now: Date,
                                   calendar: Calendar = .current) -> [NutritionDayTotal] {
        let today = calendar.startOfDay(for: now)
        var byDay: [Date: (kcal: Double, protein: Double, logged: Bool)] = [:]
        for meal in meals where meal.counts {
            let d = calendar.startOfDay(for: meal.day)
            var t = byDay[d] ?? (0, 0, false)
            t.kcal += meal.kcal
            t.protein += meal.proteinG
            t.logged = true
            byDay[d] = t
        }
        return (0..<max(days, 0)).reversed().compactMap { back in
            guard let d = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let t = byDay[d]
            return NutritionDayTotal(date: d, kcal: t?.kcal ?? 0, proteinG: t?.protein ?? 0, isLogged: t?.logged ?? false)
        }
    }

    /// Logged days before today in the last week. Today is still in progress, so it never counts as a miss.
    static func completedDays(_ meals: [NutritionMealRecord], now: Date, calendar: Calendar) -> [NutritionDayTotal] {
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return [] }
        return dailyTotals(meals, days: 7, endingOn: yesterday, calendar: calendar).filter(\.isLogged)
    }

    /// Days protein reached the lower bound, over completed logged days. nil below `minimumDays`.
    public static func proteinHitRate(_ days: [NutritionDayTotal], target: ValueRange) -> (hits: Int, days: Int)? {
        let logged = days.filter(\.isLogged)
        guard logged.count >= minimumDays else { return nil }
        return (logged.filter { $0.proteinG >= target.lower }.count, logged.count)
    }

    public static func loggingInsight(_ days: [NutritionDayTotal]) -> NutritionInsight? {
        let logged = days.filter(\.isLogged).count
        guard logged < minimumDays else { return nil }
        return NutritionInsight(id: "log", kind: .info, symbol: "square.and.pencil",
                                headline: "Log \(minimumDays) days to see trends",
                                evidence: "\(logged) of \(minimumDays) days logged", action: .log)
    }

    public static func proteinInsight(_ days: [NutritionDayTotal], target: ValueRange?) -> NutritionInsight? {
        guard let target, let rate = proteinHitRate(days, target: target) else { return nil }
        let logged = days.filter(\.isLogged)
        let series = logged.map(\.proteinG)
        let avg = series.reduce(0, +) / Double(max(series.count, 1))
        let goal = "\(whole(target.lower)) g"
        if Double(rate.hits) / Double(rate.days) >= 0.7 {
            return NutritionInsight(id: "protein", kind: .good, symbol: "bolt.fill", headline: "Protein on track",
                                    evidence: "Hit \(rate.hits) of \(rate.days) days, \(goal) target", series: series)
        }
        return NutritionInsight(id: "protein", kind: .watch, symbol: "bolt.fill", headline: "Add protein to one meal",
                                evidence: "Hit \(rate.hits) of \(rate.days) days, average \(whole(avg)) of \(goal)",
                                series: series, action: .plan)
    }

    public static func energyInsight(_ days: [NutritionDayTotal], target: ValueRange?) -> NutritionInsight? {
        guard let target else { return nil }
        let logged = days.filter(\.isLogged)
        guard logged.count >= minimumDays else { return nil }
        let over = logged.filter { $0.kcal > target.upper }.count
        let under = logged.filter { $0.kcal < target.lower }.count
        let inRange = logged.count - over - under
        let series = logged.map(\.kcal)
        if over * 2 >= logged.count {
            return NutritionInsight(id: "energy", kind: .watch, symbol: "flame.fill", headline: "Trim one portion a day",
                                    evidence: "Over range \(over) of \(logged.count) days", series: series, action: .plan)
        }
        if under * 2 >= logged.count {
            return NutritionInsight(id: "energy", kind: .watch, symbol: "flame.fill", headline: "Add a snack most days",
                                    evidence: "Under range \(under) of \(logged.count) days", series: series, action: .plan)
        }
        return NutritionInsight(id: "energy", kind: .good, symbol: "flame.fill", headline: "Energy in range",
                                evidence: "In range \(inRange) of \(logged.count) days", series: series)
    }

    public static func budgetInsight(spentUSD: Double?, budgetUSD: Double?) -> NutritionInsight? {
        guard let spent = spentUSD, let budget = budgetUSD, budget > 0 else { return nil }
        let evidence = "\(usd(spent)) of \(usd(budget)) budget"
        if spent > budget + 0.005 {
            return NutritionInsight(id: "budget", kind: .watch, symbol: "cart.fill", headline: "Try a cheaper swap",
                                    evidence: evidence, action: .groceries)
        }
        if spent >= budget * 0.9 {
            return NutritionInsight(id: "budget", kind: .watch, symbol: "cart.fill", headline: "Budget nearly spent",
                                    evidence: evidence, action: .groceries)
        }
        return NutritionInsight(id: "budget", kind: .good, symbol: "cart.fill", headline: "Groceries under budget",
                                evidence: "\(usd(spent)) of \(usd(budget)), \(usd(budget - spent)) left", action: .groceries)
    }

    /// The next prep session within three days.
    public static func prepInsight(_ prepDays: [NutritionPrepDay], now: Date, calendar: Calendar = .current) -> NutritionInsight? {
        let today = calendar.startOfDay(for: now)
        let upcoming = prepDays
            .map { ($0, calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: $0.date)).day ?? -1) }
            .filter { $0.1 >= 0 && $0.1 <= 3 }
            .min { $0.1 < $1.1 }
        guard let upcoming else { return nil }
        let (day, away) = upcoming
        let headline = away == 0 ? "Prep day today" : (away == 1 ? "Prep tomorrow" : "Prep in \(away) days")
        let weekday = calendar.weekdaySymbols[(calendar.component(.weekday, from: day.date) - 1 + 7) % 7]
        return NutritionInsight(id: "prep", kind: .info, symbol: "frying.pan.fill", headline: headline,
                                evidence: "\(weekday), about \(day.minutes) min", action: .prep)
    }

    /// The meal skipped most in the last `windowDays` days, when it was skipped at least twice.
    public static func skippedInsight(_ meals: [NutritionMealRecord], now: Date, windowDays: Int = 14,
                                      calendar: Calendar = .current) -> NutritionInsight? {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(windowDays - 1), to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        var counts: [String: Int] = [:]
        for meal in meals where meal.status == .skipped && meal.day >= start && meal.day < end {
            counts[meal.name, default: 0] += 1
        }
        guard let top = counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).first,
              top.value >= 2 else { return nil }
        return NutritionInsight(id: "skipped", kind: .watch, symbol: "forward.fill", headline: "Swap the meal you skip",
                                evidence: "\(top.key) skipped \(top.value) times in \(windowDays) days", action: .plan)
    }

    /// Up to `limit` insights, the ones that need a look first.
    public static func insights(_ input: NutritionInsightInput, calendar: Calendar = .current, limit: Int = 3) -> [NutritionInsight] {
        let completed = completedDays(input.meals, now: input.now, calendar: calendar)
        let all: [NutritionInsight?] = [
            loggingInsight(completed),
            proteinInsight(completed, target: input.proteinTarget),
            skippedInsight(input.meals, now: input.now, calendar: calendar),
            budgetInsight(spentUSD: input.weekSpendUSD, budgetUSD: input.budgetUSD),
            prepInsight(input.prepDays, now: input.now, calendar: calendar),
            energyInsight(completed, target: input.kcalTarget),
        ]
        let rank: (NutritionInsight.Kind) -> Int = { kind in
            switch kind {
            case .watch: 0
            case .info: 1
            case .good: 2
            }
        }
        let found = all.compactMap { $0 }
        let ordered = found.enumerated().sorted { a, b in
            rank(a.element.kind) != rank(b.element.kind) ? rank(a.element.kind) < rank(b.element.kind) : a.offset < b.offset
        }
        return Array(ordered.map(\.element).prefix(max(limit, 0)))
    }

    static func whole(_ v: Double) -> String { String(Int(v.rounded())) }

    static func usd(_ v: Double) -> String { "$" + String(Int(v.rounded())) }
}

// MARK: - Food art

/// Which flat illustration stands in for a dish. Illustrative only, never evidence of a meal.
public enum FoodArtCategory: String, CaseIterable, Sendable, Hashable {
    case rice, dal, curry, dosa, idli, egg, chicken, fish, greens, curd, roti, oats, snack
    case sambar, upma, poha, paratha, biryani, paneer, chole, rajma, khichdi, pongal, vada
    case chapatiCurry = "chapati-curry"
    case salad, fruit, banana, apple, milk, chai, coffee, smoothie
    case yogurtBowl = "yogurt-bowl"
    case sandwich, pasta, pizza, burger, noodles, soup, sweets, nuts
    case proteinShake = "protein-shake"

    /// Asset catalog path (the Food folder provides a namespace).
    public var assetName: String { "Food/\(rawValue)" }

    /// The closest original dish, drawn while a newer illustration is not in the catalog yet.
    public var fallback: FoodArtCategory? {
        switch self {
        case .sambar, .khichdi, .soup: .dal
        case .upma, .pongal, .vada: .idli
        case .poha, .biryani, .noodles: .rice
        case .paratha, .chapatiCurry, .sandwich, .pizza, .burger: .roti
        case .paneer, .chole, .rajma, .pasta: .curry
        case .salad: .greens
        case .fruit, .banana, .apple, .sweets, .nuts: .snack
        case .milk, .chai, .coffee, .smoothie, .yogurtBowl, .proteinShake: .curd
        case .rice, .dal, .curry, .dosa, .idli, .egg, .chicken, .fish, .greens, .curd, .roti, .oats, .snack: nil
        }
    }

    public static func category(for recipe: Recipe) -> FoodArtCategory? {
        if let name = recipe.imageName, let named = FoodArtCategory(rawValue: name) { return named }
        return category(name: "\(recipe.id) \(recipe.name)", role: recipe.role, foodIDs: recipe.ingredients.map(\.foodID))
    }

    /// Keyword rules on the dish name, most specific first. A keyword matches the start of a word,
    /// so "egg" finds "eggs" and "tea" never matches "steamed". Meat, fish and egg art is used only
    /// when the ingredients contain them, so an adapted vegetarian recipe never shows chicken.
    public static func category(name: String, role: RecipeRole? = nil, foodIDs: [String]? = nil) -> FoodArtCategory? {
        var text = " " + name.lowercased()
        for mark in ["-", "_", ",", "&", "(", ")", "/", "+"] { text = text.replacingOccurrences(of: mark, with: " ") }
        func has(_ words: String...) -> Bool { words.contains { text.contains(" " + $0) } }
        func uses(_ words: String...) -> Bool {
            guard let foodIDs else { return true }
            return foodIDs.contains { id in words.contains { id.contains($0) } }
        }
        // Named dishes first: they win over any ingredient word in the name.
        if has("protein shake", "whey") { return .proteinShake }
        if has("dosa", "pesarattu", "uttapam") { return .dosa }
        if has("idli") { return .idli }
        if has("upma", "uppittu", "rava") { return .upma }
        if has("poha", "atukulu", "aval") { return .poha }
        if has("pongal") { return .pongal }
        if has("vada", "vadai") { return .vada }
        if has("khichdi", "khichadi", "kichdi") { return .khichdi }
        if has("biryani", "biriyani", "pulao", "pulav") { return .biryani }
        if has("curd rice", "daddojanam", "perugu annam") { return .curd }
        if has("sambar", "sambhar") { return .sambar }
        if has("rajma", "kidney bean") { return .rajma }
        if has("chole", "chhole", "chana masala", "pindi chana", "chickpea curry") { return .chole }
        if has("oats", "porridge", "muesli") { return .oats }
        // Dish shapes.
        if has("pizza") { return .pizza }
        if has("burger") { return .burger }
        if has("sandwich", "toast", "wrap", "frankie") { return .sandwich }
        if has("pasta", "spaghetti", "macaroni", "penne") { return .pasta }
        if has("noodle", "hakka", "chow mein", "ramen", "maggi") { return .noodles }
        if has("soup", "shorba") { return .soup }
        if has("smoothie", "shake", "milkshake") { return .smoothie }
        if has("chai", "tea") { return .chai }
        if has("coffee", "latte", "cappuccino", "espresso") { return .coffee }
        if has("fruit salad", "fruit bowl") { return .fruit }
        if has("salad", "kosambari", "sprouts") { return .salad }
        if has("yogurt bowl", "yoghurt bowl", "greek yogurt", "parfait", "granola") { return .yogurtBowl }
        if has("pulihora", "fried rice", "lemon rice", "jeera rice", "steamed rice", "rice") { return .rice }
        if has("paratha", "parotta", "thepla") { return .paratha }
        if has("roti", "chapati", "phulka", "naan", "kulcha") {
            return has("curry", "sabzi", "kura", "masala", "dal") ? .chapatiCurry : .roti
        }
        // Proteins.
        if has("fish", "prawn", "shrimp", "chepala", "royyala"), uses("fish", "prawn", "shrimp", "tilapia", "salmon") {
            return .fish
        }
        if has("egg", "guddu", "omelette"), uses("egg") { return .egg }
        if has("paneer") { return .paneer }
        if has("pepper chicken", "chicken fry", "chicken 65", "tikka", "kebab", "roast chicken", "grilled chicken"),
           uses("chicken") {
            return .chicken
        }
        if has("dal", "pappu", "rasam") { return .dal }
        if has("curry", "kura", "masala", "bhurji", "korma", "chicken", "mutton", "kofta", "sabzi") { return .curry }
        if has("poriyal", "greens", "palak", "spinach", "cabbage", "beans", "vegetable", "thoran") { return .greens }
        if has("curd", "perugu", "yogurt", "yoghurt", "raita", "buttermilk", "lassi", "majjiga") { return .curd }
        if has("milk", "doodh") { return .milk }
        if has("laddu", "ladoo", "halwa", "kheer", "payasam", "jamun", "jalebi", "barfi", "mysore pak", "sweet",
               "dessert", "cake", "cookie", "chocolate") { return .sweets }
        if has("chana", "sundal", "murukku", "chakli", "namkeen", "bhel", "samosa") { return .snack }
        if has("almond", "cashew", "walnut", "peanut", "pistachio", "makhana", "trail mix", "nut") { return .nuts }
        if has("banana") { return .banana }
        if has("apple") { return .apple }
        if has("fruit", "guava", "papaya", "mango", "orange", "grape", "watermelon", "berries", "pomegranate") {
            return .fruit
        }
        switch role {
        case .snack: return .snack
        case .side: return .greens
        case .carb: return .rice
        case .main: return .curry
        case .complete, .none: return nil
        }
    }
}

// MARK: - Recipe actions

/// A meal in this week's plan that the recipe could take over.
public struct RecipePlanSlot: Sendable, Equatable, Identifiable {
    public var dayIndex: Int
    public var date: Date
    public var slot: MealSlot
    public var plateID: String
    /// What the slot holds now.
    public var currentTitle: String?
    public var id: String { "\(dayIndex)-\(slot.rawValue)" }
}

/// One ingredient to buy for a recipe, after the pantry.
public struct RecipeGroceryNeed: Sendable, Equatable, Identifiable {
    public var foodID: String
    public var name: String
    public var category: FoodCategory
    public var neededG: Double
    public var fromPantryG: Double
    public var packages: Int
    public var packageLabel: String
    public var packageG: Double
    /// Per package.
    public var priceUSD: Double
    public var isEstimate: Bool
    public var id: String { foodID }
}

public enum RecipeActions {
    /// Upcoming meals (today on) where a plate built on this recipe can replace the plan.
    public static func planSlots(for recipeID: String, in plan: NutritionWeekPlan, from now: Date,
                                 recipes: [Recipe] = RecipeLibrary.all, plates: [NutritionPlate] = NutritionPlate.standard,
                                 calendar: Calendar = .current, limit: Int = 6) -> [RecipePlanSlot] {
        let today = calendar.startOfDay(for: now)
        let slots = recipes.first { $0.id == recipeID }?.slots ?? MealSlot.allCases
        var out: [RecipePlanSlot] = []
        for day in plan.days where calendar.startOfDay(for: day.date) >= today {
            for slot in MealSlot.allCases where slots.contains(slot) {
                let current = day.meals.first { $0.slot == slot }
                if current?.components.contains(where: { $0.recipeID == recipeID }) == true { continue }
                let plate = NutritionWeekPlanner.alternatives(in: plan, day: day.index, slot: slot, recipes: recipes, plates: plates)
                    .first { $0.recipeIDs.contains(recipeID) }
                guard let plate else { continue }
                out.append(RecipePlanSlot(dayIndex: day.index, date: day.date, slot: slot, plateID: plate.id,
                                          currentTitle: current?.title))
                if out.count >= limit { return out }
            }
        }
        return out
    }

    /// Recipes that can stand in for this one: shared meal slot, same role first, closest protein.
    public static func similar(to recipe: Recipe, in library: [Recipe], catalog: FoodCatalog = .standard,
                               limit: Int = 4) -> [Recipe] {
        let protein = RecipeEngine.nutrition(recipe, catalog: catalog)?.perServing.proteinG ?? 0
        let slots = Set(recipe.slots)
        struct Scored { let recipe: Recipe; let roleRank: Int; let gap: Double }
        var scored: [Scored] = []
        for r in library where r.id != recipe.id && r.role != .carb && !slots.isDisjoint(with: r.slots) {
            let p = RecipeEngine.nutrition(r, catalog: catalog)?.perServing.proteinG ?? 0
            scored.append(Scored(recipe: r, roleRank: r.role == recipe.role ? 0 : 1, gap: abs(p - protein)))
        }
        scored.sort { a, b in
            if a.roleRank != b.roleRank { return a.roleRank < b.roleRank }
            if a.gap != b.gap { return a.gap < b.gap }
            return a.recipe.name < b.recipe.name
        }
        return scored.prefix(max(limit, 0)).map(\.recipe)
    }

    /// What to buy to cook `servings` of a recipe. Seasonings and food the pantry covers are left out.
    public static func groceryNeeds(_ recipe: Recipe, servings: Double, pantry: PantryStock,
                                    prices: GroceryPriceTable = .standard, catalog: FoodCatalog = .standard) -> [RecipeGroceryNeed] {
        var merged: [String: Double] = [:]
        var order: [String] = []
        for item in recipe.ingredients(forServings: servings) {
            if merged[item.foodID] == nil { order.append(item.foodID) }
            merged[item.foodID, default: 0] += item.rawGrams
        }
        return order.compactMap { id in
            guard let food = catalog.food(id), !food.isSeasoning, let needed = merged[id] else { return nil }
            let have = pantry.grams(id)
            let short = needed - have
            guard short > 0.5 else { return nil }
            let price = prices.price(id)
            let packG = price?.packageGrams ?? short
            let packages = max(1, Int((short / max(packG, 1)).rounded(.up)))
            return RecipeGroceryNeed(foodID: id, name: food.name, category: food.category, neededG: needed,
                                     fromPantryG: min(have, needed), packages: packages,
                                     packageLabel: price?.packageLabel ?? "\(Int(short.rounded())) g", packageG: packG,
                                     priceUSD: price?.priceUSD ?? 0, isEstimate: price?.isEstimate ?? true)
        }
    }

    /// Plain text for the share sheet.
    public static func shareText(_ recipe: Recipe, servings: Double, catalog: FoodCatalog = .standard) -> String {
        var lines = [recipe.name, ""]
        if let n = RecipeEngine.nutrition(recipe, catalog: catalog) {
            lines.append("Per serving, estimate: \(Int(n.perServing.kcal.rounded())) kcal, \(Int(n.perServing.proteinG.rounded())) g protein")
        }
        lines.append("\(recipe.totalMinutes) min")
        lines.append("")
        let count = servings.rounded() == servings ? String(Int(servings)) : String(format: "%.1f", servings)
        lines.append("Ingredients for \(count)")
        for item in recipe.ingredients(forServings: servings) {
            let name = catalog.food(item.foodID)?.plainName ?? item.foodID
            lines.append("- \(name), \(Int(item.rawGrams.rounded())) g")
        }
        lines.append("")
        for (i, step) in recipe.steps.enumerated() { lines.append("\(i + 1). \(step.text)") }
        return lines.joined(separator: "\n")
    }
}
