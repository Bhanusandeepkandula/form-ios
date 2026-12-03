import Foundation

public enum RecipeIssue: Codable, Sendable, Equatable, Hashable {
    case noIngredients
    case invalidServings
    case invalidYield
    case nonPositiveAmount(foodID: String)
    case unknownFood(foodID: String)
    /// Catalog energy disagrees with 4/4/9 energy by more than the tolerance.
    case energyInconsistent(kcal: Double, macroKcal: Double)
    /// An outside per-serving claim disagrees with 4/4/9 or with the catalog.
    case statedEnergyInconsistent(statedKcal: Double, macroKcal: Double)
    case statedDiffersFromCatalog(statedKcal: Double, catalogKcal: Double)

    public var message: String {
        switch self {
        case .noIngredients: return "The recipe has no ingredients."
        case .invalidServings: return "Servings must be more than zero."
        case .invalidYield: return "Cooked yield must be more than zero."
        case .nonPositiveAmount(let id): return "\(id) has no amount."
        case .unknownFood(let id): return "\(id) is not in the food catalog."
        case .energyInconsistent(let kcal, let macro):
            return "Energy is \(NutritionFormat.number(kcal)) kcal but the macros add up to \(NutritionFormat.number(macro)) kcal."
        case .statedEnergyInconsistent(let kcal, let macro):
            return "The stated \(NutritionFormat.number(kcal)) kcal does not match its macros, \(NutritionFormat.number(macro)) kcal."
        case .statedDiffersFromCatalog(let stated, let catalog):
            return "The stated \(NutritionFormat.number(stated)) kcal differs from \(NutritionFormat.number(catalog)) kcal from the ingredients."
        }
    }
}

public struct RecipeNutrition: Codable, Sendable, Equatable, Hashable {
    public var total: Nutrients
    public var perServing: Nutrients
    public var cookedGramsPerServing: Double
    public var allergens: Set<FoodAllergen>
    /// The strictest diet this recipe fits.
    public var diet: NutritionDiet
    /// Always `.estimated`: catalog values describe typical food, not this pot.
    public var provenance: Provenance
    /// True only when every ingredient's catalog values have been verified against FDC.
    public var isVerified: Bool
    public var fdcIds: [Int]

    /// Nutrients for a weighed cooked portion of this dish.
    public func nutrients(cookedGrams: Double) -> Nutrients {
        guard cookedGramsPerServing > 0 else { return .zero }
        return perServing.scaled(by: cookedGrams / cookedGramsPerServing)
    }

    public func nutrients(servings: Double) -> Nutrients { perServing.scaled(by: servings) }
}

public struct RecipeEvaluation: Sendable, Equatable {
    public var recipeID: String
    public var issues: [RecipeIssue]
    /// nil when the recipe is invalid. Invalid recipes never reach a plan.
    public var nutrition: RecipeNutrition?
    public var isValid: Bool { issues.isEmpty }
}

/// One ingredient that can stand in for another when diet or allergies rule it out.
public struct FoodSubstitution: Codable, Sendable, Equatable, Hashable {
    public var fromFoodID: String
    public var toFoodID: String
    /// Grams of `to` per gram of `from`.
    public var ratio: Double

    public init(_ from: String, _ to: String, ratio: Double = 1) {
        fromFoodID = from
        toFoodID = to
        self.ratio = ratio
    }

    /// Like-for-like swaps used to adapt a recipe. Protein foods are not swapped here; a
    /// recipe built around chicken is simply filtered out for a vegetarian.
    public static let standard: [FoodSubstitution] = [
        FoodSubstitution("peanut-oil", "sunflower-oil"),
        FoodSubstitution("ghee", "sunflower-oil"),
        FoodSubstitution("peanuts", "roasted-chana"),
    ]
}

