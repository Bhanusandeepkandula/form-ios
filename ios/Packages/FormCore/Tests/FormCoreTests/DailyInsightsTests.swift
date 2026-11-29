import Foundation
import Testing
@testable import FormCore

private let utc = Calendar.gregorianUTC
private let en = Locale(identifier: "en_US")
private let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15))!

private func day(_ offset: Int) -> Date {
    utc.date(byAdding: .day, value: offset, to: utc.startOfDay(for: now))!
}

private func todayInput(eaten: Double = 1400, planned: Double = 600, kcal: ValueRange? = ValueRange(2200, 2400),
                        protein: Double = 92, plannedProtein: Double = 0, proteinTarget: ValueRange? = ValueRange(127, 160),
                        hour: Int = 15, history: [IntakeDay] = [], steps: [Double] = []) -> TodayInsightInput {
    TodayInsightInput(eatenKcal: eaten, plannedRemainingKcal: planned, calorieTarget: kcal,
                      eatenProteinG: protein, plannedRemainingProteinG: plannedProtein, proteinTarget: proteinTarget,
                      hour: hour, history: history,
                      steps: steps.enumerated().map { DatedValue(date: day($0.offset - steps.count + 1), value: $0.element) },
                      locale: en)
}

private func trend(weekly: Double?, confidence: WeightTrend.Confidence = .high, rapid: Bool = false, plateau: Bool = false,
                   averages: [DatedValue] = []) -> WeightTrend {
    WeightTrend(weeklyChangeKg: weekly, movingAverage: averages, latestAverageKg: averages.last?.value,
                confidence: confidence, isRapidLoss: rapid, isPlateau: plateau)
}

private func journeyInput(_ t: WeightTrend, expected: ValueRange? = ValueRange(0.5, 0.9),
                          weighIns: [Int] = [0, -2, -4], logged: [Int] = [0, -1, -2, -3, -4]) -> JourneyInsightInput {
    JourneyInsightInput(trend: t, expectedWeeklyLossKg: expected,
                        weights: weighIns.map { DatedValue(date: day($0), value: 150) },
                        loggedDays: logged.map(day), now: now, calendar: utc, locale: en)
}

@Suite("Today insights")
struct TodayInsightTests {
    @Test func proteinGapAfterPlannedMealsRoundsUpToFive() throws {
        let insight = try #require(DailyInsights.protein(todayInput(protein: 92, plannedProtein: 0, hour: 15)))
        #expect(insight.headline == "Add 35 g protein by dinner")
        #expect(insight.evidence == "92 of 127 g so far")
        #expect(insight.kind == .watch)
    }

    @Test func proteinGapSaysTonightAfterSix() throws {
        let insight = try #require(DailyInsights.protein(todayInput(protein: 100, plannedProtein: 10, hour: 19)))
        #expect(insight.headline == "Add 20 g protein tonight")
    }

    @Test func plannedMealsCoveringProteinIsGood() throws {
        let insight = try #require(DailyInsights.protein(todayInput(protein: 92, plannedProtein: 40)))
        #expect(insight.kind == .good)
        #expect(insight.headline == "Planned meals cover protein")
    }

    @Test func proteinWaitsUntilLateMorning() {
        #expect(DailyInsights.protein(todayInput(protein: 20, hour: 9)) == nil)
    }

    @Test func proteinReachedIsGood() throws {
        let insight = try #require(DailyInsights.protein(todayInput(protein: 131, hour: 9)))
        #expect(insight.headline == "Protein target reached")
        #expect(insight.evidence == "131 of 127 g")
    }

    @Test func noTargetsMeansNoNutritionInsights() {
        let input = todayInput(kcal: nil, proteinTarget: nil)
        #expect(DailyInsights.protein(input) == nil)
        #expect(DailyInsights.energy(input) == nil)
        #expect(DailyInsights.proteinHistory(input) == nil)
    }

    @Test func overRangeNeverShames() throws {
        let insight = try #require(DailyInsights.energy(todayInput(eaten: 2650, planned: 0)))
        #expect(insight.kind == .info)
        #expect(insight.headline == "Back to plan tomorrow")
        #expect(insight.evidence == "2,650 of 2,200–2,400 kcal")
    }

    @Test func wellUnderRangeInTheEveningSuggestsEatingUp() throws {
        let insight = try #require(DailyInsights.energy(todayInput(eaten: 1300, planned: 300, hour: 20)))
        #expect(insight.headline == "Eat up to your range")
        #expect(insight.evidence == "1,600 of 2,200–2,400 kcal")
        #expect(DailyInsights.energy(todayInput(eaten: 1300, planned: 300, hour: 14)) == nil)
    }

