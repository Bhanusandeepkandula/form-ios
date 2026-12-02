import Foundation

public enum FoodCategory: String, Codable, Sendable, CaseIterable, Hashable {
    case protein, grain, legume, dairy, vegetable, fruit, fat, nutSeed, spice

    public var title: String {
        switch self {
        case .protein: "Meat, fish and eggs"
        case .grain: "Grains and flours"
        case .legume: "Dals and legumes"
        case .dairy: "Dairy"
        case .vegetable: "Vegetables"
        case .fruit: "Fruit"
        case .fat: "Oils and ghee"
        case .nutSeed: "Nuts and seeds"
        case .spice: "Spices and aromatics"
        }
    }
}

/// The state a catalog value describes.
public enum FoodState: String, Codable, Sendable, Hashable {
    case raw, cooked, asSold
}

/// Raw-to-cooked weight change. `cookedPerRaw` = cooked weight ÷ raw weight.
public struct CookingYield: Codable, Sendable, Equatable, Hashable {
    public var cookedPerRaw: Double
    public var method: String
    public var source: String

    public init(cookedPerRaw: Double, method: String, source: String) {
        self.cookedPerRaw = cookedPerRaw
        self.method = method
        self.source = source
    }

    public func rawGrams(fromCooked cooked: Double) -> Double { cooked / cookedPerRaw }
    public func cookedGrams(fromRaw raw: Double) -> Double { raw * cookedPerRaw }
}

/// A catalog food with values per 100 g in `state`.
public struct Food: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var aliases: [String]
    public var category: FoodCategory
    public var kind: FoodKind
    public var state: FoodState
    public var per100g: Nutrients
    /// USDA FoodData Central record, only where the record is known with confidence.
    public var fdcId: Int?
    public var fdcDescription: String?
    public var source: String
    /// false until the backend's fdc_sync script has refreshed the values from FDC.
    public var verified: Bool
    public var allergens: Set<FoodAllergen>
    public var servingGrams: Double?
    public var servingLabel: String?
    public var cookedYield: CookingYield?
    /// Used in small amounts (spices, salt): kept in recipes for honesty but never a portion.
    public var isSeasoning: Bool

    public init(id: String, name: String, aliases: [String] = [], category: FoodCategory, kind: FoodKind,
                state: FoodState = .raw, per100g: Nutrients, fdcId: Int? = nil, fdcDescription: String? = nil,
                source: String, verified: Bool = false, allergens: Set<FoodAllergen> = [],
                servingGrams: Double? = nil, servingLabel: String? = nil, cookedYield: CookingYield? = nil,
                isSeasoning: Bool = false) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.category = category
        self.kind = kind
        self.state = state
        self.per100g = per100g
        self.fdcId = fdcId
        self.fdcDescription = fdcDescription
        self.source = source
        self.verified = verified
        self.allergens = allergens
        self.servingGrams = servingGrams
        self.servingLabel = servingLabel
        self.cookedYield = cookedYield
        self.isSeasoning = isSeasoning
    }

    /// Nutrients for `grams` of this food in its catalog state.
    public func nutrients(grams: Double) -> Nutrients { per100g.scaled(by: grams / 100) }

    /// Nutrients for a weighed portion. Cooked weights are converted back to raw with the yield
    /// factor; a cooked weight for a food without one returns nil rather than guessing.
    public func nutrients(grams: Double, weighed: FoodState) -> Nutrients? {
        switch (state, weighed) {
        case (.raw, .cooked):
            guard let cookedYield else { return nil }
            return nutrients(grams: cookedYield.rawGrams(fromCooked: grams))
        default:
            return nutrients(grams: grams)
        }
    }

    public func allows(diet: NutritionDiet, allergies: Set<FoodAllergen>) -> Bool {
        diet.allows(kind) && allergens.isDisjoint(with: allergies)
    }

    /// The name without a trailing state ("Chicken breast, raw" reads "Chicken breast").
    public var plainName: String {
        for suffix in [", raw", ", dry", ", fresh grated"] where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }

    public var fdcURL: URL? {
        fdcId.flatMap { URL(string: "https://fdc.nal.usda.gov/food-details/\($0)/nutrients") }
    }
}

public struct FoodCatalog: Sendable, Equatable {
    public let foods: [Food]
    private let index: [String: Int]

    public init(foods: [Food]) {
        self.foods = foods
        var index: [String: Int] = [:]
        for (i, food) in foods.enumerated() where index[food.id] == nil { index[food.id] = i }
        self.index = index
    }

    public static let standard = FoodCatalog(foods: FoodCatalogData.all)

    public func food(_ id: String) -> Food? { index[id].map { foods[$0] } }

    public var duplicateIDs: [String] {
        var seen = Set<String>(), dupes: [String] = []
        for food in foods where !seen.insert(food.id).inserted { dupes.append(food.id) }
        return dupes
    }

    /// Case and accent insensitive match on names and aliases (Telugu and Hindi names included).
    /// Name prefix matches rank first, then name matches, then alias matches.
    public func search(_ query: String, diet: NutritionDiet = .nonVegetarian, allergies: Set<FoodAllergen> = []) -> [Food] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = foods.filter { $0.allows(diet: diet, allergies: allergies) }
        guard !q.isEmpty else { return allowed.sorted { $0.name < $1.name } }
        func matches(_ s: String) -> Bool {
            s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil || FoodSearch.matches(q, s)
        }
        func prefix(_ s: String) -> Bool { s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil }
        // Tiers as before (name starts with it, name has it, an alias has it); within a tier the
        // closer name first, so "eggs" puts "Egg" above "Egg bhurji".
        let scored: [(Food, Int, Double)] = allowed.compactMap { food in
            let closeness = max(FoodSearch.score(q, food.name), (food.aliases.map { FoodSearch.score(q, $0) }.max() ?? 0) * 0.95)
            if prefix(food.name) || FoodSearch.score(q, food.name) == 1 { return (food, 0, closeness) }
            if matches(food.name) { return (food, 1, closeness) }
            if food.aliases.contains(where: matches) { return (food, 2, closeness) }
            return nil
        }
        return scored.sorted {
            if $0.1 != $1.1 { return $0.1 < $1.1 }
            if $0.2 != $1.2 { return $0.2 > $1.2 }
            return $0.0.name < $1.0.name
        }.map(\.0)
    }
}
