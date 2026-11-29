import Foundation

public enum RestaurantPortion: String, Codable, Sendable, CaseIterable, Hashable {
    case unsure, small, regular, large

    public var title: String {
        switch self {
        case .unsure: "Not sure"
        case .small: "Small or shared"
        case .regular: "Regular plate"
        case .large: "Large or refilled"
        }
    }
}

public enum RestaurantOil: String, Codable, Sendable, CaseIterable, Hashable {
    case unsure, light, typical, heavy

    public var title: String {
        switch self {
        case .unsure: "Not sure"
        case .light: "Light, dry"
        case .typical: "Some oil visible"
        case .heavy: "Oily, pooled at the edge"
        }
    }
}

/// A common restaurant dish described as ranges, never a single number.
public struct RestaurantDish: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var aliases: [String]
    /// Plate weight in grams for each portion answer.
    public var smallG: ValueRange
    public var regularG: ValueRange
    public var largeG: ValueRange
    /// Energy and protein per 100 g of the dish before restaurant oil and ghee are added.
    public var baseKcalPer100g: ValueRange
    public var proteinPer100g: ValueRange
    public var carbsPer100g: ValueRange
    /// Added fat in grams per 100 g for light, typical and heavy cooking.
    public var lightFatPer100g: ValueRange
    public var typicalFatPer100g: ValueRange
    public var heavyFatPer100g: ValueRange
    public var kind: FoodKind
    public var allergens: Set<FoodAllergen>
    public var askAboutOil: Bool

    public func grams(_ p: RestaurantPortion) -> ValueRange {
        switch p {
        case .small: smallG
        case .regular: regularG
        case .large: largeG
        case .unsure: ValueRange(smallG.lower, largeG.upper)
        }
    }

    public func fat(_ o: RestaurantOil) -> ValueRange {
        switch o {
        case .light: lightFatPer100g
        case .typical: typicalFatPer100g
        case .heavy: heavyFatPer100g
        case .unsure: ValueRange(lightFatPer100g.lower, heavyFatPer100g.upper)
        }
    }
}

public struct RestaurantEstimate: Codable, Sendable, Equatable {
    public var dishID: String
    public var name: String
    public var kcal: ValueRange
    public var proteinG: ValueRange
    public var carbsG: ValueRange
    /// Added restaurant fat only, the part that varies most.
    public var addedFatG: ValueRange
    public var portion: RestaurantPortion
    public var oil: RestaurantOil
    public var fractionEaten: Double
    /// Restaurant meals are always estimates.
    public var provenance: Provenance { .estimated }
    public var assumptions: [String]
    /// Questions that would narrow the range.
    public var openQuestions: [String]

    /// The value logged to the day: the midpoint, flagged as an estimate.
    public var loggedKcal: Double { kcal.midpoint.rounded() }
    public var loggedProteinG: Double { proteinG.midpoint.rounded() }
    public var width: Double { kcal.upper - kcal.lower }
}

/// Restaurant estimates. Values are FORM's own estimates from typical restaurant portions and
/// home-recipe densities, not USDA records, and are always labelled as estimates.
public enum FoodRestaurant {
    public static let source = "FORM estimate from typical US Indian restaurant portions and home-recipe densities. Not a USDA record."

