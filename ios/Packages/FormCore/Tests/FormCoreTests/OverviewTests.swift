import Foundation
import Testing
@testable import FormCore

private let cal = Calendar.gregorianUTC

/// 2026-11-25 is a Wednesday; its week starts Monday 2026-11-23.
private func day(_ d: Int, month: Int = 11, year: Int = 2026, hour: Int = 0) -> Date {
    cal.date(from: DateComponents(year: year, month: month, day: d, hour: hour))!
}

private let wednesdayNoon = day(25, hour: 12)
private let monday = day(23)

/// `value` steps on each of the `count` days before `end` (exclusive).
private func series(_ value: Double, days count: Int, before end: Date) -> [DatedValue] {
    (1...count).map { DatedValue(date: cal.date(byAdding: .day, value: -$0, to: end)!, value: value) }
}

private func context(steps: [DatedValue] = [], minutes: [DatedValue] = [], person: OverviewContext.Person = .init(ageYears: 30, clearance: .cleared),
                     now: Date = wednesdayNoon) -> OverviewContext {
    OverviewContext(now: now, person: person, steps: steps, activeMinutes: minutes)
}

@Suite("Overview plan guardrails")
struct OverviewPlannerTests {
    @Test func weekStartsOnMonday() {
        #expect(OverviewDates.weekStart(wednesdayNoon, calendar: cal) == monday)
        #expect(OverviewDates.weekStart(day(29, hour: 20), calendar: cal) == monday) // Sunday
    }

    @Test func stepsGrowAboutTenPercentFromOwnAverage() {
        let t = OverviewPlanner.make(context(steps: series(5_000, days: 28, before: monday)), calendar: cal)
        #expect(t.baselineSteps == 5_000)
        #expect(t.dailySteps == 5_500)
        // Weekly total never exceeds 7 × the daily target.
        #expect(t.weeklySteps <= t.dailySteps * 7)
        #expect(t.days.count == 7)
    }

    @Test func stepsCappedAtBenefitCeilingByAge() {
        let young = OverviewPlanner.make(context(steps: series(9_500, days: 28, before: monday)), calendar: cal)
        #expect(young.dailySteps == 10_000)
        let older = OverviewPlanner.make(context(steps: series(7_500, days: 28, before: monday),
                                                 person: .init(ageYears: 66, clearance: .cleared)), calendar: cal)
        #expect(older.dailySteps == 8_000)
        #expect(older.notes.contains(.olderAdult))
    }

    @Test func alreadyActiveIsHeldNotPushed() {
        let t = OverviewPlanner.make(context(steps: series(12_340, days: 28, before: monday)), calendar: cal)
        #expect(t.dailySteps == 12_300)
        #expect(t.notes.contains(.maintainSteps))
    }

    @Test func littleDataGivesStarterNeverAJump() {
        let none = OverviewPlanner.make(context(), calendar: cal)
        #expect(none.dailySteps == OverviewPlanner.starterSteps)
        #expect(none.notes.contains(.starterSteps))
        let few = OverviewPlanner.make(context(steps: series(2_000, days: 3, before: monday)), calendar: cal)
        #expect(few.dailySteps == 2_200)
    }

    @Test func minutesGrowWithinWHORange() {
        // 20 min a day = 140 a week → 154 → 150 (rounded down to 5, then split over 6 days).
        let t = OverviewPlanner.make(context(minutes: series(20, days: 28, before: monday)), calendar: cal)
        #expect(t.baselineWeeklyMinutes == 140)
        #expect(t.weeklyMinutes <= 154 && t.weeklyMinutes >= 140)
        let high = OverviewPlanner.make(context(minutes: series(50, days: 28, before: monday)), calendar: cal)
        #expect(high.weeklyMinutes <= 350 && high.notes.contains(.maintainMinutes))
        let near = OverviewPlanner.make(context(minutes: series(40, days: 28, before: monday)), calendar: cal)
        #expect(near.weeklyMinutes <= OverviewPlanner.minutesCeiling)
    }

