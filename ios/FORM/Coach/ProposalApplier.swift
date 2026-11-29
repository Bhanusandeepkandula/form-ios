import Foundation
import SwiftData
import FormCore

/// What happened when an accepted proposal reached this iPhone.
struct ApplyReport: Sendable, Equatable {
    struct Skipped: Sendable, Equatable {
        var field: String
        var reason: String
    }

    var applied: [String] = []
    /// Fields that were not applied here, with a reason.
    var skipped: [Skipped] = []
    /// The server's plan revision after accepting, if a plan changed.
    var planRevision: Int?

    mutating func skip(_ field: String, _ reason: String) { skipped.append(Skipped(field: field, reason: reason)) }

    /// One plain line for the proposal card.
    var note: String {
        if skipped.isEmpty {
            if !applied.isEmpty { return "Updated on this iPhone." }
            return planRevision.map { "Saved to your plan, version \($0)." } ?? "Saved to your plan."
        }
        if applied.isEmpty { return skipped.first?.reason ?? "Saved to your account." }
        return "Updated \(applied.count) of \(applied.count + skipped.count). \(skipped.first?.reason ?? "")"
    }
}

/// Applies the profile fields of an accepted proposal, after checking each value is sane and
/// that the device still holds the `from` value the coach saw. Medical status (exercise
/// clearance, kidney function, pregnancy, eating-disorder history, equation sex) can never be
/// changed by the coach; only the user edits those in their profile.
enum ProposalApplier {
    /// Keys this applier understands, so a bare key from the coach is treated as a profile change.
    static let profileKeys: Set<String> = [
        "weight_kg", "height_cm", "waist_cm", "age_years", "weekly_budget_usd", "milestone_percent",
        "bedtime_minutes", "bedtime", "wake_minutes", "wake_time", "activity", "diet", "allergies", "cuisines",
    ]

    static let protectedFields: Set<String> = [
        "clearance", "exercise_clearance", "kidney", "kidney_function", "sex", "equation_sex",
        "is_pregnant_or_breastfeeding", "pregnancy", "has_eating_disorder_history", "eating_disorder_history",
    ]

    static func apply(_ changes: [ProposalChange], to profile: inout Profile) -> ApplyReport {
        var report = ApplyReport()
        for change in changes {
            let key = change.field
            if protectedFields.contains(key) {
                report.skip(key, "Medical details only change in your profile.")
                continue
            }
            guard let to = change.to, !to.isNull else {
                report.skip(key, "No new value was given.")
                continue
            }
            switch key {
            case "weight_kg":
                applyNumber(change, to: to, range: 30...400, current: profile.weightKg, report: &report) { profile.weightKg = $0 }
            case "height_cm":
                applyNumber(change, to: to, range: 100...250, current: profile.heightCm, report: &report) { profile.heightCm = $0 }
            case "waist_cm":
                applyNumber(change, to: to, range: 40...250, current: profile.waistCm, report: &report) { profile.waistCm = $0 }
            case "age_years":
                applyNumber(change, to: to, range: 18...110, current: profile.ageYears.map(Double.init), report: &report) {
                    profile.ageYears = Int($0.rounded())
                }
            case "weekly_budget_usd":
                applyNumber(change, to: to, range: 0...1000, current: profile.weeklyBudgetUSD, report: &report) { profile.weeklyBudgetUSD = $0 }
            case "milestone_percent":
                applyNumber(change, to: to, range: 5...10, current: profile.milestonePercent, report: &report) { profile.milestonePercent = $0 }
            case "bedtime_minutes", "bedtime":
                applyMinutes(change, to: to, current: profile.bedtimeMinutes, report: &report) { profile.bedtimeMinutes = $0 }
            case "wake_minutes", "wake_time":
                applyMinutes(change, to: to, current: profile.wakeMinutes, report: &report) { profile.wakeMinutes = $0 }
            case "activity":
                if let level = to.stringValue.flatMap(ActivityLevel.init(rawValue:)) {
                    if stale(change.from?.stringValue, current: profile.activity?.rawValue) {
                        report.skip(key, staleReason)
                    } else { profile.activity = level; report.applied.append(key) }
                } else { report.skip(key, "That activity level isn't recognised.") }
            case "diet":
                if let diet = to.stringValue.flatMap(Profile.Diet.init(rawValue:)) {
                    profile.diet = diet; report.applied.append(key)
                } else { report.skip(key, "That diet isn't recognised.") }
            case "allergies":
                if let list = stringList(to) {
                    // Allergies only grow from a coach proposal; removing one is a choice the user makes in their profile.
                    profile.allergies = Array(Set(profile.allergies + list)).sorted()
                    report.applied.append(key)
                } else { report.skip(key, "The allergy list wasn't readable.") }
            case "cuisines":
                if let list = stringList(to), !list.isEmpty { profile.cuisines = list; report.applied.append(key) }
                else { report.skip(key, "The cuisine list wasn't readable.") }
            default:
                report.skip(key, "Saved to your account.")
            }
        }
        return report
    }

