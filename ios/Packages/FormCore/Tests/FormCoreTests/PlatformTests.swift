import Foundation
import Testing
@testable import FormCore

private func calendar(_ identifier: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: identifier)!
    return c
}

private let newYork = calendar("America/New_York")
private let kolkata = calendar("Asia/Kolkata")

private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, in cal: Calendar = newYork) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

private func local(_ date: Date, _ cal: Calendar = newYork) -> (day: Int, hour: Int, minute: Int) {
    let c = cal.dateComponents([.day, .hour, .minute], from: date)
    return (c.day!, c.hour!, c.minute!)
}

private var noQuiet: ReminderPolicy {
    var p = ReminderPolicy()
    p.quietHours.isEnabled = false
    p.minimumGapMinutes = 0
    return p
}

// MARK: Reminders

@Suite("Reminder scheduling")
struct ReminderSchedulingTests {
    @Test func dailyReminderKeepsWallClockAcrossSpringForward() {
        // US daylight saving starts Sunday 8 March 2026 at 2:00 am.
        let rule = ReminderRule(id: "weighIn", kind: .weighIn, schedule: .daily(ReminderTime(hour: 8)))
        let plan = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: date(2026, 3, 6, 12), days: 4, calendar: newYork)
        #expect(plan.map { local($0.fireDate).day } == [7, 8, 9, 10])
        #expect(plan.allSatisfy { local($0.fireDate).hour == 8 && local($0.fireDate).minute == 0 })
        // The night clocks spring forward is an hour shorter.
        #expect(plan[1].fireDate.timeIntervalSince(plan[0].fireDate) == 23 * 3600)
        #expect(plan[2].fireDate.timeIntervalSince(plan[1].fireDate) == 24 * 3600)
        #expect(plan[1].components.hour == 8 && plan[1].components.day == 8 && plan[1].components.timeZone == nil)
    }

    @Test func skippedTimeMovesToNextExistingTime() throws {
        // 2:30 am does not exist on 8 March 2026 in New York.
        let rule = ReminderRule(id: "sleep", kind: .sleep, schedule: .daily(ReminderTime(hour: 2, minute: 30)))
        let plan = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: date(2026, 3, 7, 12), days: 2, calendar: newYork)
        let springDay = try #require(plan.first { local($0.fireDate).day == 8 })
        #expect(local(springDay.fireDate).hour == 3)
        #expect(springDay.fireDate >= date(2026, 3, 8, 3))
    }

    @Test func repeatedTimeFiresOnceWhenClocksFallBack() {
        // 1:30 am happens twice on 1 November 2026 in New York.
        let rule = ReminderRule(id: "sleep", kind: .sleep, schedule: .daily(ReminderTime(hour: 1, minute: 30)))
        let plan = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: date(2026, 10, 31, 12), days: 2, calendar: newYork)
        let onFallBack = plan.filter { newYork.isDate($0.fireDate, inSameDayAs: date(2026, 11, 1, 12)) }
        #expect(onFallBack.count == 1)
        #expect(onFallBack.first.map { local($0.fireDate).hour } == 1)
        #expect(Set(plan.map(\.id)).count == plan.count)
    }

    @Test func sameRuleResolvesInEachTimeZone() {
        let rule = ReminderRule(id: "meal.first", kind: .meal, schedule: .daily(ReminderTime(hour: 8)))
        let start = date(2026, 6, 1, 0, in: .gregorianUTC)
        let ny = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: start, days: 1, calendar: newYork)
        let india = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: start, days: 1, calendar: kolkata)
        #expect(ny.count == 1 && india.count == 1)
        #expect(local(ny[0].fireDate, newYork).hour == 8)
        #expect(local(india[0].fireDate, kolkata).hour == 8)
        #expect(ny[0].fireDate != india[0].fireDate)
    }

    @Test func weeklyRuleFiresOnChosenWeekdaysOnly() {
        let rule = ReminderRule(id: "workout", kind: .workout, schedule: .weekly(weekdays: [2, 4], time: ReminderTime(hour: 18)))
        let plan = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: date(2026, 6, 7, 0), days: 7, calendar: newYork)
        #expect(plan.map { newYork.component(.weekday, from: $0.fireDate) } == [2, 4])
    }

    @Test func quietHoursSkipTimeBoundAndDeferTheRest() throws {
        var policy = ReminderPolicy(quietHours: QuietHours(start: ReminderTime(hour: 22), end: ReminderTime(hour: 7)))
        policy.minimumGapMinutes = 0
        let meal = ReminderRule(id: "meal.late", kind: .meal, schedule: .daily(ReminderTime(hour: 23)))
        let report = ReminderRule(id: "weeklyReport", kind: .weeklyReport, schedule: .once(date(2026, 6, 1, 23)))
        let plan = ReminderScheduler.plan(rules: [meal, report], policy: policy, from: date(2026, 6, 1, 12), days: 2, calendar: newYork)
        #expect(!plan.contains { $0.kind == .meal })
        let deferred = try #require(plan.first { $0.kind == .weeklyReport })
        #expect(local(deferred.fireDate).day == 2 && local(deferred.fireDate).hour == 7)
    }

    @Test func appointmentsRingThroughQuietHours() {
        let policy = ReminderPolicy(quietHours: QuietHours(start: ReminderTime(hour: 22), end: ReminderTime(hour: 7)))
        let rule = ReminderRule(id: "appt", kind: .appointment, schedule: .once(date(2026, 6, 1, 6, 30)))
        let plan = ReminderScheduler.plan(rules: [rule], policy: policy, from: date(2026, 5, 31, 12), days: 2, calendar: newYork)
        #expect(plan.count == 1 && local(plan[0].fireDate).hour == 6)
    }

    @Test func quietHoursAcrossMidnight() {
        let q = QuietHours.fromSleep(bedtimeMinutes: 2 * 60, wakeMinutes: 9 * 60)
        #expect(q.contains(ReminderTime(hour: 3)))
        #expect(!q.contains(ReminderTime(hour: 9)))
        #expect(!q.contains(ReminderTime(hour: 1, minute: 30)))
        let overnight = QuietHours(start: ReminderTime(hour: 22), end: ReminderTime(hour: 7))
        #expect(overnight.contains(ReminderTime(hour: 23, minute: 59)))
        #expect(overnight.contains(ReminderTime(hour: 0)))
        #expect(!overnight.contains(ReminderTime(hour: 12)))
    }

    @Test func frequencyCapsLimitPerKindAndPerDay() {
        var policy = noQuiet
        policy.perKindDailyCap = [.hydration: 4]
        policy.dailyCap = 5
        let water = ReminderRule(id: "hydration", kind: .hydration,
                                 schedule: .interval(everyMinutes: 60, from: ReminderTime(hour: 8), to: ReminderTime(hour: 20)))
        let meal = ReminderRule(id: "meal.first", kind: .meal, schedule: .daily(ReminderTime(hour: 9, minute: 30)))
        let workout = ReminderRule(id: "workout", kind: .workout, schedule: .daily(ReminderTime(hour: 18, minute: 30)))
        let plan = ReminderScheduler.plan(rules: [water, meal, workout], policy: policy, from: date(2026, 6, 1, 0), days: 1, calendar: newYork)
        #expect(plan.count == 5)
        #expect(plan.filter { $0.kind == .hydration }.count == 3)
        #expect(plan.contains { $0.kind == .meal } && plan.contains { $0.kind == .workout })
        #expect(plan == plan.sorted { $0.fireDate < $1.fireDate })
    }

    @Test func minimumGapKeepsHigherPriority() {
        var policy = noQuiet
        policy.minimumGapMinutes = 20
        let meal = ReminderRule(id: "meal", kind: .meal, schedule: .daily(ReminderTime(hour: 12)))
        let water = ReminderRule(id: "water", kind: .hydration, schedule: .daily(ReminderTime(hour: 12, minute: 10)))
        let plan = ReminderScheduler.plan(rules: [water, meal], policy: policy, from: date(2026, 6, 1, 0), days: 1, calendar: newYork)
        #expect(plan.map(\.kind) == [.meal])
    }

    @Test func pendingLimitAndDisabledRules() {
        var policy = noQuiet
        policy.maxPending = 10
        policy.dailyCap = 50
        let water = ReminderRule(id: "w", kind: .hydration, schedule: .interval(everyMinutes: 30, from: ReminderTime(hour: 6), to: ReminderTime(hour: 22)))
        let off = ReminderRule(id: "off", kind: .meal, schedule: .daily(ReminderTime(hour: 12)), isEnabled: false)
        policy.perKindDailyCap = [:]
        let plan = ReminderScheduler.plan(rules: [water, off], policy: policy, from: date(2026, 6, 1, 0), days: 7, calendar: newYork)
        #expect(plan.count == 10)
        #expect(!plan.contains { $0.ruleID == "off" })
    }

    @Test func passedTimesRollToTheNextDay() {
        let rule = ReminderRule(id: "meal", kind: .meal, schedule: .daily(ReminderTime(hour: 8)))
        let plan = ReminderScheduler.plan(rules: [rule], policy: noQuiet, from: date(2026, 6, 1, 9), days: 1, calendar: newYork)
        #expect(plan.count == 1 && local(plan[0].fireDate).day == 2)
    }

    @Test func snoozeLeavesQuietHours() {
        let policy = ReminderPolicy(quietHours: QuietHours(start: ReminderTime(hour: 22), end: ReminderTime(hour: 7)))
        let early = ReminderScheduler.snoozeDate(from: date(2026, 6, 1, 12), policy: policy, calendar: newYork)
        #expect(early == date(2026, 6, 1, 12, 15))
        let late = ReminderScheduler.snoozeDate(from: date(2026, 6, 1, 21, 50), policy: policy, calendar: newYork)
        #expect(late == date(2026, 6, 2, 7))
    }

    @Test func lockScreenTextIsGenericByDefault() {
        let policy = ReminderPolicy()
        #expect(policy.showsDetailOnLockScreen == false)
        for kind in ReminderKind.allCases {
            let text = ReminderCopy.text(for: kind, detail: "Chicken curry 690 kcal", policy: policy)
            #expect(!text.body.contains("Chicken"))
            #expect(!text.title.contains("Chicken"))
        }
        #expect(ReminderCopy.text(for: .weighIn, detail: nil, policy: policy).title == "Check-in")
        var optIn = policy
        optIn.showsDetailOnLockScreen = true
        #expect(ReminderCopy.text(for: .meal, detail: "Chicken curry", policy: optIn).body.contains("Chicken curry"))
    }

    @Test func copyFollowsHouseRules() {
        let all = ReminderKind.allCases.flatMap { k in
            [k.title, ReminderCopy.text(for: k, detail: nil, policy: ReminderPolicy()).title,
             ReminderCopy.text(for: k, detail: nil, policy: ReminderPolicy()).body]
        } + ReminderAction.allCases.map(\.title)
        #expect(all.allSatisfy { !$0.contains("\u{2014}") })
        #expect(all.allSatisfy { $0 != $0.uppercased() || $0.count <= 3 })
    }

    @Test func defaultsAreOffAndIDsUnique() {
        let rules = ReminderDefaults.rules(wakeMinutes: 9 * 60, bedtimeMinutes: 2 * 60)
        #expect(rules.allSatisfy { !$0.isEnabled })
        #expect(Set(rules.map(\.id)).count == rules.count)
        let sleep = rules.first { $0.kind == .sleep }
        #expect(sleep?.schedule == .daily(ReminderTime(hour: 1, minute: 30)))
    }

    @Test func settingsDefaultQuietHoursFollowSleep() {
        let s = ReminderSettings.defaults(wakeMinutes: 9 * 60, bedtimeMinutes: 2 * 60)
        #expect(s.policy.quietHours.start == ReminderTime(hour: 2))
        #expect(s.policy.quietHours.end == ReminderTime(hour: 9))
        #expect(!s.hasEnabledRules)
        #expect(!s.policy.showsDetailOnLockScreen)
    }

    @Test func rulesRoundTripThroughJSON() throws {
        let rules = ReminderDefaults.rules(wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60)
        let data = try JSONEncoder().encode(rules)
        #expect(try JSONDecoder().decode([ReminderRule].self, from: data) == rules)
        let policy = ReminderPolicy()
        #expect(try JSONDecoder().decode(ReminderPolicy.self, from: JSONEncoder().encode(policy)) == policy)
    }
}