    @Test func oneRecoveryDayAndTwoStrengthDaysWhenCleared() {
        let t = OverviewPlanner.make(context(steps: series(6_000, days: 28, before: monday)), calendar: cal)
        #expect(t.days.filter { $0.kind == .recovery }.count == 1)
        #expect(t.days.filter { $0.kind == .strength }.count == 2)
        #expect(t.strengthDays == 2)
        let recovery = t.days.first { $0.kind == .recovery }!
        #expect(recovery.minutes == 0)
        #expect(recovery.steps < t.dailySteps)
        // Strength days are never back to back.
        let idx = t.days.indices.filter { t.days[$0].kind == .strength }
        #expect(abs(idx[0] - idx[1]) >= 2)
    }

    @Test func recoveryFallsOnTheQuietestWeekday() {
        // Tuesdays are quiet (2,000), every other day 8,000.
        let start = cal.date(byAdding: .day, value: -28, to: monday)!
        let steps = (0..<28).map { i -> DatedValue in
            DatedValue(date: cal.date(byAdding: .day, value: i, to: start)!, value: i % 7 == 1 ? 2_000 : 8_000)
        }
        let t = OverviewPlanner.make(context(steps: steps), calendar: cal)
        #expect(t.days[1].kind == .recovery)
    }

    @Test func notClearedGetsMobilityNotStrength() {
        let t = OverviewPlanner.make(context(person: .init(ageYears: 30, clearance: .notYet)), calendar: cal)
        #expect(!t.days.contains { $0.kind == .strength })
        #expect(t.days.filter { $0.kind == .mobility }.count == 2)
        #expect(t.strengthDays == 0)
        #expect(t.notes.contains(.notCleared))
    }

    @Test func restrictedHoldsCurrentLevel() {
        let t = OverviewPlanner.make(context(steps: series(5_000, days: 28, before: monday),
                                             person: .init(ageYears: 40, clearance: .restricted)), calendar: cal)
        #expect(t.dailySteps == 5_000)
        #expect(t.notes.contains(.restricted))
    }

    @Test func sleepRangesByAge() {
        #expect(OverviewPlanner.sleepRange(ageYears: 30) == ValueRange(7, 9))
        #expect(OverviewPlanner.sleepRange(ageYears: 70) == ValueRange(7, 8))
        #expect(OverviewPlanner.sleepRange(ageYears: 16) == ValueRange(8, 10))
    }

    @Test func waterNeverBelowEFSADrinksShare() {
        #expect(OverviewPlanner.waterMl(.init(sex: .female, waterGoalMl: 1_500)) == 1_600)
        #expect(OverviewPlanner.waterMl(.init(sex: .male, waterGoalMl: 1_500)) == 2_000)
        #expect(OverviewPlanner.waterMl(.init(sex: .female, waterGoalMl: 2_800)) == 2_800)
        #expect(OverviewPlanner.waterMl(.init(sex: .female, isPregnantOrBreastfeeding: true, waterGoalMl: 1_500)) == 1_900)
    }

    @Test func eatingDisorderHistoryDropsCalories() {
        let t = OverviewPlanner.make(context(person: .init(ageYears: 30, hasEatingDisorderHistory: true,
                                                           calories: ValueRange(1_800, 2_000), proteinG: ValueRange(100, 120))), calendar: cal)
        #expect(t.calories == nil)
        #expect(t.proteinG == ValueRange(100, 120))
    }

    @Test func strideFromOwnDataThenHeight() {
        let steps = series(10_000, days: 10, before: monday)
        let metres = series(7_000, days: 10, before: monday)
        var c = context(steps: steps)
        c.distanceMeters = metres
        #expect(abs(OverviewPlanner.strideMeters(c, calendar: cal) - 0.7) < 0.0001)
        let h = context(person: .init(heightCm: 180))
        #expect(abs(OverviewPlanner.strideMeters(h, calendar: cal) - 0.747) < 0.0001)
        #expect(OverviewPlanner.strideMeters(context(person: .init()), calendar: cal) == 0.75)
    }
}