    static let staleReason = "Changed on this iPhone since it was suggested."

    private static func applyNumber(_ change: ProposalChange, to: JSONValue, range: ClosedRange<Double>, current: Double?,
                                    report: inout ApplyReport, set: (Double) -> Void) {
        guard let value = to.doubleValue, value.isFinite, range.contains(value) else {
            report.skip(change.field, "That value is outside the safe range.")
            return
        }
        if let from = change.from?.doubleValue, let current, abs(from - current) > 0.05 {
            report.skip(change.field, staleReason)
            return
        }
        set(value)
        report.applied.append(change.field)
    }

    private static func applyMinutes(_ change: ProposalChange, to: JSONValue, current: Int,
                                     report: inout ApplyReport, set: (Int) -> Void) {
        guard let value = Self.minutes(from: to), (0..<1440).contains(value) else {
            report.skip(change.field, "That time wasn't readable.")
            return
        }
        if let from = change.from.flatMap({ Self.minutes(from: $0) }), from != current {
            report.skip(change.field, staleReason)
            return
        }
        set(value)
        report.applied.append(change.field)
    }

    /// Minutes after midnight from a number or an "HH:mm" string.
    static func minutes(from value: JSONValue) -> Int? {
        if let n = value.doubleValue, value.stringValue?.contains(":") != true { return Int(n) }
        guard let s = value.stringValue else { return nil }
        let parts = s.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    private static func stale(_ from: String?, current: String?) -> Bool {
        guard let from else { return false }
        return from != current
    }

    private static func stringList(_ value: JSONValue) -> [String]? {
        if let array = value.arrayValue { return array.compactMap(\.stringValue).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        if let s = value.stringValue { return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        return nil
    }
}

/// What the Coach tab needs from the app. `live` wires it to `AppModel` and SwiftData; the
/// lead can pass a custom host instead.
struct CoachHost {
    /// Apply an accepted proposal on the device. Called only after the server accepted it.
    /// `plan` is the server's new plan document (meal plan, workout plan, schedule, pantry or
    /// grocery) when the proposal changed one.
    var applyProposal: @MainActor (Proposal, PlanDocument?) -> ApplyReport
    var privacy: PrivacyHost

    /// Profile paths (`profile.weight_kg`, or bare profile keys) go through `ProposalApplier`
    /// into `AppModel`; a plan document goes to `onPlan`, which the owner of that plan's local
    /// store provides (meal planning, training). Without one the plan stays on the server.
    @MainActor
    static func live(model: AppModel, context: ModelContext,
                     onPlan: (@MainActor (PlanDocument) -> Void)? = nil) -> CoachHost {
        CoachHost(
            applyProposal: { proposal, plan in
                var report = ApplyReport()
                let profileChanges = proposal.changes
                    .filter { $0.field.hasPrefix("profile.") || ProposalApplier.profileKeys.contains($0.field) }
                    .map { ProposalChange(field: String($0.field.split(separator: ".").last ?? ""), from: $0.from, to: $0.to) }
                if !profileChanges.isEmpty {
                    if model.profile == nil {
                        report.skipped = profileChanges.map { ApplyReport.Skipped(field: $0.field, reason: "Finish your profile first.") }
                    } else {
                        model.update { profile in report = ProposalApplier.apply(profileChanges, to: &profile) }
                    }
                }
                if let plan {
                    onPlan?(plan)
                    report.planRevision = plan.revision
                }
                return report
            },
            privacy: .live(model: model, context: context))
    }
}
