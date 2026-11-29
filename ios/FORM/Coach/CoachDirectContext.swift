import Foundation
import FormCore

extension CoachContext {
    /// Today's app data for the on-device coach. The sharing flags come from the person's AI
    /// consent; `CoachContext.rendered()` drops every group that isn't shared.
    @MainActor
    static func make(model: AppModel, consent: AIConsent, mealsToday: [MealEntry], weighIns: [WeightLog],
                     now: Date = .now, calendar: Calendar = .current) -> CoachContext {
        let sharing = Sharing(profile: consent.allows(.profile), nutrition: consent.allows(.nutrition),
                              health: consent.allows(.health))
        var context = CoachContext(sharing: sharing, today: now, isSampleData: model.isDemo)

        if sharing.profile, let profile = model.profile {
            let plan = model.plan
            context.ageYears = profile.ageYears
            context.sex = profile.sex.rawValue
            context.heightCm = profile.heightCm
            context.weightKg = profile.weightKg
            context.activity = profile.activity?.title.lowercased()
            context.diet = profile.diet.title.lowercased()
            context.allergies = profile.allergies
            // Same wording FORM's server receives (CoachSync.swift).
            context.constraints = ProfileSyncPatch(profile: profile).medicalConstraints ?? []
            context.calories = plan?.calories
            context.protein = plan?.protein
            context.milestoneKg = (plan?.milestones.first { $0.percent == profile.milestonePercent } ?? plan?.milestones.first)?.targetKg
        }

        if sharing.nutrition {
            let ledger = DayLedger(entries: mealsToday)
            context.eatenKcal = ledger.eatenKcal
            context.estimatedKcal = ledger.estimatedKcal
            context.plannedKcal = ledger.plannedRemainingKcal
            context.eatenProteinG = ledger.eatenProteinG
            context.mealsLogged = mealsToday.filter { $0.status != .planned }.count
        }

        if sharing.health {
            context.steps = lastDays(model.stepsWeek, today: now, calendar: calendar)
            let current = weighIns.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) }
            context.weightsKg = lastDays(current, today: now, calendar: calendar)
        }
        return context
    }
}
