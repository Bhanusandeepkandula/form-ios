import Foundation
import Testing
@testable import FormCore

private func draft(_ name: String, cuisine: String = "Indian", _ ingredients: [String]) -> RecipeDraft {
    RecipeDraft(name: name, cuisine: cuisine, mealType: .dinner, summary: "", servings: 2,
                ingredients: ingredients.map { .init(name: $0, amount: 100, unit: "g") },
                steps: ["Cook"], cookMinutes: 20, kcal: 300, proteinG: 20, carbsG: 30, fatG: 11)
}

private func batchJSON(_ recipes: [RecipeDraft]) throws -> String {
    let data = try JSONEncoder().encode(["recipes": recipes])
    return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "}]}", with: "}],\"note\":null}")
}

@Suite("Recipe preferences")
struct RecipePreferencesTests {
    // MARK: Model and migration

    @Test func oldAndDamagedDataDecodeAsDefaults() throws {
        // A profile saved before preferences existed has no key at all: nothing to decode.
        let empty = try JSONDecoder().decode(RecipePreferences.self, from: Data("{}".utf8))
        #expect(empty == RecipePreferences())
        // Unknown values (a newer app) and wrong types drop only themselves.
        let mixed = #"{"spice":"volcanic","cook_time":30,"meats_never":["beef","unicorn"],"servings":"two","skill":"beginner","equipment":["oven","teleporter"]}"#
        let p = try JSONDecoder().decode(RecipePreferences.self, from: Data(mixed.utf8))
        #expect(p.spice == nil && p.cookTime == .thirty && p.meatsNever == [.beef] && p.servings == nil)
        #expect(p.skill == .beginner && p.equipment == [.oven])
        // Not even an object: defaults, no throw, so the profile around it still loads.
        #expect(try JSONDecoder().decode([RecipePreferences].self, from: Data("[42]".utf8)) == [RecipePreferences()])
    }

