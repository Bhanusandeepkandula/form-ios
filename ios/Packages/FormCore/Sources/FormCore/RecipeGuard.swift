import Foundation

/// The hard rules every recipe must pass: nothing from the allergies (already expanded, so
/// lactose includes milk), nothing the diet or the person's "never" list rules out, none of
/// their own allergy words, and no cuisine they avoid.
public struct RecipeHardRules: Codable, Sendable, Equatable, Hashable {
    public var diet: NutritionDiet
    public var allergies: Set<FoodAllergen>
    public var meatsNever: Set<RecipeMeat>
    /// Allergies in the person's words ("kiwi").
    public var otherAvoid: [String]
    public var avoidCuisines: Set<RecipeCuisine>

    public init(diet: NutritionDiet = .nonVegetarian, allergies: Set<FoodAllergen> = [], meatsNever: Set<RecipeMeat> = [],
                otherAvoid: [String] = [], avoidCuisines: Set<RecipeCuisine> = []) {
        self.diet = diet; self.allergies = allergies; self.meatsNever = meatsNever
        self.otherAvoid = otherAvoid; self.avoidCuisines = avoidCuisines
    }

    /// True when the rules add nothing to diet and allergies.
    public var hasExtras: Bool { !meatsNever.isEmpty || !otherAvoid.isEmpty || !avoidCuisines.isEmpty }
}

/// One broken rule: which ingredient and why, in one sentence.
public struct RecipeViolation: Sendable, Equatable, Hashable {
    public var ingredient: String
    public var reason: String
}

/// Checks ingredient names against the hard rules with keyword maps (English plus common Hindi
/// and Telugu names). Words match whole, with a plural "s" or "es" dropped, so "eggplant" is
/// not egg and "coconut milk" is not dairy. When unsure it flags: a recipe wrongly held back is
/// an inconvenience, one wrongly shown as safe is not.
public enum RecipeGuard {
    public static func violations(_ recipe: RecipeDraft, rules: RecipeHardRules) -> [RecipeViolation] {
        var out = violations(ingredients: recipe.ingredients.map(\.name), rules: rules)
        if let cuisine = RecipeCuisine(label: recipe.cuisine), rules.avoidCuisines.contains(cuisine) {
            out.append(RecipeViolation(ingredient: recipe.cuisine, reason: "It's \(cuisine.title), a cuisine you avoid."))
        }
        return out
    }

    /// The first broken rule's sentence, or nil when the recipe fits.
    public static func check(_ recipe: RecipeDraft, rules: RecipeHardRules) -> String? {
        violations(recipe, rules: rules).first?.reason
    }

    public static func violations(ingredients: [String], rules: RecipeHardRules) -> [RecipeViolation] {
        ingredients.compactMap { name in reason(for: name, rules: rules).map { RecipeViolation(ingredient: name, reason: $0) } }
    }

    /// Why one ingredient breaks the rules, or nil.
    public static func reason(for ingredient: String, rules: RecipeHardRules) -> String? {
        let words = tokens(ingredient)
        guard !words.isEmpty else { return nil }
        for allergen in rules.allergies.sorted() where hits(allergen, words) {
            return "Contains \(allergen.title.lowercased()), in your allergies."
        }
        let ruledOut = RecipeMeat.ruledOut(by: rules.diet)
        for meat in RecipeMeat.allCases where ruledOut.contains(meat) || rules.meatsNever.contains(meat) {
            guard !words.isDisjoint(with: meatWords[meat] ?? []) else { continue }
            return ruledOut.contains(meat) ? "Has \(meat.title.lowercased()), outside your \(rules.diet.title.lowercased()) diet."
                                           : "Has \(meat.title.lowercased()), which you never eat."
        }
        if rules.diet != .nonVegetarian, !words.isDisjoint(with: otherMeatWords) {
            return "Has meat, outside your \(rules.diet.title.lowercased()) diet."
        }
        if rules.diet == .vegan, isDairy(words) || !words.isDisjoint(with: ["honey", "gelatin", "gelatine"]) {
            return "Has an animal product, outside your vegan diet."
        }
        if rules.diet == .jain, !words.isDisjoint(with: jainWords) {
            return "Has root vegetables, mushrooms or honey, outside a Jain diet."
        }
        for phrase in rules.otherAvoid {
            let needed = tokens(phrase)
            if !needed.isEmpty, needed.isSubset(of: words) {
                return "Contains \(phrase.lowercased()), in your allergies."
            }
        }
        return nil
    }

    // MARK: Matching

