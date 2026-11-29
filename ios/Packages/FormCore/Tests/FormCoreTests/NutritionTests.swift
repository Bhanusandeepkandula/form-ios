import Foundation
import Testing
@testable import FormCore

private let fixtureStart = Calendar.gregorianUTC.date(from: DateComponents(year: 2026, month: 11, day: 30))!
private let fixtureCalories = ValueRange(2200, 2400)
private let fixtureProtein = ValueRange(120, 140)

private func fixturePlan(diet: NutritionDiet = .nonVegetarian, allergies: Set<FoodAllergen> = []) -> NutritionWeekPlan {
    NutritionWeekPlanner.generate(NutritionPlanRequest(calories: fixtureCalories, protein: fixtureProtein, diet: diet,
                                                       allergies: allergies, startDate: fixtureStart))
}

private struct MissingRecipe: Error { let id: String }

private func recipe(_ id: String) throws -> Recipe {
    guard let r = RecipeLibrary.recipe(id) else { throw MissingRecipe(id: id) }
    return r
}

private func nutrition(_ id: String) throws -> RecipeNutrition {
    guard let n = RecipeEngine.nutrition(try recipe(id)) else { throw MissingRecipe(id: id) }
    return n
}

/// Staples most Andhra kitchens already have.
private let stockedPantry = PantryStock([
    "salt": 700, "spice-powders": 300, "mustard-seeds": 150, "black-pepper": 80, "tamarind": 300,
    "peanut-oil": 1000, "ghee": 300, "rice-sona-masoori": 1500, "rice-basmati": 600, "atta": 1500,
    "moong-dal": 600, "toor-dal": 500, "urad-dal": 500, "chana-dal": 400, "oats": 800, "semolina": 500,
])

@Suite("Food catalog")
struct FoodCatalogTests {
    let catalog = FoodCatalog.standard

    @Test func hasStaplesWithUniqueIDs() {
        #expect(catalog.foods.count >= 45)
        #expect(catalog.duplicateIDs.isEmpty)
        for id in ["chicken-breast", "chicken-thigh", "egg", "fish-tilapia", "rice-basmati", "rice-sona-masoori", "atta", "oats",
                   "moong-dal", "toor-dal", "masoor-dal", "chana-dal", "roasted-chana", "curd", "milk", "paneer", "cabbage",
                   "carrot", "green-beans", "spinach", "onion", "tomato", "potato", "banana", "guava", "peanut-oil", "ghee",
                   "coconut", "peanuts", "rice-idli", "urad-dal", "frozen-mixed-veg", "spice-powders", "salt"] {
            #expect(catalog.food(id) != nil, "\(id) missing")
        }
    }

    @Test func valuesAreUnverifiedAndSourced() {
        for food in catalog.foods {
            #expect(food.verified == false, "\(food.id) must stay unverified until fdc_sync runs")
            #expect(!food.source.isEmpty)
            let n = food.per100g
            #expect(n.kcal >= 0 && n.proteinG >= 0 && n.carbsG >= 0 && n.fatG >= 0, "\(food.id)")
            #expect(n.sugarsG <= n.carbsG + 0.01, "\(food.id) sugars")
            #expect(n.fiberG <= n.carbsG + 0.01, "\(food.id) fibre")
            #expect(n.saturatedFatG <= n.fatG + 0.01, "\(food.id) saturated fat")
        }
    }

    @Test func energyDenseFoodsAgreeWith449() {
        for food in catalog.foods where !food.isSeasoning && food.per100g.kcal >= 100 {
            #expect(food.per100g.isEnergyConsistent(), "\(food.id) deviates \(food.per100g.energyDeviation ?? 0)")
        }
    }

    @Test func knownFdcRecords() {
        #expect(catalog.food("chicken-breast")?.fdcId == 171077)
        #expect(catalog.food("egg")?.fdcId == 171287)
        #expect(catalog.food("oats")?.fdcId == 173904)
        #expect(catalog.food("banana")?.fdcId == 173944)
        #expect(catalog.food("chicken-thigh")?.fdcId == nil, "unconfirmed records stay blank")
        #expect(catalog.food("egg")?.fdcURL?.absoluteString.contains("171287") == true)
    }

    @Test func allergensAreMarked() {
        #expect(catalog.food("curd")?.allergens == [.milk])
        #expect(catalog.food("ghee")?.allergens == [.milk])
        #expect(catalog.food("paneer")?.allergens == [.milk])
        #expect(catalog.food("egg")?.allergens == [.egg])
        #expect(catalog.food("fish-tilapia")?.allergens == [.fish])
        #expect(catalog.food("atta")?.allergens == [.wheat])
        #expect(catalog.food("semolina")?.allergens == [.wheat])
        #expect(catalog.food("peanuts")?.allergens == [.peanut])
        #expect(catalog.food("peanut-oil")?.allergens == [.peanut])
        #expect(catalog.food("moong-dal")?.allergens.isEmpty == true)
    }