// MARK: Body measurements and journal

@Suite("Body measurements")
struct BodyMeasurementTests {
    @Test func waistToHeightUsesBodyMetrics() throws {
        let r = try #require(BodyMath.waistToHeight(waistCm: 100, heightCm: 182.88))
        #expect(abs(r.ratio - 100 / 182.88) < 1e-12)
        #expect(r.band == .increased)
        #expect(BodyMath.waistToHeight(waistCm: nil, heightCm: 180) == nil)
        #expect(BodyMath.waistToHeight(waistCm: 90, heightCm: nil) == nil)
    }

    @Test func changeSinceBaselineIgnoresEstimates() throws {
        let cal = Calendar.gregorianUTC
        let d0 = date(2026, 1, 1, in: cal), d1 = date(2026, 1, 15, in: cal), d2 = date(2026, 2, 1, in: cal)
        let points = [BodyPoint(date: d1, value: 999, provenance: .estimated),
                      BodyPoint(date: d2, value: 138.5), BodyPoint(date: d0, value: 142)]
        let change = try #require(BodyMath.change(points, site: .waist, calendar: cal))
        #expect(change.baseline.value == 142 && change.latest.value == 138.5)
        #expect(abs(change.delta + 3.5) < 1e-9)
        #expect(change.days == 31)
        #expect(!change.isWithinNoise)
        let since = try #require(BodyMath.change(points + [BodyPoint(date: d1, value: 140)], site: .waist, since: d1, calendar: cal))
        #expect(since.baseline.value == 140)
    }