    /// Lowercased words, each with its plural ending dropped as an extra form.
    static func tokens(_ text: String) -> Set<String> {
        var out = Set<String>()
        for word in text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) {
            out.insert(word)
            if word.count > 3, word.hasSuffix("es") { out.insert(String(word.dropLast(2))) }
            if word.count > 2, word.hasSuffix("s") { out.insert(String(word.dropLast())) }
        }
        return out
    }

    static func hits(_ allergen: FoodAllergen, _ words: Set<String>) -> Bool {
        switch allergen {
        case .milk, .lactose:
            return isDairy(words)
        case .wheat:
            var found = words.intersection(wheatWords)
            if words.contains("sauce"), !words.isDisjoint(with: ["soy", "soya"]), !words.contains("tamari") { found.insert("soy sauce") }
            // "Rice flour", "rice noodles", "gluten-free pasta" are not wheat.
            if !found.isEmpty, found.isSubset(of: ["flour", "noodle", "vermicelli", "semiya", "pasta", "tortilla"]),
               !words.isDisjoint(with: nonWheatGrains) || (words.contains("gluten") && words.contains("free")) {
                found = []
            }
            return !found.isEmpty
        default:
            return !words.isDisjoint(with: allergenWords[allergen] ?? [])
        }
    }

    /// Dairy, except plant milks and butters ("coconut milk", "peanut butter").
    static func isDairy(_ words: Set<String>) -> Bool {
        var found = words.intersection(dairyWords)
        if !found.isEmpty, !words.isDisjoint(with: plantDairy) {
            found.subtract(["milk", "butter", "cream", "yogurt", "yoghurt", "curd", "cheese"])
        }
        return !found.isEmpty
    }

    static let dairyWords: Set<String> = [
        "milk", "paneer", "curd", "yogurt", "yoghurt", "dahi", "ghee", "butter", "cream", "cheese", "khoa", "khoya", "mawa",
        "buttermilk", "raita", "malai", "whey", "lassi", "chhena", "chenna", "chhaas", "kefir", "ricotta", "mozzarella",
        "parmesan", "cheddar", "feta", "halloumi", "mascarpone", "labneh", "quark", "casein", "lactose", "kheer", "rabri",
    ]
    static let plantDairy: Set<String> = ["coconut", "oat", "soy", "soya", "almond", "cashew", "peanut", "cocoa", "vegan", "plant"]
    static let nonWheatGrains: Set<String> = [
        "rice", "gram", "chickpea", "besan", "ragi", "millet", "corn", "maize", "almond", "coconut", "jowar", "bajra",
        "tapioca", "glass", "mung", "kelp", "buckwheat", "quinoa", "potato",
    ]
    static let wheatWords: Set<String> = [
        "wheat", "atta", "maida", "semolina", "rava", "sooji", "suji", "bread", "breadcrumb", "panko", "pasta", "spaghetti",
        "macaroni", "penne", "noodle", "vermicelli", "semiya", "seviyan", "roti", "chapati", "phulka", "paratha", "naan",
        "kulcha", "bhatura", "pav", "bun", "couscous", "barley", "rye", "malt", "spelt", "farro", "bulgur", "seitan", "flour",
        "dalia", "tortilla", "pita", "cracker", "biscuit", "gluten", "beer",
    ]

    static let allergenWords: [FoodAllergen: Set<String>] = [
        .egg: ["egg", "mayonnaise", "mayo", "meringue", "omelette", "omelet", "anda", "aioli"],
        .fish: fishWords,
        .shellfish: crustaceanWords.union(molluscWords),
        .mollusc: molluscWords,
        .treeNut: ["almond", "cashew", "walnut", "pistachio", "hazelnut", "pecan", "badam", "kaju", "akhrot", "macadamia",
                   "brazil", "pine", "chironji", "charoli", "praline", "marzipan", "pesto", "frangipane", "nut"],
        .peanut: ["peanut", "groundnut", "moongphali", "mungfali", "satay", "nut"],
        .soy: ["soy", "soya", "tofu", "edamame", "tempeh", "miso", "tamari", "shoyu", "soybean"],
        .sesame: ["sesame", "til", "tahini", "gingelly", "hummus", "gomasio"],
        .mustard: ["mustard", "rai", "sarson", "kasundi", "dijon"],
        .celery: ["celery", "celeriac"],
        .lupin: ["lupin", "lupine", "lupini"],
        .sulphite: ["wine", "sulphite", "sulfite", "raisin", "sultana", "prune"],
    ]

    static let fishWords: Set<String> = [
        "fish", "salmon", "tuna", "sardine", "mackerel", "pomfret", "anchovy", "anchovies", "cod", "tilapia", "rohu", "basa",
        "hilsa", "ilish", "surmai", "bangda", "katla", "trout", "haddock", "halibut", "herring", "seer", "kingfish",
        "nethili", "karimeen", "bass", "snapper", "worcestershire", "dashi", "bonito",
    ]
    static let crustaceanWords: Set<String> = [
        "prawn", "shrimp", "crab", "lobster", "crayfish", "langoustine", "scampi", "jhinga", "krill",
    ]
    static let molluscWords: Set<String> = [
        "mussel", "clam", "oyster", "squid", "calamari", "octopus", "scallop", "snail", "escargot", "cuttlefish", "abalone",
    ]

    static let meatWords: [RecipeMeat: Set<String>] = [
        .chicken: ["chicken", "murgh", "murg", "kodi", "hen", "poultry"],
        .muttonLamb: ["mutton", "lamb", "goat", "gosht", "keema", "kheema"],
        .beef: ["beef", "veal", "steak", "brisket", "bresaola"],
        .pork: ["pork", "bacon", "ham", "prosciutto", "chorizo", "pancetta", "salami", "pepperoni", "lard", "sausage"],
        .fish: fishWords,
        .seafood: crustaceanWords.union(molluscWords),
        .egg: ["egg", "mayonnaise", "mayo", "meringue", "omelette", "omelet", "anda", "aioli"],
    ]
    /// Meat that fits no single `RecipeMeat`, ruled out by every diet but non-vegetarian.
    static let otherMeatWords: Set<String> = [
        "meat", "mince", "turkey", "duck", "goose", "venison", "rabbit", "quail", "gelatin", "gelatine", "meatball",
        "sausage", "salami", "pepperoni", "bone", "liver",
    ]
    static let jainWords: Set<String> = [
        "onion", "garlic", "potato", "carrot", "beetroot", "beet", "radish", "ginger", "yam", "turnip", "shallot", "leek",
        "scallion", "mooli", "aloo", "pyaz", "pyaaz", "lehsun", "lahsun", "adrak", "arbi", "colocasia", "suran", "jimikand",
        "mushroom", "honey",
    ]
}
