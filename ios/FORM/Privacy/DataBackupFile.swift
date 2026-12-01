import Foundation
import SwiftData
import CoreFoundation
import FormCore

/// The FORM backup file (You > Settings > Your data): everything you entered in FORM on this
/// iPhone, so it can come back on a new phone or after a reset. Rows that came from Apple Health
/// stay out (Health has its own export, and FORM reads them again), sample data never goes in,
/// and night sound clips are not included. Progress photos only when asked.
struct FormBackup: Codable {
    var header: DataBackupHeader
    var profile: Profile?
    var settings: [String: DataBackupSetting]
    var reminders: ReminderSettings?
    var training: TrainingSettings?
    var weighIns: [WeighIn]
    var meals: [Meal]
    var water: [Water]
    var foodLogs: [FoodLog]
    var pantry: [Pantry]
    var groceries: [Grocery]
    var groceryPrices: [GroceryPrice]
    var savedMeals: [SavedMealRow]
    var nutritionPlans: [NutritionPlan]
    var workouts: [Workout]
    var sleep: [Sleep]
    var checkIns: [CheckIn]
    var measurements: [Measurement]
    var photos: [Photo]
    var journal: [Journal]
    var recipes: [Recipe]
    /// Nights FORM tracked overnight, without their sound clips.
    var nights: [NightSession]
    var coachChats: [Chat]
    var appleHealthNote = "Apple Health data stays in the Health app and is not included. Export it from Health, profile, Export all health data."

    struct WeighIn: Codable { var id: UUID; var date: Date; var kg: Double; var source: String; var supersededBy: UUID?; var createdAt: Date }
    struct Meal: Codable {
        var id: UUID; var day: Date; var slot: Int; var name: String; var status: String
        var kcal: Double; var proteinG: Double; var isEstimate: Bool; var updatedAt: Date
    }
    struct Water: Codable { var id: UUID; var date: Date; var ml: Double }
    struct FoodLog: Codable {
        var id: UUID; var day: Date; var slot: String; var name: String
        var foodID: String?; var recipeID: String?; var restaurantDishID: String?
        var grams: Double?; var servings: Double?; var unit: String
        var kcal: Double; var proteinG: Double; var carbsG: Double; var fatG: Double; var fiberG: Double
        var sugarsG: Double; var sodiumMg: Double; var saturatedFatG: Double
        var kcalLow: Double?; var kcalHigh: Double?
        var source: String; var provenance: String; var mealLogID: UUID?; var createdAt: Date
    }
    struct Pantry: Codable { var id: UUID; var foodID: String; var name: String; var grams: Double; var updatedAt: Date }
    struct Grocery: Codable {
        var id: UUID; var weekStart: Date; var foodID: String; var name: String; var category: String
        var neededG: Double; var fromPantryG: Double; var packages: Int; var packageLabel: String; var packageG: Double
        var priceUSD: Double; var isEstimate: Bool; var isChecked: Bool; var addedToPantry: Bool; var sortIndex: Int
        var addedFromRecipe: String?
    }
    struct GroceryPrice: Codable {
        var id: UUID; var foodID: String; var priceUSD: Double; var packageG: Double; var packageLabel: String; var updatedAt: Date
    }
    struct SavedMealRow: Codable {
        var id: UUID; var name: String; var foodID: String?; var recipeID: String?; var grams: Double?; var servings: Double?
        var unit: String; var kcal: Double; var proteinG: Double; var carbsG: Double; var fatG: Double
        var isFavourite: Bool; var useCount: Int; var lastUsedAt: Date
    }
    struct NutritionPlan: Codable {
        var id: UUID; var weekStart: Date; var planData: Data; var prepDone: String; var createdAt: Date; var updatedAt: Date
    }
    struct Workout: Codable {
        var id: UUID; var plannedSessionID: String?; var title: String; var focus: String
        var startedAt: Date; var endedAt: Date?; var pausedAt: Date?; var pausedSeconds: Double
        var status: String; var proposal: String; var notes: String; var createdAt: Date
        var activity: String?; var energyKcal: Double?
        var sets: [WorkoutSet]
    }
    struct WorkoutSet: Codable {
        var id: UUID; var exerciseID: String; var exerciseOrder: Int; var setIndex: Int
        var prescribedRepsLow: Int?; var prescribedRepsHigh: Int?; var prescribedLoadKg: Double?
        var prescribedDurationSeconds: Int?; var restSeconds: Int
        var actualReps: Int?; var actualLoadKg: Double?; var actualDurationSeconds: Int?; var rpe: Double?
        var painFlag: Bool; var painKind: String?; var notes: String; var status: String
        var completedAt: Date?; var substitutedFromID: String?
    }
    struct Sleep: Codable {
        var id: UUID; var night: Date; var bedtime: Date?; var wakeTime: Date?
        var asleepMinutes: Double?; var inBedMinutes: Double?; var awakeMinutes: Double?
        var coreMinutes: Double?; var deepMinutes: Double?; var remMinutes: Double?; var interruptions: Int?
        var origin: String; var sourceID: String; var sourceName: String; var provenance: String; var updatedAt: Date
    }
    struct CheckIn: Codable {
        var id: UUID; var date: Date; var fatigue: Int; var soreness: Int; var mood: Int; var note: String; var createdAt: Date
    }
    struct Measurement: Codable {
        var id: UUID; var date: Date; var waistCm: Double?; var chestCm: Double?; var armCm: Double?; var hipsCm: Double?
        var bodyFatPercent: Double?; var bodyFatMethod: String?; var enteredUnit: String; var provenance: String
        var source: String; var note: String?; var createdAt: Date
    }
    struct Photo: Codable {
        var id: UUID; var takenAt: Date; var pose: String; var weightKg: Double?
        var pixelWidth: Int; var pixelHeight: Int; var createdAt: Date
        /// The image file, base64 in JSON. nil when photos were left out.
        var image: Data?
    }
    struct Journal: Codable {
        var id: UUID; var date: Date; var kind: String; var lab: String?; var customName: String?
        var value: Double?; var secondValue: Double?; var unit: String?
        var referenceLow: Double?; var referenceHigh: Double?; var source: String?
        var symptom: String?; var severity: Int?; var note: String?; var createdAt: Date
    }
    struct Recipe: Codable {
        var id: UUID; var name: String; var cuisine: String; var mealType: String; var summary: String; var servings: Int
        var ingredients: [RecipeDraft.Ingredient]; var steps: [String]; var cookMinutes: Int
        var kcal: Double; var proteinG: Double; var carbsG: Double; var fatG: Double
        var source: String; var foodKey: String?; var createdAt: Date
    }
    struct Chat: Codable {
        /// "backend" (FORM's coach) or "direct" (the coach on your own OpenAI key).
        var kind: String
        var chat: CoachChat
        var messages: [ChatMessage]
    }