@Suite("Overview plan progress")
struct OverviewProgressTests {
    @Test func pastDaysDoneOrLighterAndTodayHighlighted() {
        let base = series(6_000, days: 28, before: monday)
        var c = context(steps: base + [DatedValue(date: monday, value: 9_000), DatedValue(date: day(24), value: 1_000),
                                       DatedValue(date: day(25, hour: 9), value: 500)])
        c.activeMinutes = []
        let t = OverviewPlanner.make(c, calendar: cal)
        let p = OverviewWeekProgress.make(t, context: c, calendar: cal)
        #expect(p.days[0].status == .done || t.days[0].kind == .recovery)
        #expect(p.days[1].status == .lighter)
        #expect(p.days[2].status == .today)
        #expect(p.todayIndex == 2)
        #expect(p.days[3].status == .upcoming)
        #expect(p.days[3].fraction == nil)
        #expect(p.stepsSoFar == 10_500)
        // Monday's 9,000 counts only up to its own target.
        let credit = min(9_000, t.days[0].steps) + 1_000 + 500
        #expect(abs(p.fraction - credit / t.weeklySteps) < 0.0001)
    }

    @Test func missingDayIsNoDataNotZero() {
        let c = context(steps: series(6_000, days: 28, before: monday))
        let t = OverviewPlanner.make(c, calendar: cal)
        let p = OverviewWeekProgress.make(t, context: c, calendar: cal)
        #expect(p.days[0].status == .noData)
        #expect(p.days[0].steps == nil)
        #expect(p.stepsSoFar == nil)
    }
}

@Suite("Overview plan writer")
struct OverviewWriterTests {
    let targets = OverviewPlanner.make(context(steps: series(5_000, days: 28, before: monday),
                                               person: .init(ageYears: 30, clearance: .cleared, calories: ValueRange(2_000, 2_200),
                                                             proteinG: ValueRange(110, 130), waterGoalMl: 2_500)), calendar: cal)

    @Test func schemaIsStrict() {
        let s = OverviewPlanWriter.schema()
        #expect(s["strict"] as? Bool == true)
        let root = s["schema"] as? [String: Any]
        #expect(root?["additionalProperties"] as? Bool == false)
        #expect((root?["required"] as? [String])?.count == 5)
    }

    @Test func bodyCarriesPlanNotRawSamples() throws {
        let c = context(steps: series(5_000, days: 28, before: monday))
        let data = try OverviewPlanWriter.body(model: "m", targets: targets, context: c, calendar: cal)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["store"] as? Bool == false)
        #expect((body["reasoning"] as? [String: Any])?["effort"] as? String == "low")
        let input = try #require((body["input"] as? [[String: Any]])?.first?["content"] as? String)
        #expect(input.contains("\"daily_steps_average\":\"5,500\""))
        #expect(input.contains("Monday"))
    }

    @Test func goodAnswerIsUsed() throws {
        let days = (0..<7).map { _ in ["title": "Walk it out", "reason": "Small step up from your 5,000 average."] }
        let json: [String: Any] = ["week_title": "Steady climb", "goal": "5,500 steps a day, 7 days.",
                                   "days": days, "upcoming_note": "Next week adapts.",
                                   "diet_tips": ["Protein 110 to 130 g a day.", "Veg first.", "Water 2.5 litres."]]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
        let plan = try #require(OverviewPlanWriter.parse(text, targets: targets))
        #expect(plan.source == .ai)
        #expect(plan.weekTitle == "Steady climb")
        #expect(plan.goal == "5,500 steps a day, 7 days.")
        #expect(plan.days[0].reason.contains("5,000"))
        #expect(plan.dietTips[0] == "Protein 110 to 130 g a day.")
    }

    @Test func inventedNumbersFallBackToTemplate() throws {
        let json: [String: Any] = ["week_title": "Go big", "goal": "12,000 steps a day this week.",
                                   "days": [["title": "Run 21 miles", "reason": "Because."]], "upcoming_note": "x",
                                   "diet_tips": ["Eat 1,200 kcal.", "ok", "fine"]]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
        let plan = try #require(OverviewPlanWriter.parse(text, targets: targets))
        let template = OverviewPlanWriter.template(targets)
        #expect(plan.goal == template.goal)
        #expect(plan.days[0].title == template.days[0].title)
        #expect(plan.days[1] == template.days[1])
        #expect(plan.dietTips[0] == template.dietTips[0])
        #expect(plan.dietTips[1] == "ok")
    }

    @Test func emDashesAreRemovedAndJunkRejected() {
        #expect(OverviewPlanWriter.parse("not json", targets: targets) == nil)
        let plan = OverviewPlanWriter.parse(#"{"week_title":"Easy — does it","goal":"","days":[],"upcoming_note":"","diet_tips":[]}"#, targets: targets)
        #expect(plan?.weekTitle == "Easy, does it")
    }

    @Test func numbersAreRead() {
        #expect(OverviewPlanWriter.numbersIn("Walk 5,500 steps, 2.5 L and 7 days.") == [5_500, 2.5, 7])
        #expect(OverviewPlanWriter.numbersIn("No numbers here.").isEmpty)
    }

    @Test func templateHasNoEmDashesAndUsesTargets() {
        let t = OverviewPlanWriter.template(targets)
        let all = [t.weekTitle, t.goal, t.upcomingNote] + t.dietTips + t.days.flatMap { [$0.title, $0.reason] }
        #expect(!all.contains { $0.contains("\u{2014}") })
        #expect(t.goal.hasPrefix("5,500 steps a day"))
        #expect(t.days.count == 7 && t.dietTips.count == 3)
        #expect(t.source == .template)
    }

    @Test func cachedPlanIsCurrentOnlyInItsWeek() {
        let plan = OverviewWeekPlan(targets: targets, text: OverviewPlanWriter.template(targets), generatedAt: wednesdayNoon)
        #expect(plan.isCurrent(now: day(29, hour: 23), calendar: cal))
        #expect(!plan.isCurrent(now: day(30, hour: 1), calendar: cal))
    }
}

