import Foundation
import SwiftData
import FormCore

/// A weigh-in. History is append-only: edits create a new entry and mark the old one superseded.
@Model
final class WeightLog {
    @Attribute(.unique) var id: UUID
    var date: Date
    var kg: Double
    var sourceRaw: String
    var supersededBy: UUID?
    var createdAt: Date

    init(id: UUID = UUID(), date: Date, kg: Double, source: Source = .manual, createdAt: Date = .now) {
        self.id = id; self.date = date; self.kg = kg; self.sourceRaw = source.rawValue; self.createdAt = createdAt
    }

    enum Source: String { case manual, healthKit, demo }
}

/// A meal on a given day. Planned meals keep their plan when skipped; actuals are never overwritten.
@Model
final class MealLog {
    @Attribute(.unique) var id: UUID
    var day: Date
    var slot: Int
    var name: String
    var statusRaw: String
    var kcal: Double
    var proteinG: Double
    var isEstimate: Bool
    var isDemo: Bool
    var updatedAt: Date

    init(id: UUID = UUID(), day: Date, slot: Int, name: String, status: MealEntry.Status, kcal: Double, proteinG: Double,
         isEstimate: Bool = false, isDemo: Bool = false) {
        self.id = id; self.day = day; self.slot = slot; self.name = name; self.statusRaw = status.rawValue
        self.kcal = kcal; self.proteinG = proteinG; self.isEstimate = isEstimate; self.isDemo = isDemo; self.updatedAt = .now
    }

    var status: MealEntry.Status {
        get { MealEntry.Status(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue; updatedAt = .now }
    }

    var entry: MealEntry { MealEntry(id: id, name: name, status: status, kcal: kcal, proteinG: proteinG, isEstimate: isEstimate) }
}

enum Store {
    static var models: [any PersistentModel.Type] {
        [WeightLog.self, MealLog.self, WaterLog.self]
            + NutritionModels.all
            + [WorkoutSessionRecord.self, WorkoutSetRecord.self, SleepEntry.self, RecoveryCheckIn.self]
            + BodyStore.models
            + [UserRecipe.self]
    }

    /// Local-only container. `cloudKitDatabase: .none` keeps personal health information out of iCloud.
    /// `name` keeps a second in-memory store (sample data) apart from the first.
    static func container(inMemory: Bool, name: String? = nil) -> ModelContainer {
        let schema = Schema(models)
        let config = ModelConfiguration(name, schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A corrupt store must not brick the app: fall back to memory and surface the problem.
            assertionFailure("ModelContainer failed: \(error)")
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try! ModelContainer(for: schema, configurations: [memory])
        }
    }

    /// Seeds two months of clearly-labelled sample data (sample mode, the -demo launch and UI
    /// screenshots), shaped around `basis`. Goes into sample mode's own in-memory store.
    @MainActor
    static func seedDemo(in context: ModelContext, now: Date = .now, basis: SampleBasis = SampleBasis(profile: .demo)) {
        let calendar = Calendar.current
        for point in sampleWeights(endingAt: now, startKg: basis.startKg, calendar: calendar) {
            context.insert(WeightLog(date: point.date, kg: (point.value * 10).rounded() / 10, source: .demo))
        }
        let today = calendar.startOfDay(for: now)
        let k = basis.targetKcal / 2_040
        let meals: [(String, MealEntry.Status, Double, Double, Bool)] = [
            ("Egg bhurji, oats and banana", .eaten, 520, 32, false),
            ("Chicken curry, rice, cabbage poriyal", .eaten, 690, 46, false),
            ("Scanned plate: roasted chana and guava", .eaten, 210, 11, true),
            ("Pesarattu and palak dal", .planned, 620, 34, false),
        ]
        for (i, m) in meals.enumerated() {
            context.insert(MealLog(day: today, slot: i, name: m.0, status: m.1, kcal: (m.2 * k / 10).rounded() * 10,
                                   proteinG: (m.3 * k).rounded(), isEstimate: m.4, isDemo: true))
        }
        HistoryDemo.seed(in: context, now: now, basis: basis)
        NutritionDemoData.seedIfNeeded(in: context)
        TrainingDemo.seedIfNeeded(in: context, now: now)
        BodyStore.seedDemo(in: context, now: now, startKg: basis.startKg)
        seedRecipes(in: context, now: now)
        try? context.save()
    }

    /// 60 days of weigh-ins from `startKg`: about 3 kg down with day-to-day noise, a two-week
    /// plateau in the middle, missed mornings and a few days away. Oldest first, at 7 am.
    static func sampleWeights(endingAt now: Date, startKg: Double, calendar: Calendar) -> [DatedValue] {
        let today = calendar.startOfDay(for: now)
        let noise: [Double] = [0.3, -0.2, 0.1, -0.4, 0.2, 0.0, -0.1, 0.4, -0.3, 0.1, 0.25, -0.15]
        let away: Set<Int> = [33, 34, 35, 36]
        return (0..<60).compactMap { daysAgo -> DatedValue? in
            if daysAgo % 5 == 3 || away.contains(daysAgo) { return nil }
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { return nil }
            let elapsed = Double(59 - daysAgo)
            // Down 1.6 kg over 24 days, flat for 14, then down 1.4 kg over the last 21.
            let trend = elapsed < 24 ? -1.6 * elapsed / 24 : (elapsed < 38 ? -1.6 : -1.6 - 1.4 * (elapsed - 38) / 21)
            return DatedValue(date: day.addingTimeInterval(7 * 3600), value: startKg + trend + noise[daysAgo % noise.count])
        }
    }

