import Foundation
import Testing
@testable import FormCore

@Suite("Meal logging")
struct MealLoggingTests {
    // MARK: Slot

    @Test(arguments: [(5, MealSlot.breakfast), (10, .breakfast), (11, .lunch), (15, .lunch), (16, .snack), (17, .snack),
                      (18, .dinner), (22, .dinner), (0, .dinner), (3, .dinner)])
    func defaultSlotByHour(hour: Int, slot: MealSlot) {
        #expect(MealLogging.defaultSlot(hour: hour) == slot)
    }

    @Test func defaultSlotFromDateUsesCalendar() {
        let cal = Calendar.gregorianUTC
        let evening = cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 19, minute: 30))!
        #expect(MealLogging.defaultSlot(for: evening, calendar: cal) == .dinner)
    }

    @Test func slotOrderRoundTrips() {
        for slot in MealSlot.allCases { #expect(MealLogging.slot(order: slot.order) == slot) }
        #expect(MealLogging.slot(order: 4) == nil)
        #expect(MealLogging.slot(order: -1) == nil)
    }

    // MARK: Placement

    @Test func loggingIntoPlannedSlotReplacesThePlan() {
        let dinner = UUID()
        let meals = [MealLogging.DayMeal(id: UUID(), slot: 0, status: .eaten),
                     MealLogging.DayMeal(id: dinner, slot: MealSlot.dinner.order, status: .planned)]
        #expect(MealLogging.planned(for: .dinner, in: meals) == dinner)
        #expect(MealLogging.placement(for: .dinner, in: meals) == .replacePlanned(dinner))
        #expect(MealLogging.placement(for: .dinner, in: meals, replacePlanned: false) == .insert(slot: 3))
    }

    @Test func loggingIntoEatenOrEmptySlotAddsARow() {
        let meals = [MealLogging.DayMeal(id: UUID(), slot: MealSlot.dinner.order, status: .eaten),
                     MealLogging.DayMeal(id: UUID(), slot: MealSlot.lunch.order, status: .skipped)]
        #expect(MealLogging.placement(for: .dinner, in: meals) == .insert(slot: 3))
        #expect(MealLogging.placement(for: .lunch, in: meals) == .insert(slot: 1))
        #expect(MealLogging.placement(for: .snack, in: []) == .insert(slot: 2))
    }

    // MARK: Ledger

    @Test func replacingAPlanMovesItFromPlannedToEaten() {
        let planned = MealEntry(name: "Pesarattu", status: .planned, kcal: 620, proteinG: 34)
        let lunch = MealEntry(name: "Rice", status: .eaten, kcal: 700, proteinG: 40)
        let actual = MealEntry(id: planned.id, name: "Chicken curry", status: .replaced, kcal: 540, proteinG: 45)
        let after = MealLogging.projected([lunch, planned], adding: actual, replacing: planned.id)
        #expect(after.eatenKcal == 1240)
        #expect(after.plannedRemainingKcal == 0)
        let delta = MealLogging.delta([lunch, planned], adding: actual, replacing: planned.id)
        #expect(delta.eatenKcal == 540)
        #expect(delta.eatenProteinG == 45)
        #expect(delta.plannedRemainingKcal == -620)
    }

    @Test func addingWithoutAPlanOnlyAddsEaten() {
        let snack = MealEntry(name: "Guava", status: .eaten, kcal: 110, proteinG: 2, isEstimate: true)
        let delta = MealLogging.delta([], adding: snack)
        #expect(delta.eatenKcal == 110)
        #expect(delta.plannedRemainingKcal == 0)
        #expect(MealLogging.projected([], adding: snack).estimatedKcal == 110)
    }

    @Test func adjustedPortionScalesThePlan() {
        let planned = MealEntry(name: "Dal rice", status: .planned, kcal: 600, proteinG: 30)
        let half = MealLogging.adjusted(planned, portion: 0.5)
        #expect(half.status == .partial)
        #expect(half.kcal == 300)
        #expect(half.proteinG == 15)
        let more = MealLogging.adjusted(planned, portion: 1.5)
        #expect(more.status == .eaten)
        #expect(more.kcal == 900)
        #expect(more.id == planned.id)
        let none = MealLogging.adjusted(planned, portion: 0)
        #expect(none.status == .skipped)
        #expect(none.kcal == 600)
    }

    // MARK: Portions

    @Test func stepSnapsAndClamps() {
        #expect(MealLogging.step(1, by: 0.5, in: 0.5...10) == 1.5)
        #expect(MealLogging.step(0.5, by: -0.5, in: 0.5...10) == 0.5)
        #expect(MealLogging.step(10, by: 0.5, in: 0.5...10) == 10)
        #expect(MealLogging.step(125, by: 10, in: 10...2000) == 140)
        #expect(MealLogging.step(1.2, by: -0.5, in: 0.5...10) == 0.5)
    }

    @Test func quantityTextDropsTrailingZeros() {
        #expect(MealLogging.quantityText(1) == "1")
        #expect(MealLogging.quantityText(1.5) == "1.5")
        #expect(MealLogging.quantityText(0.25) == "0.25")
    }

    @Test func dalOffersKatoriInCookedGrams() throws {
        let dal = try #require(FoodCatalog.standard.foods.first { $0.category == .legume && $0.state == .raw && $0.cookedYield != nil })
        let measures = MealLogging.measures(for: dal)
        let katori = try #require(measures.first { $0.kind == .katori })
        #expect(katori.weighed == .cooked)
        #expect(measures.contains { $0.kind == .grams })
        #expect(measures.contains { $0.kind == .cookedGrams })
        let one = try #require(MealLogging.nutrients(dal, katori, quantity: 1))
        let two = try #require(MealLogging.nutrients(dal, katori, quantity: 2))
        #expect(abs(two.kcal - one.kcal * 2) < 0.001)
        // A cooked katori is lighter than 150 g of dry dal.
        #expect(one.kcal < dal.nutrients(grams: 150).kcal)
    }

    @Test func servingLabelsBecomeHouseholdUnits() {
        #expect(MealLogging.servingKind(label: "1 teaspoon", category: .fat) == .tsp)
        #expect(MealLogging.servingKind(label: "flour for 1 roti", category: .grain) == .roti)
        #expect(MealLogging.servingKind(label: "1 cup cooked, about 210 g", category: .grain) == .cup)
        #expect(MealLogging.servingKind(label: "1 small bowl", category: .dairy) == .katori)
        #expect(MealLogging.servingKind(label: "1 large egg, shelled", category: .protein) == .piece)
        #expect(MealLogging.servingKind(label: "1 glass", category: .dairy) == .glass)
        #expect(MealLogging.servingKind(label: "1 portion", category: .protein) == .serving)
    }

    @Test func oilGetsTablespoonFromTeaspoon() throws {
        let oil = try #require(FoodCatalog.standard.foods.first { $0.servingLabel == "1 teaspoon" })
        let measures = MealLogging.measures(for: oil)
        let tsp = try #require(measures.first { $0.kind == .tsp })
        let tbsp = try #require(measures.first { $0.kind == .tbsp })
        #expect(tbsp.gramsPerUnit == tsp.gramsPerUnit * 3)
        #expect(Set(measures.map(\.kind)).count == measures.count)
    }

    @Test func everyCatalogFoodHasGramsAndComputablePortions() {
        for food in FoodCatalog.standard.foods {
            let measures = MealLogging.measures(for: food)
            #expect(measures.last?.kind == .grams, "\(food.id)")
            for m in measures {
                #expect(MealLogging.nutrients(food, m, quantity: m.defaultQuantity) != nil, "\(food.id) \(m.kind)")
            }
        }
    }

    @Test func recipeServingsAndGramsAgree() throws {
        let recipe = try #require(RecipeLibrary.all.first { $0.cookedYieldG > 0 })
        let n = try #require(RecipeEngine.nutrition(recipe))
        let measures = MealLogging.measures(for: recipe)
        #expect(measures.first?.kind == .serving)
        let serving = try #require(measures.first)
        let grams = try #require(measures.first { $0.kind == .cookedGrams })
        let a = try #require(MealLogging.nutrients(n, serving, quantity: 1))
        let b = try #require(MealLogging.nutrients(n, grams, quantity: recipe.cookedGramsPerServing))
        #expect(abs(a.kcal - b.kcal) < 0.5)
        let half = try #require(MealLogging.nutrients(n, serving, quantity: 0.5))
        #expect(abs(half.kcal - a.kcal / 2) < 0.001)
    }

    @Test func dalRecipeOffersKatori() {
        let bowls = RecipeLibrary.all.filter { FoodArtCategory.category(for: $0) == .dal && $0.cookedYieldG > 0 }
        for recipe in bowls {
            #expect(MealLogging.measures(for: recipe).contains { $0.kind == .katori }, "\(recipe.id)")
        }
    }

    @Test func unitTextPluralises() {
        let roti = PortionMeasure(kind: .roti, title: "Roti", gramsPerUnit: 40, weighed: .cooked)
        #expect(roti.unitText(1) == "roti")
        #expect(roti.unitText(3) == "rotis")
        let katori = PortionMeasure(kind: .katori, title: "Katori", gramsPerUnit: 150, weighed: .cooked)
        #expect(katori.unitText(2) == "katori")
        #expect(katori.grams(1.5) == 225)
    }
}