    @Test func planLandingInRange() throws {
        let insight = try #require(DailyInsights.energy(todayInput(eaten: 1420, planned: 840)))
        #expect(insight.kind == .good)
        #expect(insight.evidence == "1,420 eaten, 840 planned")
    }

    @Test func nothingEatenMeansNoEnergyInsight() {
        #expect(DailyInsights.energy(todayInput(eaten: 0, planned: 2300)) == nil)
    }

    @Test func proteinHistoryNeedsThreeLoggedDays() {
        let two = [IntakeDay(date: day(-1), kcal: 2000, proteinG: 90), IntakeDay(date: day(-2), kcal: 2000, proteinG: 80),
                   IntakeDay(date: day(-3), kcal: nil, proteinG: nil)]
        #expect(DailyInsights.proteinHistory(todayInput(history: two)) == nil)
    }

    @Test func proteinShortMostDays() throws {
        let history = [140.0, 90, 100, 85, 130].enumerated().map {
            IntakeDay(date: day(-5 + $0.offset), kcal: 2100, proteinG: $0.element)
        }
        let insight = try #require(DailyInsights.proteinHistory(todayInput(history: history)))
        #expect(insight.headline == "Protein short most days")
        #expect(insight.evidence == "Reached on 2 of 5 days")
        #expect(insight.series == [140, 90, 100, 85, 130])
    }

    @Test func proteinEveryDayIsGood() throws {
        let history = (1...4).map { IntakeDay(date: day(-$0), kcal: 2200, proteinG: 135) }
        let insight = try #require(DailyInsights.proteinHistory(todayInput(history: history)))
        #expect(insight.kind == .good)
        #expect(insight.evidence == "4 of 4 days")
    }

    @Test func stepsUnderAverageSuggestsAWalk() throws {
        let insight = try #require(DailyInsights.steps(todayInput(hour: 18, steps: [6000, 7000, 6200, 6400, 3100])))
        #expect(insight.headline == "Walk 30 minutes today")
        #expect(insight.evidence == "3,100 vs 6,400 avg")
        #expect(insight.series.count == 5)
    }

    @Test func stepsArePacedByTheHour() {
        // At noon 3,100 is within pace of a 6,400 average.
        #expect(DailyInsights.steps(todayInput(hour: 12, steps: [6000, 7000, 6200, 6400, 3100])) == nil)
        // Not enough days for an average.
        #expect(DailyInsights.steps(todayInput(hour: 20, steps: [6000, 7000, 100])) == nil)
    }

    @Test func stepsAboveAverageIsGood() throws {
        let insight = try #require(DailyInsights.steps(todayInput(hour: 9, steps: [4000, 4000, 4000, 5000])))
        #expect(insight.kind == .good)
    }

    @Test func todayRanksAndCapsAtThree() {
        let history = [90.0, 95, 100].enumerated().map { IntakeDay(date: day(-3 + $0.offset), kcal: 2100, proteinG: $0.element) }
        let insights = DailyInsights.today(todayInput(eaten: 1300, planned: 300, protein: 60, hour: 20,
                                                      history: history, steps: [6000, 7000, 6200, 6400, 3100]))
        #expect(insights.count == 3)
        #expect(insights.map(\.topic) == [.protein, .energy, .steps])
    }

    @Test func rankingIsStableForTies() {
        let a = DailyInsight(topic: .energy, kind: .info, symbol: "flame", headline: "A", priority: 10)
        let b = DailyInsight(topic: .steps, kind: .info, symbol: "figure.walk", headline: "B", priority: 10)
        let c = DailyInsight(topic: .protein, kind: .info, symbol: "fork.knife", headline: "C", priority: 20)
        #expect(DailyInsights.ranked([a, b, c]).map(\.headline) == ["C", "A", "B"])
        #expect(DailyInsights.ranked([a, b, c], limit: 1).count == 1)
    }
}

@Suite("Journey insights")
struct JourneyInsightTests {
    private func averages(_ values: [Double]) -> [DatedValue] {
        values.enumerated().map { DatedValue(date: day($0.offset - values.count + 1), value: $0.element) }
    }

    @Test func insufficientTrendAsksForWeighIns() throws {
        let insight = try #require(DailyInsights.trend(journeyInput(trend(weekly: nil, confidence: .insufficient), weighIns: [0])))
        #expect(insight.headline == "Weigh in 3 times a week")
        #expect(insight.evidence == "1 weigh-in in 14 days")
    }

