import Foundation
import Testing
@testable import FormCore

private let utc = Calendar.gregorianUTC
/// Wednesday 2 December 2026, midday UTC.
private let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12))!

private func day(_ back: Int, hour: Int = 13) -> Date {
    let start = utc.startOfDay(for: now)
    return utc.date(byAdding: .hour, value: hour, to: utc.date(byAdding: .day, value: -back, to: start)!)!
}

private func eaten(_ back: Int, kcal: Double, protein: Double, name: String = "Meal") -> NutritionMealRecord {
    NutritionMealRecord(day: day(back), name: name, status: .eaten, kcal: kcal, proteinG: protein)
}

@Suite("Nutrition insights")
struct NutritionInsightsTests {
    @Test func dailyTotalsCoverSevenDaysWithGaps() {
        let meals = [eaten(0, kcal: 500, protein: 30), eaten(0, kcal: 700, protein: 40), eaten(2, kcal: 1900, protein: 110),
                     NutritionMealRecord(day: day(1), name: "Dosa", status: .planned, kcal: 400, proteinG: 10),
                     NutritionMealRecord(day: day(1), name: "Upma", status: .skipped, kcal: 300, proteinG: 8)]
        let totals = NutritionInsights.dailyTotals(meals, endingOn: now, calendar: utc)
        #expect(totals.count == 7)
        #expect(totals.last?.date == utc.startOfDay(for: now))
        #expect(totals.last?.kcal == 1200)
        #expect(totals.last?.proteinG == 70)
        // Planned and skipped meals add nothing, so yesterday is a gap, not a zero.
        #expect(totals[5].isLogged == false)
        #expect(totals[4].kcal == 1900)
    }

    @Test func fewDaysAsksForMoreLogs() {
        let input = NutritionInsightInput(meals: [eaten(1, kcal: 2000, protein: 100)], now: now,
                                          kcalTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(120, 140))
        let out = NutritionInsights.insights(input, calendar: utc)
        #expect(out.first?.id == "log")
        #expect(out.first?.evidence == "1 of 3 days logged")
        #expect(!out.contains { $0.id == "protein" || $0.id == "energy" })
    }

    @Test func proteinHitRateIgnoresToday() {
        // Today is low but still in progress; five completed days hit 120 g, one misses.
        var meals = (1...5).map { eaten($0, kcal: 2300, protein: 125) }
        meals.append(eaten(6, kcal: 2300, protein: 90))
        meals.append(eaten(0, kcal: 400, protein: 20))
        let completed = NutritionInsights.completedDays(meals, now: now, calendar: utc)
        let rate = NutritionInsights.proteinHitRate(completed, target: ValueRange(120, 140))
        #expect(rate?.hits == 5)
        #expect(rate?.days == 6)
        let insight = NutritionInsights.proteinInsight(completed, target: ValueRange(120, 140))
        #expect(insight?.kind == .good)
        #expect(insight?.series.count == 6)
    }

    @Test func lowProteinIsAWatch() {
        let meals = (1...4).map { eaten($0, kcal: 2300, protein: 80) }
        let completed = NutritionInsights.completedDays(meals, now: now, calendar: utc)
        let insight = NutritionInsights.proteinInsight(completed, target: ValueRange(120, 140))
        #expect(insight?.kind == .watch)
        #expect(insight?.evidence == "Hit 0 of 4 days, average 80 of 120 g")
        #expect(insight?.action == .plan)
    }

    @Test func budgetStates() {
        #expect(NutritionInsights.budgetInsight(spentUSD: 38, budgetUSD: 50)?.kind == .good)
        #expect(NutritionInsights.budgetInsight(spentUSD: 38, budgetUSD: 50)?.evidence == "$38 of $50, $12 left")
        #expect(NutritionInsights.budgetInsight(spentUSD: 46, budgetUSD: 50)?.headline == "Budget nearly spent")
        #expect(NutritionInsights.budgetInsight(spentUSD: 58, budgetUSD: 50)?.headline == "Try a cheaper swap")
        #expect(NutritionInsights.budgetInsight(spentUSD: 30, budgetUSD: nil) == nil)
        #expect(NutritionInsights.budgetInsight(spentUSD: nil, budgetUSD: 50) == nil)
    }