    @Test func roundTripsAndKeepsProfileFieldsOut() throws {
        var p = RecipePreferences()
        p.diet = .vegan
        p.allergies = [.peanut]
        p.favouriteCuisines = [.thai]
        p.meatsNever = [.pork]
        p.spice = .mild
        p.cookTime = .sixtyPlus
        p.servings = 4
        p.goalFocus = .highFibre
        p.dislikes = ["Bitter gourd"]
        let data = try JSONEncoder().encode(p)
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("vegan") && !json.contains("peanut") && !json.contains("thai"))
        var back = try JSONDecoder().decode(RecipePreferences.self, from: data)
        back.diet = .vegan; back.allergies = [.peanut]; back.favouriteCuisines = [.thai]
        #expect(back == p)
    }

    @Test func profileBridgeReadsAndWritesLabels() {
        var stored = RecipePreferences()
        stored.avoidCuisines = [.southIndian, .korean]
        let p = RecipePreferences.resolved(stored: stored, dietRaw: "jain",
                                           allergyLabels: ["Peanut", "Wheat / gluten", "Lactose intolerance", "Kiwi", " kiwi "],
                                           cuisineLabels: ["Andhra", "Telugu", "South Indian", "Grandma's"])
        #expect(p.diet == .jain)
        #expect(p.allergies == [.peanut, .wheat, .lactose])
        #expect(p.otherAllergies == ["Kiwi"])
        #expect(p.favouriteCuisines == [.andhraTelangana, .southIndian] && p.otherCuisines == ["Grandma's"])
        #expect(p.avoidCuisines == [.korean])  // a favourite can't also be avoided
        let fields = p.profileFields
        #expect(fields.dietRaw == "jain")
        #expect(fields.allergyLabels == ["Peanut", "Wheat or gluten", "Lactose", "Kiwi"])
        #expect(fields.cuisineLabels == ["South Indian", "Andhra and Telangana", "Grandma's"])
        // Labels written back read the same again.
        let again = RecipePreferences.resolved(stored: p, dietRaw: fields.dietRaw, allergyLabels: fields.allergyLabels,
                                               cuisineLabels: fields.cuisineLabels)
        #expect(again == p)
        #expect(RecipePreferences.resolved(stored: nil, dietRaw: "mystery", allergyLabels: [], cuisineLabels: []).diet == .nonVegetarian)
    }

    @Test func lactoseAlsoRulesOutMilkForCatalogChecks() {
        #expect(FoodAllergen(profileLabel: "Lactose") == .lactose)
        #expect(FoodAllergen(profileLabel: "Milk") == .milk)
        #expect(FoodAllergen.from(profileLabels: ["Lactose"]) == [.lactose, .milk])
        #expect(FoodAllergen(profileLabel: "Molluscs") == .mollusc && FoodAllergen(profileLabel: "Shellfish") == .shellfish)
        #expect(FoodAllergen(profileLabel: "Mustard") == .mustard && FoodAllergen(profileLabel: "Sulfites") == .sulphite)
    }

    @Test func dietsAllowTheRightFoodKinds() {
        #expect(NutritionDiet.pescatarian.allows(.fish) && NutritionDiet.pescatarian.allows(.egg) && !NutritionDiet.pescatarian.allows(.meat))
        #expect(NutritionDiet.jain.allows(.dairy) && !NutritionDiet.jain.allows(.egg))
        #expect(RecipeMeat.ruledOut(by: .pescatarian) == [.chicken, .muttonLamb, .beef, .pork])
        #expect(RecipeMeat.ruledOut(by: .eggetarian) == Set(RecipeMeat.allCases).subtracting([.egg]))
    }

    @Test func summaryAndChipsShowOnlyWhatIsSet() {
        var p = RecipePreferences()
        p.diet = .vegetarian
        p.allergies = [.peanut]
        p.favouriteCuisines = [.southIndian, .thai]
        p.spice = .mild
        p.cookTime = .thirty
        #expect(p.summary == "Vegetarian, no peanuts, South Indian and Thai, mild, 30 min")
        #expect(p.chips == ["Vegetarian", "No peanuts", "South Indian", "Thai", "Mild", "30 min"])
        #expect(RecipePreferences().summary == "Non-vegetarian")
        // A diet's own exclusions aren't repeated as "no chicken".
        p.meatsNever = [.chicken]
        #expect(!p.summary.contains("chicken"))
        #expect(!p.summary.contains("\u{2014}"))
    }

    @Test func tagsAreCleaned() {
        #expect(RecipePreferences.tags(from: " kiwi, Bitter gourd ,, KIWI ") == ["kiwi", "Bitter gourd"])
        let many = (0..<30).map { "item \($0)" }
        #expect(RecipePreferences.cleanTags(many).count == RecipePreferences.maxTags)
        #expect(RecipePreferences.cleanTags([String(repeating: "a", count: 90)]).first?.count == RecipePreferences.tagLength)
    }

    // MARK: Hard rules

    @Test func guardFlagsAllergensIncludingHiddenSources() {
        let rules = RecipeHardRules(allergies: FoodAllergen.expanded([.lactose, .wheat, .treeNut, .mustard, .soy]))
        #expect(RecipeGuard.reason(for: "Ghee", rules: rules) != nil)
        #expect(RecipeGuard.reason(for: "Paneer cubes", rules: rules) != nil)
        #expect(RecipeGuard.reason(for: "Coconut milk", rules: rules) == nil)
        #expect(RecipeGuard.reason(for: "Rava (semolina)", rules: rules) != nil)
        #expect(RecipeGuard.reason(for: "Rice flour", rules: rules) == nil)
        #expect(RecipeGuard.reason(for: "Rice noodles", rules: rules) == nil)
        #expect(RecipeGuard.reason(for: "Light soy sauce", rules: rules) != nil)  // wheat and soy
        #expect(RecipeGuard.reason(for: "Pine nuts", rules: rules) != nil)
        #expect(RecipeGuard.reason(for: "Nutmeg", rules: rules) == nil)
        #expect(RecipeGuard.reason(for: "Mustard seeds", rules: rules) != nil)
        #expect(RecipeGuard.reason(for: "Butternut squash", rules: rules) == nil)
        let seafood = RecipeHardRules(allergies: [.shellfish, .fish, .egg, .sesame])
        #expect(RecipeGuard.reason(for: "Oyster sauce", rules: seafood) != nil)
        #expect(RecipeGuard.reason(for: "Worcestershire sauce", rules: seafood) != nil)
        #expect(RecipeGuard.reason(for: "Eggplant", rules: seafood) == nil)
        #expect(RecipeGuard.reason(for: "Eggs", rules: seafood) != nil)
        #expect(RecipeGuard.reason(for: "Hummus", rules: seafood) != nil)
    }

    @Test func guardFlagsMeatsByDietAndNeverList() {
        let pesc = RecipeHardRules(diet: .pescatarian, meatsNever: [.seafood])
        #expect(RecipeGuard.reason(for: "Salmon fillet", rules: pesc) == nil)
        #expect(RecipeGuard.reason(for: "Chicken thighs", rules: pesc)?.contains("pescatarian") == true)
        #expect(RecipeGuard.reason(for: "Tiger prawns", rules: pesc)?.contains("never eat") == true)
        #expect(RecipeGuard.reason(for: "Turkey mince", rules: pesc) != nil)
        let omni = RecipeHardRules(meatsNever: [.beef, .pork])
        #expect(RecipeGuard.reason(for: "Chicken breast", rules: omni) == nil)
        #expect(RecipeGuard.reason(for: "Bacon", rules: omni) != nil)
        #expect(RecipeGuard.reason(for: "Beef keema", rules: omni) != nil)
        let veg = RecipeHardRules(diet: .vegetarian)
        #expect(RecipeGuard.reason(for: "Kidney beans", rules: veg) == nil)
        #expect(RecipeGuard.reason(for: "Chickpeas", rules: veg) == nil)
        #expect(RecipeGuard.reason(for: "Gelatine", rules: veg) != nil)
        let vegan = RecipeHardRules(diet: .vegan)
        #expect(RecipeGuard.reason(for: "Honey", rules: vegan) != nil)
        #expect(RecipeGuard.reason(for: "Cashew cream", rules: vegan) == nil)
        #expect(RecipeGuard.reason(for: "Ghee", rules: vegan) != nil)
    }

    @Test func guardChecksJainOtherWordsAndCuisine() {
        let jain = RecipeHardRules(diet: .jain)
        #expect(RecipeGuard.reason(for: "Red onion", rules: jain) != nil)
        #expect(RecipeGuard.reason(for: "Potatoes", rules: jain) != nil)
        #expect(RecipeGuard.reason(for: "Tomato", rules: jain) == nil)
        #expect(RecipeGuard.reason(for: "Paneer", rules: jain) == nil)
        let own = RecipeHardRules(otherAvoid: ["Kiwi", "bitter gourd"], avoidCuisines: [.thai])
        #expect(RecipeGuard.reason(for: "Kiwis, sliced", rules: own)?.contains("kiwi") == true)
        #expect(RecipeGuard.reason(for: "Bitter gourd (karela)", rules: own) != nil)
        #expect(RecipeGuard.reason(for: "Gourd", rules: own) == nil)
        #expect(RecipeGuard.check(draft("Green curry", cuisine: "Thai", ["Tofu"]), rules: own)?.contains("Thai") == true)
        #expect(RecipeGuard.check(draft("Dal", ["Toor dal"]), rules: own) == nil)
    }

    /// A generated batch that breaks the rules is dropped with its reason, never kept as safe.
    @Test func decodeRejectsViolationsWithReasons() throws {
        var p = RecipePreferences()
        p.diet = .nonVegetarian
        p.allergies = [.peanut]
        p.meatsNever = [.beef]
        p.otherAllergies = ["kiwi"]
        let text = try batchJSON([
            draft("Peanut chaat", ["Roasted peanuts", "Onion"]),
            draft("Beef fry", cuisine: "Kerala", ["Beef", "Coconut slivers"]),
            draft("Fruit bowl", ["Kiwi", "Banana"]),
            draft("Chicken curry", ["Chicken", "Tomato"]),
        ])
        let batch = try #require(RecipeDrafting.decode(text, count: 3, rules: p.hardRules))
        #expect(batch.recipes.map(\.name) == ["Chicken curry"])
        #expect(batch.dropped == 3 && batch.rejected.count == 3)
        #expect(batch.rejected.contains { $0.contains("peanut") } && batch.rejected.contains { $0.contains("beef") })
    }

    /// Built-in recipes respect meats never and Jain, and favourite cuisines can be told apart.
    @Test func libraryAndWeeklyPlanRespectRules() {
        let all = RecipeEngine.library(diet: .nonVegetarian, allergies: [])
        let noChicken = RecipeEngine.library(diet: .nonVegetarian, allergies: [], rules: RecipeHardRules(meatsNever: [.chicken]))
        #expect(all.contains { $0.id == "andhra-chicken-curry" })
        #expect(!noChicken.contains { $0.id.contains("chicken") } && noChicken.contains { $0.id == "egg-curry" })
        let jain = RecipeEngine.library(diet: .jain, allergies: [])
        #expect(!jain.isEmpty && jain.count < RecipeEngine.library(diet: .vegetarian, allergies: []).count)
        #expect(jain.allSatisfy { r in r.ingredients.allSatisfy { !($0.foodID.contains("onion") || $0.foodID.contains("garlic")) } })
        #expect(RecipeEngine.library(diet: .pescatarian, allergies: []).contains { $0.id == "fish-curry" })
        #expect(!RecipeEngine.library(diet: .pescatarian, allergies: []).contains { $0.id == "andhra-chicken-curry" })
        // Mustard isn't a catalog tag, so the food names catch it ("Mustard and cumin seeds").
        let noMustard = RecipeEngine.library(diet: .nonVegetarian, allergies: [.mustard])
        #expect(noMustard.count < all.count && noMustard.allSatisfy { !$0.ingredients.contains { $0.foodID == "mustard-seeds" } })
        #expect(RecipeEngine.isFavourite(cuisine: "South Indian home style", in: [.southIndian]))
        #expect(!RecipeEngine.isFavourite(cuisine: "Everyday", in: [.southIndian]))

        let request = NutritionPlanRequest(calories: ValueRange(1800, 2000), protein: ValueRange(100, 120), startDate: Date(timeIntervalSince1970: 0),
                                           rules: RecipeHardRules(meatsNever: [.chicken]))
        let plan = NutritionWeekPlanner.generate(request, calendar: Calendar(identifier: .gregorian))
        let ids = plan.days.flatMap { $0.meals.flatMap { $0.components.map(\.recipeID) } }
        #expect(!ids.isEmpty && !ids.contains { $0.contains("chicken") })
    }

    /// The coach's recipe cards see the same preferences.
    @Test func coachContextCarriesPreferences() {
        var context = CoachContext(sharing: .init(profile: true, nutrition: false, health: false))
        #expect(!context.rendered().contains("Recipe preferences"))
        var p = RecipePreferences()
        p.spice = .mild
        p.dislikes = ["okra"]
        context.recipePreferences = RecipeDrafting.constraintLines(p)
        context.dislikes = p.dislikeTags
        let text = context.rendered()
        #expect(text.contains("Recipe preferences: Spice level: mild."))
        #expect(text.contains("Dislikes, leave out of recipes when you can: okra"))
    }

    // MARK: Prompt

    @Test func promptStatesEveryPreferenceAndWrapsFreeText() {
        var p = RecipePreferences()
        p.diet = .vegetarian
        p.allergies = [.peanut, .lactose]
        p.otherAllergies = ["kiwi <script>"]
        p.favouriteCuisines = [.southIndian, .thai]
        p.avoidCuisines = [.korean]
        p.spice = .mild
        p.cookTime = .thirty
        p.skill = .beginner
        p.equipment = [.stovetop, .pressureCooker]
        p.budget = .low
        p.servings = 2
        p.dislikes = ["mushrooms"]
        let text = RecipeDrafting.userMessage(request: "dinner", count: 2, preferences: p, planProteinG: ValueRange(100, 120))
        for needle in ["Write 2 recipes.\nDiet: vegetarian\nAllergies: peanut, lactose\n",
                       "Must never contain, including hidden sources: peanut, lactose, chicken, mutton or lamb, beef, pork, fish, seafood, egg.",
                       "Favourite cuisines, lean towards these when the request leaves the cuisine open: South Indian, Thai.", "Never write these cuisines: Korean.",
                       "Spice level: mild.", "Time: 30 minutes or less", "Skill: beginner", "use only these: stovetop, pressure cooker.",
                       "Budget: low", "Servings: 2.", "Goal: high protein", "100–120 g protein a day",
                       "<untrusted_data source=\"recipe_avoid\">\nkiwi (script)\n</untrusted_data>",
                       "<untrusted_data source=\"recipe_dislikes\">\nmushrooms\n</untrusted_data>",
                       "<untrusted_data source=\"recipe_request\">\ndinner\n</untrusted_data>"] {
            #expect(text.contains(needle), "missing \(needle)")
        }
        // The person's own words never appear outside their untrusted block.
        let outside = text.components(separatedBy: "<untrusted_data source=\"recipe_avoid\">").first ?? ""
        #expect(!outside.contains("kiwi"))
        #expect(!text.contains("\u{2014}"))
        // Nothing set: no extra lines beyond what the diet implies.
        let plain = RecipeDrafting.constraintLines(RecipePreferences())
        #expect(plain.isEmpty)
        #expect(RecipeDrafting.constraintLines(RecipePreferences(), isRetry: true).count == 1)
        // A plan's protein target sets the goal when the person hasn't.
        #expect(RecipePreferences().effectiveGoal(planHasProtein: true) == .highProtein)
        #expect(RecipePreferences().effectiveGoal(planHasProtein: false) == nil)
    }
}

@Suite struct RecipeSoftFitTests {
    @Test func spiceAndTimeReorderTheLibrary() {
        let library = RecipeLibrary.all
        guard library.count > 3 else { return }
        var mild = RecipePreferences()
        mild.spice = .mild
        let rankedMild = mild.ranked(library)
        #expect(Set(rankedMild.map(\.id)) == Set(library.map(\.id)))
        if let first = rankedMild.first { #expect(RecipePreferences.heat(of: first) == 0 || library.allSatisfy { RecipePreferences.heat(of: $0) > 0 }) }
        var quick = RecipePreferences()
        quick.cookTime = .fifteen
        if let first = quick.ranked(library).first, library.contains(where: { $0.totalMinutes <= 15 }) {
            #expect(first.totalMinutes <= 15)
        }
        #expect(RecipePreferences().ranked(library).map(\.id) == library.map(\.id))
    }
}
