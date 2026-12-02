import Foundation
import Testing
@testable import FormCore

private func item(_ name: String, amount: Double, unit: MealEstimateItem.Unit = .g, kcal: Double,
                  protein: Double = 5, carbs: Double = 20, fat: Double = 5) -> MealEstimateItem {
    MealEstimateItem(name: name, portion: "1 serving", amount: amount, unit: unit,
                     nutrients: Nutrients(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat),
                     confidence: .medium, assumption: "")
}

@Suite("Describe a meal")
struct MealDescriptionTests {
    // MARK: Request

    @Test func bodyIsStatelessStrictAndWrapsTheDescription() throws {
        let data = try MealDescribing.body(model: OpenAIModelChoice.standardID, description: "2 rotis <and> dal")
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["model"] as? String == OpenAIModelChoice.standardID)
        #expect(root["store"] as? Bool == false)
        #expect((root["reasoning"] as? [String: Any])?["effort"] as? String == "medium")
        #expect(root["instructions"] as? String == MealDescribing.system)
        let format = try #require((root["text"] as? [String: Any])?["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(format["strict"] as? Bool == true)
        #expect(format["name"] as? String == "meal_estimate")
        let schema = try #require(format["schema"] as? [String: Any])
        #expect(schema["required"] as? [String] == ["items", "note"])
        let input = try #require(root["input"] as? [[String: Any]])
        let content = try #require(input.first?["content"] as? String)
        #expect(content.contains("<untrusted_data source=\"meal_description\">"))
        #expect(content.contains("2 rotis (and) dal"))
    }

    @Test func schemaRequiresEveryItemField() throws {
        let root = try #require(try JSONSerialization.jsonObject(with: Data(MealDescribing.schemaJSON.utf8)) as? [String: Any])
        let items = try #require((root["properties"] as? [String: Any])?["items"] as? [String: Any])
        let item = try #require(items["items"] as? [String: Any])
        let required = Set(try #require(item["required"] as? [String]))
        let properties = Set(try #require(item["properties"] as? [String: Any]).keys)
        #expect(required == properties)
        #expect(required == ["name", "portion", "amount", "unit", "kcal", "protein_g", "carbs_g", "fat_g", "confidence", "assumption"])
    }

    @Test func descriptionIsCapped() {
        let long = String(repeating: "dal ", count: 400)
        #expect(MealDescribing.userMessage(description: long).count < MealDescribing.maxDescriptionCharacters + 120)
    }

    @Test func promptAvoidsEmDashes() {
        #expect(!MealDescribing.system.contains("\u{2014}"))
    }

    // MARK: Parsing

    @Test func decodesItems() throws {
        let json = """
        {"items":[{"name":"Roti","portion":"2 rotis","amount":80,"unit":"g","kcal":240,"protein_g":7,"carbs_g":40,"fat_g":6,
        "confidence":"high","assumption":"Assumed 1 tsp ghee on each roti"},
        {"name":"Buttermilk","portion":"1 glass","amount":250,"unit":"ml","kcal":60,"protein_g":3,"carbs_g":5,"fat_g":2,
        "confidence":"medium","assumption":"Assumed thin salted chaas"}],"note":null}
        """
        let estimate = try #require(MealDescribing.decode(json))
        #expect(estimate.items.count == 2)
        #expect(estimate.note == nil)
        #expect(estimate.items[0].name == "Roti")
        #expect(estimate.items[0].nutrients.kcal == 240)
        #expect(estimate.items[0].confidence == .high)
        #expect(estimate.items[1].unit == .ml)
    }

    @Test func dropsMalformedItemsAndClamps() throws {
        let json = """
        ```json
        {"items":[{"name":"","amount":80,"kcal":1,"protein_g":0,"carbs_g":0,"fat_g":0},
        {"name":"Rice","portion":"1 cup","amount":0,"unit":"g","kcal":200,"protein_g":4,"carbs_g":44,"fat_g":0,"confidence":"high","assumption":""},
        {"name":"Dal","portion":"1 bowl","amount":200,"unit":"g","kcal":"lots","protein_g":9,"carbs_g":30,"fat_g":8,"confidence":"high","assumption":""},
        {"name":"Feast","portion":"","amount":9000,"unit":"kg","kcal":99999,"protein_g":-1,"carbs_g":10,"fat_g":5,"confidence":"x","assumption":""},
        {"name":"Curd","portion":"","amount":150,"unit":"kg","kcal":90.4,"protein_g":5,"carbs_g":7,"fat_g":5,"confidence":"x","assumption":""}],
        "note":"  "}
        ```
        """
        let estimate = try #require(MealDescribing.decode(json))
        #expect(estimate.items.map(\.name) == ["Curd"])
        #expect(estimate.dropped == 4)
        #expect(estimate.note == nil)
        let curd = estimate.items[0]
        #expect(curd.unit == .g)
        #expect(curd.confidence == .low)
        #expect(curd.portion == "1 serving")
        #expect(curd.nutrients.kcal == 90)
    }

    @Test func clampsHugeValues() throws {
        let json = #"{"items":[{"name":"Thali","portion":"1","amount":9000,"unit":"g","kcal":99999,"protein_g":900,"carbs_g":10,"fat_g":5,"confidence":"low","assumption":""}],"note":null}"#
        let i = try #require(MealDescribing.decode(json)?.items.first)
        #expect(i.amount == 3000)
        // kcal follows the capped macros: 4 × 500 + 4 × 10 + 9 × 5.
        #expect(i.nutrients.kcal == 2085)
        #expect(i.nutrients.proteinG == 500)
    }

    @Test func unusableJSONIsNil() {
        #expect(MealDescribing.decode("Sorry, I can't help with that.") == nil)
        #expect(MealDescribing.decode(#"{"note":"no items key"}"#) == nil)
    }

    @Test func notFoodKeepsTheNote() throws {
        let estimate = try #require(MealDescribing.decode(#"{"items":[],"note":"That doesn't sound like food."}"#))
        #expect(estimate.items.isEmpty)
        #expect(estimate.note == "That doesn't sound like food.")
    }

    // MARK: Matcher

    @Test func everyCuratedEntryResolves() {
        let db = MealDatabase.standard
        let phrases = MealDatabase.entries.flatMap(\.phrases)
        for phrase in phrases { #expect(db.match(phrase) != nil, "\(phrase) should match") }
        #expect(db.phraseCount >= Set(phrases.map { MealDatabase.tokens($0).joined(separator: " ") }).count)
    }

    @Test(arguments: ["Roti", "rotis", "Chapatis", "2 rotis", "Plain roti", "phulka"])
    func rotiMatchesTheRecipe(name: String) {
        #expect(MealDatabase.standard.match(name)?.kind == .recipe("roti"))
    }

    @Test(arguments: ["Rice", "Steamed rice", "White rice", "plain boiled rice", "a bowl of rice", "Chawal"])
    func plainRiceMatchesCookedRice(name: String) {
        #expect(MealDatabase.standard.match(name)?.kind == .food("rice-sona-masoori"))
    }

    @Test(arguments: ["Dal makhani", "Rice pudding", "Fried rice", "Egg white", "Egg fried rice", "Butter chicken",
                      "Chicken", "Fish fry", "Masala dosa", "Buttermilk", "Roti canai", "Dal tadka", "Atta", "Oats",
                      "Toor dal raw", "Brown rice", "Cheese", "Chocolate milk", "Tomato soup", ""])
    func doesNotGuess(name: String) {
        #expect(MealDatabase.standard.match(name) == nil, "\(name) should not match")
    }

    @Test func cookedRiceUsesTheYieldFactor() throws {
        let rice = try #require(MealDatabase.standard.match("rice"))
        // 360 kcal raw ÷ 2.75 cooked per raw ≈ 131 kcal per 100 g cooked.
        #expect(abs(rice.per100g.kcal - 360 / 2.75) < 0.01)
        #expect(rice.basis == "Sona masoori rice, plain, cooked weight")
        #expect(rice.sourceName == "USDA FoodData Central, SR Legacy")
        #expect(rice.sourceLine.hasSuffix("not yet verified"))
        #expect(abs(rice.nutrients(grams: 200).kcal - 2 * 360 / 2.75) < 0.01)
    }

    @Test func recipeMatchScalesByCookedGrams() throws {
        let roti = try #require(MealDatabase.standard.match("roti"))
        let recipe = try #require(RecipeLibrary.recipe("roti"))
        let n = try #require(RecipeEngine.nutrition(recipe))
        #expect(abs(roti.nutrients(grams: n.cookedGramsPerServing).kcal - n.perServing.kcal) < 0.01)
        #expect(roti.unitGrams == 40)
        #expect(roti.sourceName == "FORM home recipe, ingredients from USDA FoodData Central")
    }

    @Test func labelValuesSayso() throws {
        #expect(try #require(MealDatabase.standard.match("paneer")).sourceName == "Typical pack label values")
        #expect(try #require(MealDatabase.standard.match("paneer bhurji")).sourceName.hasSuffix("and pack labels"))
    }

    @Test func singularHandlesCommonPlurals() {
        #expect(MealDatabase.singular("tomatoes") == "tomato")
        #expect(MealDatabase.singular("glasses") == "glass")
        #expect(MealDatabase.singular("eggs") == "egg")
        #expect(MealDatabase.singular("glass") == "glass")
        #expect(MealDatabase.singular("dal") == "dal")
    }

    // MARK: Review

    @Test func reviewDefaultsToDatabaseWhenMatched() throws {
        let rows = MealReview.items(from: MealEstimate(items: [item("Rice", amount: 200, kcal: 260),
                                                               item("Buttermilk", amount: 250, unit: .ml, kcal: 60)], note: nil))
        #expect(rows[0].choice == .database)
        #expect(rows[0].match != nil)
        #expect(rows[1].choice == .ai)
        #expect(rows[1].match == nil)
        #expect(rows[1].databaseNutrients == nil)
        #expect(rows[1].chosen?.kcal == 60)
    }

    @Test func editingTheAmountScalesBothValues() throws {
        var row = MealReviewItem(item("Rice", amount: 200, kcal: 260))
        let db200 = try #require(row.databaseNutrients).kcal
        row.amount = 100
        #expect(row.aiNutrients?.kcal == 130)
        #expect(abs(try #require(row.databaseNutrients).kcal - db200 / 2) < 0.01)
        row.choice = .ai
        #expect(row.chosen?.kcal == 130)
    }

    @Test func differenceIsFlaggedOnlyPastTwentyPercent() {
        #expect(MealReview.differenceText(ai: 100, database: 65) == "Database is 35% lower")
        #expect(MealReview.differenceText(ai: 100, database: 130) == "Database is 30% higher")
        #expect(MealReview.differenceText(ai: 100, database: 120) == nil)
        #expect(MealReview.differenceText(ai: 100, database: 81) == nil)
        #expect(MealReview.differenceText(ai: 0, database: 50) == nil)
    }

    @Test func totalsCompareOnlyItemsWithBothValues() throws {
        // Rice 200 g: database ≈ 262 kcal. AI says 400, so the database is about 35% lower.
        let rows = [MealReviewItem(item("Rice", amount: 200, kcal: 400)),
                    MealReviewItem(item("Buttermilk", amount: 250, unit: .ml, kcal: 60))]
        let t = MealReview.totals(rows)
        #expect(t.count == 2)
        #expect(t.matched == 1)
        #expect(t.ai?.kcal == 460)
        let db = try #require(rows[0].databaseNutrients).kcal
        #expect(abs(try #require(t.database).kcal - db) < 0.01)
        #expect(abs(t.chosen.kcal - (db + 60)) < 0.01)
        #expect(t.differenceText == "Database is 35% lower")
    }

    @Test func mealNameReadsNaturally() {
        let names = ["Roti", "Dal", "Rice", "Buttermilk"].map { MealReviewItem(item($0, amount: 100, kcal: 100)) }
        #expect(MealReview.mealName(Array(names.prefix(1))) == "Roti")
        #expect(MealReview.mealName(names) == "Roti, dal, rice and buttermilk")
        let many = names + ["Curd", "Pickle"].map { MealReviewItem(item($0, amount: 50, kcal: 50)) }
        #expect(MealReview.mealName(many) == "Roti, dal, rice and 3 more")
        #expect(MealReview.mealName([]) == "Meal")
    }

    // MARK: Database only

    @Test func databaseOnlySplitsAndReadsAmounts() throws {
        let rows = MealReview.databaseOnly(MealDescribing.example)
        #expect(rows.map(\.name) == ["Rotis", "Dal", "Rice", "Buttermilk"])
        #expect(rows[0].match?.kind == .recipe("roti"))
        #expect(rows[0].amount == 80)
        #expect(rows[0].portion == "2")
        #expect(rows[1].match?.kind == .recipe("moong-dal"))
        #expect(rows[1].amount == MealLogging.katoriGrams)
        #expect(rows[1].portion == "1 bowl")
        #expect(rows[1].amountNote == "Assumed 150 g a bowl. Change the grams if you know them.")
        #expect(rows[2].match?.kind == .food("rice-sona-masoori"))
        #expect(rows[3].match == nil)
        #expect(rows[3].chosen == nil)
        #expect(rows.allSatisfy { $0.ai == nil })
        #expect(MealReview.totals(rows).matched == 3)
    }

    @Test func databaseOnlySplitsWith() {
        let rows = MealReview.databaseOnly("rice with dal; 1 glass milk\nhalf a bowl of curd")
        #expect(rows.map { $0.match?.kind } == [.food("rice-sona-masoori"), .recipe("moong-dal"), .food("milk"), .food("curd")])
        #expect(rows[2].amount == 250)
        #expect(rows[3].amount == 75)
        #expect(MealReview.databaseOnly("idli with sambar").first?.match?.kind == .recipe("idli-sambar"))
    }

    @Test func databaseOnlyKeepsUnknownsWithoutValues() {
        let rows = MealReview.databaseOnly("a pizza and 3 eggs")
        #expect(rows.count == 2)
        #expect(rows[0].name == "Pizza")
        #expect(rows[0].match == nil)
        #expect(rows[1].amount == 150)
    }
}

struct MealDescribingAccuracyTests {
    @Test func inflatedCaloriesAreRecomputedFromMacros() throws {
        let json = #"{"items":[{"name":"Dal","portion":"1 bowl","amount":200,"unit":"g","kcal":600,"protein_g":12,"carbs_g":30,"fat_g":7,"confidence":"medium","assumption":"x"}],"note":null}"#
        let item = try #require(MealDescribing.decode(json)?.items.first)
        #expect(item.nutrients.kcal == 231) // 4*12 + 4*30 + 9*7
    }

    @Test func consistentCaloriesAreKept() throws {
        let json = #"{"items":[{"name":"Roti","portion":"2 rotis","amount":80,"unit":"g","kcal":240,"protein_g":7,"carbs_g":40,"fat_g":6,"confidence":"high","assumption":"x"}],"note":null}"#
        let item = try #require(MealDescribing.decode(json)?.items.first)
        #expect(item.nutrients.kcal == 240)
    }

    @Test func fallbackDatabaseFillsUnmatchedItems() {
        let match = MealDatabaseMatch(kind: .food("db-1"), basis: "Idli", sourceName: "USDA FoodData Central",
                                      verified: true, fdcIds: [1], per100g: Nutrients(kcal: 130, proteinG: 4, carbsG: 27, fatG: 0.5),
                                      unitGrams: 40)
        let rows = MealReview.databaseOnly("3 idli", fallback: { $0.lowercased().contains("idli") ? match : nil })
        #expect(rows.count == 1)
        #expect(rows.first?.match == match)
        #expect(rows.first?.amount == 120)
        #expect(rows.first?.choice == .database)
    }

    @Test func zeroAndOneAreNumbersNotBooleans() {
        let text = #"{"items":[{"name":"Basmati rice","portion":"1 cup","amount":200,"unit":"g","kcal":253,"protein_g":5,"carbs_g":56,"fat_g":1,"confidence":"high","assumption":""},{"name":"Black coffee","portion":"1 cup","amount":240,"unit":"ml","kcal":2,"protein_g":0,"carbs_g":0,"fat_g":0,"confidence":"high","assumption":""},{"name":"Odd","portion":"1","amount":100,"unit":"g","kcal":true,"protein_g":1,"carbs_g":1,"fat_g":1,"confidence":"low","assumption":""}],"note":null}"#
        let estimate = MealDescribing.decode(text)
        #expect(estimate?.items.map(\.name) == ["Basmati rice", "Black coffee"])
        #expect(estimate?.dropped == 1)
    }
}