    @Test func prepWithinThreeDays() {
        let sunday = utc.date(byAdding: .day, value: 4, to: utc.startOfDay(for: now))!
        let tomorrow = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now))!
        #expect(NutritionInsights.prepInsight([NutritionPrepDay(date: sunday, minutes: 90)], now: now, calendar: utc) == nil)
        let soon = NutritionInsights.prepInsight([NutritionPrepDay(date: sunday, minutes: 90), NutritionPrepDay(date: tomorrow, minutes: 60)],
                                                 now: now, calendar: utc)
        #expect(soon?.headline == "Prep tomorrow")
        #expect(soon?.evidence.hasSuffix("about 60 min") == true)
        let today = NutritionInsights.prepInsight([NutritionPrepDay(date: now, minutes: 45)], now: now, calendar: utc)
        #expect(today?.headline == "Prep day today")
    }

    @Test func mostSkippedNeedsTwo() {
        let once = [NutritionMealRecord(day: day(1), name: "Upma", status: .skipped, kcal: 300, proteinG: 8)]
        #expect(NutritionInsights.skippedInsight(once, now: now, calendar: utc) == nil)
        let meals = once + [NutritionMealRecord(day: day(3), name: "Upma", status: .skipped, kcal: 300, proteinG: 8),
                            NutritionMealRecord(day: day(4), name: "Dosa", status: .skipped, kcal: 300, proteinG: 8),
                            NutritionMealRecord(day: day(20), name: "Dosa", status: .skipped, kcal: 300, proteinG: 8)]
        let insight = NutritionInsights.skippedInsight(meals, now: now, calendar: utc)
        #expect(insight?.evidence == "Upma skipped 2 times in 14 days")
    }

    @Test func energyDirection() {
        let over = (1...4).map { eaten($0, kcal: 2800, protein: 120) }
        let target = ValueRange(2200, 2400)
        #expect(NutritionInsights.energyInsight(NutritionInsights.completedDays(over, now: now, calendar: utc), target: target)?.headline
                == "Trim one portion a day")
        let under = (1...4).map { eaten($0, kcal: 1500, protein: 120) }
        #expect(NutritionInsights.energyInsight(NutritionInsights.completedDays(under, now: now, calendar: utc), target: target)?.headline
                == "Add a snack most days")
        let fine = (1...4).map { eaten($0, kcal: 2300, protein: 120) }
        #expect(NutritionInsights.energyInsight(NutritionInsights.completedDays(fine, now: now, calendar: utc), target: target)?.kind == .good)
    }

    @Test func watchesComeFirstAndLimitHolds() {
        let meals = (1...5).map { eaten($0, kcal: 2300, protein: 80) }
            + [NutritionMealRecord(day: day(1), name: "Upma", status: .skipped, kcal: 0, proteinG: 0),
               NutritionMealRecord(day: day(2), name: "Upma", status: .skipped, kcal: 0, proteinG: 0)]
        let input = NutritionInsightInput(meals: meals, now: now, kcalTarget: ValueRange(2200, 2400),
                                          proteinTarget: ValueRange(120, 140), budgetUSD: 50, weekSpendUSD: 30,
                                          prepDays: [NutritionPrepDay(date: now, minutes: 60)])
        let out = NutritionInsights.insights(input, calendar: utc)
        #expect(out.count == 3)
        #expect(out.map(\.id) == ["protein", "skipped", "prep"])
        #expect(out.allSatisfy { $0.headline.split(separator: " ").count <= 6 })
    }

    @Test func headlinesAreShort() {
        let all: [NutritionInsight?] = [
            NutritionInsights.loggingInsight([]),
            NutritionInsights.budgetInsight(spentUSD: 60, budgetUSD: 50),
            NutritionInsights.budgetInsight(spentUSD: 46, budgetUSD: 50),
            NutritionInsights.budgetInsight(spentUSD: 10, budgetUSD: 50),
            NutritionInsights.prepInsight([NutritionPrepDay(date: now, minutes: 1)], now: now, calendar: utc),
        ]
        for insight in all.compactMap({ $0 }) {
            #expect(insight.headline.split(separator: " ").count <= 6)
            #expect(!insight.headline.contains("!"))
            #expect(!insight.headline.contains(":"))
        }
    }
}

