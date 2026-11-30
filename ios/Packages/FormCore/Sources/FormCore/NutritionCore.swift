import Foundation

/// Energy and nutrients for an amount of food. All values are totals for that amount.
public struct Nutrients: Codable, Sendable, Equatable, Hashable {
    public var kcal: Double
    public var proteinG: Double
    public var carbsG: Double
    public var fatG: Double
    public var fiberG: Double
    public var sugarsG: Double
    public var sodiumMg: Double
    public var saturatedFatG: Double

    public init(kcal: Double, proteinG: Double, carbsG: Double, fatG: Double,
                fiberG: Double = 0, sugarsG: Double = 0, sodiumMg: Double = 0, saturatedFatG: Double = 0) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.sugarsG = sugarsG
        self.sodiumMg = sodiumMg
        self.saturatedFatG = saturatedFatG
    }

    public static let zero = Nutrients(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0)

    public func scaled(by factor: Double) -> Nutrients {
        Nutrients(kcal: kcal * factor, proteinG: proteinG * factor, carbsG: carbsG * factor, fatG: fatG * factor,
                  fiberG: fiberG * factor, sugarsG: sugarsG * factor, sodiumMg: sodiumMg * factor,
                  saturatedFatG: saturatedFatG * factor)
    }

    public static func + (lhs: Nutrients, rhs: Nutrients) -> Nutrients {
        Nutrients(kcal: lhs.kcal + rhs.kcal, proteinG: lhs.proteinG + rhs.proteinG, carbsG: lhs.carbsG + rhs.carbsG,
                  fatG: lhs.fatG + rhs.fatG, fiberG: lhs.fiberG + rhs.fiberG, sugarsG: lhs.sugarsG + rhs.sugarsG,
                  sodiumMg: lhs.sodiumMg + rhs.sodiumMg, saturatedFatG: lhs.saturatedFatG + rhs.saturatedFatG)
    }

    public static func += (lhs: inout Nutrients, rhs: Nutrients) { lhs = lhs + rhs }

    /// Energy from macros with the approximate 4/4/9 factors.
    public var macroKcal: Double { EnergyPlanner.kcal(proteinG: proteinG, carbsG: carbsG, fatG: fatG) }

    /// Relative gap between stated energy and 4/4/9 energy. nil when there is no energy to compare.
    public var energyDeviation: Double? {
        guard kcal > 0 else { return nil }
        return abs(macroKcal - kcal) / kcal
    }

    /// True when stated energy agrees with 4/4/9 energy within `tolerance` (10 % by default).
    /// Foods with almost no energy (salt, water) always pass.
    public func isEnergyConsistent(tolerance: Double = NutritionRules.energyTolerance) -> Bool {
        guard kcal >= 5 || macroKcal >= 5 else { return true }
        guard let deviation = energyDeviation else { return false }
        return deviation <= tolerance
    }
}

public enum NutritionRules {
    /// Recipes and stated nutrition must agree with 4/4/9 within this fraction.
    public static let energyTolerance = 0.10
    /// FSIS: refrigerate cooked food within 2 hours.
    public static let refrigerateWithinHours = 2
    /// FSIS: use refrigerated leftovers within 3 to 4 days.
    public static let leftoverFridgeDays = 3...4
    /// FSIS: reheat leftovers to 165 °F (74 °C).
    public static let reheatF = 165
    public static let reheatC = 74
    public static let foodSafetySource = "USDA FSIS, Leftovers and Food Safety; Safe Minimum Internal Temperature Chart"
}