    public static var dishes: [RestaurantDish] {
        [
            RestaurantDish(id: "chicken-biryani", name: "Chicken biryani", aliases: ["biryani", "hyderabadi biryani", "dum biryani"],
                           smallG: ValueRange(300, 400), regularG: ValueRange(450, 600), largeG: ValueRange(650, 850),
                           baseKcalPer100g: ValueRange(140, 160), proteinPer100g: ValueRange(7, 9), carbsPer100g: ValueRange(19, 23),
                           lightFatPer100g: ValueRange(2, 3), typicalFatPer100g: ValueRange(4, 6), heavyFatPer100g: ValueRange(7, 10),
                           kind: .meat, allergens: [.milk], askAboutOil: true),
            RestaurantDish(id: "goat-biryani", name: "Goat biryani", aliases: ["mutton biryani"],
                           smallG: ValueRange(300, 400), regularG: ValueRange(450, 600), largeG: ValueRange(650, 850),
                           baseKcalPer100g: ValueRange(150, 175), proteinPer100g: ValueRange(7, 9), carbsPer100g: ValueRange(18, 22),
                           lightFatPer100g: ValueRange(2, 3), typicalFatPer100g: ValueRange(4, 6), heavyFatPer100g: ValueRange(7, 10),
                           kind: .meat, allergens: [.milk], askAboutOil: true),
            RestaurantDish(id: "chicken-curry-rice", name: "Chicken curry with rice", aliases: ["butter chicken", "tikka masala", "chicken curry"],
                           smallG: ValueRange(350, 450), regularG: ValueRange(500, 650), largeG: ValueRange(700, 900),
                           baseKcalPer100g: ValueRange(120, 140), proteinPer100g: ValueRange(7, 9), carbsPer100g: ValueRange(15, 19),
                           lightFatPer100g: ValueRange(2, 3), typicalFatPer100g: ValueRange(4, 6), heavyFatPer100g: ValueRange(7, 10),
                           kind: .meat, allergens: [.milk, .treeNut], askAboutOil: true),
            RestaurantDish(id: "chicken-65", name: "Chicken 65", aliases: ["chilli chicken", "fried chicken starter"],
                           smallG: ValueRange(150, 200), regularG: ValueRange(220, 300), largeG: ValueRange(320, 420),
                           baseKcalPer100g: ValueRange(170, 200), proteinPer100g: ValueRange(17, 21), carbsPer100g: ValueRange(6, 10),
                           lightFatPer100g: ValueRange(5, 7), typicalFatPer100g: ValueRange(8, 11), heavyFatPer100g: ValueRange(12, 15),
                           kind: .meat, allergens: [.egg, .wheat], askAboutOil: true),
            RestaurantDish(id: "masala-dosa", name: "Masala dosa", aliases: ["dosa", "plain dosa"],
                           smallG: ValueRange(180, 230), regularG: ValueRange(250, 330), largeG: ValueRange(350, 450),
                           baseKcalPer100g: ValueRange(130, 150), proteinPer100g: ValueRange(3, 4), carbsPer100g: ValueRange(22, 26),
                           lightFatPer100g: ValueRange(2, 3), typicalFatPer100g: ValueRange(4, 6), heavyFatPer100g: ValueRange(7, 9),
                           kind: .plant, allergens: [], askAboutOil: true),
            RestaurantDish(id: "idli-vada", name: "Idli and vada with sambar", aliases: ["idli", "vada", "medu vada"],
                           smallG: ValueRange(250, 300), regularG: ValueRange(350, 450), largeG: ValueRange(500, 600),
                           baseKcalPer100g: ValueRange(90, 110), proteinPer100g: ValueRange(3.5, 4.5), carbsPer100g: ValueRange(16, 19),
                           lightFatPer100g: ValueRange(1.5, 2.5), typicalFatPer100g: ValueRange(3, 5), heavyFatPer100g: ValueRange(6, 8),
                           kind: .plant, allergens: [], askAboutOil: true),
            RestaurantDish(id: "paneer-butter-masala", name: "Paneer butter masala with naan", aliases: ["paneer", "kadai paneer", "naan"],
                           smallG: ValueRange(300, 380), regularG: ValueRange(420, 550), largeG: ValueRange(600, 750),
                           baseKcalPer100g: ValueRange(170, 200), proteinPer100g: ValueRange(6.5, 8), carbsPer100g: ValueRange(18, 22),
                           lightFatPer100g: ValueRange(3, 4), typicalFatPer100g: ValueRange(5, 7), heavyFatPer100g: ValueRange(8, 11),
                           kind: .dairy, allergens: [.milk, .wheat, .treeNut], askAboutOil: true),
            RestaurantDish(id: "chicken-fried-rice", name: "Chicken fried rice", aliases: ["fried rice", "indo chinese", "noodles"],
                           smallG: ValueRange(300, 380), regularG: ValueRange(420, 550), largeG: ValueRange(600, 800),
                           baseKcalPer100g: ValueRange(130, 150), proteinPer100g: ValueRange(6, 8), carbsPer100g: ValueRange(20, 24),
                           lightFatPer100g: ValueRange(2, 3), typicalFatPer100g: ValueRange(4, 6), heavyFatPer100g: ValueRange(7, 9),
                           kind: .meat, allergens: [.egg, .soy, .wheat], askAboutOil: true),
            RestaurantDish(id: "tandoori-chicken", name: "Tandoori chicken, half", aliases: ["tandoori", "tikka", "kebab"],
                           smallG: ValueRange(180, 230), regularG: ValueRange(250, 320), largeG: ValueRange(350, 450),
                           baseKcalPer100g: ValueRange(150, 175), proteinPer100g: ValueRange(22, 26), carbsPer100g: ValueRange(2, 4),
                           lightFatPer100g: ValueRange(0.5, 1.5), typicalFatPer100g: ValueRange(2, 3), heavyFatPer100g: ValueRange(4, 6),
                           kind: .meat, allergens: [.milk], askAboutOil: true),
        ]
    }

