import Foundation
import CoreMotion
import Observation

/// A walk started from the Steps page: live steps from CMPedometer while it runs, mirrored to
/// the walk Live Activity. Shared so the walk survives the pager rebuilding its pages.
@MainActor
@Observable
final class WalkSession {
    static let shared = WalkSession()

    private(set) var isRunning = false
    /// Steps since the walk started.
    private(set) var steps = 0
    /// Today's steps when the walk started, so the page can show a live total.
    private(set) var baseSteps = 0
    /// Distance since the walk started, from the pedometer.
    private(set) var meters: Double = 0
    private(set) var startedAt: Date?
    /// The last finished walk, shown until it is dismissed or the next walk starts.
    var summary: WalkSummary?

    @ObservationIgnored private let pedometer = CMPedometer()
    @ObservationIgnored private var activitySeen = false

    func start(todaySteps: Int, goal: Int) {
        guard !isRunning else { return }
        isRunning = true
        steps = 0
        meters = 0
        startedAt = .now
        summary = nil
        activitySeen = false
        baseSteps = todaySteps
        WalkActivityDriver.shared.start(goalSteps: goal, stepsSoFar: todaySteps)
        guard CMPedometer.isStepCountingAvailable() else { return }
        pedometer.startUpdates(from: .now, withHandler: Self.handler())
    }

    func end() {
        guard isRunning else { return }
        pedometer.stopUpdates()
        isRunning = false
        summary = WalkSummary(duration: Date.now.timeIntervalSince(startedAt ?? .now), steps: steps, meters: meters)
        startedAt = nil
        WalkActivityDriver.shared.end()
    }

    private func receive(steps: Int, meters: Double) {
        guard isRunning else { return }
        // Ended from the Live Activity's End button: stop the pedometer too. Only once an activity
        // was seen, so a walk with Live Activities turned off keeps counting.
        if WalkActivityDriver.shared.isRunning {
            activitySeen = true
        } else if activitySeen {
            end()
            return
        }
        self.steps = steps
        self.meters = meters
        WalkActivityDriver.shared.update(steps: baseSteps + steps, distanceMeters: meters)
    }

    /// Built outside the main actor: CMPedometer calls it on a background queue, and a closure
    /// formed in a main-actor method would trap there under Swift 6.
    nonisolated private static func handler() -> CMPedometerHandler {
        { data, _ in
            guard let data else { return }
            let steps = data.numberOfSteps.intValue
            let meters = data.distance?.doubleValue ?? 0
            Task { @MainActor in WalkSession.shared.receive(steps: steps, meters: meters) }
        }
    }
}

/// Time, steps and distance of a finished walk.
struct WalkSummary: Equatable, Sendable {
    let duration: TimeInterval
    let steps: Int
    let meters: Double
}