    @Test func smallChangesAreWithinNoise() throws {
        let cal = Calendar.gregorianUTC
        let points = [BodyPoint(date: date(2026, 1, 1, in: cal), value: 120), BodyPoint(date: date(2026, 1, 8, in: cal), value: 119.4)]
        #expect(try #require(BodyMath.change(points, site: .waist, calendar: cal)).isWithinNoise)
        #expect(BodyMath.change(Array(points.prefix(1)), site: .waist, calendar: cal) == nil)
    }

    @Test func unitsAndPlausibility() {
        #expect(abs(BodyLengthUnit.inches.toCentimeters(10) - 25.4) < 1e-9)
        #expect(abs(BodyLengthUnit.inches.fromCentimeters(25.4) - 10) < 1e-12)
        #expect(abs((BodyMath.canonical(40, site: .waist, unit: .inches) ?? 0) - 101.6) < 1e-9)
        #expect(BodyMath.canonical(5, site: .waist, unit: .centimeters) == nil)
        #expect(BodyMath.canonical(28, site: .bodyFat, unit: .inches) == 28)
    }

    @Test func milestoneProgressClamps() {
        #expect(BodyMath.milestoneProgress(startKg: 150, currentKg: 146.25, targetKg: 142.5) == 0.5)
        #expect(BodyMath.milestoneProgress(startKg: 150, currentKg: 152, targetKg: 142.5) == 0)
        #expect(BodyMath.milestoneProgress(startKg: 150, currentKg: 140, targetKg: 142.5) == 1)
        #expect(BodyMath.milestoneProgress(startKg: nil, currentKg: 140, targetKg: 142.5) == nil)
    }

