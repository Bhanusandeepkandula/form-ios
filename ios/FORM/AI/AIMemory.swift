import Foundation
import FormCore

/// FORM's on-device memory for AI answers, so the same work is never done twice:
/// - a meal described once is reused when the same words come again ("Describe it");
/// - a coach question asked again on the same day, with the same numbers, gets its saved answer;
/// - the AI estimates a person keeps picking over the database become that food's number
///   (`FoodValueMemory`).
/// One small file in Application Support, locked with the passcode, excluded from backups and
/// never synced. Erased with the coach chats.
@MainActor
final class AIMemory {
    static let shared = AIMemory()

    struct SavedMeal: Codable {
        /// The estimate as JSON, read back with `MealDescribing.decode`.
        var json: String
        var savedAt: Date
        var uses: Int
    }

    struct SavedAnswer: Codable {
        var text: String
        var blocks: [CoachBlock]
        var engine: ChatMessage.Engine
        var savedAt: Date
    }

    private struct Contents: Codable {
        var meals: [String: SavedMeal] = [:]
        var answers: [String: SavedAnswer] = [:]
        /// Optional so files saved before this field still load.
        var values: FoodValueMemory?
    }

    private static let maxMeals = 400
    private static let maxAnswers = 120

    private let url: URL
    private var contents: Contents

    init(url: URL = AIMemory.defaultURL) {
        self.url = url
        contents = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
        // Answers only hold for the day they were given.
        let today = Calendar.current.startOfDay(for: .now)
        contents.answers = contents.answers.filter { $0.value.savedAt >= today }
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "AIMemory.json")
    }

    // MARK: Meals

    func meal(for description: String) -> MealEstimate? {
        let key = Self.mealKey(description)
        guard var saved = contents.meals[key], let estimate = MealDescribing.decode(saved.json), !estimate.items.isEmpty else { return nil }
        saved.uses += 1
        contents.meals[key] = saved
        save()
        return estimate
    }

    func remember(meal json: String, for description: String) {
        guard let estimate = MealDescribing.decode(json), !estimate.items.isEmpty else { return }
        contents.meals[Self.mealKey(description)] = SavedMeal(json: json, savedAt: .now, uses: 0)
        if contents.meals.count > Self.maxMeals {
            // Drop the least used, oldest first.
            let drop = contents.meals.sorted { ($0.value.uses, $0.value.savedAt) < ($1.value.uses, $1.value.savedAt) }
                .prefix(contents.meals.count - Self.maxMeals).map(\.key)
            drop.forEach { contents.meals[$0] = nil }
        }
        save()
    }

    // MARK: Coach answers

    func answer(for question: String, fingerprint: String) -> SavedAnswer? {
        contents.answers[Self.key(question) + "|" + fingerprint]
    }

    func remember(answer text: String, blocks: [CoachBlock], engine: ChatMessage.Engine, question: String, fingerprint: String) {
        guard !text.isEmpty else { return }
        contents.answers[Self.key(question) + "|" + fingerprint] = SavedAnswer(text: text, blocks: blocks, engine: engine, savedAt: .now)
        if contents.answers.count > Self.maxAnswers {
            let drop = contents.answers.sorted { $0.value.savedAt < $1.value.savedAt }
                .prefix(contents.answers.count - Self.maxAnswers).map(\.key)
            drop.forEach { contents.answers[$0] = nil }
        }
        save()
    }

    // MARK: Your food values

    var foodValues: FoodValueMemory { contents.values ?? FoodValueMemory() }

    /// One choice between the AI estimate and the database, both per 100 g.
    func recordPick(_ key: String, pickedAI: Bool, ai: FoodValueMemory.Value, database: FoodValueMemory.Value) {
        var values = foodValues
        values.record(key, pickedAI: pickedAI, ai: ai, database: database)
        contents.values = values
        save()
    }

    /// The person typed their own value for a food (per 100 g); `database` is what it replaces.
    func setFoodValue(_ key: String, yours: FoodValueMemory.Value, database: FoodValueMemory.Value) {
        var values = foodValues
        values.set(key, yours: yours, database: database)
        contents.values = values
        save()
    }

    func resetFoodValue(_ key: String) {
        var values = foodValues
        values.reset(key)
        contents.values = values
        save()
    }

    // MARK: Erase

    func eraseAll() {
        contents = Contents()
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: Storage

    /// Lowercased words only, so "2 Rotis, dal" and "2 rotis dal" match.
    /// A meal is remembered per prompt version, so a better prompt answers the same words again
    /// instead of handing back an older answer.
    static func mealKey(_ description: String) -> String {
        MealDescribing.systemVersion + "|" + key(description)
    }

    static func key(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(contents) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var file = url
            try? file.setResourceValues(values)
        } catch {
            // Memory is a speed-up only; a failed write just means the next answer is fresh.
        }
    }
}