/// The nine major allergens tracked by FORM (US FALCPA list plus sesame, FASTER Act 2021), then
/// the rest of the EU and UK 14 (mustard, celery, lupin, molluscs, sulphites) and lactose
/// intolerance. Catalog foods are tagged with the first nine only, so `from(profileLabels:)`
/// adds milk whenever lactose is listed.
public enum FoodAllergen: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case milk, egg, fish, shellfish, treeNut, peanut, wheat, soy, sesame
    case mustard, celery, lupin, mollusc, sulphite, lactose

    public var title: String {
        switch self {
        case .milk: "Milk"
        case .egg: "Egg"
        case .fish: "Fish"
        case .shellfish: "Shellfish"
        case .treeNut: "Tree nuts"
        case .peanut: "Peanut"
        case .wheat: "Wheat or gluten"
        case .soy: "Soy"
        case .sesame: "Sesame"
        case .mustard: "Mustard"
        case .celery: "Celery"
        case .lupin: "Lupin"
        case .mollusc: "Molluscs"
        case .sulphite: "Sulphites"
        case .lactose: "Lactose"
        }
    }

    /// Maps the labels saved by onboarding ("Peanut", "Tree nuts", "Wheat / gluten", ...).
    public init?(profileLabel: String) {
        let s = profileLabel.lowercased()
        if s.contains("shellfish") || s.contains("shrimp") || s.contains("prawn") { self = .shellfish }
        else if s.contains("mollusc") || s.contains("mollusk") { self = .mollusc }
        else if s.contains("peanut") || s.contains("groundnut") { self = .peanut }
        else if s.contains("tree") || s.contains("almond") || s.contains("cashew") { self = .treeNut }
        else if s.contains("lactose") { self = .lactose }
        else if s.contains("milk") || s.contains("dairy") { self = .milk }
        else if s.contains("egg") { self = .egg }
        else if s.contains("wheat") || s.contains("gluten") { self = .wheat }
        else if s.contains("soy") { self = .soy }
        else if s.contains("fish") { self = .fish }
        else if s.contains("sesame") { self = .sesame }
        else if s.contains("mustard") { self = .mustard }
        else if s.contains("celery") || s.contains("celeriac") { self = .celery }
        else if s.contains("lupin") { self = .lupin }
        else if s.contains("sulphite") || s.contains("sulfite") { self = .sulphite }
        else { return nil }
    }

    /// The allergens to check food against: lactose also rules out milk, since catalog foods
    /// carry only the milk tag.
    public static func from(profileLabels: [String]) -> Set<FoodAllergen> {
        expanded(Set(profileLabels.compactMap(FoodAllergen.init(profileLabel:))))
    }

    /// The allergens catalog foods are tagged with.
    public static let catalogTagged: Set<FoodAllergen> = [.milk, .egg, .fish, .shellfish, .treeNut, .peanut, .wheat, .soy, .sesame]

    public static func expanded(_ allergens: Set<FoodAllergen>) -> Set<FoodAllergen> {
        allergens.contains(.lactose) ? allergens.union([.milk]) : allergens
    }

    public static func < (lhs: FoodAllergen, rhs: FoodAllergen) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// What a food is, for diet filtering.
public enum FoodKind: String, Codable, Sendable, CaseIterable, Hashable {
    case meat, fish, egg, dairy, plant
}

/// Mirrors `Profile.Diet` raw values so the app can map with `NutritionDiet(rawValue:)`.
/// Jain is vegetarian without root vegetables, mushrooms or honey; `RecipeGuard` checks those
/// by ingredient name, since food kinds can't tell an onion from a tomato.
public enum NutritionDiet: String, Codable, Sendable, CaseIterable, Hashable {
    case nonVegetarian, pescatarian, eggetarian, vegetarian, vegan, jain

    public func allows(_ kind: FoodKind) -> Bool {
        switch self {
        case .nonVegetarian: true
        case .pescatarian: kind != .meat
        case .eggetarian: kind != .meat && kind != .fish
        case .vegetarian, .jain: kind == .dairy || kind == .plant
        case .vegan: kind == .plant
        }
    }

    public var title: String {
        switch self {
        case .nonVegetarian: "Non-vegetarian"
        case .pescatarian: "Pescatarian"
        case .eggetarian: "Eggs, no meat"
        case .vegetarian: "Vegetarian"
        case .vegan: "Vegan"
        case .jain: "Jain"
        }
    }

    /// The strictest diet a set of food kinds still fits.
    public static func strictest(for kinds: Set<FoodKind>) -> NutritionDiet {
        for diet in [NutritionDiet.vegan, .vegetarian, .eggetarian] where kinds.allSatisfy(diet.allows) {
            return diet
        }
        return .nonVegetarian
    }
}

public enum MealSlot: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case breakfast, lunch, snack, dinner

    public var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .snack: "Snack"
        case .dinner: "Dinner"
        }
    }

    /// Matches `MealLog.slot` ordering on Today.
    public var order: Int { MealSlot.allCases.firstIndex(of: self)! }

    public static func < (lhs: MealSlot, rhs: MealSlot) -> Bool { lhs.order < rhs.order }
}

/// Where a value sits against a target range.
public enum NutritionRangeStatus: String, Codable, Sendable, Hashable {
    case below, within, above

    public static func of(_ value: Double, in range: ValueRange) -> NutritionRangeStatus {
        if value < range.lower { return .below }
        if value > range.upper { return .above }
        return .within
    }
}

enum NutritionFormat {
    static func number(_ value: Double) -> String {
        let n = Int(value.rounded())
        let digits = String(abs(n))
        var out = ""
        for (i, ch) in digits.reversed().enumerated() {
            if i > 0, i % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }

    static func range(_ r: ValueRange) -> String {
        r.lower == r.upper ? number(r.lower) : "\(number(r.lower))–\(number(r.upper))"
    }

    static func usd(_ value: Double) -> String {
        let cents = Int((value * 100).rounded())
        let dollars = cents / 100
        let rem = abs(cents % 100)
        return "$\(number(Double(dollars))).\(rem < 10 ? "0" : "")\(rem)"
    }
}