    @Test func rapidLossComesFirst() throws {
        let insights = DailyInsights.journey(journeyInput(trend(weekly: -1.8, rapid: true), logged: [0]))
        let first = try #require(insights.first)
        #expect(first.topic == .trend)
        #expect(first.headline == "Add a snack most days")
        #expect(first.evidence == "−1.80 kg a week, over 1% a week")
    }

    @Test func onTrackWithPlan() throws {
        let insight = try #require(DailyInsights.trend(journeyInput(trend(weekly: -0.62, averages: averages(Array(stride(from: 152.0, to: 150.0, by: -0.1)))))))
        #expect(insight.kind == .good)
        #expect(insight.evidence == "−0.62 kg a week, plan 0.5–0.9")
    }

    @Test func stalledForFourteenDays() throws {
        let flat = averages(Array(repeating: 150.0, count: 10) + [150.1, 149.95, 150.05, 150, 150, 150.1, 150])
        #expect(DailyInsights.isStalled(flat, calendar: utc))
        let insight = try #require(DailyInsights.trend(journeyInput(trend(weekly: -0.02, averages: flat))))
        #expect(insight.headline == "Hold the plan two more weeks")
    }

    @Test func stallNeedsFourteenDaysOfAverages() {
        #expect(!DailyInsights.isStalled(averages(Array(repeating: 150.0, count: 10)), calendar: utc))
        #expect(!DailyInsights.isStalled(averages(Array(stride(from: 152.0, to: 150.0, by: -0.1))), calendar: utc))
    }

    @Test func slowerThanPlanMovesTheDate() throws {
        let insight = try #require(DailyInsights.trend(journeyInput(trend(weekly: -0.15, averages: averages(Array(stride(from: 152.0, to: 150.0, by: -0.1)))))))
        #expect(insight.headline == "Give the milestone more time")
    }

    @Test func gainingIsCalm() throws {
        let insight = try #require(DailyInsights.trend(journeyInput(trend(weekly: 0.3))))
        #expect(insight.kind == .info)
        #expect(insight.evidence == "+0.30 kg a week")
    }

    @Test func loggingConsistency() throws {
        let steady = try #require(DailyInsights.logging(journeyInput(trend(weekly: nil), logged: [0, -1, -2, -3, -4, -5, -5, -9])))
        #expect(steady.evidence == "6 of 7 days logged")
        let sparse = try #require(DailyInsights.logging(journeyInput(trend(weekly: nil), logged: [0, -3, -10])))
        #expect(sparse.headline == "Log one meal a day")
        #expect(sparse.evidence == "2 of 7 days logged")
        #expect(DailyInsights.logging(journeyInput(trend(weekly: nil), logged: [0, -1, -2, -3])) == nil)
    }

    @Test func fewWeighInsThisWeek() throws {
        let insight = try #require(DailyInsights.weighIns(journeyInput(trend(weekly: -0.5), weighIns: [-1, -9, -12])))
        #expect(insight.evidence == "1 weigh-in in 7 days")
        #expect(DailyInsights.weighIns(journeyInput(trend(weekly: nil, confidence: .insufficient), weighIns: [])) == nil)
    }
}

@Suite("Logging stats")
struct LoggingStatsTests {
    @Test func streakCountsBackFromToday() {
        #expect(LoggingStats.streak([day(0), day(-1), day(-2), day(-4)], now: now, calendar: utc) == 3)
    }

    @Test func streakAllowsTodayNotLoggedYet() {
        #expect(LoggingStats.streak([day(-1), day(-2)], now: now, calendar: utc) == 2)
        #expect(LoggingStats.streak([day(-2), day(-3)], now: now, calendar: utc) == 0)
        #expect(LoggingStats.streak([], now: now, calendar: utc) == 0)
    }

    @Test func averageSkipsUnloggedDays() {
        let days = [IntakeDay(date: day(0), kcal: 2000, proteinG: 100), IntakeDay(date: day(-1), kcal: nil, proteinG: nil),
                    IntakeDay(date: day(-2), kcal: 2400, proteinG: 120), IntakeDay(date: day(-9), kcal: 4000, proteinG: 0)]
        #expect(LoggingStats.average(days, lastDays: 7, now: now, calendar: utc) == 2200)
        #expect(LoggingStats.average([], lastDays: 7, now: now, calendar: utc) == nil)
    }
}
