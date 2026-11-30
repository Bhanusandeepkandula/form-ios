import Foundation
import FormCore

/// The user's editable profile. Optional fields mean "skipped", unknown is never zero.
struct Profile: Codable, Equatable, Sendable {
    static let schemaVersion = 1
    var schemaVersion = Profile.schemaVersion

    /// What Today's greeting calls the person. Optional, so profiles saved before it existed
    /// still decode (synthesised Codable uses decodeIfPresent for optionals).
    var name: String?
    var ageYears: Int?
    var heightCm: Double?
    var weightKg: Double?
    var sex: EquationSex = .unspecified
    var activity: ActivityLevel?
    var useAsianThresholds = false
    var waistCm: Double?

    var clearance: ClearanceStatus = .notYet
    var kidney: KidneyStatus = .unknown
    var isPregnantOrBreastfeeding = false
    var hasEatingDisorderHistory = false

    var milestonePercent: Double = 5
    var startDate: Date?
    var cuisines: [String] = []
    var diet: Diet = .nonVegetarian
    var allergies: [String] = []
    var weeklyBudgetUSD: Double = 50
    var bedtimeMinutes: Int = 2 * 60          // 2:00 am, confirmed during onboarding
    var wakeMinutes: Int = 9 * 60             // 9:00 am
    var prefersMetric = false
    var healthKitRequested = false
    /// Recipes > Preferences beyond diet, allergies and cuisines (those stay in the fields
    /// above). Optional, so profiles saved before it existed still decode; its own decoder
    /// never throws.
    var recipePreferences: RecipePreferences?

    /// Raw values match `NutritionDiet`.
    enum Diet: String, Codable, CaseIterable, Sendable {
        case nonVegetarian, pescatarian, eggetarian, vegetarian, vegan, jain
        var title: String { NutritionDiet(rawValue: rawValue)?.title ?? rawValue }
    }

    var planInput: PlanInput {
        PlanInput(ageYears: ageYears, heightCm: heightCm, weightKg: weightKg, sex: sex, activity: activity,
                  population: useAsianThresholds ? .asian : .general, waistCm: waistCm, kidney: kidney,
                  clearance: clearance, isPregnantOrBreastfeeding: isPregnantOrBreastfeeding,
                  hasEatingDisorderHistory: hasEatingDisorderHistory)
    }

    /// Development fixture from the brief (demo mode and UI tests only).
    static var demo: Profile {
        var p = Profile()
        let f = PlanInput.ownerFixture
        p.ageYears = f.ageYears; p.heightCm = f.heightCm; p.weightKg = f.weightKg
        p.sex = f.sex; p.activity = f.activity; p.useAsianThresholds = true
        p.cuisines = ["Andhra", "Telugu", "South Indian"]
        // Started when the two months of sample data begin.
        p.startDate = Calendar.current.date(byAdding: .day, value: -HistoryDemo.pastDays, to: Calendar.current.startOfDay(for: .now))
        return p
    }
}

/// Stores the profile as a small JSON file: protected until first unlock (so widgets/background
/// sync can read it), and excluded from iCloud backup (App Review 5.1.3(ii)).
struct ProfileStore: Sendable {
    let url: URL

    static var live: ProfileStore {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return ProfileStore(url: dir.appending(path: "profile.json"))
    }

    func load() -> Profile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Profile.self, from: data)
    }

    func save(_ profile: Profile) throws {
        let data = try JSONEncoder().encode(profile)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try mutable.setResourceValues(values)
    }

    func delete() { try? FileManager.default.removeItem(at: url) }
}
