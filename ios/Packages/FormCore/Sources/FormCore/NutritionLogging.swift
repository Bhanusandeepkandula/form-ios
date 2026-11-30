import Foundation

public enum FoodLogSource: String, Codable, Sendable, Hashable {
    case catalog, recipe, plan, restaurant, manual, demo
    /// A meal described in words: AI estimate checked against the food database (`MealReview`).
    case described
}

/// A meal on a day with both the plan and what actually happened.
public struct NutritionLogEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var day: Date
    public var slot: MealSlot
    public var name: String
    public var status: MealEntry.Status
    /// The plan, kept when a meal is skipped, partly eaten or replaced.
    public var planned: Nutrients?
    /// What was eaten. nil while planned or skipped.
    public var actual: Nutrients?
    public var recipeID: String?
    public var servings: Double?
    public var source: FoodLogSource
    public var isEstimate: Bool

    public init(id: UUID = UUID(), day: Date, slot: MealSlot, name: String, status: MealEntry.Status,
                planned: Nutrients? = nil, actual: Nutrients? = nil, recipeID: String? = nil, servings: Double? = nil,
                source: FoodLogSource, isEstimate: Bool = false) {
        self.id = id
        self.day = day
        self.slot = slot
        self.name = name
        self.status = status
        self.planned = planned
        self.actual = actual
        self.recipeID = recipeID
        self.servings = servings
        self.source = source
        self.isEstimate = isEstimate
    }

    /// The value Today's ledger reads: actual for eaten, partial and replaced; plan otherwise.
    public var mealEntry: MealEntry {
        let n: Nutrients
        switch status {
        case .eaten, .partial, .replaced: n = actual ?? .zero
        case .planned, .skipped: n = planned ?? .zero
        }
        return MealEntry(id: id, name: name, status: status, kcal: n.kcal, proteinG: n.proteinG, isEstimate: isEstimate)
    }
}

public struct NutritionDayStatus: Sendable, Equatable {
    /// The day's target. Never cut because of a skip, a big meal or a missed workout.
    public var calories: ValueRange
    public var protein: ValueRange?
    public var eaten: Nutrients
    public var plannedRemaining: Nutrients
    /// Left to the target range, floored at zero. FORM never says "eat less tomorrow".
    public var remainingKcal: ValueRange
    public var remainingProteinG: ValueRange?
    public var skipped: Int
    public var notes: [String]
}

/// Section 6 of the brief: skipped meals keep their plan and add nothing; partial and replaced
/// meals record actuals; the daily target is never cut automatically.
public enum NutritionLogRules {
    public static func planned(_ meal: NutritionPlannedMeal, day: Date) -> NutritionLogEntry {
        NutritionLogEntry(day: day, slot: meal.slot, name: meal.title, status: .planned, planned: meal.nutrition,
                          recipeID: meal.components.first?.recipeID, servings: meal.components.first?.servings,
                          source: .plan, isEstimate: true)
    }

    public static func eat(_ entry: NutritionLogEntry) -> NutritionLogEntry {
        var e = entry
        e.status = .eaten
        e.actual = entry.planned ?? entry.actual
        return e
    }

    /// Marks skipped. The plan stays, nothing is added to intake.
    public static func skip(_ entry: NutritionLogEntry) -> NutritionLogEntry {
        var e = entry
        e.status = .skipped
        e.actual = nil
        return e
    }

    /// Records a part of the planned meal.
    public static func partial(_ entry: NutritionLogEntry, fraction: Double) -> NutritionLogEntry {
        let f = min(1, max(0, fraction))
        var e = entry
        guard f > 0 else { return skip(entry) }
        e.status = f >= 1 ? .eaten : .partial
        e.actual = (entry.planned ?? entry.actual ?? .zero).scaled(by: f)
        e.servings = entry.servings.map { $0 * f }
        return e
    }

    /// Records something else eaten in place of the plan. The plan is kept for history.
    public static func replace(_ entry: NutritionLogEntry, name: String, actual: Nutrients, isEstimate: Bool,
                               source: FoodLogSource, recipeID: String? = nil, servings: Double? = nil) -> NutritionLogEntry {
        var e = entry
        e.status = .replaced
        e.name = name
        e.actual = actual
        e.isEstimate = isEstimate
        e.source = source
        e.recipeID = recipeID
        e.servings = servings
        return e
    }

    public static func eaten(_ entries: [NutritionLogEntry]) -> Nutrients {
        entries.filter { [.eaten, .partial, .replaced].contains($0.status) }.reduce(.zero) { $0 + ($1.actual ?? .zero) }
    }

    public static func status(_ entries: [NutritionLogEntry], calories: ValueRange, protein: ValueRange?) -> NutritionDayStatus {
        let eaten = eaten(entries)
        let planned = entries.filter { $0.status == .planned }.reduce(Nutrients.zero) { $0 + ($1.planned ?? .zero) }
        let skipped = entries.filter { $0.status == .skipped }.count
        var notes: [String] = []
        if skipped > 0 { notes.append("Skipped meals keep their plan. Your target stays the same.") }
        if eaten.kcal > calories.upper {
            notes.append("One day over the range doesn't change the plan.")
        }
        return NutritionDayStatus(
            calories: calories, protein: protein, eaten: eaten, plannedRemaining: planned,
            remainingKcal: ValueRange(max(0, calories.lower - eaten.kcal), max(0, calories.upper - eaten.kcal)),
            remainingProteinG: protein.map { ValueRange(max(0, $0.lower - eaten.proteinG), max(0, $0.upper - eaten.proteinG)) },
            skipped: skipped, notes: notes)
    }

    /// Raw grams to take out of the pantry. Only home-cooked meals that were eaten use stock;
    /// restaurant meals and outside replacements leave the pantry alone.
    public static func pantryUse(_ entry: NutritionLogEntry, recipes: [Recipe] = RecipeLibrary.all) -> [String: Double] {
        guard [.eaten, .partial, .replaced].contains(entry.status),
              [.recipe, .plan].contains(entry.source),
              let id = entry.recipeID, let servings = entry.servings, servings > 0,
              let recipe = recipes.first(where: { $0.id == id }) else { return [:] }
        var out: [String: Double] = [:]
        for item in recipe.ingredients(forServings: servings) { out[item.foodID, default: 0] += item.rawGrams }
        return out
    }

    /// A balanced next meal after a skip or a big restaurant meal: the most protein that fits
    /// what is left, or the lightest protein-forward option. Never "skip dinner".
    public static func nextMeal(remainingKcal: ValueRange, remainingProteinG: Double?,
                                options: [NutritionPlannedMeal]) -> NutritionPlannedMeal? {
        guard !options.isEmpty else { return nil }
        let fitting = options.filter { $0.nutrition.kcal <= max(remainingKcal.upper, 0) }
        if !fitting.isEmpty {
            if (remainingProteinG ?? 0) > 0 {
                return fitting.max { a, b in
                    a.nutrition.proteinG != b.nutrition.proteinG ? a.nutrition.proteinG < b.nutrition.proteinG : a.id > b.id
                }
            }
            return fitting.min { a, b in a.nutrition.kcal != b.nutrition.kcal ? a.nutrition.kcal < b.nutrition.kcal : a.id < b.id }
        }
        // Nothing fits: offer the option with the best protein per kcal, a normal light meal.
        return options.max { a, b in
            let ra = a.nutrition.proteinG / max(a.nutrition.kcal, 1), rb = b.nutrition.proteinG / max(b.nutrition.kcal, 1)
            return ra != rb ? ra < rb : a.id > b.id
        }
    }
}