    @Test func labConversionsAndRanges() throws {
        #expect(abs(try #require(BodyLabUnits.convert(7, kind: .hba1c, from: "%", to: "mmol/mol")) - 53.0) < 0.05)
        #expect(abs(try #require(BodyLabUnits.convert(53, kind: .hba1c, from: "mmol/mol", to: "%")) - 7.0) < 0.05)
        #expect(abs(try #require(BodyLabUnits.convert(5.5, kind: .fastingGlucose, from: "mmol/L", to: "mg/dL")) - 99.1) < 0.1)
        #expect(BodyLabUnits.convert(5, kind: .alt, from: "U/L", to: "mmol/L") == nil)
        #expect(BodyReferencePosition.of(5.9, low: 4, high: 5.6) == .above)
        #expect(BodyReferencePosition.of(5.0, low: 4, high: 5.6) == .within)
        #expect(BodyReferencePosition.of(5.0, low: nil, high: nil) == .noRange)
        #expect(BodyReferencePosition.of(3.0, low: 4, high: nil) == .below)
    }

    @Test func urgentSymptomsAreFlagged() {
        #expect(BodySymptomKind.allCases.filter(\.isUrgent) == [.chestPain, .fainting, .breathlessness])
        #expect(!BodySymptomKind.hunger.isUrgent)
        #expect(BodyJournalCopy.urgentCare.contains("urgent care"))
    }
}

// MARK: Weekly review

@Suite("Weekly review")
struct WeeklyReviewTests {
    let cal = Calendar.gregorianUTC
    var weekStart: Date { date(2026, 6, 1, in: cal) }

    func days(_ kcal: [Double?], protein: Double? = 130) -> [ReviewDay] {
        kcal.enumerated().map { i, k in
            ReviewDay(date: cal.date(byAdding: .day, value: i, to: weekStart)!, eatenKcal: k, proteinG: k == nil ? nil : protein)
        }
    }

    func weights(daily change: Double, days: Int = 21, start: Double = 150) -> [DatedValue] {
        (0..<days).map { i in
            DatedValue(date: cal.date(byAdding: .day, value: i - days + 7, to: weekStart)!, value: start + change * Double(i))
        }
    }

