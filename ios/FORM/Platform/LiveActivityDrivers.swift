import Foundation
import ActivityKit

// Concrete Live Activity drivers. Methods are synchronous; ActivityKit work runs in a serial
// task chain so an update can't overtake the start it follows.

/// Training's `WorkoutActivityDriver` (FORM/Training/WorkoutActivityDriver.swift), backed by
/// ActivityKit. Activities are found by session id, so any instance (or a fresh one after
/// relaunch) updates the right activity, and `start` on a resumed session updates it in place.
@MainActor
final class LiveWorkoutActivityDriver: WorkoutActivityDriver {
    static let shared = LiveWorkoutActivityDriver()

    private var lastTask: Task<Void, Never>?

    init() {}

    /// False when the user turned Live Activities off for FORM, or the device can't show them.
    var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func start(_ snapshot: WorkoutActivitySnapshot) {
        enqueue {
            if let existing = Self.activity(for: snapshot.sessionID) {
                await existing.update(Self.content(Self.state(snapshot, previous: existing.content.state)))
                return
            }
            // One workout at a time: end anything left from another session.
            for other in Activity<WorkoutActivityAttributes>.activities {
                await other.end(nil, dismissalPolicy: .immediate)
            }
            guard ActivityAuthorizationInfo().areActivitiesEnabled, !snapshot.isFinished else { return }
            let attributes = WorkoutActivityAttributes(sessionID: snapshot.sessionID.uuidString,
                                                       workoutName: snapshot.title, startedAt: .now)
            _ = try? Activity.request(attributes: attributes, content: Self.content(Self.state(snapshot, previous: nil)), pushType: nil)
        }
    }

    func update(_ snapshot: WorkoutActivitySnapshot) {
        enqueue {
            guard let activity = Self.activity(for: snapshot.sessionID) else { return }
            await activity.update(Self.content(Self.state(snapshot, previous: activity.content.state)))
        }
    }

    /// Ends the activity on every terminal path (finished, discarded, app error). The final
    /// state lingers on the Lock Screen for a few minutes, then goes.
    func end(_ snapshot: WorkoutActivitySnapshot) {
        enqueue {
            guard let activity = Self.activity(for: snapshot.sessionID) else { return }
            var final = Self.state(snapshot, previous: activity.content.state)
            final.isFinished = true
            final.restStartedAt = nil
            final.restEndsAt = nil
            await activity.end(ActivityContent(state: final, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(5 * 60)))
        }
    }

