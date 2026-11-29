import Foundation
import FormCore

// The server builds the coach's context itself, from what this iPhone syncs with consent:
// the profile (`PATCH /v1/profile`, only with the Profile switch) and one minimised summary per
// day (`PUT /v1/health/daily/{day}`, only with Nutrition logs or Health summaries, which also
// grant the server's `health_sync` and `ai_health_sharing`). Raw HealthKit samples, meal photos
// and free-text notes are never synced. Sample (demo) data is never synced.

/// `ProfilePatch` (strict). Values outside the server's ranges are dropped, not clamped.
struct ProfileSyncPatch: Encodable, Sendable, Equatable {
    var ageYears: Int?
    var sex: String?
    var heightCm: Double?
    var weightKg: Double?
    var activity: String?
    var population: String?
    var diet: String?
    var cuisines: [String]?
    var allergies: [String]?
    var medicalConstraints: [String]?
    var kidneyFunctionConfirmed: Bool?
    var weeklyBudgetUSD: Double?
    var sleepStart: String?
    var sleepEnd: String?
    var timezone: String?
    /// Encode every field as null (lists as empty), which clears the server copy.
    var clearAll = false

    enum CodingKeys: String, CodingKey {
        case ageYears = "age_years", sex, heightCm = "height_cm", weightKg = "weight_kg", activity, population, diet
        case cuisines, allergies, medicalConstraints = "medical_constraints"
        case kidneyFunctionConfirmed = "kidney_function_confirmed", weeklyBudgetUSD = "weekly_budget_usd"
        case sleepStart = "sleep_start", sleepEnd = "sleep_end", timezone
    }

    static var cleared: ProfileSyncPatch { ProfileSyncPatch(clearAll: true) }

    init(ageYears: Int? = nil, sex: String? = nil, heightCm: Double? = nil, weightKg: Double? = nil, activity: String? = nil,
         population: String? = nil, diet: String? = nil, cuisines: [String]? = nil, allergies: [String]? = nil,
         medicalConstraints: [String]? = nil, kidneyFunctionConfirmed: Bool? = nil, weeklyBudgetUSD: Double? = nil,
         sleepStart: String? = nil, sleepEnd: String? = nil, timezone: String? = nil, clearAll: Bool = false) {
        self.ageYears = ageYears; self.sex = sex; self.heightCm = heightCm; self.weightKg = weightKg
        self.activity = activity; self.population = population; self.diet = diet; self.cuisines = cuisines
        self.allergies = allergies; self.medicalConstraints = medicalConstraints
        self.kidneyFunctionConfirmed = kidneyFunctionConfirmed; self.weeklyBudgetUSD = weeklyBudgetUSD
        self.sleepStart = sleepStart; self.sleepEnd = sleepEnd; self.timezone = timezone; self.clearAll = clearAll
    }

    init(profile p: Profile, timezone: String = TimeZone.current.identifier) {
        func within<T: Comparable>(_ v: T?, _ r: ClosedRange<T>) -> T? { v.flatMap { r.contains($0) ? $0 : nil } }
        func list(_ items: [String], max: Int) -> [String] {
            Array(items.map { String($0.trimmingCharacters(in: .whitespaces).prefix(60)) }.filter { !$0.isEmpty }.prefix(max))
        }
        var constraints: [String] = []
        if p.kidney == .impaired { constraints.append("kidney disease, clinician sets protein") }
        if p.isPregnantOrBreastfeeding { constraints.append("pregnant or breastfeeding, clinician sets targets") }
        if p.hasEatingDisorderHistory { constraints.append("history of disordered eating, no calorie deficit") }
        switch p.clearance {
        case .notYet: constraints.append("not yet cleared for exercise, walking and mobility only")
        case .restricted: constraints.append("cleared for exercise with clinician limits")
        case .cleared: break
        }
        self.init(
            ageYears: within(p.ageYears, 13...110), sex: p.sex.rawValue,
            heightCm: within(p.heightCm.map { ($0 * 10).rounded() / 10 }, 90...250),
            weightKg: within(p.weightKg.map { ($0 * 10).rounded() / 10 }, 25...400),
            activity: p.activity?.rawValue, population: p.useAsianThresholds ? "asian" : "general",
            diet: String(p.diet.rawValue.prefix(32)), cuisines: list(p.cuisines, max: 20), allergies: list(p.allergies, max: 30),
            medicalConstraints: constraints,
            kidneyFunctionConfirmed: p.kidney == .normal ? true : (p.kidney == .impaired ? false : nil),
            weeklyBudgetUSD: within(p.weeklyBudgetUSD, 0...2000),
            sleepStart: Self.hhmm(p.bedtimeMinutes), sleepEnd: Self.hhmm(p.wakeMinutes), timezone: timezone)
    }

