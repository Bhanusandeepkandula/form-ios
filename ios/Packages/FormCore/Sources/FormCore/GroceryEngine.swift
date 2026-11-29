import Foundation

/// Grams on hand, by food ID.
public struct PantryStock: Codable, Sendable, Equatable {
    public var grams: [String: Double]

    public init(_ grams: [String: Double] = [:]) {
        self.grams = grams.filter { $0.value > 0 }
    }

    public func grams(_ foodID: String) -> Double { grams[foodID] ?? 0 }

    public mutating func add(_ foodID: String, _ g: Double) {
        let next = grams(foodID) + g
        grams[foodID] = next > 0.5 ? next : nil
    }
}

public struct GroceryLine: Codable, Sendable, Equatable, Identifiable {
    public var foodID: String
    public var name: String
    public var category: FoodCategory
    /// Raw grams the week's meals use.
    public var neededG: Double
    /// Taken from the pantry.
    public var fromPantryG: Double
    public var toBuyG: Double
    public var packages: Int
    public var packageLabel: String?
    public var packageG: Double?
    /// Price of the whole packages bought. nil when there is no price.
    public var checkoutUSD: Double?
    /// Price of the grams actually eaten this week.
    public var consumedUSD: Double?
    /// Stock left after the week.
    public var leftoverG: Double
    public var isEstimate: Bool

    public var id: String { foodID }
}

public struct GrocerySwap: Codable, Sendable, Equatable, Identifiable {
    public var fromFoodID: String
    public var toFoodID: String
    public var fromName: String
    public var toName: String
    public var fromG: Double
    public var toG: Double
    /// Saving on the food eaten this week.
    public var consumedSavingsUSD: Double
    /// Saving at the checkout, after package rounding.
    public var checkoutSavingsUSD: Double
    public var proteinChangeG: Double
    public var kcalChange: Double

    public var id: String { "\(fromFoodID)>\(toFoodID)" }

    /// The recipe swap to store on the plan request when the user accepts this suggestion.
    public var substitution: FoodSubstitution { FoodSubstitution(fromFoodID, toFoodID, ratio: fromG > 0 ? toG / fromG : 1) }

    public var message: String {
        let protein = proteinChangeG >= 0.5 ? "\(NutritionFormat.number(proteinChangeG)) g more protein" : "same protein"
        let saving = checkoutSavingsUSD > 0.05
            ? "Saves about \(NutritionFormat.usd(checkoutSavingsUSD)) at the checkout"
            : "Saves about \(NutritionFormat.usd(consumedSavingsUSD)) on what you eat"
        var text = "Swap \(NutritionFormat.number(fromG)) g \(fromName.lowercased()) for \(NutritionFormat.number(toG)) g \(toName.lowercased()). \(saving), \(protein)."
        if abs(kcalChange) >= 100 {
            text += " About \(NutritionFormat.number(abs(kcalChange))) kcal \(kcalChange > 0 ? "more" : "less") over the week."
        }
        return text
    }
}

public struct GroceryReport: Codable, Sendable, Equatable {
    public var lines: [GroceryLine]
    public var budgetUSD: Double?
    /// Cost of the food the week's meals use.
    public var consumedUSD: Double
    /// Cost of the whole packages to buy this week.
    public var checkoutUSD: Double
    /// Value of the stock left over after the week (pantry carried forward).
    public var pantryStockUSD: Double
    public var unpricedFoodIDs: [String]
    /// Cheapest swaps that keep protein, best first.
    public var swaps: [GrocerySwap]
    public var messages: [String]

    public var checkoutOverBy: Double { budgetUSD.map { max(0, checkoutUSD - $0) } ?? 0 }
    public var consumedOverBy: Double { budgetUSD.map { max(0, consumedUSD - $0) } ?? 0 }
    public var isOverBudget: Bool { checkoutOverBy > 0.005 }
    public var provenance: Provenance { .estimated }
    public var toBuy: [GroceryLine] { lines.filter { $0.packages > 0 } }
}

public enum GroceryEngine {
    /// A package covers a need up to 2 % over its size (scales and labels are not that precise).
    static let packageSlack = 0.02

    /// Like-for-like protein swaps. Grams are matched on protein, so protein never drops.
    public static let swapCandidates: [(from: String, to: String, matchProtein: Bool)] = [
        ("chicken-breast", "chicken-thigh", true),
        ("fish-tilapia", "chicken-thigh", true),
        ("chicken-breast", "egg", true),
        ("chicken-thigh", "egg", true),
        ("fish-tilapia", "egg", true),
        ("paneer", "egg", true),
        ("paneer", "chickpeas", true),
        ("toor-dal", "masoor-dal", false),
        ("moong-dal", "masoor-dal", false),
        ("rice-basmati", "rice-sona-masoori", false),
        ("ghee", "sunflower-oil", false),
        ("peanut-oil", "sunflower-oil", false),
        ("spinach", "frozen-mixed-veg", false),
    ]

    /// Upper limits for a week so a swap never turns the plan into one food (30 eggs a week).
    static let weeklyCapG: [String: Double] = ["egg": 1500, "paneer": 800, "roasted-chana": 500]