    // MARK: Preview

    var preview: DataBackupPreview {
        var dates: [Date] = []
        dates += weighIns.map(\.date); dates += meals.map(\.day); dates += water.map(\.date); dates += foodLogs.map(\.day)
        dates += workouts.map(\.startedAt); dates += sleep.map(\.night); dates += checkIns.map(\.date)
        dates += measurements.map(\.date); dates += photos.map(\.takenAt); dates += journal.map(\.date); dates += nights.map(\.start)
        return DataBackupPreview(counts: [
            ("Weigh-ins", weighIns.count), ("Meals", meals.count), ("Food log entries", foodLogs.count),
            ("Drinks", water.count), ("Workouts and walks", workouts.count), ("Sleep entries", sleep.count),
            ("Tracked nights", nights.count), ("Check-ins", checkIns.count), ("Body measurements", measurements.count),
            ("Progress photos", photos.count), ("Journal entries", journal.count), ("Recipes", recipes.count),
            ("Saved meals", savedMeals.count), ("Pantry items", pantry.count), ("Shopping list items", groceries.count),
            ("Food prices", groceryPrices.count), ("Meal plans", nutritionPlans.count), ("Coach chats", coachChats.count),
            ("Settings", settings.count),
        ], dates: dates)
    }

    // MARK: Reading

    enum ReadError: Error, Equatable {
        case notBackup, newer(Int), damaged

        var message: String {
            switch self {
            case .notBackup: "This file isn't a FORM backup."
            case .newer: "This backup is from a newer version of FORM. Update the app, then try again."
            case .damaged: "This backup is damaged and can't be read."
            }
        }
    }

    static func read(_ data: Data) throws(ReadError) -> FormBackup {
        switch DataBackup.check(data) {
        case .notBackup: throw .notBackup
        case .newer(let v): throw .newer(v)
        case .ok: break
        }
        do { return try DataBackup.decoder().decode(FormBackup.self, from: data) } catch { throw .damaged }
    }
}

// MARK: - Settings worth keeping

@MainActor
enum BackupSettings {
    /// UserDefaults keys in the app's own defaults: goals, units, landing pages, nudges, night tracking.
    static var standardKeys: [String] { [
        StepGoal.storageKey, WaterGoal.overrideKey, WaterUnit.storageKey, WaterBottleStyle.storageKey,
        MainTabView.landingKey, TrackerSelection.landingKey,
        SmartNudgeScheduler.enabledKey, SmartNudgeScheduler.disabledKindsKey,
        "body.lengthUnit", "history.metric", "photos.lockEnabled", "recovery.preferredSleepSource",
        "night.windowLength", "night.wakeBy", "night.soundDetection", "night.keepClips", "night.alarmOn",
    ] }
    /// Shared with the widgets: theme, accent, logo. Restored through their stores, not written raw.
    static var themeKey: String { ThemeID.storageKey }
    static var accentKey: String { AccentChoice.storageKey }
    static var logoKey: String { AppLogo.storageKey }
    /// Not a defaults key: the home screen icon's id.
    static let appIconKey = "form.appIcon"

    static func read(_ defaults: UserDefaults = .standard) -> [String: DataBackupSetting] {
        var out: [String: DataBackupSetting] = [:]
        for key in standardKeys {
            if let value = value(defaults.object(forKey: key)) { out[key] = value }
        }
        out[themeKey] = .string(ThemeStore.shared.theme.rawValue)
        out[accentKey] = .string(ThemeStore.shared.accent.rawValue)
        out[logoKey] = .string(AppLogo.current.rawValue)
        out[appIconKey] = .string(AppIconChoice.current.id)
        return out
    }

