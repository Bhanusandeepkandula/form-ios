import Foundation
import HealthKit
import Observation
import SwiftData
import FormCore

/// Hourly steps for the "today vs your usual" card. HealthKitService only has daily sums, so
/// this reads hours with its own store (Apple allows several; one per feature is fine).
/// Integration note: this can move into HealthKitService as `hourlySteps(from:through:)`.
@MainActor
final class OverviewHealthReader {
    static let shared = OverviewHealthReader()
    private let store = HKHealthStore()

    /// Hourly step sums from `start` through now. Hours without samples are left out.
    func hourlySteps(from start: Date, now: Date = .now) async -> [DatedValue] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: start)
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.stepCount),
            predicate: HKQuery.predicateForSamples(withStart: from, end: now))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: .cumulativeSum, anchorDate: from,
            intervalComponents: DateComponents(hour: 1))
        let health = ((try? await query.result(for: store))?.statistics() ?? []).compactMap { stats in
            stats.sumQuantity().map { DatedValue(date: stats.startDate, value: $0.doubleValue(for: .count())) }
        }
        // No Health access on this install: the iPhone's own step counter for the last 7 days.
        return health.isEmpty ? await PedometerHistory.hourlySteps(from: start, now: now) : health
    }
}

/// Builds the Overview's context from Apple Health and FORM's logs. Sample data only in demo mode.
@MainActor
enum OverviewContextBuilder {
    static func make(model: AppModel, meals: [MealLog], water: [WaterLog], workouts: [WorkoutSessionRecord],
                     sleep: [SleepEntry], weighIns: [WeightLog], now: Date = .now) async -> OverviewContext {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let year = calendar.component(.year, from: today)
        // Back to 1 January last year, for the year-on-year card.
        let yearStart = calendar.date(from: DateComponents(year: year - 1, month: 1, day: 1)) ?? today
        let recent = calendar.date(byAdding: .day, value: -35, to: today) ?? today
        let mode = model.isDemo

        var context = OverviewContext(now: now, person: person(model: model, weighIns: weighIns), stepGoal: StepGoal.current,
                                      isSampleData: mode)

        if mode {
            let activity = HistoryDemo.activity(from: yearStart, through: now, calendar: calendar)
            context.steps = activity.steps
            context.distanceMeters = activity.distanceMeters.filter { $0.date >= recent }
            context.activeKcal = activity.activeKcal.filter { $0.date >= recent }
            context.hourlySteps = SampleActivity.hourlySteps(
                from: calendar.date(byAdding: .day, value: -14, to: today) ?? today, now: now, calendar: calendar)
        } else {
            let activity = await model.health.activity(from: yearStart, through: now)
            context.steps = activity.steps
            context.distanceMeters = activity.distanceMeters.filter { $0.date >= recent }
            context.activeKcal = activity.activeKcal.filter { $0.date >= recent }
            context.activeMinutes = await model.health.dailySums(.appleExerciseTime, unit: .minute(), from: recent, through: now)
            context.hourlySteps = await OverviewHealthReader.shared.hourlySteps(
                from: calendar.date(byAdding: .day, value: -14, to: today) ?? today, now: now)
        }

        // Workouts finished in FORM count when Apple Health has no minutes for that day.
        let done = workouts.filter { $0.startedAt >= recent && $0.isDemo == mode && $0.status == .completed }
        let formMinutes = done.compactMap { w in
            w.endedAt.map { DatedValue(date: w.startedAt, value: max(0, ($0.timeIntervalSince(w.startedAt) - w.pausedSeconds) / 60).rounded()) }
        }
        let healthDays = Set(context.activeMinutes.map { calendar.startOfDay(for: $0.date) })
        context.activeMinutes += OverviewDates.byDay(formMinutes, calendar: calendar)
            .filter { !healthDays.contains($0.key) }
            .map { DatedValue(date: $0.key, value: $0.value) }
        context.activeMinutes.sort { $0.date < $1.date }

        context.waterMl = water.filter { $0.date >= recent && $0.isDemo == mode }.map { DatedValue(date: $0.date, value: $0.ml) }
        let byDay = Dictionary(grouping: meals.filter { $0.day >= recent && $0.isDemo == mode }) { calendar.startOfDay(for: $0.day) }
            .mapValues { DayLedger(entries: $0.map(\.entry)) }
            .filter { $0.value.eatenKcal > 0 }
        context.proteinG = byDay.map { DatedValue(date: $0.key, value: $0.value.eatenProteinG) }.sorted { $0.date < $1.date }
        // One value per night: the longest record when several sources logged it.
        context.sleepHours = Dictionary(grouping: sleep.filter { $0.night >= recent && $0.isDemo == mode }) { calendar.startOfDay(for: $0.night) }
            .compactMapValues { $0.compactMap(\.asleepMinutes).max() }
            .map { DatedValue(date: $0.key, value: $0.value / 60) }
            .sorted { $0.date < $1.date }
        context.weightsKg = weighIns.filter { $0.supersededBy == nil && $0.date >= recent }.map { DatedValue(date: $0.date, value: $0.kg) }
        return context
    }