@Suite("Food art")
struct FoodArtTests {
    @Test func everyLibraryRecipeHasArt() {
        for recipe in RecipeLibrary.all {
            #expect(FoodArtCategory.category(for: recipe) != nil, "\(recipe.id) has no art")
        }
    }

    @Test func libraryMapping() throws {
        let expected: [String: FoodArtCategory] = [
            "andhra-chicken-curry": .curry, "pepper-chicken": .chicken, "chicken-pulao": .biryani, "chicken-biryani": .biryani,
            "egg-curry": .egg, "egg-bhurji": .egg, "pesarattu": .dosa, "idli-sambar": .idli, "dosa": .dosa, "upma": .upma,
            "moong-dal": .dal, "chana-masala": .chole, "palak-dal": .dal, "fish-curry": .fish, "roti": .roti,
            "curd-rice": .curd, "cabbage-poriyal": .greens, "beans-poriyal": .greens, "oats-milk-banana": .oats,
            "steamed-rice": .rice, "roasted-chana-guava": .snack, "roasted-chana-banana": .snack, "boiled-eggs": .egg,
            "curd-bowl": .curd, "paneer-bhurji": .paneer,
        ]
        for (id, category) in expected {
            let recipe = try #require(RecipeLibrary.recipe(id))
            #expect(FoodArtCategory.category(for: recipe) == category, "\(id)")
        }
    }

    @Test func vegetarianAdaptationNeverShowsMeat() throws {
        var pepper = try #require(RecipeLibrary.recipe("pepper-chicken"))
        pepper.ingredients = pepper.ingredients.map { $0.foodID == "chicken-breast" ? RecipeIngredient("paneer", $0.rawGrams) : $0 }
        #expect(FoodArtCategory.category(for: pepper) == .curry)
        #expect(FoodArtCategory.category(name: "Egg curry", foodIDs: ["paneer", "onion"]) == .curry)
    }

    @Test func imageNameWinsAndNamesWorkAlone() throws {
        var dal = try #require(RecipeLibrary.recipe("moong-dal"))
        dal.imageName = "greens"
        #expect(FoodArtCategory.category(for: dal) == .greens)
        #expect(FoodArtCategory.category(name: "Chicken 65") == .chicken)
        #expect(FoodArtCategory.category(name: "Prawn fry") == .fish)
        #expect(FoodArtCategory.category(name: "Pulihora") == .rice)
        #expect(FoodArtCategory.category(name: "Rasam") == .dal)
        #expect(FoodArtCategory.category(name: "Something new") == nil)
        #expect(FoodArtCategory.category(name: "Something new", role: .snack) == .snack)
        #expect(FoodArtCategory.rice.assetName == "Food/rice")
    }

