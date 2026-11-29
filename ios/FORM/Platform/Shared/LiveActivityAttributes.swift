import Foundation
import ActivityKit

// Compiled into both the app (which starts and updates activities) and FORMWidgets (which
// renders them). Content stays small and non-sensitive: names, counts and timer dates only.

struct WorkoutActivityAttributes: ActivityAttributes, Sendable {
    /// Mirrors Training's `WorkoutActivitySnapshot`, minus the session id (kept in attributes).
    struct ContentState: Codable, Hashable, Sendable {
        var exerciseName: String?
        /// "Set 2 of 3", from Training.
        var setLabel: String?
        var completedSets: Int
        var totalSets: Int
        /// Workout clock start, shifted forward by paused time. Count up from here.
        var elapsedReference: Date
        var isPaused: Bool
        /// Elapsed seconds frozen at the pause.
        var pausedElapsedSeconds: TimeInterval?
        /// Rest timer. Both set, or both nil, with `restStartedAt <= restEndsAt`.
        var restStartedAt: Date?
        var restEndsAt: Date?
        var isFinished: Bool
        /// Added later as optionals, so states encoded by older builds still decode.
        /// SF Symbol for the current exercise.
        var exerciseSymbol: String?
        /// 1-based set within the current exercise, and how many it has.
        var setNumber: Int?
        var setCount: Int?

        init(exerciseName: String?, setLabel: String?, completedSets: Int, totalSets: Int, elapsedReference: Date,
             isPaused: Bool = false, pausedElapsedSeconds: TimeInterval? = nil, restStartedAt: Date? = nil,
             restEndsAt: Date? = nil, isFinished: Bool = false, exerciseSymbol: String? = nil,
             setNumber: Int? = nil, setCount: Int? = nil) {
            self.exerciseName = exerciseName
            self.setLabel = setLabel
            self.exerciseSymbol = exerciseSymbol
            self.setNumber = setNumber.map { max(1, $0) }
            self.setCount = setCount.map { max(1, $0) }
            self.completedSets = max(0, completedSets)
            self.totalSets = max(0, totalSets)
            self.elapsedReference = elapsedReference
            self.isPaused = isPaused
            self.pausedElapsedSeconds = pausedElapsedSeconds
            if let start = restStartedAt, let end = restEndsAt {
                self.restStartedAt = min(start, end)
                self.restEndsAt = end
            } else {
                self.restStartedAt = nil
                self.restEndsAt = nil
            }
            self.isFinished = isFinished
        }

        /// The rest interval if it is still running at `date`.
        func restInterval(at date: Date) -> ClosedRange<Date>? {
            guard !isFinished, let start = restStartedAt, let end = restEndsAt, end > date else { return nil }
            return min(start, end)...end
        }

        var setProgress: Double { totalSets > 0 ? min(1, Double(completedSets) / Double(totalSets)) : 0 }

        /// "2/3" for the compact island, from the numbers when present, else the session count.
        var shortSetText: String {
            if let n = setNumber, let c = setCount { return "\(n)/\(c)" }
            return "\(completedSets)/\(totalSets)"
        }

        /// "Set 2 of 3".
        var setText: String? {
            if let n = setNumber, let c = setCount { return "Set \(n) of \(c)" }
            return setLabel
        }

        var symbol: String { exerciseSymbol ?? "figure.strengthtraining.traditional" }
    }

    /// Training's session UUID as a string, so a resumed workout updates its own activity.
    var sessionID: String
    var workoutName: String
    var startedAt: Date
}

struct MealPrepActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        var stepTitle: String
        /// 1-based.
        var stepNumber: Int
        var stepCount: Int
        var timerStartedAt: Date?
        var timerEndsAt: Date?
        var isFinished: Bool

        init(stepTitle: String, stepNumber: Int, stepCount: Int, timerStartedAt: Date? = nil, timerEndsAt: Date? = nil,
             isFinished: Bool = false) {
            self.stepTitle = stepTitle
            self.stepNumber = max(1, stepNumber)
            self.stepCount = max(1, stepCount)
            if let start = timerStartedAt, let end = timerEndsAt {
                self.timerStartedAt = min(start, end)
                self.timerEndsAt = end
            } else {
                self.timerStartedAt = nil
                self.timerEndsAt = nil
            }
            self.isFinished = isFinished
        }

        func timerInterval(at date: Date) -> ClosedRange<Date>? {
            guard !isFinished, let start = timerStartedAt, let end = timerEndsAt, end > date else { return nil }
            return min(start, end)...end
        }

        var stepProgress: Double { isFinished ? 1 : min(1, Double(stepNumber - 1) / Double(max(stepCount, 1))) }
    }

    var sessionName: String
    var startedAt: Date
}

/// A walk started from the Steps page, a move nudge or Control Center. The clock is a system
/// timer (`Text(timerInterval:pauseTime:)`), so only step and distance changes update it.
struct WalkActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        var steps: Int
        var distanceMeters: Double
        /// Walk clock start, moved forward by paused time.
        var timerStart: Date
        /// Set while paused; the clock shows the time frozen here.
        var pausedAt: Date?
        var isFinished: Bool = false

        var isPaused: Bool { pausedAt != nil }

        func paused(at now: Date) -> ContentState {
            var s = self
            if s.pausedAt == nil { s.pausedAt = now }
            return s
        }

        func resumed(at now: Date) -> ContentState {
            var s = self
            if let p = s.pausedAt { s.timerStart = s.timerStart.addingTimeInterval(max(0, now.timeIntervalSince(p))) }
            s.pausedAt = nil
            return s
        }

        func finished(at now: Date) -> ContentState {
            var s = paused(at: now)
            s.isFinished = true
            return s
        }
    }

    /// Steps this walk aims for, at least 1.
    var goalSteps: Int
    var startedAt: Date
}

/// Bedtime countdown from the wind-down reminder or the Sleep page. Night palette.
struct BedtimeActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        var bedtime: Date
        var wake: Date
        var isInBed: Bool = false
        /// Minutes snoozed so far, shown as a gentle "+15".
        var snoozedMinutes: Int = 0

        func snoozed(minutes: Int) -> ContentState {
            var s = self
            s.bedtime = s.bedtime.addingTimeInterval(TimeInterval(minutes * 60))
            s.snoozedMinutes += minutes
            return s
        }

        /// Hours and minutes of sleep on offer between bedtime and wake.
        var sleepOpportunity: TimeInterval { max(0, wake.timeIntervalSince(bedtime)) }
    }

    var startedAt: Date
}

/// A night being tracked from the Sleep page ("Start night"). Night palette. The clock is a
/// system timer from `startedAt`, so the activity only changes when the alarm rings.
struct NightActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        /// The smart alarm window, both set or both nil.
        var windowStart: Date?
        var windowEnd: Date?
        var isRinging: Bool = false

        init(windowStart: Date?, windowEnd: Date?, isRinging: Bool = false) {
            if let start = windowStart, let end = windowEnd {
                self.windowStart = min(start, end)
                self.windowEnd = end
            } else {
                self.windowStart = nil
                self.windowEnd = nil
            }
            self.isRinging = isRinging
        }

        /// "Alarm 6:30–7:00", or "No alarm".
        var windowText: String {
            guard let start = windowStart, let end = windowEnd else { return "No alarm" }
            return "Alarm \(start.formatted(date: .omitted, time: .shortened))–\(end.formatted(date: .omitted, time: .shortened))"
        }
    }

    var startedAt: Date
}
