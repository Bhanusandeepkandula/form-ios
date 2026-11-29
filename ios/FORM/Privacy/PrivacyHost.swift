import Foundation
import SwiftData
import FormCore

/// Everything stored on this iPhone, as one JSON document the user can keep or share.
struct LocalExport: Encodable {
    struct WeighIn: Encodable {
        var id: UUID
        var date: Date
        var kg: Double
        var source: String
        var supersededBy: UUID?
        var createdAt: Date
    }

    struct Meal: Encodable {
        var id: UUID
        var day: Date
        var slot: Int
        var name: String
        var status: String
        var kcal: Double
        var proteinG: Double
        var isEstimate: Bool
        var isSampleData: Bool
        var updatedAt: Date
    }

    var format = "form.local-export"
    var formatVersion = 1
    var exportedAt = Date.now
    var isSampleData: Bool
    var profile: Profile?
    var weighIns: [WeighIn]
    var meals: [Meal]
    var aiConsent: AIConsent?
    var coachMemoryEnabled: Bool?
    var coachMessages: [ChatMessage]?
    var proposalHistory: [ProposalRecord]?
    /// Apple Health data is not copied; it stays in the Health app, which has its own export.
    var appleHealthNote = "Apple Health data stays in the Health app and is not included. Export it from Health, profile, Export all health data."

    @MainActor
    static func make(profile: Profile?, isDemo: Bool, weights: [WeightLog], meals: [MealLog]) -> LocalExport {
        LocalExport(
            isSampleData: isDemo, profile: profile,
            weighIns: weights.map { WeighIn(id: $0.id, date: $0.date, kg: $0.kg, source: $0.sourceRaw,
                                            supersededBy: $0.supersededBy, createdAt: $0.createdAt) },
            meals: meals.map { Meal(id: $0.id, day: $0.day, slot: $0.slot, name: $0.name, status: $0.statusRaw,
                                    kcal: $0.kcal, proteinG: $0.proteinG, isEstimate: $0.isEstimate,
                                    isSampleData: $0.isDemo, updatedAt: $0.updatedAt) })
    }

    /// Writes the export to a protected temporary file for `ShareLink`.
    func write() throws -> URL {
        let encoder = JSONCoding.encoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let dir = FileManager.default.temporaryDirectory.appending(path: "exports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "FORM-export-\(exportedAt.formatted(.iso8601.year().month().day())).json"
        let url = dir.appending(path: name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func removeTemporaryFiles() {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "exports"))
    }
}

/// What the privacy screens need from the app. `live` reads AppModel and SwiftData directly;
/// the lead can pass a custom host when more stores are added (workouts, photos, journal).
struct PrivacyHost {
    var localExport: @MainActor () -> LocalExport
    /// Deletes everything FORM stores on this iPhone. Apple Health is untouched.
    var deleteLocalData: @MainActor () -> Void

    @MainActor
    static func live(model: AppModel, context: ModelContext) -> PrivacyHost {
        PrivacyHost(
            localExport: {
                let weights = (try? context.fetch(FetchDescriptor<WeightLog>(sortBy: [SortDescriptor(\.date)]))) ?? []
                let meals = (try? context.fetch(FetchDescriptor<MealLog>(sortBy: [SortDescriptor(\.day)]))) ?? []
                return LocalExport.make(profile: model.profile, isDemo: model.isDemo, weights: weights, meals: meals)
            },
            deleteLocalData: {
                // In sample mode `context` is the sample store: turn it off first, then delete
                // the person's own records from the store that holds them.
                model.setSampleData(false)
                Store.deleteAll(in: model.personalContext ?? context)
                LocalExport.removeTemporaryFiles()
                if let domain = Bundle.main.bundleIdentifier {
                    UserDefaults.standard.removePersistentDomain(forName: domain)
                }
                model.resetEverything()
            })
    }
}