    @Test func indianAndCommonDishes() {
        let expected: [String: FoodArtCategory] = [
            "Sambar rice": .sambar, "Rava upma": .upma, "Kanda poha": .poha, "Aloo paratha": .paratha,
            "Hyderabadi biryani": .biryani, "Paneer tikka": .paneer, "Chole bhature": .chole, "Rajma chawal": .rajma,
            "Moong dal khichdi": .khichdi, "Ven pongal": .pongal, "Medu vada": .vada, "Chapati with aloo curry": .chapatiCurry,
            "Green salad": .salad, "Fruit bowl": .fruit, "Banana": .banana, "Apple": .apple, "Badam milk": .milk,
            "Masala chai": .chai, "Filter coffee": .coffee, "Mango smoothie": .smoothie, "Greek yogurt with granola": .yogurtBowl,
            "Veg sandwich": .sandwich, "Penne pasta": .pasta, "Margherita pizza": .pizza, "Chicken burger": .burger,
            "Hakka noodles": .noodles, "Tomato soup": .soup, "Gulab jamun": .sweets, "Mixed nuts": .nuts,
            "Whey protein shake": .proteinShake, "Masala dosa": .dosa, "Steamed rice": .rice,
        ]
        for (name, category) in expected {
            #expect(FoodArtCategory.category(name: name) == category, "\(name)")
        }
        // Word starts only: "tea" is not inside "steamed".
        #expect(FoodArtCategory.category(name: "Steamed veg") != .chai)
    }

    @Test func newArtFallsBackToAnOriginalDish() {
        for category in FoodArtCategory.allCases {
            if let fallback = category.fallback { #expect(fallback.fallback == nil, "\(category)") }
        }
        #expect(FoodArtCategory.chapatiCurry.assetName == "Food/chapati-curry")
        #expect(FoodArtCategory.biryani.fallback == .rice)
    }
}

@Suite("Recipe actions")
struct RecipeActionsTests {
    private let start = Calendar.gregorianUTC.date(from: DateComponents(year: 2026, month: 11, day: 30))!

    private func plan() -> NutritionWeekPlan {
        NutritionWeekPlanner.generate(NutritionPlanRequest(calories: ValueRange(2200, 2400), protein: ValueRange(120, 140),
                                                           diet: .nonVegetarian, allergies: [], startDate: start))
    }

    @Test func planSlotsAreUpcomingAndUseTheRecipe() throws {
        let p = plan()
        let midweek = utc.date(byAdding: .day, value: 2, to: start)!
        let slots = RecipeActions.planSlots(for: "fish-curry", in: p, from: midweek, calendar: utc)
        for s in slots {
            #expect(s.date >= utc.startOfDay(for: midweek))
            let plate = try #require(NutritionPlate.standard.first { $0.id == s.plateID })
            #expect(plate.recipeIDs.contains("fish-curry"))
            #expect(plate.slot == s.slot)
        }
        #expect(slots.count <= 6)
    }

    @Test func similarSharesASlot() throws {
        let upma = try #require(RecipeLibrary.recipe("upma"))
        let similar = RecipeActions.similar(to: upma, in: RecipeLibrary.all)
        #expect(!similar.isEmpty)
        #expect(similar.count <= 4)
        #expect(!similar.contains { $0.id == "upma" })
        #expect(similar.allSatisfy { !Set($0.slots).isDisjoint(with: upma.slots) })
    }

    @Test func groceryNeedsSkipPantryAndSeasoning() throws {
        let curry = try #require(RecipeLibrary.recipe("andhra-chicken-curry"))
        let needs = RecipeActions.groceryNeeds(curry, servings: 5, pantry: PantryStock(["onion": 1000]))
        #expect(!needs.contains { $0.foodID == "onion" })
        #expect(!needs.contains { $0.foodID == "salt" })
        let chicken = try #require(needs.first { $0.foodID == "chicken-thigh" })
        #expect(chicken.neededG == 750)
        #expect(chicken.packages >= 1)
        let doubled = RecipeActions.groceryNeeds(curry, servings: 10, pantry: PantryStock())
        #expect(doubled.first { $0.foodID == "chicken-thigh" }?.neededG == 1500)
    }

    @Test func shareTextListsEverything() throws {
        let roti = try #require(RecipeLibrary.recipe("roti"))
        let text = RecipeActions.shareText(roti, servings: roti.servings)
        #expect(text.hasPrefix("Roti"))
        #expect(text.contains("kcal"))
        #expect(text.contains("1. "))
    }
}
