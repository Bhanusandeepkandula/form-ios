import Foundation
import SwiftData
import FormCore

/// How a portion was weighed or counted.
enum PortionUnit: String, Codable, CaseIterable, Sendable {
    case raw, cooked, asSold, serving

    var title: String {
        switch self {
        case .raw: "Raw"
        case .cooked: "Cooked"
        case .asSold: "As sold"
        case .serving: "Servings"
        }
    }
}

/// A logged food or dish with full nutrients. Every entry also writes a `MealLog` so Today's
/// ledger picks it up; `mealLogID` links the two.
@Model
final class FoodLogEntry {
    @Attribute(.unique) var id: UUID
    var day: Date
    var slotRaw: String
    var name: String
    var foodID: String?
    var recipeID: String?
    var restaurantDishID: String?
    /// Grams as weighed, in `unitRaw` state. nil for servings-only entries.
    var grams: Double?
    var servings: Double?
    var unitRaw: String
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double
    var sugarsG: Double
    var sodiumMg: Double
    var saturatedFatG: Double
    /// Restaurant and other estimates keep their range.
    var kcalLow: Double?
    var kcalHigh: Double?
    var sourceRaw: String
    var provenanceRaw: String
    var mealLogID: UUID?
    var isDemo: Bool
    var createdAt: Date

    init(id: UUID = UUID(), day: Date, slot: MealSlot, name: String, foodID: String? = nil, recipeID: String? = nil,
         restaurantDishID: String? = nil, grams: Double? = nil, servings: Double? = nil, unit: PortionUnit,
         nutrients: Nutrients, kcalRange: ValueRange? = nil, source: FoodLogSource, provenance: Provenance,
         mealLogID: UUID? = nil, isDemo: Bool, createdAt: Date = .now) {
        self.id = id
        self.day = day
        self.slotRaw = slot.rawValue
        self.name = name
        self.foodID = foodID
        self.recipeID = recipeID
        self.restaurantDishID = restaurantDishID
        self.grams = grams
        self.servings = servings
        self.unitRaw = unit.rawValue
        self.kcal = nutrients.kcal
        self.proteinG = nutrients.proteinG
        self.carbsG = nutrients.carbsG
        self.fatG = nutrients.fatG
        self.fiberG = nutrients.fiberG
        self.sugarsG = nutrients.sugarsG
        self.sodiumMg = nutrients.sodiumMg
        self.saturatedFatG = nutrients.saturatedFatG
        self.kcalLow = kcalRange?.lower
        self.kcalHigh = kcalRange?.upper
        self.sourceRaw = source.rawValue
        self.provenanceRaw = provenance.rawValue
        self.mealLogID = mealLogID
        self.isDemo = isDemo
        self.createdAt = createdAt
    }

    var slot: MealSlot { MealSlot(rawValue: slotRaw) ?? .snack }
    var unit: PortionUnit { PortionUnit(rawValue: unitRaw) ?? .serving }
    var source: FoodLogSource { FoodLogSource(rawValue: sourceRaw) ?? .manual }
    var provenance: Provenance { Provenance(rawValue: provenanceRaw) ?? .estimated }

    var nutrients: Nutrients {
        Nutrients(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG, fiberG: fiberG, sugarsG: sugarsG,
                  sodiumMg: sodiumMg, saturatedFatG: saturatedFatG)
    }

    var kcalRange: ValueRange? {
        guard let kcalLow, let kcalHigh else { return nil }
        return ValueRange(kcalLow, kcalHigh)
    }

    var portionText: String {
        if let grams {
            switch unit {
            case .cooked: return "\(Format.number(grams)) g cooked"
            case .raw: return "\(Format.number(grams)) g raw"
            case .asSold, .serving: return "\(Format.number(grams)) g"
            }
        }
        if let servings { return NutritionText.servings(servings) }
        return ""
    }
}

/// Food on hand at home, in grams.
@Model
final class PantryItem {
    @Attribute(.unique) var id: UUID
    var foodID: String
    var name: String
    var grams: Double
    var updatedAt: Date
    var isDemo: Bool

    init(id: UUID = UUID(), foodID: String, name: String, grams: Double, isDemo: Bool, updatedAt: Date = .now) {
        self.id = id
        self.foodID = foodID
        self.name = name
        self.grams = grams
        self.isDemo = isDemo
        self.updatedAt = updatedAt
    }
}

/// One line on this week's shopping list. Price is per package and editable.
@Model
final class GroceryItem {
    @Attribute(.unique) var id: UUID
    var weekStart: Date
    var foodID: String
    var name: String
    var categoryRaw: String
    var neededG: Double
    var fromPantryG: Double
    var packages: Int
    var packageLabel: String
    var packageG: Double
    var priceUSD: Double
    var isEstimate: Bool
    var isChecked: Bool
    var addedToPantry: Bool
    var sortIndex: Int
    var isDemo: Bool
    /// Set when the user added a recipe's ingredients by hand. The weekly sync leaves these alone.
    var addedFromRecipe: String? = nil

