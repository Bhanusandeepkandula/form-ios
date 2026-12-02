import Foundation

// What the person wants their recipes to be: one model for Create with AI, the coach's recipe
// cards, the recipe library and the weekly plan. Diet, allergies and favourite cuisines live on
// the profile (onboarding, Account and the coach edit them too), so they are mirrored in here
// and never encoded twice; `resolved(stored:...)` overlays them on read and `profileFields`
// gives them back on save. Everything else is stored here, and every field decodes on its own,
// so old or newer data never loses the rest.
//
// Hard rules (diet, allergies, meats never, other allergies, cuisines to avoid) are checked on
// every recipe by `RecipeGuard`. The rest only steer the prompt.

public enum RecipeMeat: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case chicken, muttonLamb, beef, pork, fish, seafood, egg

    public var title: String {
        switch self {
        case .chicken: "Chicken"
        case .muttonLamb: "Mutton or lamb"
        case .beef: "Beef"
        case .pork: "Pork"
        case .fish: "Fish"
        case .seafood: "Seafood"
        case .egg: "Egg"
        }
    }

    /// Meats a diet already rules out.
    public static func ruledOut(by diet: NutritionDiet) -> Set<RecipeMeat> {
        switch diet {
        case .nonVegetarian: []
        case .pescatarian: [.chicken, .muttonLamb, .beef, .pork]
        case .eggetarian: [.chicken, .muttonLamb, .beef, .pork, .fish, .seafood]
        case .vegetarian, .vegan, .jain: Set(allCases)
        }
    }

    public static func < (lhs: RecipeMeat, rhs: RecipeMeat) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

public enum RecipeCuisine: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case northIndian, southIndian, andhraTelangana, gujarati, bengali, punjabi, maharashtrian, kerala
    case mediterranean, mexican, thai, chinese, italian, japanese, korean, middleEastern, american

    public var title: String {
        switch self {
        case .northIndian: "North Indian"
        case .southIndian: "South Indian"
        case .andhraTelangana: "Andhra and Telangana"
        case .gujarati: "Gujarati"
        case .bengali: "Bengali"
        case .punjabi: "Punjabi"
        case .maharashtrian: "Maharashtrian"
        case .kerala: "Kerala"
        case .mediterranean: "Mediterranean"
        case .mexican: "Mexican"
        case .thai: "Thai"
        case .chinese: "Chinese and Indo-Chinese"
        case .italian: "Italian"
        case .japanese: "Japanese"
        case .korean: "Korean"
        case .middleEastern: "Middle Eastern"
        case .american: "American"
        }
    }

    /// A short name for summaries ("Indo-Chinese", "Andhra").
    public var shortTitle: String {
        switch self {
        case .andhraTelangana: "Andhra"
        case .chinese: "Indo-Chinese"
        default: title
        }
    }

    /// Reads a free cuisine label (profile, a recipe's cuisine): "Andhra", "Telugu",
    /// "South Indian home style", "Indo-Chinese". nil for anything else.
    public init?(label: String) {
        let s = label.lowercased()
        func has(_ words: String...) -> Bool { words.contains { s.contains($0) } }
        if has("andhra", "telangana", "telugu", "hyderabad") { self = .andhraTelangana }
        else if has("kerala", "malayali") { self = .kerala }
        else if has("south indian", "tamil", "chettinad", "karnataka", "udupi", "kannad") { self = .southIndian }
        else if has("punjab") { self = .punjabi }
        else if has("north indian", "mughlai", "awadhi", "rajasthan") { self = .northIndian }
        else if has("gujarat") { self = .gujarati }
        else if has("bengal", "kolkata") { self = .bengali }
        else if has("maharashtra", "marathi", "malvani") { self = .maharashtrian }
        else if has("mediterranean", "greek") { self = .mediterranean }
        else if has("mexic", "tex-mex") { self = .mexican }
        else if has("thai") { self = .thai }
        else if has("chinese", "sichuan", "cantonese") { self = .chinese }
        else if has("italian") { self = .italian }
        else if has("japan") { self = .japanese }
        else if has("korea") { self = .korean }
        else if has("middle eastern", "lebanese", "arab", "persian", "turkish") { self = .middleEastern }
        else if has("american") { self = .american }
        else { return nil }
    }

    public static func < (lhs: RecipeCuisine, rhs: RecipeCuisine) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

