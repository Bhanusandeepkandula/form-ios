import Foundation
import HealthKit
import FormCore

/// Reads sleep, resting heart rate and HRV from Apple Health with its own store.
/// FORM never detects sleep itself: ShutEye, Apple Watch or any other app writes to Health,
/// FORM reads what's there. Read denial looks exactly like "no data" (Apple privacy design),
/// so every method returns an empty result rather than an error, and the UI stays neutral.
@MainActor
final class SleepService {
    private let store = HKHealthStore()
    private let anchorKey = "recovery.sleepAnchor.v1"

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static var readTypes: Set<HKObjectType> {
        [HKCategoryType(.sleepAnalysis), HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN),
         HKQuantityType(.heartRate), HKQuantityType(.appleSleepingWristTemperature), HKQuantityType(.respiratoryRate),
         HKQuantityType(.vo2Max), HKQuantityType(.heartRateRecoveryOneMinute)]
    }

    /// Shows the system sheet for any type not asked about yet. Returns normally either way.
    func requestAuthorization() async {
        guard isAvailable else { return }
        try? await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    /// Saves a night you logged as one "asleep" sample. Asks for write access the first time.
    /// Returns whether Health has it.
    func saveSleep(bedtime: Date, wake: Date) async -> Bool {
        guard isAvailable, wake > bedtime else { return false }
        let type = HKCategoryType(.sleepAnalysis)
        if store.authorizationStatus(for: type) == .notDetermined {
            try? await store.requestAuthorization(toShare: [type], read: Self.readTypes)
        }
        guard store.authorizationStatus(for: type) == .sharingAuthorized else { return false }
        let sample = HKCategorySample(type: type, value: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                                      start: bedtime, end: wake)
        return (try? await store.save(sample)) != nil
    }

    // MARK: Sleep

    /// Sleep samples (asleep stages, in bed, awake) that start in the window, oldest first.
    func sleepSamples(from start: Date, to end: Date = .now) async -> [SleepSample] {
        guard isAvailable else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.compactMap(Self.sleepSample)
    }

    /// Whether sleep data was added, edited or deleted since the last check (anchored query).
    /// The first call, with no saved anchor, always reports a change.
    func sleepChangedSinceLastCheck(window start: Date) async -> Bool {
        guard isAvailable else { return false }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: [])
        let anchor = loadAnchor()
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            anchor: anchor)
        guard let result = try? await descriptor.result(for: store) else { return anchor == nil }
        saveAnchor(result.newAnchor)
        return anchor == nil || !result.addedSamples.isEmpty || !result.deletedObjects.isEmpty
    }

    /// Forget the anchor so the next refresh re-reads everything (manual refresh, source change).
    func resetAnchor() { UserDefaults.standard.removeObject(forKey: anchorKey) }

    nonisolated static func sleepSample(_ sample: HKCategorySample) -> SleepSample? {
        guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
        let stage: SleepStage
        switch value {
        case .inBed: stage = .inBed
        case .awake: stage = .awake
        case .asleepCore: stage = .asleepCore
        case .asleepDeep: stage = .asleepDeep
        case .asleepREM: stage = .asleepREM
        case .asleepUnspecified: stage = .asleepUnspecified
        @unknown default:
            guard HKCategoryValueSleepAnalysis.allAsleepValues.contains(value) else { return nil }
            stage = .asleepUnspecified
        }
        let source = sample.sourceRevision.source
        // Nights FORM wrote are already local manual entries.
        if source.bundleIdentifier == Bundle.main.bundleIdentifier { return nil }
        return SleepSample(id: sample.uuid, start: sample.startDate, end: sample.endDate, stage: stage,
                           source: SleepSource(id: source.bundleIdentifier, name: source.name))
    }

    private func loadAnchor() -> HKQueryAnchor? {
        guard let data = UserDefaults.standard.data(forKey: anchorKey) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    private func saveAnchor(_ anchor: HKQueryAnchor?) {
        guard let anchor, let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) else { return }
        UserDefaults.standard.set(data, forKey: anchorKey)
    }

    // MARK: Devices

    /// What the person's devices recorded in the last 14 days: heart rate from a watch or band,
    /// sleep stages, HRV, wrist temperature. Read denial reads as "not recorded".
    func capabilities(now: Date = .now) async -> DeviceCapabilities {
        guard isAvailable, let start = Calendar.current.date(byAdding: .day, value: -14, to: now) else { return .phoneOnly }
        let window = HKQuery.predicateForSamples(withStart: start, end: now)
        func samples(_ type: HKSampleType, _ predicate: NSPredicate = window, limit: Int) async -> [HKSample] {
            let descriptor = HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: predicate)],
                                                     sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: limit)
            return (try? await descriptor.result(for: store)) ?? []
        }
        let heart = await samples(HKQuantityType(.heartRate), limit: 200)
        let wearable = heart.contains {
            DeviceCapabilities.isWearable(productType: $0.sourceRevision.productType, bundleID: $0.sourceRevision.source.bundleIdentifier)
        }
        // Core, deep and REM are the highest sleep values (3, 4, 5). HealthKit only accepts its own
        // comparison predicates here; a hand-written "IN" predicate throws and ends the app.
        let staged = NSCompoundPredicate(andPredicateWithSubpredicates: [
            window, HKQuery.predicateForCategorySamples(with: .greaterThanOrEqualTo,
                                                        value: HKCategoryValueSleepAnalysis.asleepCore.rawValue)])
        return DeviceCapabilities(
            wearableHeartRate: wearable,
            sleepStages: !(await samples(HKCategoryType(.sleepAnalysis), staged, limit: 1)).isEmpty,
            heartRateVariability: !(await samples(HKQuantityType(.heartRateVariabilitySDNN), limit: 1)).isEmpty,
            wristTemperature: !(await samples(HKQuantityType(.appleSleepingWristTemperature), limit: 1)).isEmpty)
    }

    // MARK: Heart

    /// Daily average resting heart rate (bpm), oldest first. HealthKit's statistics query merges sources.
    func restingHeartRate(days: Int = 31, now: Date = .now) async -> [DatedValue] {
        await dailyAverage(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), days: days, now: now)
    }

    /// Daily average breathing rate (breaths a minute; Apple Watch measures it asleep), oldest first.
    func breathingRate(days: Int = 31, now: Date = .now) async -> [DatedValue] {
        await dailyAverage(.respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), days: days, now: now)
    }

    /// Sleeping wrist temperature (°C) per night, oldest first. Series 8 or later.
    func wristTemperature(days: Int = 31, now: Date = .now) async -> [DatedValue] {
        await dailyAverage(.appleSleepingWristTemperature, unit: .degreeCelsius(), days: days, now: now)
    }

    /// Every cardio fitness (VO2 max, ml/kg/min) reading in the last `days`, oldest first.
    func vo2Max(days: Int = 90, now: Date = .now) async -> [DatedValue] {
        await readings(.vo2Max, unit: HKUnit.literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .minute())),
                       days: days, now: now)
    }

    /// Every one-minute heart rate recovery (bpm drop after a workout) in the last `days`.
    func heartRateRecovery(days: Int = 180, now: Date = .now) async -> [DatedValue] {
        await readings(.heartRateRecoveryOneMinute, unit: HKUnit.count().unitDivided(by: .minute()), days: days, now: now)
    }

    private func readings(_ id: HKQuantityTypeIdentifier, unit: HKUnit, days: Int, now: Date) async -> [DatedValue] {
        guard isAvailable, let start = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: now))],
            sortDescriptors: [SortDescriptor(\.endDate)], limit: 500)
        let samples = (try? await descriptor.result(for: store)) ?? []
        return samples.map { DatedValue(date: $0.endDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    /// Daily average heart rate variability (SDNN, ms), oldest first.
    func heartRateVariability(days: Int = 31, now: Date = .now) async -> [DatedValue] {
        await dailyAverage(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), days: days, now: now)
    }

    private func dailyAverage(_ id: HKQuantityTypeIdentifier, unit: HKUnit, days: Int, now: Date) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: now).addingTimeInterval(86_400)
        guard let start = calendar.date(byAdding: .day, value: -days, to: end) else { return [] }
        let type = HKQuantityType(id)
        let predicate = HKSamplePredicate.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        let query = HKStatisticsCollectionQueryDescriptor(predicate: predicate, options: .discreteAverage,
                                                          anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let collection = try? await query.result(for: store) else { return [] }
        return collection.statistics().compactMap { stats in
            stats.averageQuantity().map { DatedValue(date: stats.startDate, value: $0.doubleValue(for: unit)) }
        }
    }
}