    static func person(model: AppModel, weighIns: [WeightLog]) -> OverviewContext.Person {
        guard let profile = model.profile else { return OverviewContext.Person() }
        let plan = model.plan
        let weight = weighIns.last { $0.supersededBy == nil }?.kg ?? profile.weightKg
        return OverviewContext.Person(
            ageYears: profile.ageYears, sex: profile.sex, heightCm: profile.heightCm, weightKg: weight,
            clearance: profile.clearance, isPregnantOrBreastfeeding: profile.isPregnantOrBreastfeeding,
            hasEatingDisorderHistory: profile.hasEatingDisorderHistory, kidneyImpaired: profile.kidney == .impaired,
            calories: plan?.calories, proteinG: plan?.protein,
            milestoneKg: (plan?.milestones.first { $0.percent == profile.milestonePercent } ?? plan?.milestones.first)?.targetKg,
            waterGoalMl: WaterGoal.goal(weightKg: weight, isTrainingDay: false),
            diet: profile.diet.title.lowercased())
    }
}

/// The week's plan: numbers from the guardrails, words from the AI or FORM's templates.
/// Cached on the phone (complete file protection, no backup) and rewritten each Monday or on demand.
@MainActor
@Observable
final class OverviewPlanStore {
    static let shared = OverviewPlanStore()
    /// Sample mode's plan, kept apart so it never replaces the person's own.
    static let sample = OverviewPlanStore(url: FileManager.default.temporaryDirectory.appending(path: "overview-plan-sample.json"))

    private(set) var plan: OverviewWeekPlan?
    private(set) var isWriting = false

    private let url: URL
    @ObservationIgnored private var lastAIAttempt: Date?

    init(url: URL? = nil) {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        self.url = url ?? dir.appending(path: "overview-plan.json")
        if let data = try? Data(contentsOf: self.url) {
            plan = try? JSONDecoder().decode(OverviewWeekPlan.self, from: data)
        }
    }

    /// Makes sure there's a plan for this week. The guardrails always run (cheap, and they only
    /// read the 4 weeks before Monday, so the numbers hold all week unless the profile changes);
    /// the AI writes the words only with the person's key, AI consent for health data, real
    /// data and a connection, at most once an hour unless asked.
    func refresh(context: OverviewContext, ai: AIServices, force: Bool = false) async {
        let calendar = Calendar.current
        let targets = OverviewPlanner.make(context, calendar: calendar)
        let useAI = canUseAI(ai, context: context)
        let isSame = plan.map { $0.isCurrent(now: context.now, calendar: calendar) && $0.targets == targets } ?? false
        if !force, isSame, let plan {
            let tried = lastAIAttempt.map { context.now.timeIntervalSince($0) < 3_600 } ?? false
            if plan.text.source == .ai || !useAI || tried { return }
        }
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false }

        // FORM's words show right away; the AI's replace them when they arrive.
        if !isSame || plan == nil {
            save(OverviewWeekPlan(targets: targets, text: OverviewPlanWriter.template(targets), generatedAt: context.now))
        }
        if useAI, let key = ai.openAI.currentKey(),
           let body = try? OverviewPlanWriter.body(model: ai.openAI.modelID, targets: targets, context: context, calendar: calendar) {
            lastAIAttempt = context.now
            if let output = try? await ai.direct.respond(body: body, key: key),
               let written = OverviewPlanWriter.parse(output, targets: targets) {
                save(OverviewWeekPlan(targets: targets, text: written, generatedAt: .now))
            }
        }
    }

    /// Which week of FORM's plan this is ("Week 3"), counted from the first week a plan was
    /// saved on this phone. Week 1 until a second week's plan exists.
    func weekNumber(of plan: OverviewWeekPlan, calendar: Calendar = .current) -> Int {
        let first = UserDefaults.standard.object(forKey: Self.firstWeekKey) as? Date ?? plan.targets.weekStart
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first),
                                           to: calendar.startOfDay(for: plan.targets.weekStart)).day ?? 0
        return max(1, days / 7 + 1)
    }

    private static let firstWeekKey = "overview.plan.firstWeekStart"

    /// Direct mode only (FORM's server has no plan endpoint yet), never with sample data.
    func canUseAI(_ ai: AIServices, context: OverviewContext) -> Bool {
        ai.route == .direct && ai.consent.consent.allows(.health) && ai.network.isOnline && !context.isSampleData
    }

    private func save(_ plan: OverviewWeekPlan) {
        self.plan = plan
        let defaults = UserDefaults.standard
        if (defaults.object(forKey: Self.firstWeekKey) as? Date).map({ $0 > plan.targets.weekStart }) ?? true {
            defaults.set(plan.targets.weekStart, forKey: Self.firstWeekKey)
        }
        guard let data = try? JSONEncoder().encode(plan) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}