public enum RecipeSpice: String, Codable, Sendable, CaseIterable, Hashable {
    case mild, medium, hot
    public var title: String { rawValue.capitalized }
}

public enum RecipeCookTime: Int, Codable, Sendable, CaseIterable, Hashable {
    case fifteen = 15, thirty = 30, fortyFive = 45, sixtyPlus = 60
    public var title: String { self == .sixtyPlus ? "60+ min" : "\(rawValue) min" }
}

public enum RecipeSkill: String, Codable, Sendable, CaseIterable, Hashable {
    case beginner, comfortable, confident
    public var title: String { rawValue.capitalized }
}

public enum RecipeEquipment: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case stovetop, oven, airFryer, pressureCooker, microwave, blender

    public var title: String {
        switch self {
        case .stovetop: "Stovetop"
        case .oven: "Oven"
        case .airFryer: "Air fryer"
        case .pressureCooker: "Pressure cooker"
        case .microwave: "Microwave"
        case .blender: "Blender"
        }
    }

    public static func < (lhs: RecipeEquipment, rhs: RecipeEquipment) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

public enum RecipeBudget: String, Codable, Sendable, CaseIterable, Hashable {
    case low, medium, high
    public var title: String { rawValue.capitalized }
}

public enum RecipeGoalFocus: String, Codable, Sendable, CaseIterable, Hashable {
    case highProtein, lowerCarb, balanced, highFibre

    public var title: String {
        switch self {
        case .highProtein: "High protein"
        case .lowerCarb: "Lower carb"
        case .balanced: "Balanced"
        case .highFibre: "High fibre"
        }
    }
}

public struct RecipePreferences: Sendable, Equatable {
    // Mirrored from the profile, not encoded here.
    public var diet: NutritionDiet = .nonVegetarian
    /// As the person picked them (lactose stays lactose). `hardRules` expands them.
    public var allergies: Set<FoodAllergen> = []
    /// Allergies in the person's own words ("Kiwi"). Hard rules too.
    public var otherAllergies: [String] = []
    public var favouriteCuisines: Set<RecipeCuisine> = []
    /// Profile cuisine labels that match no `RecipeCuisine`, kept as they are.
    public var otherCuisines: [String] = []

    // Stored here. nil or empty means no preference, so nothing is asked of the recipe.
    public var meatsEaten: Set<RecipeMeat> = []
    public var meatsNever: Set<RecipeMeat> = []
    public var avoidCuisines: Set<RecipeCuisine> = []
    public var spice: RecipeSpice?
    public var cookTime: RecipeCookTime?
    public var skill: RecipeSkill?
    public var equipment: Set<RecipeEquipment> = []
    public var budget: RecipeBudget?
    public var servings: Int?
    /// nil follows the plan (`effectiveGoal`).
    public var goalFocus: RecipeGoalFocus?
    public var dislikes: [String] = []

    public init() {}

    public static let servingsRange = 1...8
    /// Free-text tags: at most this many, each at most `tagLength` characters.
    public static let maxTags = 12
    public static let tagLength = 40

    // MARK: Profile bridge

    /// The stored preferences with the profile's diet, allergies and cuisines laid over them.
    public static func resolved(stored: RecipePreferences?, dietRaw: String, allergyLabels: [String],
                                cuisineLabels: [String]) -> RecipePreferences {
        var p = stored ?? RecipePreferences()
        p.diet = NutritionDiet(rawValue: dietRaw) ?? .nonVegetarian
        p.allergies = []
        p.otherAllergies = []
        for label in allergyLabels {
            if let a = FoodAllergen(profileLabel: label) { p.allergies.insert(a) } else { p.otherAllergies.append(label) }
        }
        p.otherAllergies = cleanTags(p.otherAllergies)
        p.favouriteCuisines = []
        p.otherCuisines = []
        for label in cuisineLabels {
            if let c = RecipeCuisine(label: label) { p.favouriteCuisines.insert(c) } else { p.otherCuisines.append(label) }
        }
        p.avoidCuisines.subtract(p.favouriteCuisines)
        return p
    }

    /// What the profile stores: the diet's raw value, allergy labels and cuisine labels.
    public var profileFields: (dietRaw: String, allergyLabels: [String], cuisineLabels: [String]) {
        (diet.rawValue,
         allergies.sorted().map(\.title) + Self.cleanTags(otherAllergies),
         favouriteCuisines.sorted().map(\.title) + otherCuisines)
    }

