import Foundation
import Testing
@testable import FormCore

struct FoodValueMemoryTests {
    private let db = FoodValueMemory.Value(kcal: 332, protein: 10, carbs: 40, fat: 12)
    private func ai(_ kcal: Double) -> FoodValueMemory.Value { .init(kcal: kcal, protein: 12, carbs: 45, fat: 15) }

    @Test func threeAIPicksInARowSwapToTheirAverage() {
        var m = FoodValueMemory()
        #expect(m.record("food:a", pickedAI: true, ai: ai(400), database: db) == false)
        #expect(m.record("food:a", pickedAI: true, ai: ai(410), database: db) == false)
        #expect(m.yours("food:a") == nil)
        #expect(m.record("food:a", pickedAI: true, ai: ai(390), database: db) == true)
        #expect(m.yours("food:a")?.kcal == 400)
    }

    @Test func aDatabasePickStartsTheCountAgain() {
        var m = FoodValueMemory()
        m.record("k", pickedAI: true, ai: ai(400), database: db)
        m.record("k", pickedAI: true, ai: ai(400), database: db)
        m.record("k", pickedAI: false, ai: ai(400), database: db)
        m.record("k", pickedAI: true, ai: ai(400), database: db)
        m.record("k", pickedAI: true, ai: ai(400), database: db)
        #expect(m.yours("k") == nil)
        m.record("k", pickedAI: true, ai: ai(400), database: db)
        #expect(m.yours("k")?.kcal == 400)
    }

    @Test func keepingYourValueDoesNotRemoveIt_resetDoes() {
        var m = FoodValueMemory()
        for _ in 0..<3 { m.record("k", pickedAI: true, ai: ai(400), database: db) }
        m.record("k", pickedAI: false, ai: ai(500), database: db)
        #expect(m.yours("k")?.kcal == 400)
        m.reset("k")
        #expect(m.yours("k") == nil)
    }

    @Test func impossibleValuesAreNeverLearned() {
        var m = FoodValueMemory()
        for _ in 0..<4 { m.record("k", pickedAI: true, ai: ai(5000), database: db) }
        #expect(m.yours("k") == nil)
    }

    @Test func applyingScalesByTheDatabaseRatioAndKeepsMissingParts() {
        let mine = FoodValueMemory.Value(kcal: 400, protein: 12)
        let base = Nutrients(kcal: 664, proteinG: 20, carbsG: 80, fatG: 24)
        let out = mine.applied(to: base, reference: db)
        #expect(out.kcal == 800)
        #expect(out.proteinG == 24)
        #expect(out.carbsG == 80)
        #expect(out.fatG == 24)
    }
}

struct ScanKeepsAIValueTests {
    @Test func catalogFoodsCarryTheAIsOwnNumber() throws {
        let key = try #require(DirectScanPrompting.allowedKeys().first)
        let json = #"{"candidates":[{"name":"X","food_key":"\#(key)","grams_low":100,"grams_high":200,"preparation":"","confidence":0.8,"assumptions":[],"may_contain_hidden_fat":false,"kcal_per_100g":400,"protein_per_100g":11}],"clarifying_questions":[],"overall_confidence":0.8,"notes":""}"#
        let data = try #require(DirectScanPrompting.enrich(modelOutput: json))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let candidate = try #require((root["candidates"] as? [[String: Any]])?.first)
        #expect((candidate["ai_per_100g"] as? [String: Any])?["kcal"] as? Double == 400)
    }
}

struct OwnValueAndQuantityTests {
    @Test func aTypedValueIsUsedAtOnce() {
        var m = FoodValueMemory()
        m.set("food:roti", yours: .init(kcal: 250, protein: 8), database: .init(kcal: 299, protein: 7.8))
        #expect(m.yours("food:roti")?.kcal == 250)
        m.reset("food:roti")
        #expect(m.yours("food:roti") == nil)
    }

    @Test func impossibleTypedValuesAreRefused() {
        var m = FoodValueMemory()
        m.set("k", yours: .init(kcal: 5000), database: .init(kcal: 100))
        #expect(m.yours("k") == nil)
    }

    @Test func pieceGramsComeFromTheWordsOrTheDatabase() {
        let ai = MealEstimateItem(name: "Roti", portion: "2 rotis", amount: 80, unit: .g,
                                  nutrients: Nutrients(kcal: 240, proteinG: 7, carbsG: 40, fatG: 6), confidence: .high, assumption: "")
        let item = MealReviewItem(ai, database: MealDatabase(catalog: FoodCatalog(foods: []), recipes: []))
        #expect(item.pieceGrams == 40)
        #expect(item.quantity == 2)
        #expect(MealReviewItem.leadingCount("1/2 cup") == 0.5)
        #expect(MealReviewItem.leadingCount("a bowl") == 1)
        #expect(MealReviewItem.leadingCount("some rice") == nil)
    }

    @Test func theirCountStaysAndAWeightHasNoPieces() {
        func item(_ portion: String, _ amount: Double) -> MealReviewItem {
            MealReviewItem(MealEstimateItem(name: "Roti", portion: portion, amount: amount, unit: .g,
                                            nutrients: Nutrients(kcal: 400, proteinG: 12, carbsG: 76, fatG: 5),
                                            confidence: .medium, assumption: ""))
        }
        // Even where the database has its own roti weight, 4 rotis stay 4.
        #expect(item("4 rotis", 140).pieceGrams == 35)
        #expect(item("4 rotis", 140).quantity == 4)
        #expect(item("100 g", 100).pieceGrams == nil)
        #expect(MealReviewItem.isMeasure("250 ml") && MealReviewItem.isMeasure("100g"))
        #expect(!MealReviewItem.isMeasure("1 bowl") && !MealReviewItem.isMeasure("4 rotis"))
    }
}