    @Test func rawToCookedYields() throws {
        let rice = try #require(catalog.food("rice-basmati"))
        let yield = try #require(rice.cookedYield)
        #expect(yield.cookedGrams(fromRaw: 75) == 210)
        // 210 g cooked rice is 75 g raw.
        let cooked = try #require(rice.nutrients(grams: 210, weighed: .cooked))
        #expect(abs(cooked.kcal - rice.nutrients(grams: 75).kcal) < 0.001)

        // 100 g cooked breast ≈ 137 g raw ≈ 164 kcal, close to the FDC roasted record (165 kcal).
        let breast = try #require(catalog.food("chicken-breast"))
        let cookedBreast = try #require(breast.nutrients(grams: 100, weighed: .cooked))
        #expect(abs(cookedBreast.kcal - 165) < 3)
        #expect(abs(cookedBreast.proteinG - 30.8) < 0.5)

        for id in ["rice-sona-masoori", "moong-dal", "toor-dal", "masoor-dal", "chana-dal", "chicken-thigh", "fish-tilapia"] {
            let y = try #require(catalog.food(id)?.cookedYield, "\(id) needs a yield")
            #expect(!y.source.isEmpty)
        }
        // No yield means no guessing.
        #expect(catalog.food("cabbage")?.nutrients(grams: 100, weighed: .cooked) == nil)
    }

    @Test func searchFindsTeluguNamesAndRespectsFilters() {
        #expect(catalog.search("pesara").first?.id == "moong-dal")
        #expect(catalog.search("perugu").first?.id == "curd")
        #expect(catalog.search("Chicken").first?.name.hasPrefix("Chicken") == true)
        let veg = catalog.search("chicken", diet: .vegetarian)
        #expect(veg.isEmpty)
        let noPeanut = catalog.search("", allergies: [.peanut]).map(\.id)
        #expect(!noPeanut.contains("peanuts") && !noPeanut.contains("peanut-oil"))
    }

    @Test(arguments: [("Peanut", FoodAllergen.peanut), ("Tree nuts", .treeNut), ("Milk", .milk), ("Egg", .egg),
                      ("Wheat / gluten", .wheat), ("Soy", .soy), ("Fish", .fish), ("Shellfish", .shellfish), ("Sesame", .sesame)])
    func onboardingAllergyLabels(label: String, allergen: FoodAllergen) {
        #expect(FoodAllergen(profileLabel: label) == allergen)
    }

    @Test func dietMatchesProfileRawValues() {
        #expect(NutritionDiet(rawValue: "nonVegetarian") == .nonVegetarian)
        #expect(NutritionDiet(rawValue: "eggetarian") == .eggetarian)
        #expect(NutritionDiet.vegetarian.allows(.dairy) && !NutritionDiet.vegetarian.allows(.egg))
        #expect(NutritionDiet.eggetarian.allows(.egg) && !NutritionDiet.eggetarian.allows(.fish))
        #expect(!NutritionDiet.vegan.allows(.dairy))
    }
}

@Suite("Recipes")
struct RecipeTests {
    @Test func libraryCoversTheBrief() {
        let ids = Set(RecipeLibrary.all.map(\.id))
        for id in ["andhra-chicken-curry", "pepper-chicken", "chicken-pulao", "chicken-biryani", "egg-curry", "egg-bhurji",
                   "pesarattu", "idli-sambar", "dosa", "upma", "moong-dal", "chana-masala", "palak-dal", "fish-curry", "roti",
                   "curd-rice", "cabbage-poriyal", "oats-milk-banana"] {
            #expect(ids.contains(id), "\(id) missing")
        }
        #expect(RecipeLibrary.all.count == ids.count, "duplicate recipe IDs")
    }

    @Test func everyRecipeIsValidAndComplete() {
        for recipe in RecipeLibrary.all {
            let evaluation = RecipeEngine.evaluate(recipe)
            #expect(evaluation.isValid, "\(recipe.id): \(evaluation.issues.map(\.message))")
            #expect(!recipe.steps.isEmpty, "\(recipe.id) steps")
            #expect(!recipe.storage.reheat.isEmpty)
            #expect(recipe.cookedYieldG > 0 && recipe.servings > 0)
            #expect(evaluation.nutrition?.provenance == .estimated)
            #expect(evaluation.nutrition?.isVerified == false)
        }
    }

    @Test func safeTemperaturesFollowFSIS() throws {
        for id in ["andhra-chicken-curry", "pepper-chicken", "chicken-pulao", "chicken-biryani"] {
            let r = try #require(RecipeLibrary.recipe(id))
            #expect(r.storage.cookToF == 165 && r.storage.cookToC == 74, "\(id)")
            #expect(r.steps.contains { $0.text.contains("165 °F") }, "\(id) step mentions the safe temperature")
        }
        let fish = try #require(RecipeLibrary.recipe("fish-curry"))
        #expect(fish.storage.cookToF == 145)
        #expect(NutritionRules.leftoverFridgeDays == 3...4 && NutritionRules.reheatF == 165 && NutritionRules.refrigerateWithinHours == 2)
    }

    @Test func perServingNutritionComesFromTheCatalog() throws {
        let pepper = try nutrition("pepper-chicken")
        // 150 g raw breast (180 kcal, 33.8 g protein) + 6 g oil (53 kcal) + onion and spices.
        #expect(abs(pepper.perServing.kcal - 263) < 5)
        #expect(abs(pepper.perServing.proteinG - 34.7) < 0.5)
        #expect(pepper.perServing.sodiumMg > 500, "salt is counted")
        #expect(pepper.fdcIds.contains(171077))

        let oats = try nutrition("oats-milk-banana")
        #expect(abs(oats.perServing.kcal - 515) < 5)
        #expect(oats.diet == .vegetarian)
    }