    /// Trimmed, de-duplicated (case-insensitive), capped tags.
    public static func cleanTags(_ tags: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for tag in tags {
            let t = String(tag.trimmingCharacters(in: .whitespacesAndNewlines).prefix(tagLength))
            guard !t.isEmpty, seen.insert(t.lowercased()).inserted else { continue }
            out.append(t)
        }
        return Array(out.prefix(maxTags))
    }

    /// Splits typed text on commas into tags ("kiwi, bitter gourd").
    public static func tags(from text: String) -> [String] {
        cleanTags(text.split(separator: ",").map(String.init))
    }

    // MARK: Derived

    /// Every meat the recipes must never contain: the diet's and the person's own.
    public var forbiddenMeats: Set<RecipeMeat> { RecipeMeat.ruledOut(by: diet).union(meatsNever) }

    /// Meats the diet still allows, for the meat pickers.
    public var allowedMeats: [RecipeMeat] { RecipeMeat.allCases.filter { !RecipeMeat.ruledOut(by: diet).contains($0) } }

    public var hardRules: RecipeHardRules {
        RecipeHardRules(diet: diet, allergies: FoodAllergen.expanded(allergies), meatsNever: meatsNever,
                        otherAvoid: Self.cleanTags(otherAllergies), avoidCuisines: avoidCuisines)
    }

    /// The person's own choice, else high protein when their plan sets a protein target, else nil.
    public func effectiveGoal(planHasProtein: Bool) -> RecipeGoalFocus? {
        goalFocus ?? (planHasProtein ? .highProtein : nil)
    }

    /// "Vegetarian, no peanuts, South Indian and Thai, mild, 30 min". Only what is set.
    public var summary: String {
        var parts = [diet.title]
        let noes = allergies.sorted().map { "no " + Self.shortAllergen($0) } + otherAllergies.map { "no " + $0.lowercased() }
            + (meatsNever.subtracting(RecipeMeat.ruledOut(by: diet))).sorted().map { "no " + $0.title.lowercased() }
        if noes.count > 3 { parts.append(noes.prefix(2).joined(separator: ", ") + " and \(noes.count - 2) more") }
        else if !noes.isEmpty { parts.append(noes.joined(separator: ", ")) }
        let cuisines = favouriteCuisines.sorted().map(\.shortTitle)
        if cuisines.count > 2 { parts.append("\(cuisines[0]), \(cuisines[1]) and \(cuisines.count - 2) more") }
        else if !cuisines.isEmpty { parts.append(cuisines.joined(separator: " and ")) }
        if let spice { parts.append(spice.rawValue) }
        if let cookTime { parts.append(cookTime.title) }
        return parts.joined(separator: ", ")
    }

    static func shortAllergen(_ a: FoodAllergen) -> String {
        switch a {
        case .peanut: "peanuts"
        case .treeNut: "tree nuts"
        case .wheat: "gluten"
        case .egg: "eggs"
        default: a.title.lowercased()
        }
    }

    /// Short chips for the create flow: diet first, then the hard rules, then the rest.
    public var chips: [String] {
        var out = [diet.title]
        out += allergies.sorted().map { "No " + Self.shortAllergen($0) }
        out += otherAllergies.map { "No " + $0.lowercased() }
        out += meatsNever.subtracting(RecipeMeat.ruledOut(by: diet)).sorted().map { "No " + $0.title.lowercased() }
        out += favouriteCuisines.sorted().map(\.shortTitle)
        if let spice { out.append(spice.title) }
        if let cookTime { out.append(cookTime.title) }
        if let skill { out.append(skill.title) }
        if let budget { out.append("\(budget.title) budget") }
        if let goalFocus { out.append(goalFocus.title) }
        return out
    }

    // MARK: Prompt