    @Test func rapidLossSuggestsMoreFoodNeverLess() {
        let input = ReviewInput(weekStart: weekStart, days: days([1700, 1650, 1800, 1600, 1750, 1700, 1650]),
                                calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(120, 140),
                                weights: weights(daily: -0.3), now: date(2026, 6, 7, 20, in: cal), calendar: cal)
        let review = ReviewBuilder.build(input)
        #expect(review.trend.isRapidLoss)
        #expect(review.suggestions.map(\.kind).contains(.addFood))
        #expect(review.suggestions.map(\.kind).contains(.eatToRange))
        #expect(review.suggestions.allSatisfy { $0.requiresConfirmation })
        #expect(!review.achievements.contains { $0.kind == .trendDown })
    }

    @Test func unloggedDaysAreUnknownNotZero() {
        let input = ReviewInput(weekStart: weekStart, days: days([2300, nil, 2250, nil, nil, 2350, nil]),
                                calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(120, 140),
                                weights: [], now: date(2026, 6, 7, 20, in: cal), calendar: cal)
        let review = ReviewBuilder.build(input)
        #expect(review.adherence.daysLogged == 3)
        #expect(review.adherence.energyDaysInRange == 3)
        #expect(review.adherence.energyDaysBelowRange == 0)
        #expect(review.trend.confidence == .insufficient)
        #expect(review.uncertainties.contains { $0.hasPrefix("4 days have no meal logs") })
        #expect(review.suggestions.map(\.kind).contains(.simplerLogging))
    }

    @Test func plateauHoldsSteadyAndMissedSessionsMove() {
        let input = ReviewInput(weekStart: weekStart, days: days([2300, 2250, 2350, 2300, 2280, 2320, 2310]),
                                calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(120, 140),
                                weights: weights(daily: 0, days: 28), expectedWeeklyLossKg: ValueRange(0.5, 0.8),
                                workoutsPlanned: 3, workoutsCompleted: 1, now: date(2026, 6, 7, 20, in: cal), calendar: cal)
        let review = ReviewBuilder.build(input)
        #expect(review.trend.isPlateau)
        let kinds = review.suggestions.map(\.kind)
        #expect(kinds.contains(.holdSteady))
        #expect(!kinds.contains(.reviseTimeline))
        #expect(kinds.contains(.moveSession))
        #expect(review.achievements.map(\.kind).contains(.loggingStreak))
        #expect(review.achievements.map(\.kind).contains(.workouts))
        #expect(review.adherence.energyDaysInRange == 7)
    }

    @Test func slowProgressMovesTheDateNotTheFood() {
        let input = ReviewInput(weekStart: weekStart, days: days([2300, 2250, 2350, 2300, 2280, 2320, 2310]),
                                calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(120, 140),
                                weights: weights(daily: -0.02, days: 21), expectedWeeklyLossKg: ValueRange(0.6, 0.9),
                                now: date(2026, 6, 7, 20, in: cal), calendar: cal)
        let review = ReviewBuilder.build(input)
        #expect(review.suggestions.map(\.kind).contains(.reviseTimeline))
        #expect(!review.suggestions.map(\.kind).contains(.addFood))
    }

    @Test func waistNoiseIsReportedAsUncertain() {
        let change = BodyChange(site: .waist, baseline: BodyPoint(date: weekStart, value: 120),
                                latest: BodyPoint(date: weekStart.addingTimeInterval(86_400 * 7), value: 119.5),
                                delta: -0.5, percentChange: nil, days: 7, isWithinNoise: true)
        let input = ReviewInput(weekStart: weekStart, days: days([2300, 2300, 2300, 2300, 2300, 2300, 2300]),
                                calorieTarget: nil, proteinTarget: nil, weights: [], waistChange: change,
                                now: date(2026, 6, 7, 20, in: cal), calendar: cal)
        let review = ReviewBuilder.build(input)
        #expect(!review.achievements.contains { $0.kind == .waistDown })
        #expect(review.uncertainties.contains("Waist changes under 1 cm are within tape error."))
        #expect(!review.achievements.contains { $0.kind == .energyInRange })
    }
}

// MARK: Widget snapshot

@Suite("Widget snapshot")
struct WidgetSnapshotTests {
    let cal = Calendar.gregorianUTC
    var now: Date { date(2026, 6, 10, 13, in: cal) }