    @Test func oilIsIncluded() throws {
        let curry = try #require(RecipeLibrary.recipe("andhra-chicken-curry"))
        let withOil = try #require(RecipeEngine.nutrition(curry)).perServing.kcal
        var noOil = curry
        noOil.ingredients.removeAll { $0.foodID == "peanut-oil" }
        let without = try #require(RecipeEngine.nutrition(noOil)).perServing.kcal
        #expect(abs((withOil - without) - 30 * 8.84 / 5) < 0.01)
    }

    @Test func rejectsInvalidRecipes() throws {
        var bad = try #require(RecipeLibrary.recipe("egg-curry"))
        bad.statedPerServing = Nutrients(kcal: 150, proteinG: 30, carbsG: 30, fatG: 20) // macros say 420 kcal
        let issues = RecipeEngine.evaluate(bad).issues
        #expect(issues.contains { if case .statedEnergyInconsistent = $0 { true } else { false } })
        #expect(RecipeEngine.evaluate(bad).nutrition == nil)

        var mismatch = try #require(RecipeLibrary.recipe("egg-curry"))
        mismatch.statedPerServing = Nutrients(kcal: 500, proteinG: 25, carbsG: 50, fatG: 22) // consistent but double the pot
        #expect(RecipeEngine.evaluate(mismatch).issues.contains { if case .statedDiffersFromCatalog = $0 { true } else { false } })

        var unknown = try #require(RecipeLibrary.recipe("roti"))
        unknown.ingredients.append(RecipeIngredient("unicorn-flour", 10))
        #expect(RecipeEngine.evaluate(unknown).issues.contains(.unknownFood(foodID: "unicorn-flour")))

        var zero = try #require(RecipeLibrary.recipe("roti"))
        zero.servings = 0
        #expect(RecipeEngine.evaluate(zero).issues.contains(.invalidServings))

        // A catalog record whose energy disagrees with its macros poisons every recipe using it.
        var foods = FoodCatalog.standard.foods
        let i = try #require(foods.firstIndex { $0.id == "atta" })
        foods[i].per100g.kcal = 200
        let broken = FoodCatalog(foods: foods)
        let roti = try #require(RecipeLibrary.recipe("roti"))
        #expect(RecipeEngine.evaluate(roti, catalog: broken).issues.contains { if case .energyInconsistent = $0 { true } else { false } })
        #expect(RecipeEngine.library([roti], diet: .vegetarian, allergies: [], catalog: broken).isEmpty)
    }

    @Test func allergensAndDiet() throws {
        let dosa = try nutrition("dosa")
        #expect(!dosa.allergens.contains(.milk))
        #expect(dosa.allergens.contains(.peanut), "peanut oil")
        let curdRice = try nutrition("curd-rice")
        #expect(curdRice.allergens.contains(.milk))
        #expect(curdRice.diet == .vegetarian)
        #expect(try nutrition("egg-curry").diet == .eggetarian)
        #expect(try nutrition("pepper-chicken").diet == .nonVegetarian)
        #expect(try nutrition("pesarattu").diet == .vegan)

        let upma = try #require(RecipeLibrary.recipe("upma"))
        #expect(RecipeEngine.blockReason(upma, diet: .vegetarian, allergies: [.wheat]) != nil)
    }

    @Test func peanutAllergyAdaptsByStandardSwaps() throws {
        let upma = try #require(RecipeLibrary.recipe("upma"))
        let adapted = try #require(RecipeEngine.adapted(upma, diet: .vegetarian, allergies: [.peanut]))
        let ids = adapted.ingredients.map(\.foodID)
        #expect(!ids.contains("peanuts") && !ids.contains("peanut-oil"))
        #expect(ids.contains("sunflower-oil") && ids.contains("roasted-chana"))
        #expect(adapted.substitutions.first?.contains("swapped") == true)
        #expect(RecipeEngine.isAllowed(adapted, diet: .vegetarian, allergies: [.peanut]))
    }

    @Test func dietFilteringOfTheLibrary() {
        let catalog = FoodCatalog.standard
        func kinds(_ recipes: [Recipe]) -> Set<FoodKind> {
            Set(recipes.flatMap { $0.ingredients.compactMap { catalog.food($0.foodID)?.kind } })
        }
        let veg = RecipeEngine.library(diet: .vegetarian, allergies: [])
        #expect(kinds(veg).isSubset(of: [.dairy, .plant]))
        #expect(veg.contains { $0.id == "curd-rice" })
        let vegan = RecipeEngine.library(diet: .vegan, allergies: [])
        #expect(kinds(vegan) == [.plant])
        #expect(vegan.contains { $0.id == "upma" }, "ghee swapped for oil")
        let egg = RecipeEngine.library(diet: .eggetarian, allergies: [])
        #expect(egg.contains { $0.id == "egg-curry" } && !egg.contains { $0.id == "fish-curry" })
        let noEgg = RecipeEngine.library(diet: .nonVegetarian, allergies: [.egg])
        #expect(!noEgg.contains { $0.id == "egg-bhurji" || $0.id == "boiled-eggs" })
    }