    /// Fixed-vocabulary constraint lines for the prompt (no free text: that goes in
    /// `avoidTags` and `dislikeTags`, wrapped as untrusted data). Diet and allergies are their
    /// own lines in the prompt already.
    public func promptLines(planProteinG: ValueRange? = nil) -> [String] {
        var lines: [String] = []
        var never = allergies.sorted().map { $0.title.lowercased() }
        never += forbiddenMeats.sorted().map { $0.title.lowercased() }
        if diet == .jain { never.append("onion, garlic, potato, carrot, beetroot, radish, ginger and other root vegetables, mushrooms, honey") }
        if diet == .vegan { never.append("milk, ghee, butter, paneer, curd, cheese, honey or any animal product") }
        if !never.isEmpty {
            lines.append("Must never contain, including hidden sources: " + never.joined(separator: ", ") + ".")
        }
        if !meatsEaten.isEmpty {
            let eaten = meatsEaten.subtracting(forbiddenMeats).sorted().map { $0.title.lowercased() }
            if !eaten.isEmpty { lines.append("Meats they enjoy, for when the request leaves the protein open: " + eaten.joined(separator: ", ") + ".") }
        }
        if !favouriteCuisines.isEmpty {
            lines.append("Favourite cuisines, lean towards these when the request leaves the cuisine open: " + favouriteCuisines.sorted().map(\.title).joined(separator: ", ") + ".")
        }
        if !avoidCuisines.isEmpty {
            lines.append("Never write these cuisines: " + avoidCuisines.sorted().map(\.title).joined(separator: ", ") + ".")
        }
        if let spice { lines.append("Spice level: \(spice.rawValue).") }
        if let cookTime {
            lines.append(cookTime == .sixtyPlus ? "Time: an hour or more is fine." : "Time: \(cookTime.rawValue) minutes or less in total, prep included.")
        }
        if let skill {
            switch skill {
            case .beginner: lines.append("Skill: beginner. Few, simple steps and common techniques.")
            case .comfortable: lines.append("Skill: comfortable home cook.")
            case .confident: lines.append("Skill: confident cook. Bolder techniques are fine.")
            }
        }
        if !equipment.isEmpty {
            lines.append("Equipment they have, use only these: " + equipment.sorted().map { $0.title.lowercased() }.joined(separator: ", ") + ".")
        }
        if let budget {
            switch budget {
            case .low: lines.append("Budget: low. Everyday, affordable ingredients.")
            case .medium: lines.append("Budget: medium.")
            case .high: lines.append("Budget: high. Premium ingredients are fine.")
            }
        }
        if let servings { lines.append("Servings: \(min(max(servings, Self.servingsRange.lowerBound), Self.servingsRange.upperBound)).") }
        if let goal = effectiveGoal(planHasProtein: planProteinG != nil) {
            var line: String
            switch goal {
            case .highProtein: line = "Goal: high protein, about 25 g or more a serving."
            case .lowerCarb: line = "Goal: lower carb, about 30 g carbs or less a serving."
            case .balanced: line = "Goal: balanced plates."
            case .highFibre: line = "Goal: high fibre, with whole grains, pulses and vegetables."
            }
            if let p = planProteinG, goal == .highProtein {
                line += " Their plan aims for \(Int(p.lower.rounded()))–\(Int(p.upper.rounded())) g protein a day."
            }
            lines.append(line)
        }
        return lines
    }

    /// Free-text hard avoids and dislikes for the prompt, `<` and `>` neutralised.
    public var avoidTags: [String] { Self.cleanTags(otherAllergies).map(Self.neutralised) }
    public var dislikeTags: [String] { Self.cleanTags(dislikes).map(Self.neutralised) }

    static func neutralised(_ s: String) -> String {
        s.replacingOccurrences(of: "<", with: "(").replacingOccurrences(of: ">", with: ")")
    }
}

// MARK: - Codable

extension RecipePreferences: Codable {
    enum CodingKeys: String, CodingKey {
        case meatsEaten = "meats_eaten", meatsNever = "meats_never", avoidCuisines = "avoid_cuisines", spice
        case cookTime = "cook_time", skill, equipment, budget, servings, goalFocus = "goal_focus", dislikes
    }

