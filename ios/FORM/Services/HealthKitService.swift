import Foundation
import HealthKit
import FormCore

/// Reads only what the user allows. Read denial is indistinguishable from "no data" (Apple
/// privacy design), so every result is optional and the UI shows a neutral empty state.
@MainActor
final class HealthKitService {
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static let readTypes: Set<HKObjectType> = {
        var set: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
        let quantities: [HKQuantityTypeIdentifier] = [
            .bodyMass, .height, .bodyFatPercentage, .leanBodyMass, .waistCircumference,
            .stepCount, .distanceWalkingRunning, .activeEnergyBurned, .basalEnergyBurned, .appleExerciseTime,
            .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .respiratoryRate, .oxygenSaturation,
            .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
            .dietaryEnergyConsumed, .dietaryProtein, .dietaryWater,
        ]
        quantities.forEach { set.insert(HKQuantityType($0)) }
        set.insert(HKObjectType.workoutType())
        return set
    }()

    /// Shows the system sheet. Returns normally whether or not the user granted access.
    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    /// Daily step totals for the last `days` days (deduplicated by HealthKit's statistics query).
    func dailySteps(days: Int = 7, now: Date = .now) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: now).addingTimeInterval(86_400)
        guard let start = calendar.date(byAdding: .day, value: -days, to: end) else { return [] }
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.stepCount),
            predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: .cumulativeSum, anchorDate: start,
            intervalComponents: DateComponents(day: 1))
        guard let collection = try? await query.result(for: store) else { return [] }
        return collection.statistics().compactMap { stats in
            stats.sumQuantity().map { DatedValue(date: stats.startDate, value: $0.doubleValue(for: .count())) }
        }
    }

    /// Daily step totals for every day from `start` through `end` (inclusive, local days). Days
    /// without samples are left out, never returned as 0.
    func dailySteps(from start: Date, through end: Date) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: min(start, end))
        let to = calendar.startOfDay(for: max(start, end)).addingTimeInterval(86_400)
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.stepCount),
            predicate: HKQuery.predicateForSamples(withStart: from, end: to))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: .cumulativeSum, anchorDate: from,
            intervalComponents: DateComponents(day: 1))
        guard let collection = try? await query.result(for: store) else { return [] }
        return collection.statistics().compactMap { stats in
            stats.sumQuantity().map { DatedValue(date: stats.startDate, value: $0.doubleValue(for: .count())) }
        }
    }

    /// Body-mass samples in kg, newest last.
    func weights(since start: Date) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.map { DatedValue(date: $0.startDate, value: $0.quantity.doubleValue(for: .gramUnit(with: .kilo))) }
    }
}
