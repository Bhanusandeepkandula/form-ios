import Foundation
import HealthKit
import FormCore

/// Workouts and active energy from Apple Health, where Strava, Apple's Workout app and others
/// write. Read denial looks like "no data" (Apple privacy design), so reads return empty values.
@MainActor
final class ExerciseHealth {
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static var readTypes: Set<HKObjectType> { [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)] }
    private static var shareTypes: Set<HKSampleType> { [HKObjectType.workoutType()] }

    /// True until the person has seen the Health sheet for workouts.
    func shouldRequestAccess() async -> Bool {
        guard isAvailable else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        return status == .shouldRequest
    }

    func requestAccess() async {
        guard isAvailable else { return }
        try? await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
    }

    /// Other apps' workouts since `start`, newest first. FORM's own are skipped: they are already local records.
    func workouts(since start: Date) async -> [ExerciseEntry] {
        guard isAvailable else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: [])
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)])
        guard let workouts = try? await descriptor.result(for: store) else { return [] }
        let own = Bundle.main.bundleIdentifier
        return workouts.filter { $0.sourceRevision.source.bundleIdentifier != own }.map { w in
            let activity = Self.activity(w.workoutActivityType)
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            return ExerciseEntry(id: w.uuid.uuidString, title: activity.title, activity: activity, start: w.startDate,
                                 minutes: w.duration / 60, energyKcal: kcal, energyIsEstimate: false,
                                 sourceName: w.sourceRevision.source.name)
        }
    }

    /// Saves a logged workout (type and time only; FORM's energy figure is an estimate, so it stays out of Health).
    /// Asks for access the first time. Returns whether Health has it.
    func save(_ activity: ExerciseActivity, start: Date, end: Date) async -> Bool {
        guard isAvailable else { return false }
        if await shouldRequestAccess() { await requestAccess() }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return false }
        return await Self.write(Self.healthType(activity), start: start, end: end, to: store)
    }

    /// Builds the workout off the main actor so the non-Sendable builder never crosses isolation.
    private nonisolated static func write(_ type: HKWorkoutActivityType, start: Date, end: Date, to store: HKHealthStore) async -> Bool {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = type
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.endCollection(at: end)
            return try await builder.finishWorkout() != nil
        } catch {
            builder.discardWorkout()
            return false
        }
    }

    nonisolated static func activity(_ type: HKWorkoutActivityType) -> ExerciseActivity {
        switch type {
        case .walking, .hiking: .walk
        case .running: .run
        case .cycling, .handCycling: .cycle
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: .strength
        case .highIntensityIntervalTraining, .crossTraining, .mixedCardio, .jumpRope: .hiit
        case .yoga, .pilates, .mindAndBody, .flexibility: .yoga
        case .swimming: .swim
        case .cardioDance, .socialDance, .barre: .dance
        case .soccer, .basketball, .tennis, .badminton, .cricket, .volleyball, .tableTennis, .rugby, .hockey,
             .americanFootball, .baseball, .squash, .pickleball: .sport
        default: .other
        }
    }

    nonisolated static func healthType(_ activity: ExerciseActivity) -> HKWorkoutActivityType {
        switch activity {
        case .walk: .walking
        case .run: .running
        case .cycle: .cycling
        case .strength: .traditionalStrengthTraining
        case .hiit: .highIntensityIntervalTraining
        case .yoga: .yoga
        case .swim: .swimming
        case .dance: .cardioDance
        case .sport, .other: .other
        }
    }
}
