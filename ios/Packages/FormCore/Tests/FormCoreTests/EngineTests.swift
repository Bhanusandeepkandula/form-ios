import Foundation
import Testing
@testable import FormCore

private struct Golden: Decodable {
    struct Case: Decodable {
        struct Input: Decodable {
            let name: String, ageYears: Int, heightCm: Double, weightKg: Double, sex: String, activity: String
            let population: String?
        }
        struct Expected: Decodable {
            let bmi, bmrLower, bmrUpper, tdeeLower, tdeeUpper, proteinLower, proteinUpper: Double
            let bmiBand: String
            let caloriesLower, caloriesUpper: Double?
            let milestones: [Double]?
        }
        let input: Input
        let expected: Expected
    }
    let cases: [Case]

    static func load() throws -> Golden {
        let url = try #require(Bundle.module.url(forResource: "engine-golden", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }
}

@Suite("Body metrics")
struct BodyMetricsTests {
    @Test func bmiUsesExactHeight() throws {
        let height = Units.centimeters(feet: 6, inches: 0)
        #expect(abs(height - 182.88) < 1e-9)
        let bmi = try #require(BodyMetrics.bmi(weightKg: 150, heightCm: height))
        #expect(abs(bmi - 44.849) < 0.001)
    }

    @Test func missingInputsAreNotZero() {
        #expect(BodyMetrics.bmi(weightKg: 0, heightCm: 180) == nil)
        #expect(BodyMetrics.waistToHeight(waistCm: 90, heightCm: 0) == nil)
        #expect(Reading(nil, .measured).provenance == .missing)
    }

    @Test(arguments: [(22.9, BMIBand.healthy), (23.0, .overweight), (27.5, .obesity1), (37.5, .obesity3)])
    func asianActionPoints(bmi: Double, band: BMIBand) {
        #expect(BodyMetrics.bmiBand(bmi, population: .asian) == band)
    }

    @Test func whoCutoffsDifferFromAsian() {
        #expect(BodyMetrics.bmiBand(24, population: .general) == .healthy)
        #expect(BodyMetrics.bmiBand(24, population: .asian) == .overweight)
    }

    @Test func mifflinFixture() {
        let r = BodyMetrics.mifflinStJeor(weightKg: 150, heightCm: 182.88, ageYears: 26, sex: .male)
        #expect(abs(r.lower - 2518) < 1e-6)
        #expect(abs(r.lower * ActivityLevel.sedentary.factor - 3021.6) < 1e-6)
    }

    @Test func waistToHeightBands() {
        #expect(BodyMetrics.waistToHeightBand(0.45) == .healthy)
        #expect(BodyMetrics.waistToHeightBand(0.5) == .increased)
        #expect(BodyMetrics.waistToHeightBand(0.62) == .high)
    }
}

@Suite("Energy planner")
struct EnergyPlannerTests {
    @Test func matchesIndependentReference() throws {
        for c in try Golden.load().cases {
            let i = c.input, e = c.expected
            let plan = EnergyPlanner.make(PlanInput(
                ageYears: i.ageYears, heightCm: i.heightCm, weightKg: i.weightKg,
                sex: EquationSex(rawValue: i.sex)!, activity: ActivityLevel(rawValue: i.activity)!,
                population: i.population == "asian" ? .asian : .general, kidney: .normal))
            #expect(abs((plan.bmi ?? 0) - e.bmi) < 1e-9, "\(i.name) bmi")
            #expect(plan.bmiBand?.rawValue == e.bmiBand, "\(i.name) band")
            #expect(abs((plan.bmr?.lower ?? 0) - e.bmrLower) < 1e-9, "\(i.name) bmr")
            #expect(abs((plan.tdee?.upper ?? 0) - e.tdeeUpper) < 1e-9, "\(i.name) tdee")
            #expect(plan.calories?.lower == e.caloriesLower, "\(i.name) kcal lower")
            #expect(plan.calories?.upper == e.caloriesUpper, "\(i.name) kcal upper")
            #expect(plan.protein == ValueRange(e.proteinLower, e.proteinUpper), "\(i.name) protein")
            #expect(plan.milestones.map(\.targetKg) == (e.milestones ?? []), "\(i.name) milestones")
        }
    }

    @Test func ownerFixtureMatchesBrief() {
        let plan = EnergyPlanner.make(.ownerFixture)
        #expect(plan.calories == ValueRange(2200, 2400))
        #expect(plan.protein == ValueRange(120, 140))
        #expect(plan.notes.contains(.confirmKidneyForProtein))
        #expect(plan.notes.contains(.exerciseLimitedUntilCleared))
        #expect(plan.milestones.first?.targetKg == 142.5)
        #expect(plan.milestones.last?.targetKg == 135)
    }

    @Test func macrosAreEnergyConsistent() throws {
        let plan = EnergyPlanner.make(.ownerFixture)
        let c = try #require(plan.calories), p = try #require(plan.protein)
        let f = try #require(plan.fat), carbs = try #require(plan.carbs)
        // The low-carb corner of the ranges must not exceed the low calorie bound.
        #expect(EnergyPlanner.kcal(proteinG: p.upper, carbsG: carbs.lower, fatG: f.upper) <= c.lower + 20)
        #expect(EnergyPlanner.kcal(proteinG: 25, carbsG: 30, fatG: 10) == 310)
    }

