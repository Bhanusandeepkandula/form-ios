import Foundation
import UIKit
import FormCore

/// Hook for the platform side: connect a Live Activity here. The prep screen calls `update`
/// whenever a step starts, finishes or stops, and `end` when the session is done or left.
///
///     MealPrepLiveActivity.update = { state in /* Activity<…>.update(…) */ }
///     MealPrepLiveActivity.end = { /* activity.end(…) */ }
@MainActor
enum MealPrepLiveActivity {
    static var update: (@MainActor (MealPrepLiveState) -> Void)?
    static var end: (@MainActor () -> Void)?
}

/// Runs a prep session: which step is timing, and whether the screen stays awake.
@MainActor
@Observable
final class MealPrepRunner {
    private(set) var activeStepID: String?
    private(set) var activeStartedAt: Date?
    private(set) var keepAwake = false

    func setKeepAwake(_ on: Bool) {
        keepAwake = on
        UIApplication.shared.isIdleTimerDisabled = on
    }

    func start(_ step: MealPrepStep, in session: MealPrepSession, done: Set<String>, now: Date = .now) {
        activeStepID = step.id
        activeStartedAt = now
        publish(session, done: done)
    }

    func stop(_ session: MealPrepSession, done: Set<String>) {
        activeStepID = nil
        activeStartedAt = nil
        publish(session, done: done)
    }

    /// Seconds left on the running step, never below zero.
    func remaining(for step: MealPrepStep, now: Date) -> TimeInterval? {
        guard step.id == activeStepID, let activeStartedAt else { return nil }
        return max(0, Double(step.minutes) * 60 - now.timeIntervalSince(activeStartedAt))
    }

    func publish(_ session: MealPrepSession, done: Set<String>) {
        if done.count >= session.steps.count, !session.steps.isEmpty {
            MealPrepLiveActivity.end?()
            return
        }
        let state = MealPrepPlanner.liveState(session, completed: done, activeStepID: activeStepID, activeStartedAt: activeStartedAt)
        MealPrepLiveActivity.update?(state)
    }

    /// Leaving the screen lets it sleep again. A running step's Live Activity keeps going.
    func leave() {
        setKeepAwake(false)
    }

    /// Ends the session's Live Activity, for example when every step is checked.
    func finish() {
        activeStepID = nil
        activeStartedAt = nil
        MealPrepLiveActivity.end?()
    }
}
