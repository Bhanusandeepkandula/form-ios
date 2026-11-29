import Foundation
import HealthKit
import FormCore

/// Onboarding prefill and the You tab's source list. Read denial looks the same as "no data"
/// (Apple privacy design), so every value is optional.
@MainActor
enum HealthConnect {
    struct Prefill: Sendable {
        var heightCm: Double?
        var weightKg: Double?
        var ageYears: Int?
        var sex: EquationSex?
    }

    private static var characteristics: Set<HKObjectType> {
        [HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex)]
    }

    /// The system sheet: the app's usual share and read types, plus birth date and sex.
    static func authorize() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await HKHealthStore().requestAuthorization(toShare: HealthKitService.shareTypes,
                                                          read: HealthKitService.readTypes.union(characteristics))
    }

    static func prefill(now: Date = .now) async -> Prefill {
        guard HKHealthStore.isHealthDataAvailable() else { return Prefill() }
        let store = HKHealthStore()
        var result = Prefill()
        result.heightCm = await latest(.height, unit: .meterUnit(with: .centi), in: store)
        result.weightKg = await latest(.bodyMass, unit: .gramUnit(with: .kilo), in: store)
        if let dob = (try? store.dateOfBirthComponents()).flatMap({ Calendar.current.date(from: $0) }) {
            result.ageYears = Calendar.current.dateComponents([.year], from: dob, to: now).year
        }
        switch (try? store.biologicalSex())?.biologicalSex {
        case .female?: result.sex = .female
        case .male?: result.sex = .male
        default: break
        }
        return result
    }

    /// Names of the apps and devices that wrote the data FORM reads, for example "Apple Watch", "ShutEye".
    static func sourceNames() async -> [String] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let store = HKHealthStore()
        var names = Set<String>()
        for id in [HKQuantityTypeIdentifier.stepCount, .bodyMass, .activeEnergyBurned, .dietaryEnergyConsumed, .dietaryWater] {
            names.formUnion(await sources(.quantitySample(type: HKQuantityType(id)), in: store))
        }
        names.formUnion(await sources(.categorySample(type: HKCategoryType(.sleepAnalysis)), in: store))
        names.formUnion(await sources(.workout(), in: store))
        return names.sorted()
    }

    private static func sources<S: HKSample>(_ predicate: HKSamplePredicate<S>, in store: HKHealthStore) async -> [String] {
        let query = HKSourceQueryDescriptor(predicate: predicate)
        return ((try? await query.result(for: store)) ?? []).map(\.name)
    }

    private static func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit, in store: HKHealthStore) async -> Double? {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return (try? await query.result(for: store))?.first?.quantity.doubleValue(for: unit)
    }
}