public enum RecipeEngine {
    public static func evaluate(_ recipe: Recipe, catalog: FoodCatalog = .standard,
                                tolerance: Double = NutritionRules.energyTolerance) -> RecipeEvaluation {
        var issues: [RecipeIssue] = []
        if recipe.ingredients.isEmpty { issues.append(.noIngredients) }
        if !(recipe.servings > 0) { issues.append(.invalidServings) }
        if !(recipe.cookedYieldG > 0) { issues.append(.invalidYield) }

        var total = Nutrients.zero
        var allergens = Set<FoodAllergen>()
        var kinds = Set<FoodKind>()
        var verified = true
        var fdcIds: [Int] = []
        for item in recipe.ingredients {
            guard let food = catalog.food(item.foodID) else {
                issues.append(.unknownFood(foodID: item.foodID))
                continue
            }
            if !(item.rawGrams > 0) { issues.append(.nonPositiveAmount(foodID: item.foodID)) }
            total += food.nutrients(grams: item.rawGrams)
            allergens.formUnion(food.allergens)
            kinds.insert(food.kind)
            verified = verified && food.verified
            if let id = food.fdcId, !fdcIds.contains(id) { fdcIds.append(id) }
        }

        if !recipe.ingredients.isEmpty, !total.isEnergyConsistent(tolerance: tolerance) {
            issues.append(.energyInconsistent(kcal: total.kcal, macroKcal: total.macroKcal))
        }

        let perServing = recipe.servings > 0 ? total.scaled(by: 1 / recipe.servings) : .zero
        if let stated = recipe.statedPerServing {
            if !stated.isEnergyConsistent(tolerance: tolerance) {
                issues.append(.statedEnergyInconsistent(statedKcal: stated.kcal, macroKcal: stated.macroKcal))
            }
            if perServing.kcal > 0, abs(stated.kcal - perServing.kcal) / perServing.kcal > tolerance {
                issues.append(.statedDiffersFromCatalog(statedKcal: stated.kcal, catalogKcal: perServing.kcal))
            }
        }

        guard issues.isEmpty else { return RecipeEvaluation(recipeID: recipe.id, issues: issues, nutrition: nil) }
        let nutrition = RecipeNutrition(
            total: total, perServing: perServing, cookedGramsPerServing: recipe.cookedGramsPerServing,
            allergens: allergens, diet: NutritionDiet.strictest(for: kinds), provenance: .estimated,
            isVerified: verified, fdcIds: fdcIds.sorted())
        return RecipeEvaluation(recipeID: recipe.id, issues: [], nutrition: nutrition)
    }

    public static func nutrition(_ recipe: Recipe, catalog: FoodCatalog = .standard) -> RecipeNutrition? {
        evaluate(recipe, catalog: catalog).nutrition
    }

    /// Swaps ingredients that the diet or allergies rule out for a like-for-like substitute
    /// (peanut oil to sunflower oil, ghee to oil for vegan). Returns nil when no swap exists.
    /// `preferred` holds swaps the user accepted (for example from the grocery budget check);
    /// they apply first wherever the replacement fits the diet and allergies.
    public static func adapted(_ recipe: Recipe, diet: NutritionDiet, allergies: Set<FoodAllergen>,
                               catalog: FoodCatalog = .standard,
                               substitutions: [FoodSubstitution] = FoodSubstitution.standard,
                               preferred: [FoodSubstitution] = []) -> Recipe? {
        var result = recipe
        var changed: [String] = []
        for (i, item) in recipe.ingredients.enumerated() {
            guard let food = catalog.food(item.foodID) else { return nil }
            if let swap = preferred.first(where: { $0.fromFoodID == item.foodID }),
               let to = catalog.food(swap.toFoodID), to.allows(diet: diet, allergies: allergies), swap.ratio > 0 {
                result.ingredients[i] = RecipeIngredient(to.id, item.rawGrams * swap.ratio, item.note)
                changed.append("\(food.plainName) swapped for \(to.plainName.lowercased())")
                continue
            }
            if food.allows(diet: diet, allergies: allergies) { continue }
            let swap = substitutions.first { sub in
                sub.fromFoodID == item.foodID && (catalog.food(sub.toFoodID)?.allows(diet: diet, allergies: allergies) ?? false)
            }
            guard let swap, let to = catalog.food(swap.toFoodID) else { return nil }
            result.ingredients[i] = RecipeIngredient(to.id, item.rawGrams * swap.ratio, item.note)
            changed.append("\(food.plainName) swapped for \(to.plainName.lowercased())")
        }
        if !changed.isEmpty {
            result.substitutions = changed + recipe.substitutions
            result.statedPerServing = nil
        }
        return result
    }

    public static func isAllowed(_ recipe: Recipe, diet: NutritionDiet, allergies: Set<FoodAllergen>,
                                 catalog: FoodCatalog = .standard, rules: RecipeHardRules? = nil) -> Bool {
        blockReason(recipe, diet: diet, allergies: allergies, catalog: catalog, rules: rules) == nil
    }