    @Test func costPerServingIsAnEstimate() throws {
        for recipe in RecipeLibrary.all {
            let cost = try #require(RecipeEngine.costPerServing(recipe), "\(recipe.id) has an unpriced ingredient")
            #expect(cost > 0 && cost < 3, "\(recipe.id) \(cost)")
        }
        var prices = GroceryPriceTable.standard
        let before = try #require(RecipeEngine.costPerServing(try recipe("pepper-chicken"), prices: prices))
        prices.set("chicken-breast", priceUSD: 17.94)
        let after = try #require(RecipeEngine.costPerServing(try recipe("pepper-chicken"), prices: prices))
        #expect(after > before)
    }

    @Test func scalingKeepsPerServingNutrition() throws {
        let curry = try #require(RecipeLibrary.recipe("andhra-chicken-curry"))
        let double = curry.scaled(toServings: 10)
        #expect(double.ingredients.first?.rawGrams == 1500)
        #expect(double.cookedYieldG == 2000)
        let a = try #require(RecipeEngine.nutrition(curry)).perServing
        let b = try #require(RecipeEngine.nutrition(double)).perServing
        #expect(abs(a.kcal - b.kcal) < 0.001)
        let n = try #require(RecipeEngine.nutrition(curry))
        #expect(abs(n.nutrients(cookedGrams: curry.cookedGramsPerServing).kcal - n.perServing.kcal) < 0.001)
    }
}

@Suite("Weekly plan")
struct WeeklyPlanTests {
    @Test func fixtureFitsEnergyAndProtein() {
        let plan = fixturePlan()
        #expect(plan.days.count == 7)
        for day in plan.days {
            #expect(fixtureCalories.contains(day.totals.kcal), "day \(day.index) \(day.totals.kcal) kcal")
            #expect(fixtureProtein.contains(day.totals.proteinG), "day \(day.index) \(day.totals.proteinG) g")
            #expect(day.meals.count == 4)
        }
        #expect(plan.feasibility.isFeasible)
        #expect(plan.feasibility.messages.first == "All 7 days fit 2,200–2,400 kcal and 120–140 g protein.")
        #expect(plan.provenance == .planned)
    }

    @Test func isDeterministic() {
        #expect(fixturePlan() == fixturePlan())
    }

