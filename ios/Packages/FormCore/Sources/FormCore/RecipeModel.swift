import Foundation

/// How a recipe sits on a plate, used by the weekly planner.
public enum RecipeRole: String, Codable, Sendable, Hashable {
    /// A protein dish eaten with a carb (curries, bhurji).
    case main
    /// Rice or roti; the planner adjusts its portion first.
    case carb
    /// Dal, poriyal, curd.
    case side
    /// A full plate on its own (pulao, biryani, dosa, oats).
    case complete
    case snack
}

/// Batch-cooked on prep days, or made fresh at the meal.
public enum RecipePrepStyle: String, Codable, Sendable, Hashable {
    case batch, fresh
}

public enum RecipeStepKind: String, Codable, Sendable, Hashable {
    /// Hands-on, no burner (chopping, grinding, kneading).
    case prep
    /// Hands-on at the stove (tempering, frying onions).
    case cook
    /// On a burner or in a pressure cooker, no hands needed (simmering, pressure cooking).
    case passive
    /// Neither hands nor a burner (soaking, marinating, resting, fermenting).
    case rest

    public var needsCook: Bool { self == .prep || self == .cook }
    public var needsBurner: Bool { self == .cook || self == .passive }
}

public struct RecipeStep: Codable, Sendable, Equatable, Hashable {
    public var text: String
    public var minutes: Int
    public var kind: RecipeStepKind

    public init(_ text: String, minutes: Int, _ kind: RecipeStepKind) {
        self.text = text
        self.minutes = minutes
        self.kind = kind
    }
}

public struct RecipeIngredient: Codable, Sendable, Equatable, Hashable {
    public var foodID: String
    /// Always raw (or as-sold) grams, before cooking.
    public var rawGrams: Double
    public var note: String?

    public init(_ foodID: String, _ rawGrams: Double, _ note: String? = nil) {
        self.foodID = foodID
        self.rawGrams = rawGrams
        self.note = note
    }
}

/// Storage and reheating guidance, from USDA FSIS.
public struct RecipeStorage: Codable, Sendable, Equatable, Hashable {
    public var fridgeDaysMin: Int
    public var fridgeDaysMax: Int
    public var freezerMonths: Int?
    /// Safe minimum internal temperature for the main ingredient when cooking.
    public var cookToF: Int?
    public var cookToC: Int?
    public var reheat: String
    public var note: String
    public var source: String

    public init(fridgeDaysMin: Int = 3, fridgeDaysMax: Int = 4, freezerMonths: Int? = 3, cookToF: Int? = nil, cookToC: Int? = nil,
                reheat: String, note: String, source: String = NutritionRules.foodSafetySource) {
        self.fridgeDaysMin = fridgeDaysMin
        self.fridgeDaysMax = fridgeDaysMax
        self.freezerMonths = freezerMonths
        self.cookToF = cookToF
        self.cookToC = cookToC
        self.reheat = reheat
        self.note = note
        self.source = source
    }

    public static let reheatCurry = "Reheat until steaming throughout, 165 °F (74 °C). Stir halfway in the microwave."

    public static func poultry(_ reheat: String = reheatCurry) -> RecipeStorage {
        RecipeStorage(cookToF: 165, cookToC: 74, reheat: reheat,
                      note: "Cook chicken to 165 °F (74 °C). Cool and refrigerate within 2 hours. Eat within 3 to 4 days or freeze.")
    }

    public static func fish(_ reheat: String = reheatCurry) -> RecipeStorage {
        RecipeStorage(freezerMonths: 2, cookToF: 145, cookToC: 63, reheat: reheat,
                      note: "Cook fish to 145 °F (63 °C), until it flakes. Refrigerate within 2 hours. Eat within 3 to 4 days.")
    }

    public static func eggs(_ reheat: String = reheatCurry) -> RecipeStorage {
        RecipeStorage(fridgeDaysMin: 3, fridgeDaysMax: 4, freezerMonths: nil, cookToF: 160, cookToC: 71, reheat: reheat,
                      note: "Cook eggs until yolk and white are firm, 160 °F (71 °C) for egg dishes. Refrigerate within 2 hours. Do not freeze boiled eggs.")
    }

