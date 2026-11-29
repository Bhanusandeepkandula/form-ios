import ActivityKit
import AppIntents
import Foundation

// Buttons inside the walk and bedtime Live Activities. Compiled into the app and FORMWidgets;
// the system runs them in the app's process. They change only the activity itself, so the
// activity content is the one source of truth the drivers read back.

struct ToggleWalkPauseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Pause or resume walk" }
    static var isDiscoverable: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        let now = Date.now
        for activity in Activity<WalkActivityAttributes>.activities where activity.activityState == .active {
            let state = activity.content.state
            let next = state.isPaused ? state.resumed(at: now) : state.paused(at: now)
            await activity.update(ActivityContent(state: next, staleDate: now.addingTimeInterval(2 * 3600), relevanceScore: 90))
        }
        return .result()
    }
}

struct EndWalkIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "End walk" }
    static var isDiscoverable: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        let now = Date.now
        for activity in Activity<WalkActivityAttributes>.activities {
            await activity.end(ActivityContent(state: activity.content.state.finished(at: now), staleDate: nil),
                               dismissalPolicy: .after(now.addingTimeInterval(5 * 60)))
        }
        return .result()
    }
}

struct InBedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "I'm in bed" }
    static var isDiscoverable: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        let now = Date.now
        for activity in Activity<BedtimeActivityAttributes>.activities {
            var state = activity.content.state
            state.isInBed = true
            await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(now.addingTimeInterval(10 * 60)))
        }
        return .result()
    }
}

struct SnoozeBedtimeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Snooze bedtime" }
    static var isDiscoverable: Bool { false }
    static let minutes = 15

    init() {}

    func perform() async throws -> some IntentResult {
        for activity in Activity<BedtimeActivityAttributes>.activities where activity.activityState == .active {
            let next = activity.content.state.snoozed(minutes: Self.minutes)
            await activity.update(ActivityContent(state: next, staleDate: next.bedtime.addingTimeInterval(2 * 3600), relevanceScore: 60))
        }
        return .result()
    }
}