    /// Never throws: each field decodes on its own and unknown values are dropped, so a newer
    /// or damaged copy keeps every field it can and the profile around it always loads.
    public init(from decoder: any Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func set<T: RawRepresentable & Hashable>(_ key: CodingKeys, _ type: T.Type) -> Set<T> where T.RawValue == String {
            Set(((try? c.decodeIfPresent([String].self, forKey: key)) ?? []).compactMap(T.init(rawValue:)))
        }
        meatsEaten = set(.meatsEaten, RecipeMeat.self)
        meatsNever = set(.meatsNever, RecipeMeat.self)
        avoidCuisines = set(.avoidCuisines, RecipeCuisine.self)
        equipment = set(.equipment, RecipeEquipment.self)
        spice = (try? c.decodeIfPresent(String.self, forKey: .spice)).flatMap(RecipeSpice.init(rawValue:))
        cookTime = (try? c.decodeIfPresent(Int.self, forKey: .cookTime)).flatMap(RecipeCookTime.init(rawValue:))
        skill = (try? c.decodeIfPresent(String.self, forKey: .skill)).flatMap(RecipeSkill.init(rawValue:))
        budget = (try? c.decodeIfPresent(String.self, forKey: .budget)).flatMap(RecipeBudget.init(rawValue:))
        servings = (try? c.decodeIfPresent(Int.self, forKey: .servings)).map {
            min(max($0, Self.servingsRange.lowerBound), Self.servingsRange.upperBound)
        }
        goalFocus = (try? c.decodeIfPresent(String.self, forKey: .goalFocus)).flatMap(RecipeGoalFocus.init(rawValue:))
        dislikes = Self.cleanTags((try? c.decodeIfPresent([String].self, forKey: .dislikes)) ?? [])
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(meatsEaten.sorted().map(\.rawValue), forKey: .meatsEaten)
        try c.encode(meatsNever.sorted().map(\.rawValue), forKey: .meatsNever)
        try c.encode(avoidCuisines.sorted().map(\.rawValue), forKey: .avoidCuisines)
        try c.encode(equipment.sorted().map(\.rawValue), forKey: .equipment)
        try c.encodeIfPresent(spice?.rawValue, forKey: .spice)
        try c.encodeIfPresent(cookTime?.rawValue, forKey: .cookTime)
        try c.encodeIfPresent(skill?.rawValue, forKey: .skill)
        try c.encodeIfPresent(budget?.rawValue, forKey: .budget)
        try c.encodeIfPresent(servings, forKey: .servings)
        try c.encodeIfPresent(goalFocus?.rawValue, forKey: .goalFocus)
        try c.encode(dislikes, forKey: .dislikes)
    }
}

// MARK: - Soft fit (ranking the built-in library)

extension RecipePreferences {
    /// How hot a recipe reads from its ingredients: chillies and hot sauces counted, 0 for none.
    public static func heat(of recipe: Recipe) -> Int {
        let hot = ["chilli", "chili", "cayenne", "jalapen", "pepper_flake", "pepper flake", "sriracha", "gochujang",
                   "paprika_hot", "mirchi", "harissa", "habanero"]
        return recipe.ingredients.filter { i in
            let text = (i.foodID + " " + (i.note ?? "")).lowercased()
            return hot.contains { text.contains($0) }
        }.count
    }

    /// A ranking score for one built-in recipe against the soft preferences (favourite cuisines,
    /// spice, time per meal, equipment). Higher fits better; 0 means nothing either way. Hard
    /// rules are not here: those recipes are already filtered out.
    public func fitScore(_ recipe: Recipe) -> Int {
        var score = 0
        if RecipeEngine.isFavourite(cuisine: recipe.cuisine, in: favouriteCuisines) { score += 3 }
        if let spice {
            let h = Self.heat(of: recipe)
            switch spice {
            case .mild: score += h == 0 ? 2 : (h >= 2 ? -2 : -1)
            case .medium: score += h == 1 ? 2 : (h == 0 ? 0 : 1)
            case .hot: score += h >= 2 ? 2 : (h == 1 ? 1 : -1)
            }
        }
        if let cookTime, cookTime != .sixtyPlus {
            score += recipe.totalMinutes <= cookTime.rawValue ? 2 : -2
        }
        if !equipment.isEmpty {
            let needs: [(RecipeEquipment, [String])] = [(.oven, ["oven", "bake"]), (.airFryer, ["air fryer", "air-fryer"]),
                                                        (.blender, ["blender", "mixer", "grinder"]),
                                                        (.pressureCooker, ["pressure cooker", "instant pot"]),
                                                        (.microwave, ["microwave"])]
            let listed = recipe.equipment.map { $0.lowercased() }
            for (kind, words) in needs where !equipment.contains(kind) {
                if listed.contains(where: { item in words.contains { item.contains($0) } }) { score -= 3 }
            }
        }
        return score
    }

    /// The list reordered by `fitScore`, keeping the given order among equal scores.
    public func ranked(_ recipes: [Recipe]) -> [Recipe] {
        recipes.enumerated()
            .sorted { a, b in
                let sa = fitScore(a.element), sb = fitScore(b.element)
                return sa != sb ? sa > sb : a.offset < b.offset
            }
            .map(\.element)
    }
}