    /// Two of "your" recipes, saved from the coach and from Create with AI, without photos:
    /// FORM never fabricates images, so they show their illustration.
    @MainActor
    private static func seedRecipes(in context: ModelContext, now: Date) {
        let existing = (try? context.fetchCount(FetchDescriptor<UserRecipe>(predicate: #Predicate { $0.isDemo == true }))) ?? 0
        guard existing == 0 else { return }
        let drafts: [(RecipeDraft, UserRecipe.Source, Double)] = [
            (RecipeDraft(name: "High-protein pesarattu", cuisine: "Andhra", mealType: .breakfast,
                         summary: "Green gram crepes with paneer filling, light on oil.", servings: 2,
                         ingredients: [.init(name: "whole green gram, soaked", amount: 150, unit: "g"),
                                       .init(name: "paneer, crumbled", amount: 100, unit: "g"),
                                       .init(name: "green chilli", amount: 2, unit: nil),
                                       .init(name: "ginger", amount: 10, unit: "g"),
                                       .init(name: "salt", amount: nil, unit: nil)],
                         steps: ["Grind the soaked gram with chilli and ginger into a thick batter.",
                                 "Spread thin on a hot pan and cook until the edges lift.",
                                 "Fill with paneer, fold and serve."],
                         cookMinutes: 25, kcal: 410, proteinG: 29, carbsG: 38, fatG: 15), .coach, 9),
            (RecipeDraft(name: "Chicken and vegetable pulao", cuisine: "South Indian", mealType: .lunch,
                         summary: "One-pot rice with chicken breast and plenty of vegetables.", servings: 3,
                         ingredients: [.init(name: "chicken breast", amount: 400, unit: "g"),
                                       .init(name: "basmati rice", amount: 180, unit: "g"),
                                       .init(name: "mixed vegetables", amount: 250, unit: "g"),
                                       .init(name: "onion", amount: 1, unit: nil),
                                       .init(name: "whole spices", amount: nil, unit: nil)],
                         steps: ["Brown the onion and spices, add the chicken and sear.",
                                 "Add rice, vegetables and twice the water.",
                                 "Cover and cook on low for 15 minutes, then rest 5."],
                         cookMinutes: 40, kcal: 520, proteinG: 41, carbsG: 55, fatG: 13), .ai, 3),
        ]
        for (draft, source, daysAgo) in drafts {
            context.insert(UserRecipe(draft, source: source, isDemo: true, createdAt: now.addingTimeInterval(-daysAgo * 86_400)))
        }
    }

    /// Removes every sample entry so demo data never mixes with real history.
    @MainActor
    static func clearDemo(in context: ModelContext) {
        let demoSource = WeightLog.Source.demo.rawValue
        try? context.delete(model: WeightLog.self, where: #Predicate { $0.sourceRaw == demoSource })
        try? context.delete(model: MealLog.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: WaterLog.self, where: #Predicate { $0.isDemo == true })
        NutritionDemoData.clear(in: context)
        TrainingDemo.clear(in: context)
        BodyStore.clearDemo(in: context)
        for recipe in (try? context.fetch(FetchDescriptor<UserRecipe>(predicate: #Predicate { $0.isDemo == true }))) ?? [] {
            RecipeImageStore.delete(recipe.imageFileName)
            context.delete(recipe)
        }
        try? context.save()
    }

    /// Deletes the files sample records point to (recipe photos, progress photos), without
    /// deleting the records, for when sample mode drops its whole store.
    @MainActor
    static func removeSampleFiles(in context: ModelContext) {
        for recipe in (try? context.fetch(FetchDescriptor<UserRecipe>(predicate: #Predicate { $0.isDemo == true }))) ?? [] {
            RecipeImageStore.delete(recipe.imageFileName)
        }
        for photo in (try? context.fetch(FetchDescriptor<ProgressPhoto>(predicate: #Predicate { $0.isDemo == true }))) ?? [] {
            ProgressPhotoFiles.delete(fileName: photo.fileName)
        }
    }

    /// Removes every user record on this iPhone (all areas), plus shared widget data.
    @MainActor
    static func deleteAll(in context: ModelContext) {
        try? context.delete(model: WeightLog.self)
        try? context.delete(model: MealLog.self)
        try? context.delete(model: WaterLog.self)
        for model in NutritionModels.all { deleteAll(model, in: context) }
        TrainingDemo.deleteAll(in: context)
        BodyStore.deleteAll(in: context)
        try? context.delete(model: UserRecipe.self)
        RecipeImageStore.deleteAll()
        ProfilePhoto.delete()
        PlatformSync.eraseShared()
        try? context.save()
    }

    @MainActor
    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) {
        try? context.delete(model: type)
    }
}
