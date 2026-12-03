import Testing
@testable import FormCore

@Suite("Split a logged dish into ingredients")
struct RecipeUnpackTests {
    @Test func oneServingIsItsShare() throws {
        let recipe = try #require(RecipeLibrary.all.first { $0.servings >= 2 && $0.ingredients.count >= 2 })
        let share = try #require(RecipeEngine.share(of: recipe, servings: 1, cookedGrams: nil))
        #expect(abs(share - 1 / recipe.servings) < 0.0001)
        let parts = RecipeEngine.unpack(recipe, share: share)
        #expect(!parts.isEmpty)
        let whole = try #require(RecipeEngine.nutrition(recipe))
        let sum = parts.reduce(0) { $0 + $1.nutrients.kcal }
        #expect(abs(sum - whole.perServing.kcal) < 2) // the parts add up to the serving
    }

    @Test func refusesNoShare() throws {
        let recipe = try #require(RecipeLibrary.all.first)
        #expect(RecipeEngine.unpack(recipe, share: 0).isEmpty)
        #expect(RecipeEngine.share(of: recipe, servings: nil, cookedGrams: nil) == nil)
    }
}