    /// Clears every workout activity (delete all data, sign-out).
    func endAll() async {
        for running in Activity<WorkoutActivityAttributes>.activities {
            await running.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Nonisolated so the returned activity isn't tied to the main actor; it is handed straight to
    /// ActivityKit's async calls without crossing an isolation boundary (Swift 6 region checks).
    nonisolated private static func activity(for sessionID: UUID) -> Activity<WorkoutActivityAttributes>? {
        Activity<WorkoutActivityAttributes>.activities.first { $0.attributes.sessionID == sessionID.uuidString }
    }

    /// Maps Training's snapshot. The rest start is kept from the previous state while the rest end
    /// is unchanged, so the progress bar doesn't restart on every update.
    nonisolated static func state(_ s: WorkoutActivitySnapshot, previous: WorkoutActivityAttributes.ContentState?) -> WorkoutActivityAttributes.ContentState {
        var restStart: Date?
        if let end = s.restEndsAt {
            restStart = (previous?.restEndsAt == end ? previous?.restStartedAt : nil) ?? .now
        }
        return WorkoutActivityAttributes.ContentState(
            exerciseName: s.exerciseName, setLabel: s.setLabel, completedSets: s.completedSets, totalSets: s.totalSets,
            elapsedReference: s.elapsedReference, isPaused: s.isPaused, pausedElapsedSeconds: s.pausedElapsedSeconds,
            restStartedAt: restStart, restEndsAt: s.restEndsAt, isFinished: s.isFinished,
            exerciseSymbol: s.exerciseSymbol, setNumber: s.setNumber, setCount: s.setCount)
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = lastTask
        lastTask = Task {
            await previous?.value
            await work()
        }
    }

    nonisolated private static func content(_ state: WorkoutActivityAttributes.ContentState) -> ActivityContent<WorkoutActivityAttributes.ContentState> {
        // Stale shortly after the rest ends, or after an hour without updates.
        let stale = (state.restEndsAt ?? .now.addingTimeInterval(3600)).addingTimeInterval(10 * 60)
        return ActivityContent(state: state, staleDate: stale, relevanceScore: 80)
    }
}

@MainActor
final class LiveMealPrepActivityDriver {
    static let shared = LiveMealPrepActivityDriver()

    /// The running activity is looked up from ActivityKit each time rather than stored, so it
    /// never lives in main-actor state (Swift 6 region checks).
    private var running = false
    private var lastTask: Task<Void, Never>?

    init() {}

    var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
    var isRunning: Bool { running }

    func start(sessionName: String, stepTitle: String, stepNumber: Int, stepCount: Int, timerEndsAt: Date? = nil) {
        let state = MealPrepActivityAttributes.ContentState(stepTitle: stepTitle, stepNumber: stepNumber, stepCount: stepCount,
                                                            timerStartedAt: timerEndsAt == nil ? nil : .now, timerEndsAt: timerEndsAt)
        enqueue { driver in
            await driver.endAllNow()
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let attributes = MealPrepActivityAttributes(sessionName: sessionName, startedAt: .now)
            driver.running = (try? Activity.request(attributes: attributes, content: Self.content(state), pushType: nil)) != nil
        }
    }

    func update(stepTitle: String, stepNumber: Int, stepCount: Int, timerEndsAt: Date? = nil) {
        let state = MealPrepActivityAttributes.ContentState(stepTitle: stepTitle, stepNumber: stepNumber, stepCount: stepCount,
                                                            timerStartedAt: timerEndsAt == nil ? nil : .now, timerEndsAt: timerEndsAt)
        enqueue { _ in
            guard let activity = Self.current() else { return }
            await activity.update(Self.content(state))
        }
    }

    func end() {
        enqueue { driver in
            driver.running = false
            guard let activity = Self.current() else { return }
            var final = activity.content.state
            final.isFinished = true
            final.timerStartedAt = nil
            final.timerEndsAt = nil
            await activity.end(ActivityContent(state: final, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(5 * 60)))
        }
    }

    func endAll() async {
        lastTask?.cancel()
        await endAllNow()
    }

    private func endAllNow() async {
        for live in Activity<MealPrepActivityAttributes>.activities {
            await live.end(nil, dismissalPolicy: .immediate)
        }
        running = false
    }

    nonisolated private static func current() -> Activity<MealPrepActivityAttributes>? {
        Activity<MealPrepActivityAttributes>.activities.first
    }

    private func enqueue(_ work: @escaping @MainActor (LiveMealPrepActivityDriver) async -> Void) {
        let previous = lastTask
        lastTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
    }

    nonisolated private static func content(_ state: MealPrepActivityAttributes.ContentState) -> ActivityContent<MealPrepActivityAttributes.ContentState> {
        let stale = (state.timerEndsAt ?? .now.addingTimeInterval(2 * 3600)).addingTimeInterval(10 * 60)
        return ActivityContent(state: state, staleDate: stale, relevanceScore: 70)
    }
}

/// The Steps page's walk (brief §4.4). Pause and End can also come from the Live Activity
/// itself (`ToggleWalkPauseIntent`, `EndWalkIntent`), so updates read the activity's own state
/// back instead of keeping a copy here.
@MainActor
final class WalkActivityDriver {
    static let shared = WalkActivityDriver()

    private var running = false
    /// True between `start` and ActivityKit's answer, when there is no activity to look at yet.
    private var starting = false
    private var lastTask: Task<Void, Never>?

    init() {}

    /// False once the walk was ended here or from the Live Activity's End button.
    var isRunning: Bool { running && (starting || Self.current() != nil) }

    func start(goalSteps: Int, stepsSoFar: Int) {
        running = true
        starting = true
        let attributes = WalkActivityAttributes(goalSteps: max(1, goalSteps), startedAt: .now)
        let state = WalkActivityAttributes.ContentState(steps: max(0, stepsSoFar), distanceMeters: 0, timerStart: .now)
        enqueue { driver in
            defer { driver.starting = false }
            for old in Activity<WalkActivityAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            guard ActivityAuthorizationInfo().areActivitiesEnabled,
                  (try? Activity.request(attributes: attributes, content: Self.content(state), pushType: nil)) != nil else {
                driver.running = false
                return
            }
        }
    }

    func update(steps: Int, distanceMeters: Double) {
        enqueue { driver in
            guard let activity = Self.current() else {
                driver.running = false
                return
            }
            var state = activity.content.state
            state.steps = max(0, steps)
            state.distanceMeters = max(0, distanceMeters)
            await activity.update(Self.content(state))
        }
    }

    func end() {
        running = false
        enqueue { _ in
            let now = Date.now
            for activity in Activity<WalkActivityAttributes>.activities {
                await activity.end(ActivityContent(state: activity.content.state.finished(at: now), staleDate: nil),
                                   dismissalPolicy: .after(now.addingTimeInterval(5 * 60)))
            }
        }
    }

    func endAll() async {
        running = false
        for activity in Activity<WalkActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated private static func current() -> Activity<WalkActivityAttributes>? {
        Activity<WalkActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    nonisolated private static func content(_ state: WalkActivityAttributes.ContentState) -> ActivityContent<WalkActivityAttributes.ContentState> {
        ActivityContent(state: state, staleDate: .now.addingTimeInterval(2 * 3600), relevanceScore: 90)
    }

    private func enqueue(_ work: @escaping @MainActor (WalkActivityDriver) async -> Void) {
        let previous = lastTask
        lastTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
    }
}

/// Bedtime countdown (brief §4.4). "I'm in bed" and "Snooze 15 min" run in the activity
/// (`InBedIntent`, `SnoozeBedtimeIntent`).
@MainActor
final class BedtimeActivityDriver {
    static let shared = BedtimeActivityDriver()

    private var running = false
    private var starting = false
    private var lastTask: Task<Void, Never>?

    init() {}

    var isRunning: Bool { running && (starting || Self.current() != nil) }

    /// `wake` before `bedtime` is read as the next morning.
    func start(bedtime: Date, wake: Date) {
        running = true
        starting = true
        var morning = wake
        while morning <= bedtime { morning = morning.addingTimeInterval(86_400) }
        let state = BedtimeActivityAttributes.ContentState(bedtime: bedtime, wake: morning)
        enqueue { driver in
            defer { driver.starting = false }
            for old in Activity<BedtimeActivityAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            guard ActivityAuthorizationInfo().areActivitiesEnabled,
                  (try? Activity.request(attributes: BedtimeActivityAttributes(startedAt: .now), content: Self.content(state),
                                         pushType: nil)) != nil else {
                driver.running = false
                return
            }
        }
    }

    func end() {
        running = false
        enqueue { _ in
            for activity in Activity<BedtimeActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func endAll() async {
        running = false
        for activity in Activity<BedtimeActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated private static func current() -> Activity<BedtimeActivityAttributes>? {
        Activity<BedtimeActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    nonisolated private static func content(_ state: BedtimeActivityAttributes.ContentState) -> ActivityContent<BedtimeActivityAttributes.ContentState> {
        // Gone stale two hours past bedtime, so a forgotten countdown never sits there all night.
        ActivityContent(state: state, staleDate: state.bedtime.addingTimeInterval(2 * 3600), relevanceScore: 60)
    }

    private func enqueue(_ work: @escaping @MainActor (BedtimeActivityDriver) async -> Void) {
        let previous = lastTask
        lastTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
    }
}

/// The night being tracked (Sleep page, Start night). Started and ended by `NightTracker`; the
/// only update is the alarm ringing.
@MainActor
final class NightActivityDriver {
    static let shared = NightActivityDriver()

    private var lastTask: Task<Void, Never>?

    init() {}

    func start(startedAt: Date, windowStart: Date?, windowEnd: Date?) {
        let state = NightActivityAttributes.ContentState(windowStart: windowStart, windowEnd: windowEnd)
        enqueue {
            for old in Activity<NightActivityAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            _ = try? Activity.request(attributes: NightActivityAttributes(startedAt: startedAt),
                                      content: Self.content(state, startedAt: startedAt), pushType: nil)
        }
    }

    func update(ringing: Bool) {
        enqueue {
            for activity in Activity<NightActivityAttributes>.activities {
                var state = activity.content.state
                state.isRinging = ringing
                await activity.update(Self.content(state, startedAt: activity.attributes.startedAt))
            }
        }
    }

    /// The morning report opens in the app, so the activity goes straight away.
    func end() {
        enqueue {
            for activity in Activity<NightActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func endAll() async {
        lastTask?.cancel()
        for activity in Activity<NightActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated private static func content(_ state: NightActivityAttributes.ContentState,
                                            startedAt: Date) -> ActivityContent<NightActivityAttributes.ContentState> {
        // Stale two hours after the window (or 12 hours in without one), so a night FORM lost
        // never sits there all day.
        let stale = (state.windowEnd ?? startedAt.addingTimeInterval(12 * 3600)).addingTimeInterval(2 * 3600)
        return ActivityContent(state: state, staleDate: stale, relevanceScore: state.isRinging ? 100 : 60)
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = lastTask
        lastTask = Task {
            await previous?.value
            await work()
        }
    }
}
