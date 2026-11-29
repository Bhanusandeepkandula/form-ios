import CoreMotion
import Foundation
import HealthKit
import FormCore

/// Steps, distance and floors straight from the iPhone's motion coprocessor, for days Apple
/// Health can't answer (an install without the HealthKit entitlement, such as a free Apple ID
/// sideload, or Health access turned off). The phone keeps the last 7 days. Needs Motion &
/// Fitness permission, asked on first use.
enum PedometerHistory {
    enum Field: Sendable {
        case steps, distance, floors

        init?(_ id: HKQuantityTypeIdentifier) {
            switch id {
            case .stepCount: self = .steps
            case .distanceWalkingRunning: self = .distance
            case .flightsClimbed: self = .floors
            default: return nil
            }
        }
    }

    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }

    /// One total per local day from `start` through `end`, limited to the last 7 days.
    static func daily(_ field: Field, from start: Date, through end: Date, now: Date = .now) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let calendar = Calendar.current
        let oldest = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        var day = max(calendar.startOfDay(for: start), oldest)
        let last = calendar.startOfDay(for: min(end, now))
        var values: [DatedValue] = []
        while day <= last {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
            if let value = await query(field, from: day, to: min(next, now)), value > 0 {
                values.append(DatedValue(date: day, value: value))
            }
            day = next
        }
        return values
    }

    /// Hourly steps from `start` through now, within the last 7 days.
    static func hourlySteps(from start: Date, now: Date = .now) async -> [DatedValue] {
        guard isAvailable else { return [] }
        let calendar = Calendar.current
        let oldest = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        var hour = max(calendar.startOfDay(for: start), oldest)
        var values: [DatedValue] = []
        while hour < now {
            let next = hour.addingTimeInterval(3_600)
            if let steps = await query(.steps, from: hour, to: min(next, now)), steps > 0 {
                values.append(DatedValue(date: hour, value: steps))
            }
            hour = next
        }
        return values
    }

    /// The pedometer calls back on its own queue; the closure is built outside any actor and
    /// passes out only a number.
    /// One long-lived pedometer: a temporary one is released before it answers, and its
    /// handler then never runs (which left the Overview loading forever).
    private nonisolated(unsafe) static let pedometer = CMPedometer()

    private nonisolated static func query(_ field: Field, from: Date, to: Date) async -> Double? {
        await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: from, to: to) { data, _ in
                let value: Double? = switch field {
                case .steps: data?.numberOfSteps.doubleValue
                case .distance: data?.distance?.doubleValue
                case .floors: data?.floorsAscended?.doubleValue
                }
                continuation.resume(returning: value)
            }
        }
    }
}