    /// Writes the values back. Merge keeps what this iPhone already has; replace overwrites.
    /// Returns how many were applied.
    static func apply(_ settings: [String: DataBackupSetting], overwrite: Bool, defaults: UserDefaults = .standard) async -> Int {
        var applied = 0
        for key in standardKeys {
            guard let value = settings[key], overwrite || defaults.object(forKey: key) == nil else { continue }
            switch value {
            case .string(let v): defaults.set(v, forKey: key)
            case .number(let v): defaults.set(v, forKey: key)
            case .bool(let v): defaults.set(v, forKey: key)
            case .strings(let v): defaults.set(v, forKey: key)
            }
            applied += 1
        }
        // Appearance always has a value here, so only "Replace all" restores it.
        guard overwrite else { return applied }
        if case .string(let raw)? = settings[themeKey], let theme = ThemeID(rawValue: raw) {
            await ThemeStore.shared.select(theme)
            applied += 1
        }
        if case .string(let raw)? = settings[accentKey], let accent = AccentChoice(rawValue: raw) {
            ThemeStore.shared.selectAccent(accent)
            applied += 1
        }
        if case .string(let raw)? = settings[logoKey], AppLogo(rawValue: raw) != nil {
            ThemeID.defaults?.set(raw, forKey: logoKey)
            applied += 1
        }
        if case .string(let id)? = settings[appIconKey], id != AppIconChoice.current.id,
           let icon = AppIconChoice.all.first(where: { $0.id == id }) {
            // The system shows its own alert for an icon change.
            if await AppIconStore.shared.select(icon) { applied += 1 }
        }
        return applied
    }

    private static func value(_ object: Any?) -> DataBackupSetting? {
        switch object {
        case let s as String: return .string(s)
        case let a as [String]: return .strings(a)
        case let n as NSNumber:
            return CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .number(n.doubleValue)
        default: return nil
        }
    }
}

// MARK: - Building