    @Test func rotatesFamiliarPlatesAndReusesIngredients() {
        let plan = fixturePlan()
        for slot in MealSlot.allCases {
            let ids = plan.days.compactMap { $0.meal(slot)?.plateID }
            for i in 1..<ids.count { #expect(ids[i] != ids[i - 1], "\(slot) repeats on consecutive days") }
            let everyday = Set(ids.filter { !$0.contains("biryani") })
            #expect(everyday.count <= NutritionWeekPlanner.maxDistinctPlates(slot))
        }
        let needs = GroceryEngine.needs(for: plan)
        #expect(needs.count <= 42, "a week should reuse staples, got \(needs.count) foods")
    }

    @Test func biryaniOnlyAtTheWeekend() {
        let plan = fixturePlan()
        for day in plan.days {
            let weekday = Calendar.gregorianUTC.component(.weekday, from: day.date)
            if day.meals.contains(where: { $0.plateID.contains("biryani") }) {
                #expect(weekday == 1 || weekday == 7)
            }
        }
    }

    @Test func respectsAllergiesAndDiet() {
        let catalog = FoodCatalog.standard
        for (diet, allergies) in [(NutritionDiet.nonVegetarian, Set<FoodAllergen>([.egg, .peanut])),
                                  (.vegetarian, [.wheat]), (.eggetarian, [.milk])] {
            let plan = fixturePlan(diet: diet, allergies: allergies)
            for food in GroceryEngine.needs(for: plan).keys {
                let f = catalog.food(food)
                #expect(f?.allows(diet: diet, allergies: allergies) == true, "\(food) in a \(diet) plan avoiding \(allergies)")
            }
        }
    }

    @Test func reportsInfeasibleProteinWithoutCuttingEnergy() {
        let plan = fixturePlan(diet: .vegan)
        #expect(!plan.feasibility.isFeasible)
        #expect(plan.feasibility.messages.contains { $0.contains("Protein stays under 120 g") })
        for day in plan.days {
            #expect(day.totals.kcal >= fixtureCalories.lower, "energy is never dropped to chase a target")
            if day.proteinStatus == .below { #expect(day.notes.contains { $0.contains("g protein of 120–140 g") }) }
        }
    }

    @Test func saysWhenEnergyCannotFit() {
        let plan = NutritionWeekPlanner.generate(NutritionPlanRequest(calories: ValueRange(4200, 4400), protein: fixtureProtein,
                                                                      startDate: fixtureStart, days: 2))
        #expect(!plan.feasibility.isFeasible)
        #expect(plan.days.allSatisfy { $0.kcalStatus == .below })
        #expect(plan.days[0].notes.contains { $0.contains("under your 4,200–4,400 kcal range") })
    }

    @Test func withheldProteinPlansEnergyOnly() {
        let plan = NutritionWeekPlanner.generate(NutritionPlanRequest(calories: fixtureCalories, protein: nil,
                                                                      startDate: fixtureStart, days: 3))
        #expect(plan.feasibility.messages.first == "All 3 days fit 2,200–2,400 kcal.")
        #expect(plan.days.allSatisfy { $0.proteinStatus == .within && fixtureCalories.contains($0.totals.kcal) })
    }

    @Test func missingSlotsAreReported() {
        // Vegan with a wheat and peanut allergy and no rice dishes left for some slots.
        let plan = NutritionWeekPlanner.generate(NutritionPlanRequest(
            calories: fixtureCalories, protein: fixtureProtein, diet: .vegan, allergies: [.wheat],
            startDate: fixtureStart, excludedRecipeIDs: ["roasted-chana-guava", "roasted-chana-banana", "boiled-eggs", "curd-bowl"]))
        #expect(plan.days.allSatisfy { $0.meal(.snack) == nil })
        #expect(!plan.feasibility.isFeasible)
        #expect(plan.days[0].notes.contains("No snack fits your diet and allergies."))
    }

    @Test func swapChangesOnlyThatDay() throws {
        let plan = fixturePlan()
        let current = try #require(plan.meal(day: 2, slot: .lunch))
        let options = NutritionWeekPlanner.alternatives(in: plan, day: 2, slot: .lunch)
        let choice = try #require(options.first)
        #expect(choice.id != current.plateID)
        let swapped = NutritionWeekPlanner.swap(plan, day: 2, slot: .lunch, to: choice.id)
        #expect(swapped.meal(day: 2, slot: .lunch)?.plateID == choice.id)
        for i in [0, 1, 3, 4, 5, 6] { #expect(swapped.days[i] == plan.days[i]) }
        let unknown = NutritionWeekPlanner.swap(plan, day: 2, slot: .lunch, to: "does-not-exist")
        #expect(unknown == plan)
    }
}

@Suite("Groceries")
struct GroceryTests {
    @Test func aggregatesRawGramsFromServings() throws {
        let plan = fixturePlan()
        let needs = GroceryEngine.needs(for: plan)
        var expected = 0.0
        for (_, c) in plan.components {
            let r = try #require(RecipeLibrary.recipe(c.recipeID))
            expected += r.ingredients(forServings: c.servings).filter { $0.foodID == "onion" }.map(\.rawGrams).reduce(0, +)
        }
        #expect(abs((needs["onion"] ?? 0) - expected) < 0.001)
    }

    @Test func roundsUpToPackagesAndSubtractsPantry() throws {
        let r1 = GroceryEngine.build(needs: ["chicken-thigh": 1400], budgetUSD: nil)
        #expect(r1.lines.first?.packages == 2)
        let r2 = GroceryEngine.build(needs: ["chicken-thigh": 1380], budgetUSD: nil)
        #expect(r2.lines.first?.packages == 1, "within 2 % of a pack")
        let r3 = GroceryEngine.build(needs: ["chicken-thigh": 1400], pantry: PantryStock(["chicken-thigh": 500]), budgetUSD: nil)
        let line = try #require(r3.lines.first)
        #expect(line.fromPantryG == 500 && line.toBuyG == 900 && line.packages == 1)
        #expect(abs(line.leftoverG - (500 + 1361 - 1400)) < 0.001)
        let r4 = GroceryEngine.build(needs: ["salt": 10], pantry: PantryStock(["salt": 700]), budgetUSD: nil)
        #expect(r4.lines.first?.packages == 0 && r4.checkoutUSD == 0)
    }

    @Test func separatesConsumedCheckoutAndStock() throws {
        let r = GroceryEngine.build(needs: ["rice-sona-masoori": 600], budgetUSD: 50)
        let price = try #require(GroceryPriceTable.standard.price("rice-sona-masoori"))
        #expect(abs(r.checkoutUSD - price.priceUSD) < 0.001)
        #expect(abs(r.consumedUSD - 600 * price.costPerGram) < 0.001)
        #expect(abs(r.pantryStockUSD - (price.packageGrams - 600) * price.costPerGram) < 0.001)
        #expect(r.provenance == .estimated)
        #expect(r.messages.contains(GroceryPriceTable.note))
    }

    @Test func fixtureWeekFitsTheBudget() {
        let plan = fixturePlan()
        let empty = GroceryEngine.report(for: plan, budgetUSD: 50)
        #expect(empty.consumedUSD <= 50, "food eaten costs \(empty.consumedUSD)")
        #expect(empty.checkoutUSD > empty.consumedUSD, "a first shop buys whole packages")
        #expect(empty.isOverBudget && empty.consumedOverBy == 0)
        #expect(empty.messages.contains { $0.contains("because of package sizes") })
        #expect(empty.pantryStockUSD > 0, "what is left over is pantry stock, not spent food")

        let stocked = GroceryEngine.report(for: plan, pantry: stockedPantry, budgetUSD: 50)
        #expect(stocked.checkoutUSD < empty.checkoutUSD)
        #expect(stocked.consumedUSD == empty.consumedUSD, "eaten cost doesn't depend on the pantry")
    }

    @Test func acceptingSwapsLowersCheckoutAndKeepsProtein() throws {
        var request = NutritionPlanRequest(calories: fixtureCalories, protein: fixtureProtein, startDate: fixtureStart)
        var checkouts: [Double] = []
        for _ in 0..<3 {
            let plan = NutritionWeekPlanner.generate(request)
            for day in plan.days { #expect(day.totals.proteinG >= fixtureProtein.lower, "swaps must keep protein") }
            let report = GroceryEngine.report(for: plan, pantry: stockedPantry, budgetUSD: 50)
            #expect(report.consumedUSD <= 50)
            checkouts.append(report.checkoutUSD)
            guard report.isOverBudget, let top = report.swaps.first else { break }
            #expect(needsAfter(top, plan: plan)["egg"] ?? 0 <= 1500, "no swap piles on eggs")
            #expect(top.checkoutSavingsUSD > -0.005)
            request.foodSwaps.append(top.substitution)
        }
        let plan = NutritionWeekPlanner.generate(request)
        let needs = GroceryEngine.needs(for: plan)
        for swap in request.foodSwaps { #expect(needs[swap.fromFoodID] == nil, "\(swap.fromFoodID) was swapped out") }
        let first = try #require(checkouts.first), last = try #require(checkouts.last)
        #expect(last < first, "accepted swaps lower the checkout, \(checkouts)")
    }

    private func needsAfter(_ swap: GrocerySwap, plan: NutritionWeekPlan) -> [String: Double] {
        var needs = GroceryEngine.needs(for: plan)
        needs[swap.fromFoodID] = nil
        needs[swap.toFoodID, default: 0] += swap.toG
        return needs
    }

    @Test func overBudgetSuggestsSwapsThatKeepProtein() throws {
        let plan = fixturePlan()
        let r = GroceryEngine.report(for: plan, pantry: stockedPantry, budgetUSD: 30)
        #expect(r.isOverBudget)
        #expect(!r.swaps.isEmpty)
        for swap in r.swaps { #expect(swap.proteinChangeG >= -0.5, "\(swap.id)") }
        let savings = r.swaps.map { max($0.checkoutSavingsUSD, $0.consumedSavingsUSD) }
        #expect(savings == savings.sorted(by: >))
        #expect(Set(r.swaps.map(\.fromFoodID)).count == r.swaps.count, "one suggestion per food")
        #expect(r.messages.contains { $0.contains("over your $30.00 budget") })

        let veg = GroceryEngine.swaps(needs: ["paneer": 400], diet: .vegetarian, allergies: [])
        #expect(!veg.contains { $0.toFoodID == "egg" })
        #expect(veg.first?.toFoodID == "chickpeas")
    }

    @Test func impossibleBudgetIsReportedNotHidden() {
        let r = GroceryEngine.report(for: fixturePlan(), pantry: stockedPantry, budgetUSD: 10)
        #expect(r.consumedOverBy > 0)
        #expect(r.messages.contains { $0.contains("FORM keeps your protein") })
    }

    @Test func editedPriceChangesTheTotal() {
        var prices = GroceryPriceTable.standard
        let before = GroceryEngine.build(needs: ["egg": 600], prices: prices, budgetUSD: nil)
        prices.set("egg", priceUSD: 6.49)
        let after = GroceryEngine.build(needs: ["egg": 600], prices: prices, budgetUSD: nil)
        #expect(abs(after.checkoutUSD - before.checkoutUSD - 2) < 0.001)
        #expect(after.lines.first?.isEstimate == false, "a typed price is not an estimate")
    }

    @Test func pantryUpdatesOnlyOnConfirmation() throws {
        let report = GroceryEngine.build(needs: ["egg": 600, "onion": 500], budgetUSD: nil)
        let stocked = GroceryEngine.pantry(PantryStock(), afterBuying: report.lines)
        #expect(stocked.grams("egg") == 900 && stocked.grams("onion") == 1361)
        let curry = try #require(RecipeLibrary.recipe("egg-curry"))
        let after = GroceryEngine.pantry(stocked, afterCooking: curry, servings: 4)
        #expect(after.grams("egg") == 500)
        #expect(after.grams("onion") == 1161)
        #expect(after.grams("tamarind") == 0, "never negative")
    }
}

@Suite("Meal prep")
struct MealPrepTests {
    @Test func sessionsFallOnSundayAndWednesday() {
        let sessions = MealPrepPlanner.sessions(for: fixturePlan())
        #expect(!sessions.isEmpty)
        for s in sessions {
            #expect(s.weekday == 1 || s.weekday == 4)
            #expect(s.title == (s.weekday == 1 ? "Sunday prep" : "Wednesday prep"))
        }
        #expect(MealPrepPlanner.sessionDate(for: fixtureStart) == Calendar.gregorianUTC.date(byAdding: .day, value: -1, to: fixtureStart))
    }

    @Test func containersAreLabelledAndSafe() throws {
        let cal = Calendar.gregorianUTC
        for s in MealPrepPlanner.sessions(for: fixturePlan()) {
            #expect(!s.containers.isEmpty)
            for c in s.containers {
                #expect(c.portionG > 0)
                #expect(c.label.contains(","))
                let recipe = try #require(RecipeLibrary.recipe(c.recipeID))
                if c.storage == .fridge {
                    let days = cal.dateComponents([.day], from: c.cookedOn, to: c.useBy).day ?? 99
                    #expect(days <= recipe.storage.fridgeDaysMin)
                    #expect(c.mealDate <= c.useBy, "\(c.label) eaten after its use-by date")
                } else {
                    #expect(c.instructions.hasPrefix("Freeze today"))
                }
            }
            #expect(s.notes.contains { $0.contains("within 2 hours") })
            let batchServings = s.batches.map(\.servings).reduce(0, +)
            let containerServings = s.containers.map(\.servings).reduce(0, +)
            #expect(abs(batchServings - containerServings) < 0.001)
        }
    }

    @Test func freezesWhatOutlastsTheFridge() throws {
        // A dish that keeps 1 day, cooked Wednesday for Saturday, goes in the freezer.
        var dal = try #require(RecipeLibrary.recipe("moong-dal"))
        dal.storage = RecipeStorage(fridgeDaysMin: 1, fridgeDaysMax: 2, freezerMonths: 2, reheat: "Reheat to 165 °F (74 °C).", note: "")
        let saturday = try #require(Calendar.gregorianUTC.date(byAdding: .day, value: 5, to: fixtureStart))
        let meal = NutritionPlannedMeal(dayIndex: 0, slot: .dinner, plateID: "x", title: "x",
                                        components: [PlannedComponent(dal.id)], nutrition: .zero)
        var plan = fixturePlan()
        plan.days = [NutritionPlannedDay(index: 0, date: saturday, meals: [meal], totals: .zero, kcalStatus: .within,
                                         proteinStatus: .within, notes: [])]
        let session = try #require(MealPrepPlanner.sessions(for: plan, recipes: [dal]).first)
        #expect(session.weekday == 4, "Saturday belongs to Wednesday prep")
        let container = try #require(session.containers.first)
        #expect(container.storage == .freezer)
        #expect(container.instructions.hasPrefix("Freeze today"))
        #expect(session.notes.contains("Containers past 3 days go in the freezer."))
        #expect(container.label == "Moong dal, Sat dinner")
    }

    @Test func timelineRunsInParallelWithoutConflicts() throws {
        let sessions = MealPrepPlanner.sessions(for: fixturePlan())
        let session = try #require(sessions.max { $0.steps.count < $1.steps.count })
        let steps = session.steps
        // Recipe order is kept.
        for recipeID in Set(steps.map(\.recipeID)) {
            let mine = steps.filter { $0.recipeID == recipeID }.sorted { $0.index < $1.index }
            for i in 1..<max(1, mine.count) { #expect(mine[i].startMinute >= mine[i - 1].endMinute) }
        }
        // One cook.
        let handsOn = steps.filter { $0.kind.needsCook }.sorted { $0.startMinute < $1.startMinute }
        for i in 1..<max(1, handsOn.count) { #expect(handsOn[i].startMinute >= handsOn[i - 1].endMinute) }
        // Three burners at most.
        for minute in 0..<session.totalMinutes {
            let busy = steps.filter { $0.burner != nil && $0.startMinute <= minute && minute < $0.endMinute }
            #expect(busy.count <= MealPrepPlanner.burners)
            #expect(Set(busy.compactMap(\.burner)).count == busy.count)
        }
        #expect(session.totalMinutes < steps.map(\.minutes).reduce(0, +), "parallel work saves time")
    }

    @Test func longSoaksMoveToTheNightBefore() throws {
        let chana = try #require(RecipeLibrary.recipe("chana-masala"))
        let (steps, before) = MealPrepPlanner.schedule([(chana, 2)])
        #expect(before == ["Chana masala: Soak the chickpeas 8 hours."])
        #expect(steps.count == chana.steps.count - 1)
        #expect(steps.first { $0.kind == .prep }.map { $0.minutes } == 11, "prep scales with batch size")
    }

    @Test func liveActivityState() throws {
        let session = try #require(MealPrepPlanner.sessions(for: fixturePlan()).first)
        let first = try #require(session.steps.first)
        let start = Date(timeIntervalSince1970: 1_000_000)
        let state = MealPrepPlanner.liveState(session, completed: [], activeStepID: first.id, activeStartedAt: start)
        #expect(state.stepText == first.text)
        #expect(state.stepEndsAt == start.addingTimeInterval(Double(first.minutes) * 60))
        #expect(state.totalSteps == session.steps.count && state.completedSteps == 0)
        let done = MealPrepPlanner.liveState(session, completed: Set(session.steps.map(\.id)), activeStepID: nil, activeStartedAt: nil)
        #expect(done.stepText == "All steps done" && done.completedSteps == session.steps.count && done.stepEndsAt == nil)
    }
}

@Suite("Restaurant estimate")
struct RestaurantTests {
    @Test func answersNarrowTheRange() throws {
        let biryani = try #require(FoodRestaurant.dish("chicken-biryani"))
        let unsure = FoodRestaurant.estimate(biryani)
        let portion = FoodRestaurant.estimate(biryani, portion: .regular)
        let both = FoodRestaurant.estimate(biryani, portion: .regular, oil: .typical)
        #expect(unsure.width > portion.width && portion.width > both.width)
        #expect(unsure.openQuestions.count == 2 && both.openQuestions.isEmpty)
        #expect(both.kcal.lower >= 700 && both.kcal.upper <= 1400, "\(both.kcal)")
        #expect(both.provenance == .estimated)
        #expect(both.kcal.contains(both.loggedKcal))
        #expect(FoodRestaurant.estimate(biryani, portion: .regular, oil: .heavy).kcal.upper > both.kcal.upper)
    }

    @Test func partEatenScalesDown() throws {
        let dosa = try #require(FoodRestaurant.dish("masala-dosa"))
        let full = FoodRestaurant.estimate(dosa, portion: .regular, oil: .typical)
        let half = FoodRestaurant.estimate(dosa, portion: .regular, oil: .typical, fractionEaten: 0.5)
        #expect(abs(half.kcal.midpoint - full.kcal.midpoint / 2) <= 10)
    }

    @Test func searchUsesAliases() {
        #expect(FoodRestaurant.search("biryani").map(\.id).contains("chicken-biryani"))
        #expect(FoodRestaurant.search("butter chicken").first?.id == "chicken-curry-rice")
        #expect(FoodRestaurant.search("").count == FoodRestaurant.dishes.count)
    }
}

@Suite("Logging rules")
struct NutritionLoggingTests {
    let day = fixtureStart

    private func plannedLunch() throws -> NutritionLogEntry {
        let meal = try #require(fixturePlan().meal(day: 0, slot: .lunch))
        return NutritionLogRules.planned(meal, day: day)
    }

    @Test func skipKeepsPlanAndTarget() throws {
        let lunch = try plannedLunch()
        let skipped = NutritionLogRules.skip(lunch)
        #expect(skipped.status == .skipped && skipped.actual == nil && skipped.planned == lunch.planned)
        let ledger = DayLedger(entries: [skipped.mealEntry])
        #expect(ledger.eatenKcal == 0 && ledger.plannedRemainingKcal == 0)
        let status = NutritionLogRules.status([skipped], calories: fixtureCalories, protein: fixtureProtein)
        #expect(status.calories == fixtureCalories, "target is never cut")
        #expect(status.remainingKcal == fixtureCalories)
        #expect(status.notes.first == "Skipped meals keep their plan. Your target stays the same.")
    }

    @Test func partialAndReplaceRecordActuals() throws {
        let lunch = try plannedLunch()
        let planned = try #require(lunch.planned)
        let half = NutritionLogRules.partial(lunch, fraction: 0.5)
        #expect(half.status == .partial)
        #expect(abs((half.actual?.kcal ?? 0) - planned.kcal / 2) < 0.001)
        #expect(half.planned == planned)
        #expect(NutritionLogRules.partial(lunch, fraction: 0).status == .skipped)

        let biryani = FoodRestaurant.estimate(try #require(FoodRestaurant.dish("chicken-biryani")), portion: .regular, oil: .typical)
        let replaced = NutritionLogRules.replace(lunch, name: biryani.name,
                                                 actual: Nutrients(kcal: biryani.loggedKcal, proteinG: biryani.loggedProteinG,
                                                                   carbsG: biryani.carbsG.midpoint, fatG: 30),
                                                 isEstimate: true, source: .restaurant)
        #expect(replaced.status == .replaced && replaced.planned == planned && replaced.isEstimate)
        let ledger = DayLedger(entries: [replaced.mealEntry, half.mealEntry])
        #expect(abs(ledger.eatenKcal - (biryani.loggedKcal + planned.kcal / 2)) < 0.001)
        #expect(ledger.estimatedKcal == ledger.eatenKcal, "both entries are estimates")
    }

    @Test func pantryOnlyForHomeCooking() throws {
        let lunch = try plannedLunch()
        #expect(NutritionLogRules.pantryUse(lunch).isEmpty, "planned meals use nothing yet")
        let eaten = NutritionLogRules.eat(lunch)
        #expect(!NutritionLogRules.pantryUse(eaten).isEmpty)
        let restaurant = NutritionLogRules.replace(lunch, name: "Biryani", actual: Nutrients(kcal: 900, proteinG: 40, carbsG: 100, fatG: 35),
                                                   isEstimate: true, source: .restaurant)
        #expect(NutritionLogRules.pantryUse(restaurant).isEmpty)
    }

    @Test func balancedNextMealNeverSkips() throws {
        let plan = fixturePlan()
        let options = plan.days.compactMap { $0.meal(.dinner) }
        let pick = try #require(NutritionLogRules.nextMeal(remainingKcal: ValueRange(700, 900), remainingProteinG: 40, options: options))
        #expect(pick.nutrition.kcal <= 900)
        let none = NutritionLogRules.nextMeal(remainingKcal: ValueRange(0, 0), remainingProteinG: 0, options: options)
        #expect(none != nil, "after a big lunch FORM still suggests a light dinner")
        let overStatus = NutritionLogRules.status(
            [NutritionLogEntry(day: day, slot: .lunch, name: "Biryani", status: .eaten,
                               actual: Nutrients(kcal: 2600, proteinG: 80, carbsG: 300, fatG: 100), source: .restaurant, isEstimate: true)],
            calories: fixtureCalories, protein: fixtureProtein)
        #expect(overStatus.remainingKcal == ValueRange(0, 0))
        #expect(overStatus.calories == fixtureCalories)
    }
}
