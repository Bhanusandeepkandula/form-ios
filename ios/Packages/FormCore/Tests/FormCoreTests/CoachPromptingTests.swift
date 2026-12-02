import Foundation
import Testing
@testable import FormCore

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func day(_ d: Int) -> Date { utc.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12))! }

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

private let hasPrompts = FileManager.default.fileExists(atPath: promptsDir.appending(path: "coach_direct.md").path)

private func json(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

@Suite("Coach prompting")
struct CoachPromptingTests {
    // MARK: Prompts stay in step with prompts/

    @Test(.enabled(if: hasPrompts)) func directPromptMatchesFile() throws {
        let body = try #require(promptBody("coach_direct"))
        #expect(body == CoachPrompts.directSystem)
    }

    @Test(.enabled(if: hasPrompts)) func directPromptKeepsServerPersona() throws {
        let body = try #require(promptBody("coach_system"))
        let persona = try #require(body.components(separatedBy: "\n\n").first)
        #expect(CoachPrompts.directSystem.hasPrefix(persona))
    }

    @Test(.enabled(if: hasPrompts)) func scanPromptMatchesFile() throws {
        let body = try #require(promptBody("meal_scan"))
        #expect(body == CoachPrompts.mealScan)
    }

    @Test func promptsAvoidEmDashes() {
        #expect(!CoachPrompts.directSystem.contains("\u{2014}"))
        #expect(!CoachPrompts.mealScanDirectAddendum.contains("\u{2014}"))
    }

    // MARK: Models

    @Test func modelResolvesToOfferedIDs() {
        #expect(OpenAIModelChoice.resolve(nil) == OpenAIModelChoice.defaultID)
        #expect(OpenAIModelChoice.resolve("gpt-6-luna") == OpenAIModelChoice.liteID)
        #expect(OpenAIModelChoice.resolve("gpt-6.2-astra") == OpenAIModelChoice.defaultID) // v1 choice, no longer offered
        #expect(OpenAIModelChoice.options.map(\.title) == ["Standard", "Lite"])
        #expect(OpenAIModelChoice.resolve("made-up") == OpenAIModelChoice.defaultID)
        #expect(OpenAIModelChoice.options.contains { $0.id == OpenAIModelChoice.defaultID })
    }

    // MARK: Key format

    @Test func keyNormalizeStripsPasteNoise() {
        #expect(OpenAIKeyFormat.normalize("  sk-test-abc\n") == "sk-test-abc")
        #expect(OpenAIKeyFormat.normalize("\"sk-test-abc\"") == "sk-test-abc")
        #expect(OpenAIKeyFormat.normalize("Bearer sk-test-abc") == "sk-test-abc")
    }

    @Test func keyFormatChecks() {
        let good = "sk-test-" + String(repeating: "a", count: 32)
        #expect(OpenAIKeyFormat.problem(good) == nil)
        #expect(OpenAIKeyFormat.problem("") == .empty)
        #expect(OpenAIKeyFormat.problem("pk-" + String(repeating: "a", count: 32)) == .prefix)
        #expect(OpenAIKeyFormat.problem("sk-short") == .length)
        #expect(OpenAIKeyFormat.problem("sk-test-" + String(repeating: "a", count: 20) + " b") == .characters)
        #expect(OpenAIKeyFormat.problem("sk-test-" + String(repeating: "é", count: 20)) == .characters)
    }

    @Test func keyMaskShowsOnlyLastFour() {
        let key = "sk-test-secretsecretsecret1234wxyz"
        let masked = OpenAIKeyFormat.mask(key)
        #expect(masked == "sk-…wxyz")
        #expect(!masked.contains("secret"))
        #expect(OpenAIKeyFormat.mask("sk-1") == "sk-…")
    }

    // MARK: Context

    private func fullContext(_ sharing: CoachContext.Sharing) -> CoachContext {
        CoachContext(sharing: sharing, today: day(29), ageYears: 26, sex: "male", heightCm: 183, weightKg: 68,
                     activity: "light", diet: "nonVegetarian", allergies: ["peanut"], constraints: ["kidney disease, clinician sets protein"],
                     calories: ValueRange(2100, 2300), protein: ValueRange(110, 140), milestoneKg: 64.6,
                     stepGoal: 8000, waterGoalMl: 2400, plannedToday: ["Workout planned: Upper body, 40 min"],
                     eatenKcal: 1240.4, estimatedKcal: 300, plannedKcal: 600, eatenProteinG: 81.6, mealsLogged: 2,
                     kcalDays: [DatedValue(date: day(28), value: 2150), DatedValue(date: day(29), value: 1240)],
                     waterDays: [DatedValue(date: day(29), value: 750)],
                     steps: [DatedValue(date: day(28), value: 8200), DatedValue(date: day(29), value: 4100)],
                     exerciseMinutes: [DatedValue(date: day(27), value: 35)],
                     sleepHours: [DatedValue(date: day(29), value: 6.75)],
                     weightsKg: [DatedValue(date: day(27), value: 68.4)])
    }

    @Test func contextIncludesEverythingWhenShared() {
        let text = fullContext(.init(profile: true, nutrition: true, health: true)).rendered(calendar: utc)
        #expect(text.hasPrefix("<app_data"))
        #expect(text.hasSuffix("</app_data>"))
        #expect(text.contains("date=\"2026-11-29\""))
        #expect(text.contains("age 26"))
        #expect(text.contains("energy 2100-2300 kcal a day"))
        #expect(text.contains("protein 110-140 g a day"))
        #expect(text.contains("Goals: steps 8000 a day, water 2400 ml a day"))
        #expect(text.contains("Planned today (not done yet): Workout planned: Upper body, 40 min"))
        #expect(text.contains("Safety: kidney disease"))
        #expect(text.contains("Allergies: peanut"))
        #expect(text.contains("eaten 1240 kcal (300 of it estimated), protein 82 g, 2 meals logged, still planned 600 kcal"))
        #expect(text.contains("Steps (Apple Health, measured): today 4100; last 7 days 2026-11-23 -;"))
        #expect(text.contains("2026-11-28 8200; 2026-11-29 4100"))
        #expect(text.contains("Steps (Apple Health, measured), last 28 days: average 6150 on 2 days with data"))
        #expect(text.contains("Water ml (logged in FORM, measured): today 750"))
        #expect(text.contains("Exercise minutes (completed workouts logged in FORM): today -"))
        #expect(text.contains("total 35 over 1 days with data"))
        #expect(text.contains("Sleep hours (Apple Health or logged in FORM, by wake day): today 6.8"))
        #expect(text.contains("2026-11-27 68.4"))
        #expect(text.contains("Weight trend: not enough weigh-ins yet"))
    }

    @Test func contextDropsEverythingNotShared() {
        let text = fullContext(.none).rendered(calendar: utc)
        for leaked in ["age", "2100", "peanut", "kidney", "1240", "8200", "68.4", "183", "750", "6.8", "Upper body", "8000"] {
            #expect(!text.contains(leaked), "\(leaked) leaked without consent")
        }
        #expect(text.contains("Profile, targets and goals: not shared"))
        #expect(text.contains("Food and water logs: not shared"))
        #expect(text.contains("Steps, exercise, sleep and weight: not shared"))
    }

    @Test func contextGatesEachCategoryOnItsOwn() {
        let nutritionOnly = fullContext(.init(profile: false, nutrition: true, health: false)).rendered(calendar: utc)
        #expect(nutritionOnly.contains("eaten 1240 kcal"))
        #expect(nutritionOnly.contains("Water ml"))
        #expect(!nutritionOnly.contains("2100-2300"))
        #expect(!nutritionOnly.contains("8200"))
        #expect(!nutritionOnly.contains("Sleep hours"))

        let healthOnly = fullContext(.init(profile: false, nutrition: false, health: true)).rendered(calendar: utc)
        #expect(healthOnly.contains("8200"))
        #expect(!healthOnly.contains("1240"))
        #expect(!healthOnly.contains("peanut"))
    }

    @Test func contextSaysWhenNothingIsLogged() {
        let empty = CoachContext(sharing: .init(profile: true, nutrition: true, health: true), today: day(29), isSampleData: true)
        let text = empty.rendered(calendar: utc)
        #expect(text.contains("Food today (logged in FORM): nothing logged yet"))
        #expect(text.contains("not available, profile incomplete"))
        #expect(text.contains("Steps (Apple Health, measured): no data in the last 28 days"))
        #expect(text.contains("Sample data: yes"))
        #expect(!text.contains("Goals:"))
    }

    @Test func contextWeightTrendNeedsEnoughWeighIns() {
        let weights = (2...29).map { DatedValue(date: day($0), value: 80 - Double($0) * 0.05) }
        let text = CoachContext(sharing: .init(profile: false, nutrition: false, health: true), today: day(29), weightsKg: weights)
            .rendered(calendar: utc)
        #expect(text.contains("Weight trend (estimate): 7-day average"))
        #expect(text.contains("-0.35 kg a week over 28 days"))
    }

    @Test func dailyTotalsSumPerDay() {
        let entries = [DatedValue(date: day(28), value: 250), DatedValue(date: day(29), value: 250),
                       DatedValue(date: day(29).addingTimeInterval(3600), value: 500)]
        let totals = CoachContext.dailyTotals(entries, calendar: utc)
        #expect(totals.map(\.value) == [250, 750])
    }

    @Test func lastDaysKeepsAWeekEndingToday() {
        let series = (15...30).map { DatedValue(date: day($0), value: Double($0)) }
        let week = CoachContext.lastDays(series, days: 7, today: day(29), calendar: utc)
        #expect(week.map(\.value) == [23, 24, 25, 26, 27, 28, 29])
    }

    @Test func instructionsAppendContext() {
        let text = CoachPrompts.instructions(context: CoachContext(sharing: .none, today: day(29)))
        #expect(text.hasPrefix(CoachPrompts.directSystem))
        #expect(text.contains("<app_data"))
    }

    // MARK: Responses API

    @Test func chatBodyIsStatelessStreamAndTrimsHistory() throws {
        var history = (0..<30).map { OpenAIResponses.Turn(role: $0.isMultiple(of: 2) ? .user : .assistant, text: "m\($0)") }
        history.append(.init(role: .assistant, text: "  "))
        history.append(.init(role: .user, text: String(repeating: "x", count: 5000)))
        let body = json(try OpenAIResponses.chatBody(model: "gpt-6.2-sol", instructions: "be kind", history: history))
        #expect(body["model"] as? String == "gpt-6.2-sol")
        #expect(body["stream"] as? Bool == true)
        #expect((body["reasoning"] as? [String: Any])?["effort"] as? String == "low")
        #expect(body["store"] as? Bool == false)
        #expect(body["instructions"] as? String == "be kind")
        let input = try #require(body["input"] as? [[String: Any]])
        #expect(input.count == OpenAIResponses.maxHistory)
        #expect((input.last?["content"] as? String)?.count == OpenAIResponses.maxTurnCharacters)
        #expect(input.last?["role"] as? String == "user")
        let tools = try #require(body["tools"] as? [[String: Any]])
        #expect(tools.first?["name"] as? String == "show_blocks")
        #expect(body["tool_choice"] as? String == "auto")
        let forced = json(try OpenAIResponses.chatBody(model: "m", instructions: "i", history: history, requireCards: true))
        #expect((forced["tool_choice"] as? [String: Any])?["name"] as? String == "show_blocks")
        #expect(tools.first?["strict"] as? Bool == true)
    }

    @Test func recipeRequestsAreSpottedTyposIncluded() {
        for text in ["Give a recepi for the above ingredients", "chicken recipe please", "recice with paneer",
                     "How do I make dal tadka?", "any reciepe for oats"] {
            #expect(OpenAIResponses.asksForRecipe(text), "\(text)")
        }
        for text in ["How many steps today?", "I ate rice and dal", "Plan my week"] {
            #expect(!OpenAIResponses.asksForRecipe(text), "\(text)")
        }
    }

    @Test func streamEventsDecode() {
        #expect(ResponsesStreamEvent.decode(event: "response.output_text.delta",
                                            data: #"{"type":"response.output_text.delta","delta":"Hi"}"#) == .delta("Hi"))
        #expect(ResponsesStreamEvent.decode(event: "message",
                                            data: #"{"type":"response.output_text.delta","delta":" there"}"#) == .delta(" there"))
        let completed = #"{"type":"response.completed","response":{"status":"completed","output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"Hi there"}]}]}}"#
        #expect(ResponsesStreamEvent.decode(event: "response.completed", data: completed) == .completed(text: "Hi there"))
        #expect(ResponsesStreamEvent.decode(event: "error", data: #"{"type":"error","code":"insufficient_quota","message":"x"}"#)
                == .failed(code: "insufficient_quota"))
        #expect(ResponsesStreamEvent.decode(event: "response.failed",
                                            data: #"{"response":{"error":{"code":"server_error"}}}"#) == .failed(code: "server_error"))
        #expect(ResponsesStreamEvent.decode(event: "response.created", data: "{}") == .ignored)
        let call = #"{"type":"response.output_item.done","item":{"type":"function_call","name":"show_blocks","call_id":"c1","arguments":"{\"blocks\":[{\"type\":\"text\",\"markdown\":\"Hi\"}]}"}}"#
        #expect(ResponsesStreamEvent.decode(event: "response.output_item.done", data: call) == .blocks([.text("Hi")]))
        let other = #"{"type":"response.output_item.done","item":{"type":"function_call","name":"other","arguments":"{}"}}"#
        #expect(ResponsesStreamEvent.decode(event: "response.output_item.done", data: other) == .ignored)
        #expect(ResponsesStreamEvent.decode(event: "message", data: "[DONE]") == .ignored)
    }

    @Test func outputTextReadsMessageParts() {
        let data = Data(#"{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"{\"a\":"},{"type":"output_text","text":"1}"}]}]}"#.utf8)
        #expect(OpenAIResponses.outputText(fromResponse: data) == #"{"a":1}"#)
        #expect(OpenAIResponses.status(fromResponse: data) == "completed")
        #expect(OpenAIResponses.outputText(fromResponse: Data("nope".utf8)) == nil)
    }

    @Test func failuresClassify() {
        func body(_ code: String) -> Data { Data(#"{"error":{"code":"\#(code)","message":"Incorrect API key provided: sk-abc"}}"#.utf8) }
        #expect(DirectAIFailure.classify(status: 401, body: body("invalid_api_key")) == .invalidKey)
        #expect(DirectAIFailure.classify(status: 429, body: body("insufficient_quota")) == .quota)
        #expect(DirectAIFailure.classify(status: 429, body: body("rate_limit_exceeded")) == .rateLimited)
        #expect(DirectAIFailure.classify(status: 404, body: body("model_not_found")) == .modelUnavailable)
        #expect(DirectAIFailure.classify(status: 400, body: body("model_not_found")) == .modelUnavailable)
        #expect(DirectAIFailure.classify(status: 503, body: Data()) == .server)
        #expect(DirectAIFailure.fromStream(code: "insufficient_quota") == .quota)
        // OpenAI's own message (which can echo the key) never reaches the user.
        #expect(!DirectAIFailure.invalidKey.userMessage.contains("sk-abc"))
    }

    // MARK: Photo scan

    @Test func scanBodyCarriesImageAndStrictSchema() throws {
        let body = json(try DirectScanPrompting.body(model: OpenAIModelChoice.visionID, jpegBase64: "AAAA"))
        #expect(body["store"] as? Bool == false)
        #expect((body["reasoning"] as? [String: Any])?["effort"] as? String == "medium")
        #expect(body["stream"] == nil)
        let input = try #require(body["input"] as? [[String: Any]])
        let content = try #require(input.first?["content"] as? [[String: Any]])
        #expect(content.last?["image_url"] as? String == "data:image/jpeg;base64,AAAA")
        let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(format["strict"] as? Bool == true)
        #expect((body["instructions"] as? String)?.contains("Allowed food_key values:") == true)
    }

    @Test func allowedKeysAreComputable() {
        let keys = DirectScanPrompting.allowedKeys()
        #expect(!keys.isEmpty)
        for key in keys {
            #expect(FoodCatalog.standard.food(key)?.nutrients(grams: 100, weighed: .cooked) != nil)
        }
    }

    @Test func enrichUsesCatalogThenAIEstimateAndAlwaysAsksAboutOil() throws {
        let key = try #require(DirectScanPrompting.allowedKeys().first)
        let food = try #require(FoodCatalog.standard.food(key))
        let per100 = try #require(food.nutrients(grams: 100, weighed: .cooked))
        let output = """
        {"candidates":[
          {"name":"Matched","food_key":"\(key)","grams_low":200,"grams_high":100,"preparation":"","confidence":0.8,
           "assumptions":[],"may_contain_hidden_fat":false,"kcal_per_100g":999,"protein_per_100g":null},
          {"name":"Curry","food_key":null,"grams_low":150,"grams_high":250,"preparation":"","confidence":1.4,
           "assumptions":["assumed cooked in oil"],"may_contain_hidden_fat":true,"kcal_per_100g":120,"protein_per_100g":8},
          {"name":"Mystery","food_key":"not_a_key","grams_low":50,"grams_high":80,"preparation":"","confidence":0.2,
           "assumptions":[],"may_contain_hidden_fat":false,"kcal_per_100g":null,"protein_per_100g":null},
          {"name":"","food_key":null,"grams_low":10,"grams_high":20}
        ],"clarifying_questions":["Was the plate large?"],"overall_confidence":0.6,"notes":"ok"}
        """
        let enriched = json(try #require(DirectScanPrompting.enrich(modelOutput: output)))
        let candidates = try #require(enriched["candidates"] as? [[String: Any]])
        #expect(candidates.count == 3)

        let matched = candidates[0]
        let grams = try #require(matched["grams"] as? [String: Double])
        #expect(grams["low"] == 100 && grams["high"] == 200) // swapped into order
        let nutrition = try #require(matched["estimated_nutrition"] as? [String: Any])
        let kcal = try #require(nutrition["energy_kcal"] as? [String: Double])
        #expect(abs((kcal["low"] ?? 0) - per100.kcal) < 0.11) // catalog, not the model's 999
        #expect(nutrition["source"] as? String != DirectScanPrompting.aiSource)

        let curry = candidates[1]
        let curryNutrition = try #require(curry["estimated_nutrition"] as? [String: Any])
        #expect(curryNutrition["source"] as? String == DirectScanPrompting.aiSource)
        #expect(curryNutrition["verified"] as? Bool == false)
        #expect((curryNutrition["energy_kcal"] as? [String: Double])?["high"] == 300)
        #expect((curryNutrition["protein_g"] as? [String: Double])?["low"] == 12)
        #expect(curry["confidence"] as? Double == 1)

        #expect(candidates[2]["estimated_nutrition"] == nil) // no energy rather than a guess
        #expect(candidates[2]["food_key"] == nil)

        let questions = try #require(enriched["clarifying_questions"] as? [String])
        #expect(questions.contains(DirectScanPrompting.oilQuestion))
        #expect(enriched["saved"] as? Bool == false)
    }

    @Test func enrichRejectsNonJSON() {
        #expect(DirectScanPrompting.enrich(modelOutput: "I see rice") == nil)
    }

    // MARK: Markdown

    @Test func markdownListsAndHeadings() {
        let text = CoachMarkdown.prepare("## Today\n- **Lunch** dal\n* Walk 20 min\nPlain line")
        #expect(text == "**Today**\n• **Lunch** dal\n• Walk 20 min\nPlain line")
    }
}
