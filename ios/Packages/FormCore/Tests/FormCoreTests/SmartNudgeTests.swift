import Foundation
import Testing
@testable import FormCore

@Suite struct SmartNudgeTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: hour, minute: minute))!
    }

    @Test func shortNightGetsARecapAndAnEarlierBedtime() {
        let c = SmartNudgeContext(now: at(6), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60,
                                  sleepLastNightMinutes: 5 * 60, recentSleepMinutes: [300, 360, 330, 420, 400])
        let plan = SmartNudgePlanner.plan(c, calendar: calendar)
        let recap = plan.first { $0.kind == .sleepRecap }
        #expect(recap?.fireDate == at(7, 30))
        #expect(recap?.title == "5 h asleep")
        #expect(recap?.body.contains("3 h under your goal") == true)
        let bedtime = plan.first { $0.kind == .bedtime }
        // Debt is well over 2 h, so lights out moves 30 min earlier and the nudge 45 before that.
        #expect(bedtime?.fireDate == at(21, 45))
        #expect(bedtime?.body.contains("short this week") == true)
    }

    @Test func waterPaceRepeatsUntilMet() {
        var c = SmartNudgeContext(now: at(10), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60,
                                  waterMl: 300, waterGoalMl: 3000, enabled: [.waterPace])
        let behind = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(behind.count > 1)
        #expect(behind.first?.fireDate == at(10, 3))
        // 90 minutes apart, later ones say when they were counted.
        #expect(behind[1].fireDate.timeIntervalSince(behind[0].fireDate) == 90 * 60)
        #expect(behind[1].body.contains("Counted at"))
        #expect(Set(behind.map(\.id)).count == behind.count)
        c.waterMl = 3000
        #expect(SmartNudgePlanner.plan(c, calendar: calendar).isEmpty)
        // Cooldown from the last delivery.
        c.waterMl = 300
        c.lastSent = [.waterPace: at(9, 50)]
        #expect(SmartNudgePlanner.plan(c, calendar: calendar).first?.fireDate == at(11, 20))
    }

    @Test func goalKindsIgnoreTheCapOthersShareIt() {
        var c = SmartNudgeContext(now: at(6), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60,
                                  sleepLastNightMinutes: 480, recentSleepMinutes: [480], steps: 1000, stepGoal: 8000,
                                  waterMl: 0, waterGoalMl: 3000, proteinG: 20, proteinTargetG: 120)
        c.usualLunchMinutes = 13 * 60
        c.usualDinnerMinutes = 20 * 60
        let plan = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(plan.map(\.fireDate) == plan.map(\.fireDate).sorted())
        #expect(plan.filter { !$0.kind.isGoal }.count == 4)
        #expect(plan.contains { $0.kind == .stepsPace } && plan.contains { $0.kind == .protein })
        c.cappedSentToday = 3
        let later = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(Set(later.filter { !$0.kind.isGoal }.map(\.kind)) == [.sleepRecap])
        let steps = SmartNudgePlanner.plan(SmartNudgeContext(now: at(8), wakeMinutes: 420, bedtimeMinutes: 1380,
                                                             steps: 1000, stepGoal: 8000, enabled: [.stepsPace]),
                                           calendar: calendar)
        #expect(steps.first?.title == "7,000 steps to go")
        #expect(steps.first?.fireDate == at(18))
        #expect(steps.first?.body.contains("70 minutes") == true)
    }

    @Test func usualPaceUsesTheCurveNotTheGoal() {
        var c = SmartNudgeContext(now: at(9), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60, steps: 1500, stepGoal: 20000,
                                  enabled: [.usualPace])
        c.usualStepsByHour = (0..<24).map { Double(max(0, $0 - 6)) * 500 }
        let plan = SmartNudgePlanner.plan(c, calendar: calendar)
        let first = plan.first
        #expect(first?.kind == .usualPace)
        #expect(first?.fireDate == at(11, 30))
        // Steeper curve: usual by 10:59 is 4,000.
        c.usualStepsByHour = (0..<24).map { Double(max(0, $0 - 6)) * 1000 }
        let behind = SmartNudgePlanner.plan(c, calendar: calendar).first
        #expect(behind?.body.contains("You usually have 4,000 steps") == true)
        #expect(behind?.body.contains("A 25 minute walk") == true)
        c.steps = 9000
        #expect(SmartNudgePlanner.plan(c, calendar: calendar).isEmpty)
    }

    @Test func streakRiskCelebrationAndAfterActivity() {
        var c = SmartNudgeContext(now: at(17), wakeMinutes: 420, bedtimeMinutes: 1380, steps: 6000, stepGoal: 8000,
                                  enabled: [.streakRisk, .stepsPace, .celebration])
        c.stepStreakDays = 5
        let risk = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(risk.allSatisfy { $0.kind == .streakRisk })
        #expect(risk.first?.title == "6 day streak at risk")
        #expect(risk.first?.body == "2,000 steps keep it going, about 20 minutes of walking.")
        c.steps = 9000
        c.bestStepsThisWeek = 8500
        let party = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(party.map(\.kind) == [.celebration])
        #expect(party.first?.title == "Best day this week")
        c.lastSent = [.celebration: at(9)]
        #expect(SmartNudgePlanner.plan(c, calendar: calendar).isEmpty)

        var w = SmartNudgeContext(now: at(15), wakeMinutes: 420, bedtimeMinutes: 1380, waterMl: 1200, waterGoalMl: 3000,
                                  enabled: [.afterActivity])
        w.lastActivity = .init(name: "Walk", minutes: 35, endedAt: at(14, 50))
        #expect(SmartNudgePlanner.plan(w, calendar: calendar).first?.fireDate == at(15, 5))
        w.lastWaterAt = at(14, 55)
        #expect(SmartNudgePlanner.plan(w, calendar: calendar).isEmpty)
    }

    @Test func proteinRecipeMealGapRecapAndWeight() {
        var c = SmartNudgeContext(now: at(12), wakeMinutes: 420, bedtimeMinutes: 1380, proteinG: 60, proteinTargetG: 120,
                                  enabled: [.protein, .mealGap])
        c.proteinRecipe = .init(name: "Chicken tikka bowl", proteinG: 42)
        c.usualLunchMinutes = 13 * 60
        c.lastMealLoggedAt = at(8)
        let plan = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(plan.first { $0.kind == .protein }?.body.contains("Chicken tikka bowl lists 42 g") == true)
        #expect(plan.first { $0.kind == .mealGap }?.fireDate == at(14))
        c.lastMealLoggedAt = at(12, 5)
        #expect(!SmartNudgePlanner.plan(c, calendar: calendar).contains { $0.kind == .mealGap })

        // 2026-11-29 is a Sunday.
        let sunday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 10))!
        var r = SmartNudgeContext(now: sunday, wakeMinutes: 420, bedtimeMinutes: 1380, enabled: [.weeklyRecap])
        r.week = .init(steps: (8200, 7600), sleepMinutes: (430, nil), waterMl: (2100, 2100))
        let recap = SmartNudgePlanner.plan(r, calendar: calendar).first
        #expect(recap?.body == "Steps 8,200 a day (up 600), sleep 7 h 10 min, water 2.1 L (same as last week).")
        r.now = at(10)
        #expect(SmartNudgePlanner.plan(r, calendar: calendar).isEmpty)

        var m = SmartNudgeContext(now: at(6), wakeMinutes: 420, bedtimeMinutes: 1380, enabled: [.weightMilestone])
        m.weightGoalKg = 75
        m.weightTrend = [DatedValue(date: at(6).addingTimeInterval(-7 * 86400), value: 82.3),
                         DatedValue(date: at(6), value: 81.8)]
        let w = SmartNudgePlanner.plan(m, calendar: calendar).first
        #expect(w?.title == "Trend weight under 82 kg")
        #expect(w?.body == "Down from 82.3 a week ago. 6.8 kg to your milestone.")
        m.weightTrend[1].value = 82.1
        #expect(SmartNudgePlanner.plan(m, calendar: calendar).isEmpty)
    }

    @Test func nothingInThePastOrQuietHoursOrWhenOff() {
        let late = SmartNudgeContext(now: at(22, 30), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60,
                                     sleepLastNightMinutes: 300, steps: 10, stepGoal: 8000, waterMl: 0, waterGoalMl: 3000)
        #expect(SmartNudgePlanner.plan(late, calendar: calendar).isEmpty)
        let off = SmartNudgeContext(now: at(6), wakeMinutes: 420, bedtimeMinutes: 1380, sleepLastNightMinutes: 300, enabled: [])
        #expect(SmartNudgePlanner.plan(off, calendar: calendar).isEmpty)
        for nudge in SmartNudgePlanner.plan(SmartNudgeContext(now: at(6), wakeMinutes: 420, bedtimeMinutes: 1380,
                                                              sleepLastNightMinutes: 300), calendar: calendar) {
            #expect(!nudge.body.contains("—") && !nudge.title.contains("—"))
        }
    }
}
