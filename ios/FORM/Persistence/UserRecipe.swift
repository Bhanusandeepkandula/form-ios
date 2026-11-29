import Foundation
import SwiftData
import FormCore

/// A recipe the person saved from the coach or from Create with AI. Nutrition is per serving and
/// always an estimate (the model's, not FORM's catalog). Ingredient amounts are for `servings`.
@Model
final class UserRecipe {
    enum Source: String, Codable, Sendable {
        case ai, coach
        var title: String { self == .ai ? "Made with AI" : "From the coach" }
    }

    @Attribute(.unique) var id: UUID
    var name: String
    var cuisine: String
    var mealTypeRaw: String
    var summary: String
    var servings: Int
    /// JSON `[RecipeDraft.Ingredient]`, for all servings.
    var ingredientsData: Data
    var steps: [String]
    var cookMinutes: Int
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    /// Always true: the numbers are the model's estimate.
    var isEstimate: Bool
    var sourceRaw: String
    var foodKey: String?
    /// A file in `RecipeImageStore`, or nil while there is no AI image.
    var imageFileName: String?
    var createdAt: Date
    var isDemo: Bool

    init(_ draft: RecipeDraft, source: Source, isDemo: Bool, id: UUID = UUID(), createdAt: Date = .now) {
        self.id = id
        name = draft.name
        cuisine = draft.cuisine
        mealTypeRaw = draft.mealType.rawValue
        summary = draft.summary
        servings = draft.servings
        ingredientsData = (try? JSONEncoder().encode(draft.ingredients)) ?? Data("[]".utf8)
        steps = draft.steps
        cookMinutes = draft.cookMinutes
        kcal = draft.kcal
        proteinG = draft.proteinG
        carbsG = draft.carbsG
        fatG = draft.fatG
        isEstimate = true
        sourceRaw = source.rawValue
        foodKey = draft.foodKey
        imageFileName = nil
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    var source: Source { Source(rawValue: sourceRaw) ?? .ai }
    var mealType: MealSlot { MealSlot(rawValue: mealTypeRaw) ?? .lunch }

    var ingredients: [RecipeDraft.Ingredient] {
        get { (try? JSONDecoder().decode([RecipeDraft.Ingredient].self, from: ingredientsData)) ?? [] }
        set { ingredientsData = (try? JSONEncoder().encode(newValue)) ?? ingredientsData }
    }

    var perServing: Nutrients { Nutrients(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG) }

    /// Back to the shared shape, for art matching, scaling and image prompts.
    var draft: RecipeDraft {
        RecipeDraft(name: name, cuisine: cuisine, mealType: mealType, summary: summary, servings: servings, ingredients: ingredients,
                    steps: steps, cookMinutes: cookMinutes, kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG, foodKey: foodKey)
    }

    /// Changes the servings and scales every ingredient with it. Per-serving nutrition stays.
    func setServings(_ target: Int) {
        let t = min(max(target, 1), 12)
        guard t != servings else { return }
        ingredients = draft.ingredients(forServings: t)
        servings = t
    }
}

/// AI recipe photos on this iPhone: Application Support/RecipeImages, one file per recipe,
/// excluded from backup. Deleting a recipe deletes its photo.
enum RecipeImageStore {
    static var directory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appending(path: "RecipeImages", directoryHint: .isDirectory)
    }

    static func url(_ fileName: String) -> URL { directory.appending(path: fileName) }

    /// Writes the image and returns its file name.
    static func save(_ data: Data, for id: UUID, ext: String = "webp") throws -> String {
        var dir = directory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        let name = "\(id.uuidString).\(ext)"
        try data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return name
    }

    static func data(_ fileName: String?) -> Data? {
        guard let fileName else { return nil }
        return try? Data(contentsOf: url(fileName))
    }

    static func delete(_ fileName: String?) {
        guard let fileName else { return }
        try? FileManager.default.removeItem(at: url(fileName))
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
