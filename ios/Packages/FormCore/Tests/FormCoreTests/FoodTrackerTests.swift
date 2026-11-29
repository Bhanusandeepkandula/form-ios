import Foundation
import Testing
@testable import FormCore

@Suite("Food tracker")
struct FoodTrackerTests {
    private let calendar = Calendar.gregorianUTC
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 13))! }

    private func meal(_ daysAgo: Int, _ kcal: Double, _ status: MealEntry.Status = .eaten) -> NutritionMealRecord {
        NutritionMealRecord(day: calendar.date(byAdding: .day, value: -daysAgo, to: now)!, name: "Dal", status: status,
                            kcal: kcal, proteinG: 20)
    }

    @Test func daysAreTotalsAndMissingDaysAreNil() {
        let bars = FoodTracker.buckets([meal(0, 500), meal(0, 700), meal(2, 1800), meal(1, 900, .planned)],
                                       by: .day, count: 7, now: now, calendar: calendar)
        #expect(bars.count == 7)
        #expect(bars.last?.kcalPerDay == 1200)
        #expect(bars[4].kcalPerDay == 1800)
        // A planned meal is not eaten, so yesterday stays empty.
        #expect(bars[5].kcalPerDay == nil)
        #expect(bars[0].kcalPerDay == nil)
    }

    @Test func weeksAverageLoggedDaysOnly() {
        var monday = calendar
        monday.firstWeekday = 2
        // Sunday the 29th and Saturday the 28th share a Monday-first week; the 9th sits three weeks back.
        let bars = FoodTracker.buckets([meal(0, 2000), meal(1, 1000), meal(20, 2400)], by: .weekOfYear, count: 4,
                                       now: now, calendar: monday)
        #expect(bars.map(\.kcalPerDay) == [nil, 2400, nil, 1500])
        #expect(bars.last?.loggedDays == 2)
    }
}