    static func hhmm(_ minutes: Int) -> String? {
        guard (0..<1440).contains(minutes) else { return nil }
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if clearAll {
            for key in [CodingKeys.ageYears, .sex, .heightCm, .weightKg, .activity, .population, .diet,
                        .kidneyFunctionConfirmed, .weeklyBudgetUSD, .sleepStart, .sleepEnd] {
                try c.encodeNil(forKey: key)
            }
            for key in [CodingKeys.cuisines, .allergies, .medicalConstraints] { try c.encode([String](), forKey: key) }
            return
        }
        try c.encodeIfPresent(ageYears, forKey: .ageYears)
        try c.encodeIfPresent(sex, forKey: .sex)
        try c.encodeIfPresent(heightCm, forKey: .heightCm)
        try c.encodeIfPresent(weightKg, forKey: .weightKg)
        try c.encodeIfPresent(activity, forKey: .activity)
        try c.encodeIfPresent(population, forKey: .population)
        try c.encodeIfPresent(diet, forKey: .diet)
        try c.encodeIfPresent(cuisines, forKey: .cuisines)
        try c.encodeIfPresent(allergies, forKey: .allergies)
        try c.encodeIfPresent(medicalConstraints, forKey: .medicalConstraints)
        try c.encodeIfPresent(kidneyFunctionConfirmed, forKey: .kidneyFunctionConfirmed)
        try c.encodeIfPresent(weeklyBudgetUSD, forKey: .weeklyBudgetUSD)
        try c.encodeIfPresent(sleepStart, forKey: .sleepStart)
        try c.encodeIfPresent(sleepEnd, forKey: .sleepEnd)
        try c.encodeIfPresent(timezone, forKey: .timezone)
    }
}

/// `DailySummaryIn` (strict). Each field is included only if its consent switch is on; the
/// server replaces the whole day on every PUT, so a switched-off field is cleared too.
struct DailySummarySync: Encodable, Sendable, Equatable {
    var intakeKcal: Double?
    var proteinG: Double?
    var steps: Int?
    var weightKg: Double?
    var waterMl: Double?
    var exerciseMinutes: Int?
    var sleepMinutes: Int?
    var provenance: [String: String]

    enum CodingKeys: String, CodingKey {
        case intakeKcal = "intake_kcal", proteinG = "protein_g", steps, weightKg = "weight_kg", waterMl = "water_ml"
        case exerciseMinutes = "exercise_minutes", sleepMinutes = "sleep_minutes", provenance
    }

    /// nil when neither summary switch is on (the server then holds no summaries at all, since
    /// `health_sync` is withdrawn). Otherwise the full day, so a switched-off field is cleared.
    static func make(meals: [MealEntry], stepsToday: Double?, weightToday: (kg: Double, fromHealth: Bool)?,
                     waterMl: Double? = nil, exerciseMinutes: Double? = nil, sleepMinutes: Double? = nil,
                     consent: AIConsent) -> DailySummarySync? {
        guard consent.allows(.nutrition) || consent.allows(.health) else { return nil }
        var s = DailySummarySync(provenance: [:])
        if consent.allows(.nutrition) {
            let ledger = DayLedger(entries: meals)
            if ledger.eatenKcal > 0 {
                s.intakeKcal = min(20_000, ledger.eatenKcal.rounded())
                s.proteinG = min(1_000, ledger.eatenProteinG.rounded())
                let kind = ledger.estimatedKcal > 0 ? "estimated" : "manual"
                s.provenance["intake_kcal"] = kind
                s.provenance["protein_g"] = kind
            }
            if let waterMl, waterMl > 0 {
                s.waterMl = min(20_000, waterMl.rounded())
                s.provenance["water_ml"] = "manual"
            }
        }
        if consent.allows(.health) {
            if let steps = stepsToday, steps >= 0 {
                s.steps = min(200_000, Int(steps.rounded()))
                s.provenance["steps"] = "healthkit"
            }
            if let w = weightToday, (25...400).contains(w.kg) {
                s.weightKg = (w.kg * 10).rounded() / 10
                s.provenance["weight_kg"] = w.fromHealth ? "healthkit" : "manual"
            }
            if let exerciseMinutes, exerciseMinutes > 0 {
                s.exerciseMinutes = min(1_440, Int(exerciseMinutes.rounded()))
                s.provenance["exercise_minutes"] = "manual"
            }
            if let sleepMinutes, sleepMinutes > 0 {
                s.sleepMinutes = min(1_440, Int(sleepMinutes.rounded()))
                s.provenance["sleep_minutes"] = "measured"
            }
        }
        return s
    }
}

