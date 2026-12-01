import Foundation
import HealthKit
import FormCore

/// One Apple Health movement or heart metric shown on the Movement page.
enum MovementMetric: String, CaseIterable, Identifiable, Sendable {
    case steps, distance, flights, activeEnergy, restingEnergy, exerciseTime, standTime, daylight, workouts
    case walkingSpeed, stepLength, asymmetry, doubleSupport, steadiness
    case heartRate, walkingHeartRate, vo2Max, oxygen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: "Steps"
        case .distance: "Walking + running distance"
        case .flights: "Flights climbed"
        case .activeEnergy: "Active energy"
        case .restingEnergy: "Resting energy"
        case .exerciseTime: "Exercise minutes"
        case .standTime: "Stand minutes"
        case .daylight: "Time in daylight"
        case .workouts: "Workouts"
        case .walkingSpeed: "Walking speed"
        case .stepLength: "Walking step length"
        case .asymmetry: "Walking asymmetry"
        case .doubleSupport: "Double support time"
        case .steadiness: "Walking steadiness"
        case .heartRate: "Heart rate"
        case .walkingHeartRate: "Walking heart rate average"
        case .vo2Max: "Cardio fitness"
        case .oxygen: "Blood oxygen"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .distance: "point.topleft.down.to.point.bottomright.curvepath"
        case .flights: "figure.stairs"
        case .activeEnergy: "flame.fill"
        case .restingEnergy: "flame"
        case .exerciseTime: "figure.run"
        case .standTime: "figure.stand"
        case .daylight: "sun.max.fill"
        case .workouts: "dumbbell.fill"
        case .walkingSpeed: "speedometer"
        case .stepLength: "ruler"
        case .asymmetry: "arrow.left.arrow.right"
        case .doubleSupport: "shoeprints.fill"
        case .steadiness: "figure.walk.motion"
        case .heartRate, .walkingHeartRate: "heart.fill"
        case .vo2Max: "lungs.fill"
        case .oxygen: "drop.fill"
        }
    }

    /// HealthKit quantity behind the metric; nil for workouts.
    var quantity: HKQuantityTypeIdentifier? {
        switch self {
        case .steps: .stepCount
        case .distance: .distanceWalkingRunning
        case .flights: .flightsClimbed
        case .activeEnergy: .activeEnergyBurned
        case .restingEnergy: .basalEnergyBurned
        case .exerciseTime: .appleExerciseTime
        case .standTime: .appleStandTime
        case .daylight: .timeInDaylight
        case .workouts: nil
        case .walkingSpeed: .walkingSpeed
        case .stepLength: .walkingStepLength
        case .asymmetry: .walkingAsymmetryPercentage
        case .doubleSupport: .walkingDoubleSupportPercentage
        case .steadiness: .appleWalkingSteadiness
        case .heartRate: .heartRate
        case .walkingHeartRate: .walkingHeartRateAverage
        case .vo2Max: .vo2Max
        case .oxygen: .oxygenSaturation
        }
    }

    /// Base unit values are read in (converted for display by `format`).
    var unit: HKUnit {
        switch self {
        case .steps, .flights, .workouts: .count()
        case .distance, .stepLength: .meter()
        case .activeEnergy, .restingEnergy: .kilocalorie()
        case .exerciseTime, .standTime, .daylight: .minute()
        case .walkingSpeed: .meter().unitDivided(by: .second())
        case .asymmetry, .doubleSupport, .steadiness, .oxygen: .percent()
        case .heartRate, .walkingHeartRate: .count().unitDivided(by: .minute())
        case .vo2Max: HKUnit.literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .minute()))
        }
    }

    /// Daily totals (sum) or daily means (average).
    var isCumulative: Bool {
        switch self {
        case .steps, .distance, .flights, .activeEnergy, .restingEnergy, .exerciseTime, .standTime, .daylight, .workouts: true
        default: false
        }
    }

    /// Recorded only by Apple Watch, so an empty card says so instead of looking broken.
    var needsWatch: Bool {
        switch self {
        case .restingEnergy, .exerciseTime, .standTime, .daylight, .heartRate, .walkingHeartRate, .vo2Max, .oxygen: true
        default: false
        }
    }

    /// A value in this metric's base unit, shown in the person's units.
    func format(_ value: Double, metric: Bool) -> (value: String, unit: String) {
        switch self {
        case .steps: (Format.number(value), "steps")
        case .distance: metric ? (Format.number(value / 1_000, decimals: 2), "km") : (Format.number(value / 1_609.344, decimals: 2), "mi")
        case .flights: (Format.number(value), "floors")
        case .activeEnergy, .restingEnergy: (Format.number(value), "kcal")
        case .exerciseTime, .standTime, .daylight, .workouts: (Format.number(value), "min")
        case .walkingSpeed: metric ? (Format.number(value * 3.6, decimals: 1), "km/h") : (Format.number(value * 2.236_936, decimals: 1), "mph")
        case .stepLength: metric ? (Format.number(value * 100), "cm") : (Format.number(value / 0.0254), "in")
        case .asymmetry, .doubleSupport, .steadiness, .oxygen: (Format.number(value * 100, decimals: 1), "%")
        case .heartRate, .walkingHeartRate: (Format.number(value), "bpm")
        case .vo2Max: (Format.number(value, decimals: 1), "mL/kg/min")
        }
    }
}