    /// Why a recipe is not shown, in one plain sentence, or nil when it fits. `rules` adds the
    /// person's recipe preferences (meats never, own allergy words, cuisines to avoid); a Jain
    /// diet is always checked by ingredient name.
    public static func blockReason(_ recipe: Recipe, diet: NutritionDiet, allergies: Set<FoodAllergen>,
                                   catalog: FoodCatalog = .standard, rules: RecipeHardRules? = nil) -> String? {
        // Food names are checked when the catalog's tags can't tell: a Jain diet, or allergens
        // the catalog doesn't tag (mustard, celery, lupin, molluscs, sulphites).
        let byName = diet == .jain || !allergies.isSubset(of: FoodAllergen.catalogTagged)
        let named = rules ?? (byName ? RecipeHardRules(diet: diet, allergies: allergies) : nil)
        for item in recipe.ingredients {
            guard let food = catalog.food(item.foodID) else { return "Uses a food that is not in the catalog." }
            if !diet.allows(food.kind) { return "Contains \(food.name.lowercased()), outside your diet." }
            if let hit = food.allergens.intersection(allergies).sorted().first {
                return "Contains \(hit.title.lowercased())."
            }
            if let named, let reason = RecipeGuard.reason(for: food.name, rules: named) { return reason }
        }
        if let named, let cuisine = RecipeCuisine(label: recipe.cuisine), named.avoidCuisines.contains(cuisine) {
            return "It's \(cuisine.title), a cuisine you avoid."
        }
        return nil
    }

    /// Valid recipes that fit the diet, allergies and hard rules, adapted with substitutions
    /// where possible. Changes take effect immediately because nothing is cached.
    public static func library(_ recipes: [Recipe] = RecipeLibrary.all, diet: NutritionDiet, allergies: Set<FoodAllergen>,
                               catalog: FoodCatalog = .standard, preferred: [FoodSubstitution] = [],
                               rules: RecipeHardRules? = nil) -> [Recipe] {
        recipes.compactMap { recipe in
            guard let adapted = adapted(recipe, diet: diet, allergies: allergies, catalog: catalog, preferred: preferred),
                  isAllowed(adapted, diet: diet, allergies: allergies, catalog: catalog, rules: rules),
                  evaluate(adapted, catalog: catalog).isValid else { return nil }
            return adapted
        }
    }

    /// True when a cuisine label ("South Indian home style") is one of the favourites.
    public static func isFavourite(cuisine: String, in favourites: Set<RecipeCuisine>) -> Bool {
        RecipeCuisine(label: cuisine).map(favourites.contains) ?? false
    }

    /// Estimated cost of the food eaten in one serving (not the checkout cost of whole packages).
    /// nil when any ingredient has no price.
    public static func costPerServing(_ recipe: Recipe, prices: GroceryPriceTable = .standard) -> Double? {
        guard recipe.servings > 0 else { return nil }
        var total = 0.0
        for item in recipe.ingredients {
            guard let perGram = prices.costPerGram(item.foodID) else { return nil }
            total += perGram * item.rawGrams
        }
        return total / recipe.servings
    }
}

// Adapted from FoodYou (github.com/maksimowiczm/FoodYou, UnpackFoodDiaryEntryUseCase), GNU GPL-3.0.
// See NOTICES.md.

/// One ingredient of a logged dish, scaled to the share of the recipe that was eaten.
public struct UnpackedIngredient: Sendable, Equatable {
    public var foodID: String
    public var name: String
    public var rawGrams: Double
    public var nutrients: Nutrients
}

extension RecipeEngine {
    /// The share of the whole recipe in a log: servings ÷ the recipe's servings, or cooked grams
    /// ÷ the cooked weight of the whole recipe. Nil when it can't be told.
    public static func share(of recipe: Recipe, servings: Double?, cookedGrams: Double?, catalog: FoodCatalog = .standard) -> Double? {
        if let servings, servings > 0, recipe.servings > 0 { return servings / recipe.servings }
        if let cookedGrams, cookedGrams > 0, let n = nutrition(recipe, catalog: catalog), n.cookedGramsPerServing > 0, recipe.servings > 0 {
            return cookedGrams / (n.cookedGramsPerServing * recipe.servings)
        }
        return nil
    }

    /// The recipe's ingredients at `share` of the whole, in recipe order, so a logged dish can be
    /// split into what went into it. Ingredients FORM's catalog doesn't know are left out.
    public static func unpack(_ recipe: Recipe, share: Double, catalog: FoodCatalog = .standard) -> [UnpackedIngredient] {
        guard share > 0, share.isFinite else { return [] }
        return recipe.ingredients.compactMap { item in
            guard let food = catalog.food(item.foodID), item.rawGrams > 0 else { return nil }
            let grams = (item.rawGrams * share * 10).rounded() / 10
            return UnpackedIngredient(foodID: food.id, name: food.plainName, rawGrams: grams,
                                      nutrients: food.nutrients(grams: grams))
        }
    }
}
