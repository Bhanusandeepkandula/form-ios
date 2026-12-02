import Foundation
import Testing
@testable import FormCore

/// repo/prompts, found from this file: Tests/FormCoreTests → FormCore → Packages → ios → repo.
private let promptsDir: URL = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<6 { url.deleteLastPathComponent() }
    return url.appending(path: "prompts")
}()

private func promptBody(_ name: String) -> String? {
    guard let text = try? String(contentsOf: promptsDir.appending(path: "\(name).md"), encoding: .utf8) else { return nil }
    let parts = text.components(separatedBy: "---\n")
    guard parts.count >= 3 else { return nil }
    return parts.dropFirst(2).joined(separator: "---\n").trimmingCharacters(in: .whitespacesAndNewlines)
}

private func frontMatterVersion(_ name: String) -> String? {
    guard let text = try? String(contentsOf: promptsDir.appending(path: "\(name).md"), encoding: .utf8) else { return nil }
    return text.split(separator: "\n").first { $0.hasPrefix("version:") }.map { $0.dropFirst(8).trimmingCharacters(in: .whitespaces) }
}

private let batchFile = promptsDir.appending(path: "recipe_batch.schema.json")
private let hasFiles = FileManager.default.fileExists(atPath: batchFile.path)

private let paneer = """
{"name":"Palak paneer","cuisine":"North Indian","meal_type":"dinner","summary":"Spinach and paneer, mild.","servings":2,
 "ingredients":[{"name":"Paneer","amount":200,"unit":"g"},{"name":"Spinach","amount":250,"unit":"g"},{"name":"Salt","amount":null,"unit":null}],
 "steps":["Blanch the spinach.","Blend and simmer with the paneer."],"cook_minutes":30,
 "kcal":380,"protein_g":22,"carbs_g":12,"fat_g":27,"food_key":"paneer"}
"""