@Suite("Overview insight cards")
struct OverviewInsightTests {
    @Test func todayVsUsualNeedsFiveDaysOfHours() {
        var hourly: [DatedValue] = []
        for d in 1...6 {
            let date = cal.date(byAdding: .day, value: -d, to: day(25))!
            for h in 8..<12 { hourly.append(DatedValue(date: cal.date(byAdding: .hour, value: h, to: date)!, value: 500)) }
        }
        for h in 8..<12 { hourly.append(DatedValue(date: day(25, hour: h), value: 800)) }
        var c = context()
        c.hourlySteps = hourly
        let card = try? #require(OverviewInsights.todayVsUsual(c, calendar: cal))
        #expect(card?.today.last == 3_200)
        #expect(card?.usual[12] == 2_000)
        #expect(card?.sentence == "3,200 steps so far, 1,200 ahead of your usual for 1 pm.")
        c.hourlySteps = hourly.filter { $0.date >= cal.date(byAdding: .day, value: -2, to: day(25))! }
        #expect(OverviewInsights.todayVsUsual(c, calendar: cal) == nil)
    }

    @Test func weekStepsComparesSevenDayWindows() {
        let today = day(25)
        let recent = series(6_000, days: 7, before: today)
        let before = series(5_000, days: 7, before: cal.date(byAdding: .day, value: -7, to: today)!)
        let card = OverviewInsights.weekSteps(context(steps: recent + before), calendar: cal)
        #expect(card?.average == 6_000)
        #expect(card?.sentence == "6,000 steps a day this week, 20% up on the week before.")
        #expect(OverviewInsights.weekSteps(context(steps: recent), calendar: cal) == nil)
    }

    @Test func yearNeedsThirtyDaysEachYear() {
        let thisYear = series(7_000, days: 40, before: day(25))
        let lastYear = series(6_000, days: 40, before: day(25, year: 2025))
        let card = OverviewInsights.yearSteps(context(steps: thisYear + lastYear), calendar: cal)
        #expect(card?.sentence == "7,000 steps a day this year, 1,000 more than this time last year.")
        #expect(OverviewInsights.yearSteps(context(steps: thisYear), calendar: cal) == nil)
    }

    @Test func waterAveragesLoggedDaysOnly() {
        var c = context()
        c.waterMl = series(2_000, days: 3, before: day(25))
        let card = OverviewInsights.water(c, calendar: cal)
        #expect(card?.average == 2_000)
        #expect(card?.days.compactMap { $0 }.count == 3)
        #expect(card?.sentence == "2 L a day on average, on the 3 of the last 7 days you logged.")
        c.waterMl = series(2_000, days: 2, before: day(25))
        #expect(OverviewInsights.water(c, calendar: cal) == nil)
    }