@MainActor
enum DataBackupBuilder {
    /// Tracked nights of the person's own (never the sample folder).
    static var personalNightRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Night", directoryHint: .isDirectory)
    }

    /// `context` must be the person's own store (`AppModel.personalContext`), so sample data never
    /// goes in. Every row also carries `isDemo`; those are skipped as a second guard.
    static func make(context: ModelContext, model: AppModel, ai: AIServices, includePhotos: Bool, now: Date = .now) -> FormBackup {
        func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

        let profile = model.usesSampleProfile ? ProfileStore.live.load() : model.profile
        let healthWeight = WeightLog.Source.healthKit.rawValue
        let healthBody = BodyMeasurement.Source.healthKit.rawValue
        let healthSleep = SleepEntry.Origin.healthKit.rawValue

        let weighIns = all(WeightLog.self).filter { $0.sourceRaw != healthWeight && $0.sourceRaw != WeightLog.Source.demo.rawValue }
            .map { FormBackup.WeighIn(id: $0.id, date: $0.date, kg: $0.kg, source: $0.sourceRaw, supersededBy: $0.supersededBy, createdAt: $0.createdAt) }
        let meals = all(MealLog.self).filter { !$0.isDemo }
            .map { FormBackup.Meal(id: $0.id, day: $0.day, slot: $0.slot, name: $0.name, status: $0.statusRaw, kcal: $0.kcal,
                                   proteinG: $0.proteinG, isEstimate: $0.isEstimate, updatedAt: $0.updatedAt) }
        let water = all(WaterLog.self).filter { !$0.isDemo }.map { FormBackup.Water(id: $0.id, date: $0.date, ml: $0.ml) }
        let foodLogs = all(FoodLogEntry.self).filter { !$0.isDemo }.map { e in
            FormBackup.FoodLog(id: e.id, day: e.day, slot: e.slotRaw, name: e.name, foodID: e.foodID, recipeID: e.recipeID,
                               restaurantDishID: e.restaurantDishID, grams: e.grams, servings: e.servings, unit: e.unitRaw,
                               kcal: e.kcal, proteinG: e.proteinG, carbsG: e.carbsG, fatG: e.fatG, fiberG: e.fiberG,
                               sugarsG: e.sugarsG, sodiumMg: e.sodiumMg, saturatedFatG: e.saturatedFatG,
                               kcalLow: e.kcalLow, kcalHigh: e.kcalHigh, source: e.sourceRaw, provenance: e.provenanceRaw,
                               mealLogID: e.mealLogID, createdAt: e.createdAt)
        }
        let pantry = all(PantryItem.self).filter { !$0.isDemo }
            .map { FormBackup.Pantry(id: $0.id, foodID: $0.foodID, name: $0.name, grams: $0.grams, updatedAt: $0.updatedAt) }
        let groceries = all(GroceryItem.self).filter { !$0.isDemo }.map { g in
            FormBackup.Grocery(id: g.id, weekStart: g.weekStart, foodID: g.foodID, name: g.name, category: g.categoryRaw,
                               neededG: g.neededG, fromPantryG: g.fromPantryG, packages: g.packages, packageLabel: g.packageLabel,
                               packageG: g.packageG, priceUSD: g.priceUSD, isEstimate: g.isEstimate, isChecked: g.isChecked,
                               addedToPantry: g.addedToPantry, sortIndex: g.sortIndex, addedFromRecipe: g.addedFromRecipe)
        }
        let prices = all(GroceryPriceEntry.self).filter { !$0.isDemo }
            .map { FormBackup.GroceryPrice(id: $0.id, foodID: $0.foodID, priceUSD: $0.priceUSD, packageG: $0.packageG,
                                           packageLabel: $0.packageLabel, updatedAt: $0.updatedAt) }
        let saved = all(SavedMeal.self).filter { !$0.isDemo }.map { s in
            FormBackup.SavedMealRow(id: s.id, name: s.name, foodID: s.foodID, recipeID: s.recipeID, grams: s.grams, servings: s.servings,
                                    unit: s.unitRaw, kcal: s.kcal, proteinG: s.proteinG, carbsG: s.carbsG, fatG: s.fatG,
                                    isFavourite: s.isFavourite, useCount: s.useCount, lastUsedAt: s.lastUsedAt)
        }
        let plans = all(NutritionPlanRecord.self).filter { !$0.isDemo }
            .map { FormBackup.NutritionPlan(id: $0.id, weekStart: $0.weekStart, planData: $0.planData, prepDone: $0.prepDoneRaw,
                                            createdAt: $0.createdAt, updatedAt: $0.updatedAt) }
        let workouts = all(WorkoutSessionRecord.self).filter { !$0.isDemo }.map { w in
            FormBackup.Workout(id: w.id, plannedSessionID: w.plannedSessionID, title: w.title, focus: w.focusRaw,
                               startedAt: w.startedAt, endedAt: w.endedAt, pausedAt: w.pausedAt, pausedSeconds: w.pausedSeconds,
                               status: w.statusRaw, proposal: w.proposalRaw, notes: w.notes, createdAt: w.createdAt,
                               activity: w.activityRaw, energyKcal: w.energyKcal,
                               sets: w.orderedSets.map { s in
                                   FormBackup.WorkoutSet(id: s.id, exerciseID: s.exerciseID, exerciseOrder: s.exerciseOrder,
                                                         setIndex: s.setIndex, prescribedRepsLow: s.prescribedRepsLow,
                                                         prescribedRepsHigh: s.prescribedRepsHigh, prescribedLoadKg: s.prescribedLoadKg,
                                                         prescribedDurationSeconds: s.prescribedDurationSeconds, restSeconds: s.restSeconds,
                                                         actualReps: s.actualReps, actualLoadKg: s.actualLoadKg,
                                                         actualDurationSeconds: s.actualDurationSeconds, rpe: s.rpe, painFlag: s.painFlag,
                                                         painKind: s.painKindRaw, notes: s.notes, status: s.statusRaw,
                                                         completedAt: s.completedAt, substitutedFromID: s.substitutedFromID)
                               })
        }
        let sleep = all(SleepEntry.self).filter { !$0.isDemo && $0.originRaw != healthSleep }.map { e in
            FormBackup.Sleep(id: e.id, night: e.night, bedtime: e.bedtime, wakeTime: e.wakeTime, asleepMinutes: e.asleepMinutes,
                             inBedMinutes: e.inBedMinutes, awakeMinutes: e.awakeMinutes, coreMinutes: e.coreMinutes,
                             deepMinutes: e.deepMinutes, remMinutes: e.remMinutes, interruptions: e.interruptions,
                             origin: e.originRaw, sourceID: e.sourceID, sourceName: e.sourceName, provenance: e.provenanceRaw,
                             updatedAt: e.updatedAt)
        }
        let checkIns = all(RecoveryCheckIn.self).filter { !$0.isDemo }
            .map { FormBackup.CheckIn(id: $0.id, date: $0.date, fatigue: $0.fatigue, soreness: $0.soreness, mood: $0.mood,
                                      note: $0.note, createdAt: $0.createdAt) }
        let measurements = all(BodyMeasurement.self).filter { !$0.isDemo && $0.sourceRaw != healthBody }.map { m in
            FormBackup.Measurement(id: m.id, date: m.date, waistCm: m.waistCm, chestCm: m.chestCm, armCm: m.armCm, hipsCm: m.hipsCm,
                                   bodyFatPercent: m.bodyFatPercent, bodyFatMethod: m.bodyFatMethodRaw, enteredUnit: m.enteredUnitRaw,
                                   provenance: m.provenanceRaw, source: m.sourceRaw, note: m.note, createdAt: m.createdAt)
        }
        let photos = all(ProgressPhoto.self).filter { !$0.isDemo }.map { p in
            FormBackup.Photo(id: p.id, takenAt: p.takenAt, pose: p.poseRaw, weightKg: p.weightKg, pixelWidth: p.pixelWidth,
                             pixelHeight: p.pixelHeight, createdAt: p.createdAt,
                             image: includePhotos ? (try? Data(contentsOf: ProgressPhotoFiles.url(for: p.fileName))) : nil)
        }
        let journal = all(JournalEntry.self).filter { !$0.isDemo }.map { j in
            FormBackup.Journal(id: j.id, date: j.date, kind: j.kindRaw, lab: j.labRaw, customName: j.customName, value: j.value,
                               secondValue: j.secondValue, unit: j.unit, referenceLow: j.referenceLow, referenceHigh: j.referenceHigh,
                               source: j.source, symptom: j.symptomRaw, severity: j.severity, note: j.note, createdAt: j.createdAt)
        }
        let recipes = all(UserRecipe.self).filter { !$0.isDemo }.map { r in
            FormBackup.Recipe(id: r.id, name: r.name, cuisine: r.cuisine, mealType: r.mealTypeRaw, summary: r.summary,
                              servings: r.servings, ingredients: r.ingredients, steps: r.steps, cookMinutes: r.cookMinutes,
                              kcal: r.kcal, proteinG: r.proteinG, carbsG: r.carbsG, fatG: r.fatG, source: r.sourceRaw,
                              foodKey: r.foodKey, createdAt: r.createdAt)
        }
        // Sound clips stay on this iPhone: the nights go without them.
        let nights = NightStore.all(in: personalNightRoot).map { session -> NightSession in
            var s = session
            for i in s.events.indices { s.events[i].clipFile = nil }
            return s
        }
        let coachChats = chats(of: ai.coach.chats, kind: "backend") + chats(of: ai.directCoach.chats, kind: "direct")

        return FormBackup(
            header: DataBackupHeader(exportedAt: now, appVersion: AccountView.version, includesPhotos: includePhotos),
            profile: profile, settings: BackupSettings.read(), reminders: ReminderSettingsStore.live.load(),
            training: TrainingSettingsStore.live.load(),
            weighIns: weighIns, meals: meals, water: water, foodLogs: foodLogs, pantry: pantry, groceries: groceries,
            groceryPrices: prices, savedMeals: saved, nutritionPlans: plans, workouts: workouts, sleep: sleep,
            checkIns: checkIns, measurements: measurements, photos: photos, journal: journal, recipes: recipes,
            nights: nights, coachChats: coachChats)
    }

    private static func chats(of store: CoachChatStore, kind: String) -> [FormBackup.Chat] {
        store.chats.map { FormBackup.Chat(kind: kind, chat: $0, messages: store.messages(of: $0.id)) }
    }

    /// Writes the backup to a protected temporary file for sharing or saving.
    static func write(_ backup: FormBackup) throws -> URL {
        let data = try DataBackup.encoder().encode(backup)
        return try writeTemporary(data, name: DataBackup.fileName(.backup, on: backup.header.exportedAt))
    }

    static func writeTemporary(_ data: Data, name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "exports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    // MARK: Daily CSV

    /// One row per day: steps, distance and active energy from Apple Health (read only), the rest
    /// from FORM's own logs. Sample data is never used.
    static func dailyCSV(context: ModelContext, health: HealthKitService, now: Date = .now) async throws -> URL {
        let calendar = Calendar.current
        func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
        func byDay(_ values: [(Date, Double)], last: Bool = false) -> [DatedValue] {
            var sums: [Date: Double] = [:]
            for (date, v) in values.sorted(by: { $0.0 < $1.0 }) {
                let day = calendar.startOfDay(for: date)
                sums[day] = last ? v : (sums[day] ?? 0) + v
            }
            return sums.map { DatedValue(date: $0.key, value: $0.value) }
        }

        let eaten = all(MealLog.self).filter { !$0.isDemo && $0.status == .eaten }
        let weights = all(WeightLog.self).filter { $0.supersededBy == nil && $0.sourceRaw != WeightLog.Source.demo.rawValue }
        let water = all(WaterLog.self).filter { !$0.isDemo }
        let nights = SleepAnalysis.onePerNight(all(SleepEntry.self).filter { !$0.isDemo }.map(\.sleepNight),
                                               preferredSourceID: UserDefaults.standard.string(forKey: "recovery.preferredSleepSource"))

        let firstLog = (eaten.map(\.day) + weights.map(\.date) + water.map(\.date) + nights.map(\.night)).min()
        let yearAgo = calendar.date(byAdding: .year, value: -1, to: now) ?? now
        let start = calendar.startOfDay(for: min(firstLog ?? yearAgo, yearAgo))
        let activity = await health.activity(from: start, through: now)

        let rows = DataBackupCSV.rows(
            steps: activity.steps, distanceMeters: activity.distanceMeters, activeKcal: activity.activeKcal,
            waterMl: byDay(water.map { ($0.date, $0.ml) }),
            kcalEaten: byDay(eaten.map { ($0.day, $0.kcal) }), proteinG: byDay(eaten.map { ($0.day, $0.proteinG) }),
            weightKg: byDay(weights.map { ($0.date, $0.kg) }, last: true),
            sleepMinutes: nights.compactMap { n in n.asleepSeconds.map { DatedValue(date: n.night, value: $0 / 60) } },
            calendar: calendar)
        let csv = DataBackupCSV.make(rows, calendar: calendar)
        return try writeTemporary(Data(csv.utf8), name: DataBackup.fileName(.dailyCSV, on: now))
    }
}