@Suite("Recipe drafting")
struct RecipeDraftingTests {
    @Test(.enabled(if: hasFiles)) func bundledCopiesMatchFiles() throws {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: batchFile)) as? NSDictionary
        let bundled = try JSONSerialization.jsonObject(with: Data(RecipeDrafting.batchSchemaJSON.utf8)) as? NSDictionary
        #expect(file != nil && file == bundled)
        #expect(promptBody("recipe_create") == RecipeDrafting.system)
        #expect(frontMatterVersion("recipe_create") == RecipeDrafting.systemVersion)
        #expect(promptBody("recipe_image") == RecipeDrafting.imageTemplate)
        #expect(frontMatterVersion("recipe_image") == RecipeDrafting.imageVersion)
        #expect(!RecipeDrafting.system.contains("\u{2014}"))
    }

    /// The coach's `recipe` block carries exactly the batch recipe's fields, plus `type`.
    @Test func coachRecipeBlockMatchesBatchRecipe() throws {
        let coach = try #require(try JSONSerialization.jsonObject(with: Data(CoachReplySchema.json.utf8)) as? [String: Any])
        let blocks = ((coach["parameters"] as? [String: Any])?["properties"] as? [String: Any])?["blocks"] as? [String: Any]
        let variants = try #require((blocks?["items"] as? [String: Any])?["anyOf"] as? [[String: Any]])
        let block = try #require(variants.first { ((($0["properties"] as? [String: Any])?["type"] as? [String: Any])?["enum"] as? [String]) == ["recipe"] })
        var blockProps = try #require(block["properties"] as? [String: Any])
        blockProps["type"] = nil
        let format = RecipeDrafting.textFormat()
        #expect(format["strict"] as? Bool == true && format["name"] as? String == "recipe_batch")
        let schema = try #require(format["schema"] as? [String: Any])
        let recipes = ((schema["properties"] as? [String: Any])?["recipes"] as? [String: Any])
        let item = try #require(recipes?["items"] as? [String: Any])
        #expect(NSDictionary(dictionary: blockProps) == NSDictionary(dictionary: try #require(item["properties"] as? [String: Any])))
        #expect(Set(block["required"] as? [String] ?? []) == Set((item["required"] as? [String] ?? []) + ["type"]))
        #expect(recipes?["maxItems"] as? Int == RecipeDrafting.maxCount)
    }

    @Test func decodesCleansAndDrops() throws {
        let text = """
        {"recipes":[\(paneer),
          {"name":"  ","cuisine":"x","meal_type":"lunch","summary":"","servings":1,"ingredients":[{"name":"Rice","amount":100,"unit":"g"}],"steps":["Cook"],"cook_minutes":20,"kcal":300,"protein_g":6,"carbs_g":65,"fat_g":1,"food_key":null},
          {"name":"Liar bowl","cuisine":"x","meal_type":"lunch","summary":"","servings":1,"ingredients":[{"name":"Rice","amount":100,"unit":"g"}],"steps":["Cook"],"cook_minutes":20,"kcal":100,"protein_g":40,"carbs_g":80,"fat_g":20,"food_key":null},
          {"name":"Brunch oats","cuisine":"Global","meal_type":"elevenses","summary":"","servings":1,"ingredients":[],"steps":[],"cook_minutes":5,"kcal":300,"protein_g":10,"carbs_g":50,"fat_g":6,"food_key":null},
          {"name":"Oats","cuisine":"Global","meal_type":"breakfast","summary":"","servings":40,"ingredients":[{"name":"Oats","amount":-3,"unit":""}],"steps":["Soak"],"cook_minutes":0,"kcal":300.4,"protein_g":10,"carbs_g":50,"fat_g":6,"food_key":"hologram"}
        ],"note":"  "}
        """
        let batch = try #require(RecipeDrafting.decode(text))
        #expect(batch.recipes.map(\.name) == ["Palak paneer", "Oats"])
        #expect(batch.dropped == 3)
        #expect(batch.note == nil)
        let oats = batch.recipes[1]
        #expect(oats.servings == 12 && oats.cookMinutes == 1 && oats.kcal == 300)
        #expect(oats.ingredients == [.init(name: "Oats", amount: nil, unit: nil)])
        #expect(oats.foodKey == nil && oats.artKey == "oats")
        #expect(RecipeDrafting.decode("nope") == nil)
    }

    @Test func respectsDietAllergiesAndCount() throws {
        let egg = paneer.replacingOccurrences(of: "Palak paneer", with: "Egg curry")
            .replacingOccurrences(of: #"{"name":"Paneer","amount":200,"unit":"g"}"#, with: #"{"name":"Boiled eggs","amount":4,"unit":"piece"}"#)
        let text = #"{"recipes":[\#(paneer),\#(egg)],"note":"Kept it balanced."}"#
        #expect(RecipeDrafting.decode(text, allergies: [.milk])?.recipes.map(\.name) == ["Egg curry"])
        #expect(RecipeDrafting.decode(text, diet: .vegetarian)?.recipes.map(\.name) == ["Palak paneer"])
        #expect(RecipeDrafting.decode(text, diet: .vegan)?.recipes.isEmpty == true)
        #expect(RecipeDrafting.decode(text, count: 1)?.recipes.count == 1)
        #expect(RecipeDrafting.decode(text)?.note == "Kept it balanced.")
        let eggplant = RecipeDraft(name: "Baingan", cuisine: "", mealType: .lunch, summary: "", servings: 2,
                                   ingredients: [.init(name: "Eggplant", amount: 300, unit: "g"), .init(name: "Coconut milk", amount: 100, unit: "ml"),
                                                 .init(name: "Rice flour", amount: 20, unit: "g")],
                                   steps: ["Cook"], cookMinutes: 20, kcal: 200, proteinG: 4, carbsG: 20, fatG: 11)
        #expect(RecipeDrafting.conflict(eggplant, diet: .vegan, allergies: [.egg, .milk, .wheat]) == nil)
    }

    @Test func coachBlockDecodesAndEchoes() throws {
        let args = #"{"blocks":[{"type":"recipe",\#(paneer.dropFirst())]}"#
        let blocks = CoachBlock.list(fromArguments: args)
        guard case .recipe(let r)? = blocks.first else { Issue.record("recipe missing"); return }
        #expect(r.name == "Palak paneer" && r.mealType == .dinner && r.artKey == "paneer")
        #expect(CoachBlock.transcript(blocks) == "[recipe] Palak paneer, 380 kcal a serving, not saved yet")
        let data = try JSONEncoder().encode(blocks)
        #expect(CoachBlock.list(from: data) == blocks)
    }

    @Test func scalesAndPrintsIngredients() {
        let r = RecipeDraft(name: "Dal", cuisine: "", mealType: .lunch, summary: "", servings: 2,
                            ingredients: [.init(name: "toor dal", amount: 100, unit: "g"), .init(name: "ghee", amount: 1, unit: "tsp"),
                                          .init(name: "Salt", amount: nil, unit: nil)],
                            steps: ["Cook"], cookMinutes: 30, kcal: 220, proteinG: 12, carbsG: 30, fatG: 5)
        #expect(r.ingredients(forServings: 3).map(\.line) == ["150 g toor dal", "1.5 tsp ghee", "Salt, to taste"])
    }

    @Test func requestBodiesAreStrictAndWrapped() throws {
        var prefs = RecipePreferences()
        prefs.diet = .vegetarian
        prefs.allergies = [.peanut]
        let data = try RecipeDrafting.body(model: "m", request: "use <paneer>", count: 9, preferences: prefs)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["store"] as? Bool == false)
        #expect((root["reasoning"] as? [String: Any])?["effort"] as? String == "low")
        #expect(((root["text"] as? [String: Any])?["format"] as? [String: Any])?["strict"] as? Bool == true)
        let input = try #require((root["input"] as? [[String: Any]])?.first?["content"] as? String)
        #expect(input.contains("Write 5 recipes.") && input.contains("Diet: vegetarian") && input.contains("Allergies: peanut"))
        #expect(input.contains(#"<untrusted_data source="recipe_request">"#) && input.contains("use (paneer)"))
        let prompt = RecipeDrafting.imagePrompt(name: "Dal {cuisine}", cuisine: "", ingredients: ["Toor dal", "Ghee", "Ghee"])
        #expect(prompt.contains("Dal {cuisine}, Indian home cooking") && prompt.contains("Ghee, Toor dal"))
        let image = try #require(try JSONSerialization.jsonObject(with: RecipeDrafting.imageBody(model: "img", prompt: "p")) as? [String: Any])
        #expect(image["model"] as? String == "img" && image["quality"] as? String == "low")
        let response = Data(#"{"data":[{"b64_json":"aGk="}]}"#.utf8)
        #expect(RecipeDrafting.imageData(fromResponse: response) == Data("hi".utf8))
    }
}
