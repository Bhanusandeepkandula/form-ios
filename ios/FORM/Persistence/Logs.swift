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
    static func container(inMemory: Bool) -> ModelContainer {
        let schema = Schema(models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A corrupt store must not brick the app: fall back to memory and surface the problem.
            assertionFailure("ModelContainer failed: \(error)")
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try! ModelContainer(for: schema, configurations: [memory])
        }
    }

    /// Seeds clearly-labelled sample data for demo mode and UI screenshots.
    @MainActor
    static func seedDemo(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        for point in DemoSeries.weights(endingAt: now, days: 42, start: 153.8, weeklyChange: -0.62, calendar: calendar) {
            context.insert(WeightLog(date: point.date.addingTimeInterval(7 * 3600), kg: (point.value * 10).rounded() / 10, source: .demo))
        }
        let today = calendar.startOfDay(for: now)
        let meals: [(String, MealEntry.Status, Double, Double, Bool)] = [
            ("Egg bhurji, oats and banana", .eaten, 520, 32, false),
            ("Chicken curry, rice, cabbage poriyal", .eaten, 690, 46, false),
            ("Roasted chana and guava", .eaten, 210, 11, true),
            ("Pesarattu and palak dal", .planned, 620, 34, false),
        ]
        for (i, m) in meals.enumerated() {
            context.insert(MealLog(day: today, slot: i, name: m.0, status: m.1, kcal: m.2, proteinG: m.3, isEstimate: m.4, isDemo: true))
        }
        HistoryDemo.seed(in: context, now: now)
        NutritionDemoData.seedIfNeeded(in: context)
        TrainingDemo.seedIfNeeded(in: context, now: now)
        BodyStore.seedDemo(in: context, now: now)
        try? context.save()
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
