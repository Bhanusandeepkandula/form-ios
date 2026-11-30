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

    @Test func waterPaceOnlyWhenBehind() {
        var c = SmartNudgeContext(now: at(10), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60,
                                  waterMl: 300, waterGoalMl: 3000, enabled: [.waterPace])
        let behind = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(behind.count == 1)
        #expect(behind.first?.fireDate == at(13))
        c.waterMl = 1800
        #expect(SmartNudgePlanner.plan(c, calendar: calendar).isEmpty)
        c.waterMl = 3000
        #expect(SmartNudgePlanner.plan(c, calendar: calendar).isEmpty)
    }

    @Test func stepsAndProteinAndCap() {
        let c = SmartNudgeContext(now: at(6), wakeMinutes: 7 * 60, bedtimeMinutes: 23 * 60,
                                  sleepLastNightMinutes: 480, recentSleepMinutes: [480], steps: 1000, stepGoal: 8000,
                                  waterMl: 0, waterGoalMl: 3000, proteinG: 20, proteinTargetG: 120)
        let plan = SmartNudgePlanner.plan(c, calendar: calendar)
        #expect(plan.count == SmartNudgePlanner.dailyCap)
        #expect(plan.map(\.fireDate) == plan.map(\.fireDate).sorted())
        // Highest priority kinds win the cap.
        #expect(Set(plan.map(\.kind)) == [.sleepRecap, .bedtime, .waterPace])
        let steps = SmartNudgePlanner.plan(SmartNudgeContext(now: at(8), wakeMinutes: 420, bedtimeMinutes: 1380,
                                                             steps: 1000, stepGoal: 8000, enabled: [.stepsPace]),
                                           calendar: calendar)
        #expect(steps.first?.title == "7,000 steps to go")
        #expect(steps.first?.body.contains("70 minutes") == true)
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