    public static func dish(_ id: String) -> RestaurantDish? { dishes.first { $0.id == id } }

    public static func search(_ query: String) -> [RestaurantDish] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return dishes }
        func hit(_ s: String) -> Bool { s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return dishes.filter { hit($0.name) || $0.aliases.contains(where: hit) }
    }

    /// A range that narrows as portion and oil are answered. `fractionEaten` handles "I ate half".
    public static func estimate(_ dish: RestaurantDish, portion: RestaurantPortion = .unsure, oil: RestaurantOil = .unsure,
                                fractionEaten: Double = 1) -> RestaurantEstimate {
        let f = min(1, max(0.1, fractionEaten))
        let g = dish.grams(portion)
        let fat = dish.fat(dish.askAboutOil ? oil : .typical)
        let lowKcal = g.lower / 100 * (dish.baseKcalPer100g.lower + 9 * fat.lower) * f
        let highKcal = g.upper / 100 * (dish.baseKcalPer100g.upper + 9 * fat.upper) * f
        var questions: [String] = []
        if portion == .unsure { questions.append("How big was the plate?") }
        if dish.askAboutOil, oil == .unsure { questions.append("How oily was it?") }
        var assumptions = ["\(NutritionFormat.range(ValueRange((g.lower * f).rounded(), (g.upper * f).rounded()))) g eaten",
                           "Restaurant oil or ghee adds \(NutritionFormat.range(ValueRange((g.lower / 100 * fat.lower * f).rounded(), (g.upper / 100 * fat.upper * f).rounded()))) g fat"]
        assumptions.append(source)
        return RestaurantEstimate(
            dishID: dish.id, name: dish.name,
            kcal: ValueRange(round10(lowKcal), round10(highKcal)),
            proteinG: ValueRange((g.lower / 100 * dish.proteinPer100g.lower * f).rounded(),
                                 (g.upper / 100 * dish.proteinPer100g.upper * f).rounded()),
            carbsG: ValueRange((g.lower / 100 * dish.carbsPer100g.lower * f).rounded(),
                               (g.upper / 100 * dish.carbsPer100g.upper * f).rounded()),
            addedFatG: ValueRange((g.lower / 100 * fat.lower * f).rounded(), (g.upper / 100 * fat.upper * f).rounded()),
            portion: portion, oil: oil, fractionEaten: f, assumptions: assumptions, openQuestions: questions)
    }

    static func round10(_ v: Double) -> Double { (v / 10).rounded() * 10 }
}