enum SyncPaths {
    static let profile = "/v1/profile"
    static func daily(_ day: Date, calendar: Calendar = .current) -> String {
        "/v1/health/daily/\(day.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()))"
    }
}

extension AIServices {
    /// Sends the consented profile and today's summary when they changed. Skipped for sample
    /// data, when signed out, and when AI sharing is off. Offline changes queue.
    func syncCoachData(profile: Profile?, mealsToday: [MealEntry], stepsToday: Double?,
                       weightToday: (kg: Double, fromHealth: Bool)?, waterMl: Double? = nil, exerciseMinutes: Double? = nil,
                       sleepMinutes: Double? = nil, isDemo: Bool) async {
        guard isConfigured, auth.isSignedIn, consent.allowsAI, !isDemo else { return }
        await ensureConsentSynced()

        if consent.consent.allows(.profile), let profile,
           let endpoint = try? Endpoint.json(.patch, SyncPaths.profile, body: ProfileSyncPatch(profile: profile)),
           endpoint.body != lastProfileSync {
            if (try? await perform(endpoint, label: "profile.sync")) != nil { lastProfileSync = endpoint.body }
        }

        if let summary = DailySummarySync.make(meals: mealsToday, stepsToday: stepsToday, weightToday: weightToday,
                                               waterMl: waterMl, exerciseMinutes: exerciseMinutes, sleepMinutes: sleepMinutes,
                                               consent: consent.consent),
           let endpoint = try? Endpoint.json(.put, SyncPaths.daily(.now), body: summary, idempotencyKey: nil),
           endpoint.body != lastDailySync {
            if (try? await perform(endpoint, label: "daily.sync")) != nil { lastDailySync = endpoint.body }
        }
    }

    /// Profile switch turned off: clear the server's copy (the patch sets every field to null).
    func clearServerProfileIfNeeded() async {
        guard isConfigured, auth.isSignedIn, !consent.consent.allows(.profile),
              let endpoint = try? Endpoint.json(.patch, SyncPaths.profile, body: ProfileSyncPatch.cleared),
              endpoint.body != lastProfileSync else { return }
        if (try? await perform(endpoint, label: "profile.clear")) != nil { lastProfileSync = endpoint.body }
    }
}

/// Today's deterministic numbers, shown when the coach is unavailable. Computed on the device
/// from FormCore only, so it works offline and never depends on AI.
struct TodaySnapshot: Sendable, Equatable {
    var calories: ValueRange?
    var protein: ValueRange?
    var eatenKcal: Double
    var estimatedKcal: Double
    var plannedKcal: Double
    var eatenProteinG: Double
    var plannedProteinG: Double
    var blocker: String?
    var stepsToday: Double?

    init(plan: EnergyPlan?, meals: [MealEntry], stepsToday: Double?) {
        let ledger = DayLedger(entries: meals)
        calories = plan?.calories
        protein = plan?.protein
        eatenKcal = ledger.eatenKcal
        estimatedKcal = ledger.estimatedKcal
        plannedKcal = ledger.plannedRemainingKcal
        eatenProteinG = ledger.eatenProteinG
        plannedProteinG = ledger.plannedRemainingProteinG
        blocker = plan?.blockers.first?.message
        self.stepsToday = stepsToday
    }

    /// Plain guidance from the numbers alone. Never suggests eating below the range.
    var line: String {
        guard let calories else { return blocker ?? "Finish your profile to see today's targets." }
        if eatenKcal > calories.upper {
            return "You're above today's range. That's fine, one day doesn't change the plan."
        }
        let toLower = max(0, calories.lower - eatenKcal)
        if toLower == 0 { return "You're within today's range." }
        return "About \(Format.number(toLower))–\(Format.number(max(0, calories.upper - eatenKcal))) kcal left in today's range."
    }
}
