import Foundation
import Observation
import HealthKit
import FormCore

/// Reads only what the user allows. Read denial is indistinguishable from "no data" (Apple
/// privacy design), so every result is optional and the UI shows a neutral empty state.
@MainActor
@Observable
final class HealthKitService {
    /// One store for the app; `AppModel.health` and `MealLogWriter` share it.
    static let shared = HealthKitService()

    @ObservationIgnored private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static let readTypes: Set<HKObjectType> = {
        var set: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
        let quantities: [HKQuantityTypeIdentifier] = [
            .bodyMass, .height, .bodyFatPercentage, .leanBodyMass, .waistCircumference,
            .stepCount, .distanceWalkingRunning, .flightsClimbed, .activeEnergyBurned, .basalEnergyBurned, .appleExerciseTime,
            .walkingSpeed, .walkingStepLength, .walkingAsymmetryPercentage, .walkingDoubleSupportPercentage,
            .appleWalkingSteadiness, .appleStandTime, .timeInDaylight, .walkingHeartRateAverage, .vo2Max,
            .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .respiratoryRate, .oxygenSaturation,
            .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
            .dietaryEnergyConsumed, .dietaryProtein, .dietaryWater,
        ]
        quantities.forEach { set.insert(HKQuantityType($0)) }
        set.insert(HKObjectType.workoutType())
        return set
    }()