/// What the Movement page knows about one metric: daily values for the last 30 days (days
/// without data left out) and the latest reading.
struct MovementSeries: Identifiable, Sendable {
    let metric: MovementMetric
    var daily: [DatedValue]
    /// Latest value in the base unit and when it was recorded. nil when Health has nothing.
    var latest: DatedValue?

    var id: String { metric.id }
}

/// Reads the Movement page's metrics from Apple Health. A denied read looks the same as no data.
@MainActor
final class MovementReader {
    static let shared = MovementReader()
    private let store = HKHealthStore()

    static let days = 30

    func load(isDemo: Bool, now: Date = .now) async -> [MovementSeries] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -(Self.days - 1), to: calendar.startOfDay(for: now)) ?? now
        if isDemo {
            // Sample mode has sample steps, distance, energy and floors only; nothing else is shown.
            let demo = HistoryDemo.activity(from: start, through: now, calendar: calendar)
            let pairs: [(MovementMetric, [DatedValue])] = [(.steps, demo.steps), (.distance, demo.distanceMeters),
                                                           (.activeEnergy, demo.activeKcal), (.flights, demo.flights)]
            return MovementMetric.allCases.map { metric in
                let daily = pairs.first { $0.0 == metric }?.1 ?? []
                return MovementSeries(metric: metric, daily: daily, latest: daily.last)
            }
        }
        var result: [MovementSeries] = []
        for metric in MovementMetric.allCases {
            result.append(await series(metric, from: start, now: now, calendar: calendar))
        }
        return result
    }

    private func series(_ metric: MovementMetric, from start: Date, now: Date, calendar: Calendar) async -> MovementSeries {
        let health = HealthKitService.shared
        guard let id = metric.quantity else { return await workouts(from: start, now: now, calendar: calendar) }
        let daily = metric.isCumulative
            ? await health.dailySums(id, unit: metric.unit, from: start, through: now)
            : await health.dailyAverages(id, unit: metric.unit, from: start, through: now)
        let sample = await latestSample(id)
        let latest: DatedValue?
        if metric.isCumulative {
            // The latest day's total, timed by its last sample when Health has one that day.
            latest = daily.last.map { day in
                let time = sample.map(\.endDate).flatMap { calendar.isDate($0, inSameDayAs: day.date) ? $0 : nil }
                return DatedValue(date: time ?? day.date, value: day.value)
            }
        } else {
            latest = sample.map { DatedValue(date: $0.endDate, value: $0.quantity.doubleValue(for: metric.unit)) }
        }
        return MovementSeries(metric: metric, daily: daily, latest: latest)
    }

    private func latestSample(_ id: HKQuantityTypeIdentifier) async -> HKQuantitySample? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return (try? await descriptor.result(for: store))?.first
    }

    /// Workout minutes per day (any app that saves workouts to Health).
    private func workouts(from start: Date, now: Date, calendar: Calendar) async -> MovementSeries {
        guard HKHealthStore.isHealthDataAvailable() else { return MovementSeries(metric: .workouts, daily: [], latest: nil) }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: now))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        let list = (try? await descriptor.result(for: store)) ?? []
        let byDay = Dictionary(grouping: list) { calendar.startOfDay(for: $0.startDate) }
            .mapValues { $0.reduce(0) { $0 + $1.duration / 60 } }
        let daily = byDay.map { DatedValue(date: $0.key, value: $0.value.rounded()) }.sorted { $0.date < $1.date }
        let latest = list.last.map { w in
            DatedValue(date: w.endDate, value: byDay[calendar.startOfDay(for: w.startDate)]?.rounded() ?? 0)
        }
        return MovementSeries(metric: .workouts, daily: daily, latest: latest)
    }
}