    @Test func capsulesCountGoalDaysThisWeek() {
        let steps = [DatedValue(date: monday, value: 7_000), DatedValue(date: day(24), value: 3_000)]
        let card = OverviewInsights.stepCapsules(context(steps: steps), calendar: cal)
        #expect(card?.daysAtGoal == 1)
        #expect(card?.daysSoFar == 3)
        #expect(card?.fractions[1] == 0.5)
        #expect(card?.fractions[2] == nil)
        #expect(card?.fractions[6] == nil)
    }

    @Test func sleepConsistencyAndRange() {
        var c = context()
        c.sleepHours = [7, 8, 6, 7, 7].enumerated().map { DatedValue(date: cal.date(byAdding: .day, value: -$0.offset, to: day(25))!, value: $0.element) }
        let card = OverviewInsights.sleep(c, range: ValueRange(7, 9), calendar: cal)
        #expect(card?.nightsInRange == 4)
        #expect(card?.nights == 5)
        #expect(card?.sentence.hasPrefix("7 h a night, give or take 38 min.") == true)
    }

    @Test func proteinHiddenWithoutTargetOrKidneyFlag() {
        var c = context(person: .init(proteinG: ValueRange(100, 120)))
        c.proteinG = [110, 90, 130, 40].enumerated().map { DatedValue(date: cal.date(byAdding: .day, value: -($0.offset + 1), to: day(25))!, value: $0.element) }
        #expect(OverviewInsights.protein(c, calendar: cal)?.daysHit == 2)
        c.person.kidneyImpaired = true
        #expect(OverviewInsights.protein(c, calendar: cal) == nil)
        c.person = .init()
        #expect(OverviewInsights.protein(c, calendar: cal) == nil)
    }

    @Test func noDataNoCards() {
        #expect(OverviewInsights.cards(context(), sleepRange: ValueRange(7, 9), calendar: cal).isEmpty)
    }

    @Test func hourLabels() {
        #expect(OverviewInsights.hourLabel(9) == "9 am")
        #expect(OverviewInsights.hourLabel(12) == "noon")
        #expect(OverviewInsights.hourLabel(13) == "1 pm")
        #expect(OverviewInsights.hourLabel(24) == "midnight")
    }
}

@Suite("Overview streak")
struct OverviewStreakTests {
    @Test func currentLongestAndStepsLeft() {
        // Goal 6,000. Met 22nd to 24th, below on the 21st, met 15th to 20th... then today 2,000 so far.
        var steps: [DatedValue] = []
        for d in 15...20 { steps.append(DatedValue(date: day(d), value: 6_500)) }
        steps.append(DatedValue(date: day(21), value: 1_000))
        for d in 22...24 { steps.append(DatedValue(date: day(d), value: 7_000)) }
        steps.append(DatedValue(date: day(25, hour: 10), value: 2_000))
        let s = OverviewStreak.make(context(steps: steps), calendar: cal)
        #expect(s.current == 3)
        #expect(s.longest == 6)
        #expect(s.stepsLeftToday == 4_000)
        #expect(s.month.count == 30)
        #expect(s.month[20].dot == .below)
        #expect(s.month[24].dot == .today)
        #expect(s.month[25].dot == .upcoming)
        #expect(s.month[0].dot == .noData)
    }
}

@Suite("Overview tips")
struct OverviewTipTests {
    @Test func everyTipHasSourcesAndNoEmDashes() {
        for tip in OverviewTips.all {
            #expect(!tip.sources.isEmpty)
            #expect(tip.image.hasPrefix("Articles/"))
            let text = tip.allText.joined()
            #expect(!text.contains("\u{2014}"))
            #expect(tip.sources.allSatisfy { $0.url.hasPrefix("https://") })
            #expect(!tip.intro.isEmpty)
            #expect((3...6).contains(tip.points.count))
            #expect(Set(tip.points.map(\.id)).count == tip.points.count)
        }
        #expect(Set(OverviewTips.all.map(\.id)).count == OverviewTips.all.count)
    }
}
