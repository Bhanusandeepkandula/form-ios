import Testing
@testable import FormCore

@Suite("Food capture parsers")
struct FoodCaptureParsersTests {
    // MARK: Nutrition label

    @Test func readsAPer100gColumn() {
        let r = NutritionLabelParser.parse("""
        Nutrition information per 100 g
        Energy 2176 kJ / 520 kcal
        Protein 12.5 g
        Carbohydrate 60 g
        Sugars 4 g
        Fat 25,5 g
        Salt 1.2 g
        """)
        #expect(r.basis == .per100g)
        #expect(r.values[.energy] == 520)
        #expect(r.values[.protein] == 12.5)
        #expect(r.values[.fat] == 25.5)
        #expect(r.values[.salt] == 1.2)
    }

    @Test func readsIndianUnitFirstLabels() {
        let r = NutritionLabelParser.parse("""
        Nutritional Information (Approx.) Per 100g
        Energy (kcal) 495
        Protein (g) 8.2
        Total Carbohydrate (g) 64
        Added Sugars (g) 12
        Total Fat (g) 22
        Sodium (mg) 400
        """)
        #expect(r.basis == .per100g)
        #expect(r.values[.energy] == 495)
        #expect(r.values[.carbs] == 64)
        #expect(r.values[.sugar] == nil) // added sugars are not total sugars
        #expect(r.values[.fat] == 22)
        #expect(r.values[.salt] == 1.0) // 400 mg sodium × 2.5
    }

    @Test func refusesAnUnclearColumnAndGuesses() {
        #expect(NutritionLabelParser.parse("Per 100 g  Per serving\nEnergy 100 kcal").basis == nil)
        let r = NutritionLabelParser.parse("per 100 ml\nSugars <0.5 g\nEnergy 42 kcal")
        #expect(r.values[.sugar] == nil)
        #expect(r.values[.energy] == 42)
        #expect(r.issues.contains { $0.contains("sugar") })
    }

    // MARK: Typed and spoken lines

    @Test func readsEverydayLines() {
        let lines = FoodLineParser.parse("2 roti; 150 g chicken curry\ntwo boiled eggs\n1 katori dal\na cup of chai\nhalf a plate of rice")
        #expect(lines == [
            FoodLine(name: "roti", amount: 2, unit: .piece),
            FoodLine(name: "chicken curry", amount: 150, unit: .grams),
            FoodLine(name: "boiled eggs", amount: 2, unit: .piece),
            FoodLine(name: "dal", amount: 1, unit: .serving),
            FoodLine(name: "chai", amount: 1, unit: .serving),
            FoodLine(name: "rice", amount: 0.5, unit: .serving),
        ])
    }

    @Test func gramsAndCommaDecimals() {
        #expect(FoodLineParser.parse("250gm paneer") == [FoodLine(name: "paneer", amount: 250, unit: .grams)])
        #expect(FoodLineParser.parse("1,5 x banana") == [FoodLine(name: "banana", amount: 1.5, unit: .piece)])
        #expect(FoodLineParser.parse("poha") == [FoodLine(name: "poha", amount: 1, unit: .serving)])
        #expect(FoodLineParser.parse("slice of bread") == [FoodLine(name: "bread", amount: 1, unit: .piece)])
    }

    // MARK: Offline describe (FORM's database path)

    @Test func offlineDescribeTakesWeightsAndCounts() {
        func one(_ text: String) -> MealReviewItem? { MealReview.databaseOnly(text).first }
        #expect(one("250gm paneer").map { ($0.amount, $0.match != nil) } ?? (0, false) == (250, true))
        #expect(one("150 g chicken curry")?.amount == 150)
        #expect(MealReview.databaseOnly("1,5 roti").count == 1) // a decimal comma is not two foods
        #expect(one("a couple of eggs")?.match != nil)
        #expect(MealReview.databaseOnly("4 roti and dal").count == 2)
    }
}
