import Foundation
import Testing
@testable import FormCore

/// repo/prompts, found from this file: Tests/FormCoreTests → FormCore → Packages → ios → repo.
private let promptsDir: URL = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<6 { url.deleteLastPathComponent() }
    return url.appending(path: "prompts")
}()

private let schemaFile = promptsDir.appending(path: "coach_reply.schema.json")
private let hasSchema = FileManager.default.fileExists(atPath: schemaFile.path)

@Suite("Coach reply")
struct CoachReplyTests {
    @Test(.enabled(if: hasSchema)) func bundledSchemaMatchesFile() throws {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: schemaFile)) as? NSDictionary
        let bundled = try JSONSerialization.jsonObject(with: Data(CoachReplySchema.json.utf8)) as? NSDictionary
        #expect(file != nil)
        #expect(file == bundled)
        #expect(file?["version"] as? Int == CoachReplySchema.version)
        #expect(file?["name"] as? String == CoachReplySchema.toolName)
    }

    @Test func toolIsStrictFunction() {
        let tool = CoachReplySchema.tool()
        #expect(tool["type"] as? String == "function")
        #expect(tool["strict"] as? Bool == true)
        let params = tool["parameters"] as? [String: Any]
        #expect((params?["required"] as? [String]) == ["blocks"])
    }

    @Test func schemaFoodKeysMatchArt() throws {
        let root = try #require(try JSONSerialization.jsonObject(with: Data(CoachReplySchema.json.utf8)) as? [String: Any])
        let blocks = ((root["parameters"] as? [String: Any])?["properties"] as? [String: Any])?["blocks"] as? [String: Any]
        let variants = try #require((blocks?["items"] as? [String: Any])?["anyOf"] as? [[String: Any]])
        let types = variants.compactMap { (($0["properties"] as? [String: Any])?["type"] as? [String: Any])?["enum"] as? [String] }.flatMap { $0 }
        #expect(types == ["text", "metric", "chart", "meal", "plan", "choices", "action", "warning", "follow_ups", "recipe"])
        let meal = try #require(variants.first { ((($0["properties"] as? [String: Any])?["type"] as? [String: Any])?["enum"] as? [String]) == ["meal"] })
        let item = (((meal["properties"] as? [String: Any])?["items"] as? [String: Any])?["items"] as? [String: Any])?["properties"] as? [String: Any]
        let keys = ((item?["food_key"] as? [String: Any])?["enum"] as? [Any])?.compactMap { $0 as? String }
        #expect(Set(keys ?? []) == Set(CoachFoodArt.keys))
        #expect(keys?.count == CoachFoodArt.keys.count)
        #expect(CoachFoodArt.keys.count == 43)
    }

    @Test func decodesEveryKindAndSkipsUnknown() {
        let json = """
        {"blocks":[
         {"type":"text","markdown":"**Nice** work"},
         {"type":"metric","title":"Steps today","value":6240,"unit":"steps","goal":8000,"caption":null,"provenance":"measured","pastel":"lemon"},
         {"type":"chart","title":"Steps","kind":"bar","unit":"steps","points":[{"label":"Mon","value":8200},{"label":"Tue","value":null}],"goal":8000,"caption":null,"provenance":"measured"},
         {"type":"meal","title":"Dal rice","items":[{"name":"Dal","food_key":"dal","grams_low":150,"grams_high":200}],"kcal_low":520,"kcal_high":410,"protein_g":18,"carbs_g":null,"fat_g":null,"confidence":1.7,"questions":["Any ghee?"]},
         {"type":"plan","title":"Tonight","steps":[{"title":"Walk 10 min","detail":null}]},
         {"type":"choices","prompt":"Which fits?","options":[{"label":"Walk","reply":"I'll walk"},{"label":"Rest","reply":"I'll rest"}]},
         {"type":"action","kind":"log_water","title":"Log 250 ml","tracker":"water","amount":250},
         {"type":"proposal","proposal_id":"p1"},
         {"type":"warning","text":"Call emergency services now.","urgent":true},
         {"type":"follow_ups","items":["What about dinner?",""]},
         {"type":"hologram","x":1},
         {"type":"metric","title":42},
         {"type":"chart","title":"Empty","kind":"bar","unit":"steps","points":[{"label":"Mon","value":null}],"goal":null,"caption":null,"provenance":"missing"}
        ]}
        """
        let blocks = CoachBlock.list(from: Data(json.utf8))
        #expect(blocks.map(\.typeName) == ["text", "metric", "chart", "meal", "plan", "choices", "action", "proposal", "warning", "follow_ups"])
        if case .meal(let meal) = blocks[3] {
            #expect(meal.kcalLow == 410 && meal.kcalHigh == 520) // swapped into order
            #expect(meal.confidence == 1)                         // clamped
            #expect(meal.artKey == "dal")
        } else { Issue.record("meal missing") }
        if case .followUps(let items) = blocks[9] { #expect(items == ["What about dinner?"]) }
        if case .action(let action) = blocks[6] { #expect(action.kind == .logWater && action.amount == 250) }
    }

    @Test func garbageDecodesToNothing() {
        #expect(CoachBlock.list(from: Data("not json".utf8)).isEmpty)
        #expect(CoachBlock.list(fromArguments: #"{"blocks":"nope"}"#).isEmpty)
    }

    @Test func roundTripsThroughJSON() throws {
        let blocks: [CoachBlock] = [
            .text("Hi"), .metric(.init(title: "Water", value: 750, unit: "ml", provenance: .measured, pastel: "sky")),
            .meal(.init(title: "Oats", items: [.init(name: "Oats", foodKey: "oats", gramsLow: 40, gramsHigh: 60)], kcalLow: 150, kcalHigh: 230)),
            .proposal(id: "abc"), .followUps(["Next?"]),
            .action(.init(kind: .openTracker, title: "Open sleep", tracker: "sleep")),
        ]
        let data = try JSONEncoder().encode(blocks)
        #expect(CoachBlock.list(from: data) == blocks)
    }

    @Test func foodArtMatchesWordStarts() {
        #expect(CoachFoodArt.match("Masala dosa") == "dosa")
        #expect(CoachFoodArt.match("Chapati with curry") == "curry")
        #expect(CoachFoodArt.match("Chapati curry") == "chapati-curry")
        #expect(CoachFoodArt.match("Grilled steak") == nil) // not "tea"
        #expect(CoachFoodArt.match("Masala chai") == "chai")
        #expect(CoachFoodArt.match("Greek yogurt bowl") == "yogurt-bowl")
        #expect(CoachFoodArt.match("Two boiled eggs") == "egg")
        #expect(CoachFoodArt.match("Plain chapati") == "roti")
    }

    @Test func transcriptEchoesCards() {
        let text = CoachBlock.transcript([
            .text("ignored"), .metric(.init(title: "Steps today", value: 6240, unit: "steps")),
            .choices(.init(prompt: "Walk or rest?", options: [.init(label: "Walk", reply: "walk"), .init(label: "Rest", reply: "rest")])),
            .meal(.init(title: "Dal rice", items: [], kcalLow: 410, kcalHigh: 520.5)),
        ])
        #expect(text == "[card] Steps today: 6240 steps\n[question] Walk or rest? options: Walk | Rest\n[meal] Dal rice, 410-520.5 kcal, not logged yet")
    }
}