    init(id: UUID = UUID(), weekStart: Date, line: GroceryLine, priceUSD: Double, sortIndex: Int, isDemo: Bool) {
        self.id = id
        self.weekStart = weekStart
        self.foodID = line.foodID
        self.name = line.name
        self.categoryRaw = line.category.rawValue
        self.neededG = line.neededG
        self.fromPantryG = line.fromPantryG
        self.packages = line.packages
        self.packageLabel = line.packageLabel ?? "\(Int(line.toBuyG.rounded())) g"
        self.packageG = line.packageG ?? line.toBuyG
        self.priceUSD = priceUSD
        self.isEstimate = line.isEstimate
        self.isChecked = false
        self.addedToPantry = false
        self.sortIndex = sortIndex
        self.isDemo = isDemo
    }

    /// An extra line from a recipe's ingredients, outside the weekly plan.
    init(id: UUID = UUID(), weekStart: Date, need: RecipeGroceryNeed, recipeName: String, sortIndex: Int, isDemo: Bool) {
        self.id = id
        self.weekStart = weekStart
        self.foodID = need.foodID
        self.name = need.name
        self.categoryRaw = need.category.rawValue
        self.neededG = need.neededG
        self.fromPantryG = need.fromPantryG
        self.packages = need.packages
        self.packageLabel = need.packageLabel
        self.packageG = need.packageG
        self.priceUSD = need.priceUSD
        self.isEstimate = need.isEstimate
        self.isChecked = false
        self.addedToPantry = false
        self.sortIndex = sortIndex
        self.isDemo = isDemo
        self.addedFromRecipe = recipeName
    }

    /// From a backup file (You > Settings > Your data). The caller sets the remaining fields.
    init(id: UUID, weekStart: Date, foodID: String, name: String, categoryRaw: String) {
        self.id = id
        self.weekStart = weekStart
        self.foodID = foodID
        self.name = name
        self.categoryRaw = categoryRaw
        self.neededG = 0
        self.fromPantryG = 0
        self.packages = 0
        self.packageLabel = ""
        self.packageG = 0
        self.priceUSD = 0
        self.isEstimate = true
        self.isChecked = false
        self.addedToPantry = false
        self.sortIndex = 0
        self.isDemo = false
    }

    var category: FoodCategory { FoodCategory(rawValue: categoryRaw) ?? .vegetable }
    var checkoutUSD: Double { Double(packages) * priceUSD }
}

/// A price the user edited. Overrides the built-in estimate for that food from now on.
@Model
final class GroceryPriceEntry {
    @Attribute(.unique) var id: UUID
    var foodID: String
    var priceUSD: Double
    var packageG: Double
    var packageLabel: String
    var updatedAt: Date
    var isDemo: Bool

    init(id: UUID = UUID(), foodID: String, priceUSD: Double, packageG: Double, packageLabel: String, isDemo: Bool,
         updatedAt: Date = .now) {
        self.id = id
        self.foodID = foodID
        self.priceUSD = priceUSD
        self.packageG = packageG
        self.packageLabel = packageLabel
        self.isDemo = isDemo
        self.updatedAt = updatedAt
    }
}

/// A meal saved for quick logging. Recent meals are saved automatically; favourites are pinned.
@Model
final class SavedMeal {
    @Attribute(.unique) var id: UUID
    var name: String
    var foodID: String?
    var recipeID: String?
    var grams: Double?
    var servings: Double?
    var unitRaw: String
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var isFavourite: Bool
    var useCount: Int
    var lastUsedAt: Date
    var isDemo: Bool

    init(id: UUID = UUID(), name: String, foodID: String? = nil, recipeID: String? = nil, grams: Double? = nil,
         servings: Double? = nil, unit: PortionUnit, nutrients: Nutrients, isFavourite: Bool, isDemo: Bool,
         lastUsedAt: Date = .now) {
        self.id = id
        self.name = name
        self.foodID = foodID
        self.recipeID = recipeID
        self.grams = grams
        self.servings = servings
        self.unitRaw = unit.rawValue
        self.kcal = nutrients.kcal
        self.proteinG = nutrients.proteinG
        self.carbsG = nutrients.carbsG
        self.fatG = nutrients.fatG
        self.isFavourite = isFavourite
        self.useCount = 1
        self.lastUsedAt = lastUsedAt
        self.isDemo = isDemo
    }

    var unit: PortionUnit { PortionUnit(rawValue: unitRaw) ?? .serving }
}

/// The week's plan, stored as JSON from FormCore so swaps and prep progress survive relaunch.
@Model
final class NutritionPlanRecord {
    @Attribute(.unique) var id: UUID
    var weekStart: Date
    var planData: Data
    /// Comma-separated meal prep step IDs marked done.
    var prepDoneRaw: String
    var createdAt: Date
    var updatedAt: Date
    var isDemo: Bool

    init(id: UUID = UUID(), weekStart: Date, planData: Data, isDemo: Bool, createdAt: Date = .now) {
        self.id = id
        self.weekStart = weekStart
        self.planData = planData
        self.prepDoneRaw = ""
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.isDemo = isDemo
    }

    var prepDone: Set<String> {
        get { Set(prepDoneRaw.split(separator: ",").map(String.init)) }
        set { prepDoneRaw = newValue.sorted().joined(separator: ","); updatedAt = .now }
    }
}

enum NutritionModels {
    /// Add to `Store.models`.
    static var all: [any PersistentModel.Type] {
        [FoodLogEntry.self, PantryItem.self, GroceryItem.self, GroceryPriceEntry.self, SavedMeal.self, NutritionPlanRecord.self]
    }
}
