import Testing
@testable import FormCore

@Suite("Food search")
struct FoodSearchTests {
    @Test func plurals() {
        #expect(FoodSearch.stem("eggs") == "egg")
        #expect(FoodSearch.stem("berries") == "berry")
        #expect(FoodSearch.stem("tomatoes") == "tomato")
        #expect(FoodSearch.stem("sandwiches") == "sandwich")
        #expect(FoodSearch.stem("hummus") == "hummus")
        #expect(FoodSearch.stem("dal") == "dal")
    }

    @Test func matching() {
        #expect(FoodSearch.matches("eggs", "Egg"))
        #expect(FoodSearch.matches("boiled egg", "Egg, boiled"))
        #expect(FoodSearch.matches("chick", "Chickpeas curry"))
        #expect(!FoodSearch.matches("eggs", "Cadbury creme"))
    }

    @Test func ranking() {
        #expect(FoodSearch.score("eggs", "Egg") == 1)
        #expect(FoodSearch.score("egg", "Egg bhurji") > FoodSearch.score("egg", "Cadbury creme egg"))
        #expect(FoodSearch.score("paneer", "Paneer tikka") > FoodSearch.score("paneer", "Palak paneer"))
        #expect(FoodSearch.score("dal", "Rice") == 0)
    }
}

@Suite("Portion words")
struct PortionWordTests {
    @Test func foodsOwnPortion() {
        let bread = MealDatabaseMatch(kind: .food("bread"), basis: "Bread", sourceName: "USDA", verified: true, fdcIds: [],
                                      per100g: Nutrients(kcal: 265, proteinG: 9, carbsG: 49, fatG: 3), unitGrams: 30,
                                      portions: ["1 slice": 28, "1 loaf": 450])
        #expect(bread.portion(named: ["3", "slices"])?.grams == 28)
        #expect(bread.portion(named: ["slice"])?.word == "slice")
        #expect(bread.portion(named: ["katori"]) == nil)
    }
}