// MARK: - Importing

@MainActor
enum DataBackupImporter {
    enum Mode { case merge, replace }

    struct Result: Equatable {
        var added = 0
        var skipped = 0
        var settings = 0
        var photosMissing = 0
    }

    /// Writes the backup into the person's own store (`context`), never Apple Health. Entries keep
    /// their original ids and dates and are marked as the person's own (not sample) data.
    static func apply(_ b: FormBackup, mode: Mode, context: ModelContext, model: AppModel, ai: AIServices) async -> Result {
        var result = Result()
        let overwrite = mode == .replace
        if overwrite { wipe(context: context, ai: ai) }

        func ids<T: PersistentModel>(_ type: T.Type, _ id: (T) -> UUID) -> Set<UUID> {
            Set(((try? context.fetch(FetchDescriptor<T>())) ?? []).map(id))
        }
        func insert<D>(_ incoming: [D], existing: Set<UUID>, keys: Set<String> = [], id: (D) -> UUID,
                       key: ((D) -> String?)? = nil, make: (D) -> Void) {
            let fresh = DataBackup.newItems(incoming, existingIDs: existing, existingKeys: keys, id: id, key: key)
            fresh.forEach(make)
            result.added += fresh.count
            result.skipped += incoming.count - fresh.count
        }

        // Weigh-ins: also skip one at the same moment and weight.
        let weights = (try? context.fetch(FetchDescriptor<WeightLog>())) ?? []
        insert(b.weighIns, existing: Set(weights.map(\.id)), keys: Set(weights.map { DataBackup.momentKey($0.date, "\($0.kg)") }),
               id: \.id, key: { DataBackup.momentKey($0.date, "\($0.kg)") }) { w in
            let source = WeightLog.Source(rawValue: w.source) ?? .manual
            let log = WeightLog(id: w.id, date: w.date, kg: w.kg, source: source == .healthKit ? .manual : source, createdAt: w.createdAt)
            log.supersededBy = w.supersededBy
            context.insert(log)
        }
        insert(b.meals, existing: ids(MealLog.self, \.id), id: \.id) { m in
            let log = MealLog(id: m.id, day: m.day, slot: m.slot, name: m.name, status: MealEntry.Status(rawValue: m.status) ?? .planned,
                              kcal: m.kcal, proteinG: m.proteinG, isEstimate: m.isEstimate)
            log.updatedAt = m.updatedAt
            context.insert(log)
        }
        let drinks = (try? context.fetch(FetchDescriptor<WaterLog>())) ?? []
        insert(b.water, existing: Set(drinks.map(\.id)), keys: Set(drinks.map { DataBackup.momentKey($0.date, "\($0.ml)") }),
               id: \.id, key: { DataBackup.momentKey($0.date, "\($0.ml)") }) { w in
            context.insert(WaterLog(id: w.id, date: w.date, ml: w.ml))
        }
        insert(b.foodLogs, existing: ids(FoodLogEntry.self, \.id), id: \.id) { f in
            let e = FoodLogEntry(id: f.id, day: f.day, slot: MealSlot(rawValue: f.slot) ?? .snack, name: f.name,
                                 unit: PortionUnit(rawValue: f.unit) ?? .serving,
                                 nutrients: Nutrients(kcal: f.kcal, proteinG: f.proteinG, carbsG: f.carbsG, fatG: f.fatG),
                                 source: .manual, provenance: .estimated, isDemo: false, createdAt: f.createdAt)
            e.slotRaw = f.slot; e.foodID = f.foodID; e.recipeID = f.recipeID; e.restaurantDishID = f.restaurantDishID
            e.grams = f.grams; e.servings = f.servings; e.unitRaw = f.unit
            e.fiberG = f.fiberG; e.sugarsG = f.sugarsG; e.sodiumMg = f.sodiumMg; e.saturatedFatG = f.saturatedFatG
            e.kcalLow = f.kcalLow; e.kcalHigh = f.kcalHigh
            e.sourceRaw = f.source; e.provenanceRaw = f.provenance; e.mealLogID = f.mealLogID
            context.insert(e)
        }
        insert(b.pantry, existing: ids(PantryItem.self, \.id), id: \.id) { p in
            context.insert(PantryItem(id: p.id, foodID: p.foodID, name: p.name, grams: p.grams, isDemo: false, updatedAt: p.updatedAt))
        }
        insert(b.groceries, existing: ids(GroceryItem.self, \.id), id: \.id) { g in
            let item = GroceryItem(id: g.id, weekStart: g.weekStart, foodID: g.foodID, name: g.name, categoryRaw: g.category)
            item.neededG = g.neededG; item.fromPantryG = g.fromPantryG; item.packages = g.packages
            item.packageLabel = g.packageLabel; item.packageG = g.packageG; item.priceUSD = g.priceUSD
            item.isEstimate = g.isEstimate; item.isChecked = g.isChecked; item.addedToPantry = g.addedToPantry
            item.sortIndex = g.sortIndex; item.addedFromRecipe = g.addedFromRecipe
            context.insert(item)
        }
        insert(b.groceryPrices, existing: ids(GroceryPriceEntry.self, \.id), id: \.id) { p in
            context.insert(GroceryPriceEntry(id: p.id, foodID: p.foodID, priceUSD: p.priceUSD, packageG: p.packageG,
                                             packageLabel: p.packageLabel, isDemo: false, updatedAt: p.updatedAt))
        }
        insert(b.savedMeals, existing: ids(SavedMeal.self, \.id), id: \.id) { s in
            let meal = SavedMeal(id: s.id, name: s.name, foodID: s.foodID, recipeID: s.recipeID, grams: s.grams, servings: s.servings,
                                 unit: PortionUnit(rawValue: s.unit) ?? .serving,
                                 nutrients: Nutrients(kcal: s.kcal, proteinG: s.proteinG, carbsG: s.carbsG, fatG: s.fatG),
                                 isFavourite: s.isFavourite, isDemo: false, lastUsedAt: s.lastUsedAt)
            meal.unitRaw = s.unit; meal.useCount = s.useCount
            context.insert(meal)
        }
        insert(b.nutritionPlans, existing: ids(NutritionPlanRecord.self, \.id), id: \.id) { p in
            let record = NutritionPlanRecord(id: p.id, weekStart: p.weekStart, planData: p.planData, isDemo: false, createdAt: p.createdAt)
            record.prepDoneRaw = p.prepDone
            record.updatedAt = p.updatedAt
            context.insert(record)
        }
        let knownSets = ids(WorkoutSetRecord.self, \.id)
        insert(b.workouts, existing: ids(WorkoutSessionRecord.self, \.id), id: \.id) { w in
            let session = WorkoutSessionRecord(id: w.id, plannedSessionID: w.plannedSessionID, title: w.title,
                                               focus: SessionFocus(rawValue: w.focus) ?? .fullBody, startedAt: w.startedAt)
            session.focusRaw = w.focus; session.endedAt = w.endedAt; session.pausedAt = w.pausedAt
            session.pausedSeconds = w.pausedSeconds; session.statusRaw = w.status; session.proposalRaw = w.proposal
            session.notes = w.notes; session.createdAt = w.createdAt; session.activityRaw = w.activity; session.energyKcal = w.energyKcal
            context.insert(session)
            for s in w.sets where !knownSets.contains(s.id) {
                let set = WorkoutSetRecord(id: s.id, exerciseID: s.exerciseID, exerciseOrder: s.exerciseOrder, setIndex: s.setIndex,
                                           prescribedRepsLow: s.prescribedRepsLow, prescribedRepsHigh: s.prescribedRepsHigh,
                                           prescribedLoadKg: s.prescribedLoadKg, prescribedDurationSeconds: s.prescribedDurationSeconds,
                                           restSeconds: s.restSeconds)
                set.actualReps = s.actualReps; set.actualLoadKg = s.actualLoadKg; set.actualDurationSeconds = s.actualDurationSeconds
                set.rpe = s.rpe; set.painFlag = s.painFlag; set.painKindRaw = s.painKind; set.notes = s.notes
                set.statusRaw = s.status; set.completedAt = s.completedAt; set.substitutedFromID = s.substitutedFromID
                context.insert(set)
                set.session = session
            }
        }
        // Sleep: also skip a night this iPhone already has from the same source.
        let sleeps = (try? context.fetch(FetchDescriptor<SleepEntry>())) ?? []
        insert(b.sleep, existing: Set(sleeps.map(\.id)), keys: Set(sleeps.map { DataBackup.momentKey($0.night, $0.sourceID) }),
               id: \.id, key: { DataBackup.momentKey($0.night, $0.sourceID) }) { s in
            let origin = SleepEntry.Origin(rawValue: s.origin) ?? .manual
            let entry = SleepEntry(id: s.id, night: SleepNight(night: s.night, source: .manual, asleepSeconds: nil),
                                   origin: origin == .healthKit ? .manual : origin)
            entry.bedtime = s.bedtime; entry.wakeTime = s.wakeTime; entry.asleepMinutes = s.asleepMinutes
            entry.inBedMinutes = s.inBedMinutes; entry.awakeMinutes = s.awakeMinutes; entry.coreMinutes = s.coreMinutes
            entry.deepMinutes = s.deepMinutes; entry.remMinutes = s.remMinutes; entry.interruptions = s.interruptions
            entry.sourceID = s.sourceID; entry.sourceName = s.sourceName; entry.provenanceRaw = s.provenance
            entry.updatedAt = s.updatedAt
            context.insert(entry)
        }
        insert(b.checkIns, existing: ids(RecoveryCheckIn.self, \.id), id: \.id) { c in
            let checkIn = RecoveryCheckIn(id: c.id, date: c.date, fatigue: c.fatigue, soreness: c.soreness, mood: c.mood, note: c.note)
            checkIn.createdAt = c.createdAt
            context.insert(checkIn)
        }
        insert(b.measurements, existing: ids(BodyMeasurement.self, \.id), id: \.id) { m in
            let row = BodyMeasurement(id: m.id, date: m.date, waistCm: m.waistCm, chestCm: m.chestCm, armCm: m.armCm, hipsCm: m.hipsCm,
                                      bodyFatPercent: m.bodyFatPercent, note: m.note)
            row.bodyFatMethodRaw = m.bodyFatMethod; row.enteredUnitRaw = m.enteredUnit; row.provenanceRaw = m.provenance
            row.sourceRaw = m.source == BodyMeasurement.Source.healthKit.rawValue ? BodyMeasurement.Source.manual.rawValue : m.source
            row.createdAt = m.createdAt
            context.insert(row)
        }
        // Photos come back only with their image; a record without one would show a broken tile.
        let photos = b.photos.filter { $0.image != nil }
        result.photosMissing = b.photos.count - photos.count
        var savedPhotos: [UUID: ProgressPhotoFiles.Saved] = [:]
        for p in DataBackup.newItems(photos, existingIDs: ids(ProgressPhoto.self, \.id), id: \.id) {
            if let image = p.image, let saved = try? await ProgressPhotoFiles.save(image) { savedPhotos[p.id] = saved }
        }
        insert(photos, existing: ids(ProgressPhoto.self, \.id), id: \.id) { p in
            guard let saved = savedPhotos[p.id] else { result.added -= 1; result.skipped += 1; return }
            let photo = ProgressPhoto(id: p.id, takenAt: p.takenAt, pose: ProgressPhoto.Pose(rawValue: p.pose) ?? .front,
                                      fileName: saved.fileName, weightKg: p.weightKg, pixelWidth: p.pixelWidth, pixelHeight: p.pixelHeight)
            photo.createdAt = p.createdAt
            context.insert(photo)
        }
        insert(b.journal, existing: ids(JournalEntry.self, \.id), id: \.id) { j in
            let entry = JournalEntry(id: j.id, date: j.date, kind: JournalEntry.Kind(rawValue: j.kind) ?? .lab, customName: j.customName,
                                     value: j.value, secondValue: j.secondValue, unit: j.unit, referenceLow: j.referenceLow,
                                     referenceHigh: j.referenceHigh, source: j.source, severity: j.severity, note: j.note)
            entry.labRaw = j.lab; entry.symptomRaw = j.symptom; entry.createdAt = j.createdAt
            context.insert(entry)
        }
        insert(b.recipes, existing: ids(UserRecipe.self, \.id), id: \.id) { r in
            let draft = RecipeDraft(name: r.name, cuisine: r.cuisine, mealType: MealSlot(rawValue: r.mealType) ?? .lunch, summary: r.summary,
                                    servings: r.servings, ingredients: r.ingredients, steps: r.steps, cookMinutes: r.cookMinutes,
                                    kcal: r.kcal, proteinG: r.proteinG, carbsG: r.carbsG, fatG: r.fatG, foodKey: r.foodKey)
            let recipe = UserRecipe(draft, source: UserRecipe.Source(rawValue: r.source) ?? .ai, isDemo: false, id: r.id, createdAt: r.createdAt)
            recipe.mealTypeRaw = r.mealType
            context.insert(recipe)
        }
        try? context.save()

        // Tracked nights, into the person's own folder even while sample mode is on.
        let root = DataBackupBuilder.personalNightRoot
        insert(b.nights, existing: Set(NightStore.all(in: root).map(\.id)), id: \.id) { NightStore.save($0, in: root) }

        // Coach chats.
        for c in b.coachChats {
            let store = c.kind == "direct" ? ai.directCoach.chats : ai.coach.chats
            if store.restore(c.chat, messages: c.messages) { result.added += 1 } else { result.skipped += 1 }
        }

        // Profile, reminders and training: merge keeps what this iPhone has.
        if let profile = b.profile, overwrite || (model.usesSampleProfile ? ProfileStore.live.load() == nil : model.profile == nil) {
            if model.usesSampleProfile { try? ProfileStore.live.save(profile) } else { model.update { $0 = profile } }
            result.settings += 1
        }
        if let reminders = b.reminders, overwrite || ReminderSettingsStore.live.load() == nil {
            try? ReminderSettingsStore.live.save(reminders)
            result.settings += 1
        }
        if let training = b.training, overwrite || TrainingSettingsStore.live.load() == nil {
            try? TrainingSettingsStore.live.save(training)
            result.settings += 1
        }
        result.settings += await BackupSettings.apply(b.settings, overwrite: overwrite)
        return result
    }