    public static func vegetarian(_ reheat: String = reheatCurry, freezerMonths: Int? = 3) -> RecipeStorage {
        RecipeStorage(freezerMonths: freezerMonths, reheat: reheat,
                      note: "Cool quickly in shallow containers. Refrigerate within 2 hours. Eat within 3 to 4 days.")
    }

    public static var rice: RecipeStorage {
        RecipeStorage(fridgeDaysMin: 1, fridgeDaysMax: 3, freezerMonths: 1,
                      reheat: "Reheat once only, until steaming hot, 165 °F (74 °C).",
                      note: "Spread rice to cool and refrigerate within 1 hour if you can, never more than 2. Cooked rice can carry Bacillus cereus.",
                      source: "USDA FSIS leftovers guidance; NHS food safety advice on rice")
    }

    public static var freshOnly: RecipeStorage {
        RecipeStorage(fridgeDaysMin: 1, fridgeDaysMax: 2, freezerMonths: nil,
                      reheat: "Best eaten fresh. Reheat on a hot pan until hot throughout.",
                      note: "Batter keeps 3 to 4 days in the fridge. Cooked pieces are best the same day.")
    }
}

/// A recipe with ingredients in raw grams, including the oil.
public struct Recipe: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var cuisine: String
    public var summary: String
    public var slots: [MealSlot]
    public var role: RecipeRole
    public var ingredients: [RecipeIngredient]
    public var servings: Double
    public var servingLabel: String
    /// Total cooked weight of the dish, used to turn a cooked portion into a share of the pot.
    public var cookedYieldG: Double
    public var prepMinutes: Int
    public var cookMinutes: Int
    public var steps: [RecipeStep]
    public var equipment: [String]
    public var storage: RecipeStorage
    public var substitutions: [String]
    public var prepStyle: RecipePrepStyle
    /// Per-serving nutrition claimed by an outside source (an AI draft, a website). Library
    /// recipes leave it nil and rely on the catalog. When present it must agree with the catalog.
    public var statedPerServing: Nutrients?
    /// Illustrative image name; never evidence of what was eaten.
    public var imageName: String?

    public init(id: String, name: String, summary: String, cuisine: String = "Andhra", slots: [MealSlot], role: RecipeRole,
                ingredients: [RecipeIngredient], servings: Double, servingLabel: String, cookedYieldG: Double,
                prepMinutes: Int, cookMinutes: Int, steps: [RecipeStep], equipment: [String], storage: RecipeStorage,
                substitutions: [String] = [], prepStyle: RecipePrepStyle = .batch, statedPerServing: Nutrients? = nil,
                imageName: String? = nil) {
        self.id = id
        self.name = name
        self.cuisine = cuisine
        self.summary = summary
        self.slots = slots
        self.role = role
        self.ingredients = ingredients
        self.servings = servings
        self.servingLabel = servingLabel
        self.cookedYieldG = cookedYieldG
        self.prepMinutes = prepMinutes
        self.cookMinutes = cookMinutes
        self.steps = steps
        self.equipment = equipment
        self.storage = storage
        self.substitutions = substitutions
        self.prepStyle = prepStyle
        self.statedPerServing = statedPerServing
        self.imageName = imageName
    }

    public var totalMinutes: Int { prepMinutes + cookMinutes }
    public var cookedGramsPerServing: Double { servings > 0 ? cookedYieldG / servings : 0 }

    /// Raw grams of every ingredient for `servings` servings.
    public func ingredients(forServings target: Double) -> [RecipeIngredient] {
        guard servings > 0 else { return [] }
        let f = target / servings
        return ingredients.map { RecipeIngredient($0.foodID, $0.rawGrams * f, $0.note) }
    }

    /// The same recipe cooked for a different number of servings.
    public func scaled(toServings target: Double) -> Recipe {
        var r = self
        guard servings > 0, target > 0 else { return r }
        let f = target / servings
        r.ingredients = ingredients(forServings: target)
        r.cookedYieldG = cookedYieldG * f
        r.servings = target
        return r
    }
}