    @Test func missingDataBlocksWithReasons() {
        var input = PlanInput.ownerFixture
        input.ageYears = nil
        input.activity = nil
        let plan = EnergyPlanner.make(input)
        #expect(plan.calories == nil)
        #expect(plan.blockers.contains(.missingAge))
        #expect(plan.blockers.contains(.missingActivity))
        #expect(plan.bmi != nil, "BMI still shown when only age is missing")
    }

    @Test func safetyGatesWithholdDeficit() {
        var input = PlanInput.ownerFixture
        input.hasEatingDisorderHistory = true
        #expect(EnergyPlanner.make(input).calories == nil)
        input.hasEatingDisorderHistory = false
        input.isPregnantOrBreastfeeding = true
        #expect(EnergyPlanner.make(input).blockers.contains(.pregnancyNeedsClinician))
        input.isPregnantOrBreastfeeding = false
        input.kidney = .impaired
        let plan = EnergyPlanner.make(input)
        #expect(plan.protein == nil)
        #expect(plan.blockers.contains(.kidneyNeedsClinician))
    }

    @Test func clinicianOverrideWins() {
        var input = PlanInput.ownerFixture
        input.clinicianCalorieRange = ValueRange(2000, 2100)
        let plan = EnergyPlanner.make(input)
        #expect(plan.calories == ValueRange(2000, 2100))
        #expect(plan.notes.contains(.clinicianOverrideApplied))
    }

    @Test func neverBelowFloorOrFasterThanOnePercent() {
        let plan = EnergyPlanner.make(PlanInput(ageYears: 60, heightCm: 150, weightKg: 62, sex: .female, activity: .sedentary))
        #expect((plan.calories?.lower ?? 0) >= 1200)
        let fixture = EnergyPlanner.make(.ownerFixture)
        #expect((fixture.expectedWeeklyLossKg?.upper ?? 99) <= 150 * 0.01)
    }

    @Test func underweightGetsNoDeficit() {
        let plan = EnergyPlanner.make(PlanInput(ageYears: 25, heightCm: 180, weightKg: 55, sex: .male, activity: .light))
        #expect(plan.calories == nil)
        #expect(plan.blockers.contains(.underweightNoDeficit))
    }
}

@Suite("Trends")
struct TrendTests {
    let cal = Calendar.gregorianUTC
    func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: Date(timeIntervalSince1970: 1_796_083_200))! } // 2026-12-01

    @Test func steadyLossIsDetected() throws {
        let series = (0..<28).map { DatedValue(date: day($0), value: 150 - Double($0) * 0.1) } // 0.7 kg/week
        let t = Trends.weightTrend(series, asOf: day(27))
        let weekly = try #require(t.weeklyChangeKg)
        #expect(abs(weekly + 0.7) < 1e-9)
        #expect(t.confidence == .high)
        #expect(!t.isRapidLoss)
    }

    @Test func oneDayNeverDrivesTrend() {
        let series = [DatedValue(date: day(0), value: 150), DatedValue(date: day(1), value: 146)]
        #expect(Trends.weightTrend(series, asOf: day(1)).weeklyChangeKg == nil)
    }

    @Test func rapidLossFlagged() {
        let series = (0..<21).map { DatedValue(date: day($0), value: 150 - Double($0) * 0.3) } // 2.1 kg/week
        #expect(Trends.weightTrend(series, asOf: day(20)).isRapidLoss)
    }

    @Test func plateauFlagged() {
        let series = (0..<28).map { DatedValue(date: day($0), value: 140 + ($0 % 2 == 0 ? 0.2 : -0.2)) }
        #expect(Trends.weightTrend(series, asOf: day(27)).isPlateau)
    }

    @Test func sameDayWeighInsCollapse() {
        let morning = day(0), evening = morning.addingTimeInterval(12 * 3600)
        let daily = Trends.dailyMeans([DatedValue(date: morning, value: 150), DatedValue(date: evening, value: 151)])
        #expect(daily.count == 1)
        #expect(daily.first?.value == 150.5)
    }

    @Test func projectionOnlyWhenMovingTowardTarget() {
        #expect(Trends.weeksToTarget(currentKg: 150, targetKg: 142.5, weeklyChangeKg: 0.5) == nil)
        let r = Trends.weeksToTarget(currentKg: 150, targetKg: 142.5, weeklyChangeKg: -0.75)
        #expect(r == ValueRange(8, 10.0 / 0.75))
    }
}

@Suite("Day ledger")
struct DayLedgerTests {
    @Test func skippedAndPlannedMealsAreNotEaten() {
        let ledger = DayLedger(entries: [
            MealEntry(name: "breakfast", status: .eaten, kcal: 520, proteinG: 32),
            MealEntry(name: "lunch", status: .skipped, kcal: 700, proteinG: 45),
            MealEntry(name: "biryani (restaurant)", status: .replaced, kcal: 900, proteinG: 30, isEstimate: true),
            MealEntry(name: "dinner", status: .planned, kcal: 650, proteinG: 40),
        ])
        #expect(ledger.eatenKcal == 1420)
        #expect(ledger.estimatedKcal == 900)
        #expect(ledger.plannedRemainingKcal == 650)
        #expect(ledger.remaining(to: ValueRange(2200, 2400)) == ValueRange(780, 980))
    }

    @Test func overTargetNeverGoesNegative() {
        let ledger = DayLedger(entries: [MealEntry(name: "feast", status: .eaten, kcal: 2600, proteinG: 90)])
        #expect(ledger.remaining(to: ValueRange(2200, 2400)) == ValueRange(0, 0))
    }
}