    /// Raw grams of every food the plan uses, after the plan's diet and allergy substitutions.
    public static func needs(for plan: NutritionWeekPlan, recipes: [Recipe] = RecipeLibrary.all,
                             catalog: FoodCatalog = .standard) -> [String: Double] {
        let adapted = RecipeEngine.library(recipes, diet: plan.request.diet, allergies: plan.request.allergies, catalog: catalog,
                                           preferred: plan.request.foodSwaps)
        let byID = Dictionary(adapted.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var needs: [String: Double] = [:]
        for (_, component) in plan.components {
            guard let recipe = byID[component.recipeID] else { continue }
            for item in recipe.ingredients(forServings: component.servings) {
                needs[item.foodID, default: 0] += item.rawGrams
            }
        }
        return needs
    }

    public static func report(for plan: NutritionWeekPlan, pantry: PantryStock = PantryStock(),
                              prices: GroceryPriceTable = .standard, budgetUSD: Double?,
                              recipes: [Recipe] = RecipeLibrary.all, catalog: FoodCatalog = .standard) -> GroceryReport {
        build(needs: needs(for: plan, recipes: recipes, catalog: catalog), pantry: pantry, prices: prices, budgetUSD: budgetUSD,
              diet: plan.request.diet, allergies: plan.request.allergies, catalog: catalog)
    }

    public static func build(needs: [String: Double], pantry: PantryStock = PantryStock(),
                             prices: GroceryPriceTable = .standard, budgetUSD: Double?,
                             diet: NutritionDiet = .nonVegetarian, allergies: Set<FoodAllergen> = [],
                             catalog: FoodCatalog = .standard, includeSwaps: Bool = true) -> GroceryReport {
        let lines = makeLines(needs: needs, pantry: pantry, prices: prices, catalog: catalog)
        let consumed = lines.compactMap(\.consumedUSD).reduce(0, +)
        let checkout = lines.compactMap(\.checkoutUSD).reduce(0, +)
        let stock = lines.reduce(0.0) { sum, line in sum + line.leftoverG * (prices.costPerGram(line.foodID) ?? 0) }
        let unpriced = lines.filter { $0.consumedUSD == nil }.map(\.foodID)

        var report = GroceryReport(lines: lines, budgetUSD: budgetUSD, consumedUSD: consumed, checkoutUSD: checkout,
                                   pantryStockUSD: stock, unpricedFoodIDs: unpriced, swaps: [], messages: [])
        let overBudget = budgetUSD.map { checkout > $0 + 0.005 || consumed > $0 + 0.005 } ?? false
        if includeSwaps, overBudget {
            report.swaps = swaps(needs: needs, pantry: pantry, prices: prices, diet: diet, allergies: allergies,
                                 catalog: catalog, baseCheckout: checkout)
        }
        report.messages = messages(report, needs: needs, pantry: pantry, prices: prices, catalog: catalog)
        return report
    }

    static func makeLines(needs: [String: Double], pantry: PantryStock, prices: GroceryPriceTable,
                          catalog: FoodCatalog) -> [GroceryLine] {
        needs.keys.sorted().compactMap { id -> GroceryLine? in
            let needed = needs[id] ?? 0
            guard needed > 0, let food = catalog.food(id) else { return nil }
            let fromPantry = min(pantry.grams(id), needed)
            let toBuy = needed - fromPantry
            let price = prices.price(id)
            var packages = 0
            if let price, price.packageGrams > 0, toBuy > 0 {
                packages = Int((max(0, toBuy - packageSlack * price.packageGrams) / price.packageGrams).rounded(.up))
                packages = max(packages, 1)
            }
            let bought = Double(packages) * (price?.packageGrams ?? 0)
            return GroceryLine(
                foodID: id, name: food.name, category: food.category, neededG: needed, fromPantryG: fromPantry, toBuyG: toBuy,
                packages: packages, packageLabel: price?.packageLabel, packageG: price?.packageGrams,
                checkoutUSD: price.map { Double(packages) * $0.priceUSD },
                consumedUSD: price.map { needed * $0.costPerGram },
                leftoverG: max(0, pantry.grams(id) + bought - needed),
                isEstimate: price?.isEstimate ?? true)
        }
        .sorted { ($0.category.sortIndex, $0.name) < ($1.category.sortIndex, $1.name) }
    }

    /// Cheapest swaps that keep protein, sorted by saving.
    public static func swaps(needs: [String: Double], pantry: PantryStock = PantryStock(), prices: GroceryPriceTable = .standard,
                             diet: NutritionDiet, allergies: Set<FoodAllergen>, catalog: FoodCatalog = .standard,
                             baseCheckout: Double? = nil) -> [GrocerySwap] {
        let base = baseCheckout ?? makeLines(needs: needs, pantry: pantry, prices: prices, catalog: catalog)
            .compactMap(\.checkoutUSD).reduce(0, +)
        var out: [GrocerySwap] = []
        for candidate in swapCandidates {
            guard let fromG = needs[candidate.from], fromG > 0,
                  let from = catalog.food(candidate.from), let to = catalog.food(candidate.to),
                  to.allows(diet: diet, allergies: allergies),
                  let fromPrice = prices.costPerGram(from.id), let toPrice = prices.costPerGram(to.id) else { continue }
            let toG: Double
            if candidate.matchProtein {
                guard to.per100g.proteinG > 0 else { continue }
                toG = fromG * from.per100g.proteinG / to.per100g.proteinG
            } else {
                toG = fromG
            }
            if let cap = weeklyCapG[to.id], (needs[to.id] ?? 0) + toG > cap { continue }
            let proteinChange = to.nutrients(grams: toG).proteinG - from.nutrients(grams: fromG).proteinG
            guard proteinChange >= -0.5 else { continue }
            var swapped = needs
            swapped[from.id] = nil
            swapped[to.id, default: 0] += toG
            let newCheckout = makeLines(needs: swapped, pantry: pantry, prices: prices, catalog: catalog)
                .compactMap(\.checkoutUSD).reduce(0, +)
            let consumedSaving = fromG * fromPrice - toG * toPrice
            let checkoutSaving = base - newCheckout
            // Never suggest a swap that makes this week's checkout dearer (a new bottle of oil).
            guard checkoutSaving > -0.005, consumedSaving > 0.05 || checkoutSaving > 0.05 else { continue }
            out.append(GrocerySwap(
                fromFoodID: from.id, toFoodID: to.id, fromName: from.plainName, toName: to.plainName, fromG: fromG, toG: toG,
                consumedSavingsUSD: consumedSaving, checkoutSavingsUSD: checkoutSaving, proteinChangeG: proteinChange,
                kcalChange: to.nutrients(grams: toG).kcal - from.nutrients(grams: fromG).kcal))
        }
        let sorted = out.sorted {
            let a = max($0.checkoutSavingsUSD, $0.consumedSavingsUSD), b = max($1.checkoutSavingsUSD, $1.consumedSavingsUSD)
            return a != b ? a > b : $0.id < $1.id
        }
        // One suggestion per food: the best saving.
        var seen = Set<String>()
        return sorted.filter { seen.insert($0.fromFoodID).inserted }
    }

    static func messages(_ r: GroceryReport, needs: [String: Double], pantry: PantryStock, prices: GroceryPriceTable,
                         catalog: FoodCatalog) -> [String] {
        var out: [String] = []
        out.append("Checkout about \(NutritionFormat.usd(r.checkoutUSD)). The food eaten this week costs about \(NutritionFormat.usd(r.consumedUSD)).")
        if let budget = r.budgetUSD {
            if r.checkoutOverBy > 0.005 {
                if r.consumedOverBy > 0.005 {
                    out.append("This week is about \(NutritionFormat.usd(r.consumedOverBy)) over your \(NutritionFormat.usd(budget)) budget, even counting only what you eat.")
                } else {
                    out.append("Checkout is \(NutritionFormat.usd(r.checkoutOverBy)) over your \(NutritionFormat.usd(budget)) budget because of package sizes. What you eat fits.")
                }
                // Best case with every compatible swap applied once, greedily.
                var best = needs
                for swap in r.swaps where best[swap.fromFoodID] != nil {
                    best[swap.fromFoodID] = nil
                    best[swap.toFoodID, default: 0] += swap.toG
                }
                let bestConsumed = makeLines(needs: best, pantry: pantry, prices: prices, catalog: catalog)
                    .compactMap(\.consumedUSD).reduce(0, +)
                if r.consumedOverBy > 0.005, bestConsumed > budget + 0.005 {
                    out.append("Even with every swap the food costs about \(NutritionFormat.usd(bestConsumed)). FORM keeps your protein rather than cutting meals to fit.")
                }
            } else {
                out.append("Fits your \(NutritionFormat.usd(budget)) budget with \(NutritionFormat.usd(budget - r.checkoutUSD)) to spare.")
            }
        }
        if !r.unpricedFoodIDs.isEmpty {
            out.append("\(r.unpricedFoodIDs.count) \(r.unpricedFoodIDs.count == 1 ? "item has" : "items have") no price yet and are not counted.")
        }
        out.append(GroceryPriceTable.note)
        return out
    }

    /// Adds what was bought (checked lines) to the pantry. Call only after the user confirms.
    public static func pantry(_ pantry: PantryStock, afterBuying lines: [GroceryLine]) -> PantryStock {
        var p = pantry
        for line in lines where line.packages > 0 {
            p.add(line.foodID, Double(line.packages) * (line.packageG ?? 0))
        }
        return p
    }

    /// Removes what a cooked meal used. Stock never goes below zero.
    public static func pantry(_ pantry: PantryStock, afterCooking recipe: Recipe, servings: Double) -> PantryStock {
        var p = pantry
        for item in recipe.ingredients(forServings: servings) {
            p.add(item.foodID, -min(item.rawGrams, p.grams(item.foodID)))
        }
        return p
    }
}

extension FoodCategory {
    var sortIndex: Int { FoodCategory.allCases.firstIndex(of: self) ?? 0 }
}