    /// "Replace all": removes what a backup holds. Rows that came from Apple Health stay (FORM reads
    /// them from Health again anyway), and so do the profile photo, sign-in and AI keys.
    private static func wipe(context: ModelContext, ai: AIServices) {
        func remove<T: PersistentModel>(_ type: T.Type, keep: (T) -> Bool = { _ in false }, before: (T) -> Void = { _ in }) {
            for row in (try? context.fetch(FetchDescriptor<T>())) ?? [] where !keep(row) {
                before(row)
                context.delete(row)
            }
        }
        let healthWeight = WeightLog.Source.healthKit.rawValue
        let healthBody = BodyMeasurement.Source.healthKit.rawValue
        let healthSleep = SleepEntry.Origin.healthKit.rawValue
        remove(WeightLog.self, keep: { $0.sourceRaw == healthWeight })
        remove(MealLog.self)
        remove(WaterLog.self)
        remove(FoodLogEntry.self)
        remove(PantryItem.self)
        remove(GroceryItem.self)
        remove(GroceryPriceEntry.self)
        remove(SavedMeal.self)
        remove(NutritionPlanRecord.self)
        remove(WorkoutSetRecord.self)
        remove(WorkoutSessionRecord.self)
        remove(SleepEntry.self, keep: { $0.originRaw == healthSleep })
        remove(RecoveryCheckIn.self)
        remove(BodyMeasurement.self, keep: { $0.sourceRaw == healthBody })
        remove(ProgressPhoto.self, before: { ProgressPhotoFiles.delete(fileName: $0.fileName) })
        remove(JournalEntry.self)
        remove(UserRecipe.self, before: { RecipeImageStore.delete($0.imageFileName) })
        try? context.save()
        NightStore.deleteAll(in: DataBackupBuilder.personalNightRoot)
        for store in [ai.coach.chats, ai.directCoach.chats] {
            store.onErase?()
            store.deleteAll()
        }
    }
}