    var meals: [(entry: MealEntry, slot: Int)] {
        [(MealEntry(name: "Pesarattu", status: .planned, kcal: 620, proteinG: 34), 3),
         (MealEntry(name: "Egg bhurji", status: .eaten, kcal: 520, proteinG: 32), 0),
         (MealEntry(name: "Snack", status: .eaten, kcal: 210, proteinG: 11, isEstimate: true), 2),
         (MealEntry(name: "Curd rice", status: .planned, kcal: 400, proteinG: 12), 4),
         (MealEntry(name: "Lunch", status: .skipped, kcal: 690, proteinG: 46), 1)]
    }

    func build(weights: [DatedValue] = [], milestone: Milestone? = nil, start: Double? = nil) -> WidgetSnapshot {
        SnapshotBuilder.make(meals: meals, calorieTarget: ValueRange(2200, 2400), proteinTarget: ValueRange(120, 140),
                             weights: weights, startWeightKg: start, milestone: milestone, nextWorkout: nil,
                             prefersMetric: true, showsDetailOnLockScreen: false, isDemo: false, now: now, calendar: cal)
    }

    @Test func plannedMealsAreNotCountedAsEaten() {
        let s = build()
        #expect(s.eatenKcal == 730)
        #expect(s.estimatedKcal == 210)
        #expect(s.plannedRemainingKcal == 1020)
        #expect(s.eatenProteinG == 43)
        #expect(s.nextMeal?.name == "Pesarattu")
        #expect(s.upcomingMeals.map(\.name) == ["Pesarattu", "Curd rice"])
        #expect(s.weightAverageKg == nil)
        #expect(s.trendConfidence == .insufficient)
    }

    @Test func skipAdvancesToNextMealWithoutAddingEnergy() throws {
        let s = build()
        let id = try #require(s.nextMeal?.id)
        let skipped = s.applyingSkip(mealID: id, at: now)
        #expect(skipped.nextMeal?.name == "Curd rice")
        #expect(skipped.eatenKcal == s.eatenKcal)
        #expect(skipped.plannedRemainingKcal == 400)
        #expect(s.applyingSkip(mealID: UUID(), at: now) == s)
    }

    @Test func averagesAndMilestoneProgress() throws {
        let weights = (0..<21).map { DatedValue(date: cal.date(byAdding: .day, value: $0 - 20, to: now)!, value: 150 - 0.1 * Double($0)) }
        let s = build(weights: weights, milestone: Milestone(percent: 5, targetKg: 142.5), start: 150)
        let avg = try #require(s.weightAverageKg)
        #expect(avg < 148.5 && avg > 147.9)
        #expect(s.weightAverages.count <= 30)
        let progress = try #require(s.milestone?.progress)
        #expect(progress > 0.2 && progress < 0.3)
    }

    @Test func staleDayAndCodableRoundTrip() throws {
        let s = build()
        #expect(s.isCurrent(at: now, calendar: cal))
        #expect(!s.isCurrent(at: now.addingTimeInterval(86_400), calendar: cal))
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: data) == s)
        // Compact: the widget reads this on every timeline refresh.
        #expect(data.count < 4096)
        #expect(SnapshotBuilder.sample().isDemo)
        #expect(WidgetSnapshot(generatedAt: now, day: now).showsDetailOnLockScreen == false)
        #expect(!s.showsDetailOnLockScreen)
    }

    @Test func actionQueueAppliesEachActionOnce() {
        var queue = SnapshotActionQueue()
        let meal = UUID()
        let a = SnapshotPendingAction(kind: .skipMeal(mealID: meal), createdAt: now, origin: "widget")
        let b = SnapshotPendingAction(kind: .logWeight(kg: 148.2, date: now), createdAt: now.addingTimeInterval(-60), origin: "siri")
        queue.enqueue(a); queue.enqueue(a); queue.enqueue(b)
        #expect(queue.pending.count == 2)

        var order: [UUID] = []
        let first = queue.drain { action in
            order.append(action.id)
            return action.id == b.id   // the skip fails this time and stays queued
        }
        #expect(order == [b.id, a.id])
        #expect(first == [b.id])
        #expect(queue.pending.map(\.id) == [a.id])

        queue.enqueue(b)                  // a replay of an applied action is ignored
        #expect(queue.pending.count == 1)
        let second = queue.drain { _ in true }
        #expect(second == [a.id])
        #expect(queue.pending.isEmpty)

        let data = try? JSONEncoder().encode(queue)
        #expect(data.flatMap { try? JSONDecoder().decode(SnapshotActionQueue.self, from: $0) } == queue)
    }
}