    /// FORM writes only what you log (water, meals' energy and protein), so Apple Health and other
    /// apps see it too. Workouts and sleep ask for their own share access (ExerciseHealth, SleepService).
    static let shareTypes: Set<HKSampleType> = [
        HKQuantityType(.dietaryWater), HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryProtein),
    ]

    /// Shows the system sheet. Returns normally whether or not the user granted access.
    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
    }

    /// Bumped after every permission request, so pages reading Health reload at once.
    private(set) var accessRevision = 0

    /// Asks for access from a "Connect Apple Health" button. Returns a readable reason when the
    /// request itself fails (for example the install is missing the HealthKit entitlement),
    /// nil when the system sheet ran. A denied read is invisible by Apple's design.
    func connect() async -> String? {
        guard isAvailable else { return "Apple Health isn't available on this device." }
        do {
            try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
            accessRevision += 1
            return nil
        } catch {
            return "Apple Health said: \(error.localizedDescription)"
        }
    }

    /// Shows the system sheet only when Health has something new to ask (first launch after
    /// onboarding was skipped, or types added in an update). Returns true when the sheet was shown.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        guard isAvailable else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        guard status == .shouldRequest else { return false }
        try? await requestAuthorization()
        accessRevision += 1
        return true
    }

    /// Daily step totals for the last `days` days (deduplicated by HealthKit's statistics query).
    func dailySteps(days: Int = 7, now: Date = .now) async -> [DatedValue] {
        let start = Calendar.current.date(byAdding: .day, value: -(days - 1), to: now) ?? now
        return await dailySteps(from: start, through: now)
    }

    /// Daily step totals for every day from `start` through `end` (inclusive, local days). Days
    /// without samples are left out, never returned as 0.
    func dailySteps(from start: Date, through end: Date) async -> [DatedValue] {
        await dailySums(.stepCount, unit: .count(), from: start, through: end)
    }

    /// Daily sums of a cumulative quantity, one HKStatisticsCollectionQuery for the whole range
    /// (HealthKit deduplicates iPhone and Watch). Days without samples are left out; a denied
    /// read looks the same as no data.
    func dailySums(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date, through end: Date) async -> [DatedValue] {
        let health = await daily(id, unit: unit, options: .cumulativeSum, from: start, through: end)
        // Nothing from Health (no entitlement on this install, or access off): steps, distance
        // and floors still come from the iPhone's own motion chip for the last 7 days.
        guard health.isEmpty, let field = PedometerHistory.Field(id) else { return health }
        return await PedometerHistory.daily(field, from: start, through: end)
    }

    /// Daily averages of a discrete quantity (walking speed), one HKStatisticsCollectionQuery for
    /// the whole range. Days without samples are left out.
    func dailyAverages(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date, through end: Date) async -> [DatedValue] {
        await daily(id, unit: unit, options: .discreteAverage, from: start, through: end)
    }

    private func daily(_ id: HKQuantityTypeIdentifier, unit: HKUnit, options: HKStatisticsOptions,
                       from start: Date, through end: Date) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: min(start, end))
        let to = calendar.startOfDay(for: max(start, end)).addingTimeInterval(86_400)
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(id),
            predicate: HKQuery.predicateForSamples(withStart: from, end: to))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: options, anchorDate: from,
            intervalComponents: DateComponents(day: 1))
        guard let collection = try? await query.result(for: store) else { return [] }
        return collection.statistics().compactMap { stats in
            let quantity = options.contains(.discreteAverage) ? stats.averageQuantity() : stats.sumQuantity()
            return quantity.map { DatedValue(date: stats.startDate, value: $0.doubleValue(for: unit)) }
        }
    }

    /// Average, lowest and highest of a discrete quantity (heart rate, breathing rate, blood
    /// oxygen) between two moments, or nil when Health has no samples or no access.
    func spread(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date, to end: Date) async -> VitalSpread? {
        guard isAvailable, end > start else { return nil }
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(id),
            predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        let query = HKStatisticsQueryDescriptor(predicate: predicate, options: [.discreteAverage, .discreteMin, .discreteMax])
        guard let stats = try? await query.result(for: store),
              let average = stats.averageQuantity(), let low = stats.minimumQuantity(), let high = stats.maximumQuantity()
        else { return nil }
        return VitalSpread(average: average.doubleValue(for: unit), low: low.doubleValue(for: unit), high: high.doubleValue(for: unit))
    }

    /// Steps, walking + running distance (m), active energy (kcal) and flights, daily.
    func activity(from start: Date, through end: Date) async -> ActivityHistory {
        ActivityHistory(
            steps: await dailySums(.stepCount, unit: .count(), from: start, through: end),
            distanceMeters: await dailySums(.distanceWalkingRunning, unit: .meter(), from: start, through: end),
            activeKcal: await dailySums(.activeEnergyBurned, unit: .kilocalorie(), from: start, through: end),
            flights: await dailySums(.flightsClimbed, unit: .count(), from: start, through: end),
            exerciseMinutes: await dailySums(.appleExerciseTime, unit: .minute(), from: start, through: end))
    }

    // MARK: Water

    /// Saves one drink to Apple Health, tagged with the log's id so undo can remove it.
    /// Fails quietly when sharing is off: the drink is still in FORM.
    func saveWater(ml: Double, at date: Date, id: UUID) async {
        guard isAvailable, store.authorizationStatus(for: HKQuantityType(.dietaryWater)) == .sharingAuthorized else { return }
        let sample = HKQuantitySample(
            type: HKQuantityType(.dietaryWater), quantity: HKQuantity(unit: .literUnit(with: .milli), doubleValue: ml),
            start: date, end: date,
            metadata: [HKMetadataKeySyncIdentifier: id.uuidString, HKMetadataKeySyncVersion: 1])
        try? await store.save(sample)
    }

    /// Removes the drink FORM saved for this log, if any.
    func deleteWater(id: UUID) async {
        guard isAvailable, store.authorizationStatus(for: HKQuantityType(.dietaryWater)) == .sharingAuthorized else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                    allowedValues: [id.uuidString])
        _ = try? await store.deleteObjects(of: HKQuantityType(.dietaryWater), predicate: predicate)
    }

    /// Saves one eaten meal as a food correlation (energy and protein), tagged with the meal's id
    /// so undo can remove it. Fails quietly when sharing is off: the meal is still in FORM.
    func saveMeal(kcal: Double, proteinG: Double, at date: Date, id: UUID) async {
        guard isAvailable, store.authorizationStatus(for: HKQuantityType(.dietaryEnergyConsumed)) == .sharingAuthorized else { return }
        let meta: [String: Any] = [HKMetadataKeySyncIdentifier: id.uuidString, HKMetadataKeySyncVersion: 1]
        var objects: Set<HKSample> = [HKQuantitySample(type: HKQuantityType(.dietaryEnergyConsumed),
                                                        quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                                        start: date, end: date, metadata: meta)]
        if proteinG > 0, store.authorizationStatus(for: HKQuantityType(.dietaryProtein)) == .sharingAuthorized {
            objects.insert(HKQuantitySample(type: HKQuantityType(.dietaryProtein),
                                            quantity: HKQuantity(unit: .gram(), doubleValue: proteinG),
                                            start: date, end: date, metadata: meta))
        }
        try? await store.save(HKCorrelation(type: HKCorrelationType(.food), start: date, end: date, objects: objects, metadata: meta))
    }

    /// Removes the meal FORM saved for this id, if any.
    func deleteMeal(id: UUID) async {
        guard isAvailable else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [id.uuidString])
        for type in [HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryProtein)]
        where store.authorizationStatus(for: type) == .sharingAuthorized {
            _ = try? await store.deleteObjects(of: type, predicate: predicate)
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

/// Daily activity from Apple Health. Each series leaves out days without data.
struct ActivityHistory: Sendable {
    var steps: [DatedValue] = []
    var distanceMeters: [DatedValue] = []
    var activeKcal: [DatedValue] = []
    var flights: [DatedValue] = []
    /// Apple Exercise Time (the green ring), minutes a day.
    var exerciseMinutes: [DatedValue] = []
}

/// A vital sign over a stretch of time.
struct VitalSpread: Sendable, Hashable {
    var average: Double
    var low: Double
    var high: Double
}
