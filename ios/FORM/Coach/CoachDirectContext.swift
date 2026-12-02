import Foundation
import FormCore

extension CoachContext {
    /// The on-device coach's context pack: today, 7 and 28 days of every tracker, goals and
    /// today's plan. The sharing flags come from the person's AI consent;
    /// `CoachContext.rendered()` drops every group that isn't shared. Sample data is used only
    /// in demo mode (callers pass logs already filtered to the current mode).
    /// `onDevice` fills every group whatever the consent: Apple's model on this iPhone sends
    /// nothing anywhere. That context never goes to OpenAI.
    @MainActor
    static func make(model: AppModel, consent: AIConsent, meals: [MealLog], weighIns: [WeightLog], water: [WaterLog],
                     workouts: [WorkoutSessionRecord], sleep: [SleepEntry], now: Date = .now,
                     calendar: Calendar = .current, onDevice: Bool = false) -> CoachContext {
        let sharing = onDevice ? Sharing(profile: true, nutrition: true, health: true)
            : Sharing(profile: consent.allows(.profile), nutrition: consent.allows(.nutrition), health: consent.allows(.health))
        var context = CoachContext(sharing: sharing, today: now, isSampleData: model.isDemo)
        let since = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: now)) ?? now

        if sharing.profile, let profile = model.profile {
            let plan = model.plan
            context.ageYears = profile.ageYears
            context.sex = profile.sex.rawValue
            context.heightCm = profile.heightCm
            context.weightKg = profile.weightKg
            context.activity = profile.activity?.title.lowercased()
            context.diet = profile.diet.title.lowercased()
            context.allergies = profile.allergies
            // Recipe preferences, so the coach's recipe cards follow them like Create with AI.
            let preferences = model.recipePreferences
            context.recipePreferences = RecipeDrafting.constraintLines(preferences, planProteinG: plan?.protein)
            context.dislikes = preferences.dislikeTags
            // Same wording FORM's server receives (CoachSync.swift).
            context.constraints = ProfileSyncPatch(profile: profile).medicalConstraints ?? []
            context.calories = plan?.calories
            context.protein = plan?.protein
            context.milestoneKg = (plan?.milestones.first { $0.percent == profile.milestonePercent } ?? plan?.milestones.first)?.targetKg
            context.stepGoal = StepGoal.current
            context.waterGoalMl = WaterGoal.goal(weightKg: weighIns.last { $0.supersededBy == nil }?.kg ?? profile.weightKg,
                                                 isTrainingDay: false)
            if let next = PlatformRouter.shared.nextWorkout, let date = next.date, calendar.isDate(date, inSameDayAs: now) {
                let minutes = next.durationMinutes.map { ", \($0) min" } ?? ""
                context.plannedToday = ["Workout planned: \(next.name)\(minutes)"]
            }
        }

        if sharing.nutrition {
            let recent = meals.filter { $0.day >= since && $0.isDemo == model.isDemo }
            let today = recent.filter { calendar.isDate($0.day, inSameDayAs: now) }.map(\.entry)
            let ledger = DayLedger(entries: today)
            context.eatenKcal = ledger.eatenKcal
            context.estimatedKcal = ledger.estimatedKcal
            context.plannedKcal = ledger.plannedRemainingKcal
            context.eatenProteinG = ledger.eatenProteinG
            context.mealsLogged = today.filter { $0.status != .planned }.count
            // Per day, from the same ledger the Food page uses, so planned meals never count.
            let byDay = Dictionary(grouping: recent) { calendar.startOfDay(for: $0.day) }
                .mapValues { DayLedger(entries: $0.map(\.entry)) }
                .filter { $0.value.eatenKcal > 0 }
            context.kcalDays = byDay.map { DatedValue(date: $0.key, value: $0.value.eatenKcal) }.sorted { $0.date < $1.date }
            context.proteinDays = byDay.map { DatedValue(date: $0.key, value: $0.value.eatenProteinG) }.sorted { $0.date < $1.date }
            context.waterDays = dailyTotals(water.filter { $0.date >= since && $0.isDemo == model.isDemo }
                .map { DatedValue(date: $0.date, value: $0.ml) }, calendar: calendar)
        }

        if sharing.health {
            context.steps = lastDays(model.stepsWeek, days: 28, today: now, calendar: calendar)
            let done = workouts.filter { $0.startedAt >= since && $0.isDemo == model.isDemo && $0.status == .completed }
            context.exerciseMinutes = dailyTotals(done.compactMap { w in
                w.endedAt.map { DatedValue(date: w.startedAt, value: max(0, ($0.timeIntervalSince(w.startedAt) - w.pausedSeconds) / 60).rounded()) }
            }, calendar: calendar)
            // One value per night: the longest record when several sources logged it.
            let nights = Dictionary(grouping: sleep.filter { $0.night >= since && $0.isDemo == model.isDemo }) { calendar.startOfDay(for: $0.night) }
                .compactMapValues { $0.compactMap(\.asleepMinutes).max() }
            context.sleepHours = nights.map { DatedValue(date: $0.key, value: $0.value / 60) }.sorted { $0.date < $1.date }
            let current = weighIns.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) }
            context.weightsKg = lastDays(current, days: 28, today: now, calendar: calendar)
        }
        return context
    }
}
