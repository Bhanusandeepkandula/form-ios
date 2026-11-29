import Foundation

// Local reminder rules (brief §14). Pure scheduling: the app turns `ScheduledReminder`s into
// `UNNotificationRequest`s. Times are wall-clock ("8:00 wherever I am"), resolved with the
// caller's `Calendar` so time zones and daylight saving changes come out right.

public enum ReminderKind: String, Codable, Sendable, CaseIterable {
    case meal, prep, hydration, workout, grocery, weighIn, sleep, expiry, weeklyReport, appointment
    /// v4: an afternoon walk nudge, and an evening nudge when the water streak is still open.
    case move, streak

    /// Higher wins when a daily cap or the minimum gap forces a choice.
    public var priority: Int {
        switch self {
        case .appointment: 9
        case .meal: 8
        case .workout: 7
        case .weighIn: 6
        case .prep, .expiry, .streak: 5
        case .sleep: 4
        case .grocery, .weeklyReport: 3
        case .move: 2
        case .hydration: 1
        }
    }

    /// Actions offered on the notification, in display order.
    public var actions: [ReminderAction] {
        switch self {
        case .meal: [.log, .skip, .snooze]
        case .workout: [.start, .skip, .snooze]
        case .prep: [.start, .snooze]
        case .weighIn: [.log, .snooze]
        case .move, .sleep: [.start, .snooze]
        case .hydration, .streak, .grocery, .expiry: [.complete, .snooze]
        case .weeklyReport: [.complete]
        case .appointment: [.complete, .reschedule, .snooze]
        }
    }

    /// Appointments are user-requested at a fixed time, so they ring through quiet hours.
    public var respectsQuietHours: Bool { self != .appointment }

    /// What happens when a reminder lands in quiet hours. Time-bound nudges (a meal, water)
    /// make no sense later and are dropped; the rest move to the end of quiet hours.
    public var quietHoursBehavior: QuietHoursBehavior {
        switch self {
        case .meal, .hydration, .sleep, .workout, .weighIn, .move, .streak: .skip
        case .prep, .grocery, .expiry, .weeklyReport, .appointment: .deferToEnd
        }
    }

    public var title: String {
        switch self {
        case .meal: "Meals"
        case .prep: "Meal prep"
        case .hydration: "Water"
        case .workout: "Workouts"
        case .grocery: "Groceries"
        case .weighIn: "Weigh-ins"
        case .sleep: "Wind down"
        case .expiry: "Pantry expiry"
        case .weeklyReport: "Weekly review"
        case .appointment: "Appointments"
        case .move: "Walk nudge"
        case .streak: "Streak saver"
        }
    }
}

public enum QuietHoursBehavior: String, Codable, Sendable { case skip, deferToEnd }

public enum ReminderAction: String, Codable, Sendable, CaseIterable {
    case log, skip, snooze, start, complete, reschedule

    /// Sentence-case button titles.
    public var title: String {
        switch self {
        case .log: "Log"
        case .skip: "Skip"
        case .snooze: "Snooze"
        case .start: "Start"
        case .complete: "Done"
        case .reschedule: "Reschedule"
        }
    }

    /// Actions that change health records ask for Face ID / passcode first.
    public var requiresAuthentication: Bool { self == .log || self == .skip }
    /// Actions that need the app on screen.
    public var opensApp: Bool { self == .start || self == .reschedule }
}

/// A wall-clock time of day.
public struct ReminderTime: Codable, Sendable, Hashable, Comparable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int = 0) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public init(minutesSinceMidnight m: Int) {
        let wrapped = ((m % 1440) + 1440) % 1440
        self.init(hour: wrapped / 60, minute: wrapped % 60)
    }

    public var minutesSinceMidnight: Int { hour * 60 + minute }
    public var components: DateComponents { DateComponents(hour: hour, minute: minute) }

    public static func < (a: ReminderTime, b: ReminderTime) -> Bool { a.minutesSinceMidnight < b.minutesSinceMidnight }
}

public enum ReminderSchedule: Codable, Sendable, Equatable {
    /// Every day at a time.
    case daily(ReminderTime)
    /// On the given weekdays (Calendar numbering, 1 = Sunday … 7 = Saturday).
    case weekly(weekdays: Set<Int>, time: ReminderTime)
    /// Repeats every `everyMinutes` from `from` to `to` (inclusive) each day. `to` before `from` ends at midnight.
    case interval(everyMinutes: Int, from: ReminderTime, to: ReminderTime)
    /// A single moment (an appointment, an expiry date).
    case once(Date)
}

public struct ReminderRule: Codable, Sendable, Equatable, Identifiable {
    /// Stable identifier, e.g. "meal.lunch". Becomes the prefix of every notification id.
    public var id: String
    public var kind: ReminderKind
    public var schedule: ReminderSchedule
    public var isEnabled: Bool
    /// Private detail (a meal name, an appointment). Only shown when the user opts in.
    public var detail: String?
    /// Record this reminder acts on (a planned meal or workout id), if any.
    public var targetID: String?

    public init(id: String, kind: ReminderKind, schedule: ReminderSchedule, isEnabled: Bool = true,
                detail: String? = nil, targetID: String? = nil) {
        self.id = id; self.kind = kind; self.schedule = schedule; self.isEnabled = isEnabled
        self.detail = detail; self.targetID = targetID
    }
}

public struct QuietHours: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var start: ReminderTime
    public var end: ReminderTime

    public init(isEnabled: Bool = true, start: ReminderTime, end: ReminderTime) {
        self.isEnabled = isEnabled; self.start = start; self.end = end
    }

    /// Quiet hours follow the user's own sleep window (bedtime to wake), not a generic 10 pm.
    public static func fromSleep(bedtimeMinutes: Int, wakeMinutes: Int) -> QuietHours {
        QuietHours(start: ReminderTime(minutesSinceMidnight: bedtimeMinutes), end: ReminderTime(minutesSinceMidnight: wakeMinutes))
    }

    /// Start inclusive, end exclusive; handles windows that cross midnight.
    public func contains(_ time: ReminderTime) -> Bool {
        guard isEnabled, start != end else { return false }
        let m = time.minutesSinceMidnight, s = start.minutesSinceMidnight, e = end.minutesSinceMidnight
        return s < e ? (m >= s && m < e) : (m >= s || m < e)
    }
}

public struct ReminderPolicy: Codable, Sendable, Equatable {
    public var quietHours: QuietHours
    /// Most notifications FORM sends in one calendar day.
    public var dailyCap: Int
    /// Per-kind caps (hydration is the usual one to limit).
    public var perKindDailyCap: [ReminderKind: Int]
    /// Two reminders closer than this collapse to the higher-priority one.
    public var minimumGapMinutes: Int
    /// Off by default: lock-screen text stays generic and never shows meals, weights or labs.
    public var showsDetailOnLockScreen: Bool
    public var snoozeMinutes: Int
    /// iOS keeps at most 64 pending local notifications per app; stay under it.
    public var maxPending: Int

    public init(quietHours: QuietHours = QuietHours(start: ReminderTime(hour: 22), end: ReminderTime(hour: 7)),
                dailyCap: Int = 8, perKindDailyCap: [ReminderKind: Int] = [.hydration: 6],
                minimumGapMinutes: Int = 20, showsDetailOnLockScreen: Bool = false,
                snoozeMinutes: Int = 15, maxPending: Int = 60) {
        self.quietHours = quietHours; self.dailyCap = dailyCap; self.perKindDailyCap = perKindDailyCap
        self.minimumGapMinutes = minimumGapMinutes; self.showsDetailOnLockScreen = showsDetailOnLockScreen
        self.snoozeMinutes = snoozeMinutes; self.maxPending = maxPending
    }
}

public struct ScheduledReminder: Codable, Sendable, Equatable, Identifiable {
    /// "<rule id>@yyyy-MM-ddTHH:mm" in local wall-clock time. Unique and stable across reschedules.
    public var id: String
    public var ruleID: String
    public var kind: ReminderKind
    public var fireDate: Date
    /// Local wall-clock components (no time zone) for `UNCalendarNotificationTrigger`, so a
    /// trip abroad keeps "8:00" meaning 8:00 until FORM reschedules.
    public var components: DateComponents
    public var targetID: String?
}

public enum ReminderScheduler {
    /// Concrete fire dates for the next `days` days after `start`, with quiet hours, caps and
    /// the minimum gap applied. Sorted by date.
    public static func plan(rules: [ReminderRule], policy: ReminderPolicy, from start: Date, days: Int = 7,
                            calendar: Calendar) -> [ScheduledReminder] {
        guard days > 0, let end = calendar.date(byAdding: .day, value: days, to: start) else { return [] }
        var candidates: [ScheduledReminder] = []
        for rule in rules where rule.isEnabled {
            for date in occurrences(of: rule.schedule, from: start, until: end, calendar: calendar) {
                guard let placed = applyQuietHours(date, kind: rule.kind, policy: policy, calendar: calendar),
                      placed > start, placed < end else { continue }
                candidates.append(make(rule: rule, at: placed, calendar: calendar))
            }
        }
        let capped = applyCaps(dedupe(candidates), policy: policy, calendar: calendar)
        return Array(capped.sorted { $0.fireDate < $1.fireDate }.prefix(max(0, policy.maxPending)))
    }

    /// Wall-clock occurrences in [start, end). One per local day for daily/weekly rules, even on
    /// the day clocks fall back and a time happens twice; a time skipped by spring-forward moves
    /// to the next existing time, keeping its minutes (2:30 becomes 3:30).
    public static func occurrences(of schedule: ReminderSchedule, from start: Date, until end: Date,
                                   calendar: Calendar) -> [Date] {
        switch schedule {
        case .once(let date):
            return date >= start && date < end ? [date] : []
        case .daily(let time):
            return eachDay(from: start, until: end, calendar: calendar).compactMap { resolve(time, on: $0, calendar: calendar) }
                .filter { $0 >= start && $0 < end }
        case .weekly(let weekdays, let time):
            return eachDay(from: start, until: end, calendar: calendar)
                .filter { weekdays.contains(calendar.component(.weekday, from: $0)) }
                .compactMap { resolve(time, on: $0, calendar: calendar) }
                .filter { $0 >= start && $0 < end }
        case .interval(let every, let from, let to):
            guard every >= 15 else { return [] }
            let last = to > from ? to.minutesSinceMidnight : 1439
            let times = stride(from: from.minutesSinceMidnight, through: last, by: every).map { ReminderTime(minutesSinceMidnight: $0) }
            return eachDay(from: start, until: end, calendar: calendar).flatMap { day in
                times.compactMap { resolve($0, on: day, calendar: calendar) }
            }
            .filter { $0 >= start && $0 < end }
        }
    }

    /// When a snoozed reminder should come back: `snoozeMinutes` later, moved past quiet hours.
    public static func snoozeDate(from now: Date, policy: ReminderPolicy, calendar: Calendar) -> Date {
        let proposed = now.addingTimeInterval(TimeInterval(max(1, policy.snoozeMinutes) * 60))
        let local = localTime(of: proposed, calendar: calendar)
        guard policy.quietHours.contains(local) else { return proposed }
        return nextOccurrence(of: policy.quietHours.end, after: proposed, calendar: calendar) ?? proposed
    }

    // MARK: Internals

    static func eachDay(from start: Date, until end: Date, calendar: Calendar) -> [Date] {
        var days: [Date] = []
        var day = calendar.startOfDay(for: start)
        while day < end {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        return days
    }

    /// The first instant on `day` showing `time` on the wall clock (or the next existing time).
    static func resolve(_ time: ReminderTime, on day: Date, calendar: Calendar) -> Date? {
        let before = day.addingTimeInterval(-1)
        guard let date = calendar.nextDate(after: before, matching: time.components,
                                           matchingPolicy: .nextTimePreservingSmallerComponents,
                                           repeatedTimePolicy: .first, direction: .forward),
              calendar.isDate(date, inSameDayAs: day) else { return nil }
        return date
    }

    public static func nextOccurrence(of time: ReminderTime, after date: Date, calendar: Calendar) -> Date? {
        calendar.nextDate(after: date, matching: time.components, matchingPolicy: .nextTimePreservingSmallerComponents,
                          repeatedTimePolicy: .first, direction: .forward)
    }

    static func localTime(of date: Date, calendar: Calendar) -> ReminderTime {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return ReminderTime(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }

    static func applyQuietHours(_ date: Date, kind: ReminderKind, policy: ReminderPolicy, calendar: Calendar) -> Date? {
        guard kind.respectsQuietHours, policy.quietHours.contains(localTime(of: date, calendar: calendar)) else { return date }
        switch kind.quietHoursBehavior {
        case .skip: return nil
        case .deferToEnd: return nextOccurrence(of: policy.quietHours.end, after: date, calendar: calendar)
        }
    }

    static func make(rule: ReminderRule, at date: Date, calendar: Calendar) -> ScheduledReminder {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let stamp = String(format: "%04ld-%02ld-%02ldT%02ld:%02ld", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
        return ScheduledReminder(id: "\(rule.id)@\(stamp)", ruleID: rule.id, kind: rule.kind, fireDate: date,
                                 components: c, targetID: rule.targetID)
    }

    static func dedupe(_ items: [ScheduledReminder]) -> [ScheduledReminder] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    /// Per local day: highest priority first, then earliest. A reminder is kept only if its kind
    /// and the day are under their caps and nothing already kept is within the minimum gap.
    static func applyCaps(_ items: [ScheduledReminder], policy: ReminderPolicy, calendar: Calendar) -> [ScheduledReminder] {
        let byDay = Dictionary(grouping: items) { calendar.startOfDay(for: $0.fireDate) }
        var kept: [ScheduledReminder] = []
        let gap = TimeInterval(max(0, policy.minimumGapMinutes) * 60)
        for (_, dayItems) in byDay {
            let ordered = dayItems.sorted {
                $0.kind.priority != $1.kind.priority ? $0.kind.priority > $1.kind.priority : $0.fireDate < $1.fireDate
            }
            var dayKept: [ScheduledReminder] = []
            var perKind: [ReminderKind: Int] = [:]
            for item in ordered {
                guard dayKept.count < policy.dailyCap else { break }
                if let cap = policy.perKindDailyCap[item.kind], perKind[item.kind, default: 0] >= cap { continue }
                if gap > 0, dayKept.contains(where: { abs($0.fireDate.timeIntervalSince(item.fireDate)) < gap }) { continue }
                dayKept.append(item)
                perKind[item.kind, default: 0] += 1
            }
            kept += dayKept
        }
        return kept
    }
}

/// Notification text. With the default policy nothing personal reaches the lock screen:
/// no meal names, numbers, weights, labs or body details.
public struct ReminderText: Sendable, Equatable {
    public var title: String
    public var body: String
}

/// Short, warm, a little cheeky, never shaming. Titles of four words or fewer.
public enum ReminderCopy {
    public static func text(for kind: ReminderKind, detail: String?, policy: ReminderPolicy) -> ReminderText {
        let detail = policy.showsDetailOnLockScreen ? detail?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let named = (detail ?? "").isEmpty ? nil : detail
        switch kind {
        case .meal:
            return ReminderText(title: "Meal time", body: named.map { "\($0) is up next." } ?? "Your next meal is ready when you are.")
        case .prep:
            return ReminderText(title: "Prep time", body: named.map { "\($0) is ready to start." } ?? "Twenty minutes now, easy meals all week.")
        case .hydration:
            return ReminderText(title: "Water break", body: "A glass now. Your afternoon self says thanks.")
        case .workout:
            return ReminderText(title: "Workout time", body: named.map { "\($0) is ready when you are." } ?? "Your session is warmed up and waiting.")
        case .grocery:
            return ReminderText(title: "Grocery list", body: "Your list is ready for the shop.")
        case .weighIn:
            // A weigh-in title reveals weight tracking, so the generic version says check-in.
            return policy.showsDetailOnLockScreen
                ? ReminderText(title: "Weigh-in", body: "Same time as usual. Your plan follows the 7-day average.")
                : ReminderText(title: "Check-in", body: "A quick check-in is ready.")
        case .sleep:
            return ReminderText(title: "Wind down", body: "Bedtime is coming up. Lights low, screens down.")
        case .expiry:
            return ReminderText(title: "Use it soon", body: named.map { "\($0) needs using soon." } ?? "Something in your kitchen needs using soon.")
        case .weeklyReport:
            return ReminderText(title: "Your week", body: "Seven days, one quick recap. It's ready.")
        case .appointment:
            return ReminderText(title: "Reminder", body: named ?? "You have something scheduled.")
        case .move:
            return ReminderText(title: "Walk break", body: "Your legs are asking for ten minutes outside.")
        case .streak:
            return ReminderText(title: "Streak check", body: "Your water streak is still in play. A few glasses keep it going.")
        }
    }
}

public enum ReminderDefaults {
    /// Starting rules built from the user's day. Everything is off until the user turns it on,
    /// FORM sends notifications only when they are wanted.
    public static func rules(wakeMinutes: Int, bedtimeMinutes: Int) -> [ReminderRule] {
        let wake = ReminderTime(minutesSinceMidnight: wakeMinutes)
        func after(_ minutes: Int) -> ReminderTime { ReminderTime(minutesSinceMidnight: wakeMinutes + minutes) }
        // Hydration runs from an hour after waking to two hours before bed.
        let awakeSpan = ((bedtimeMinutes - wakeMinutes) % 1440 + 1440) % 1440
        let hydrationEnd = ReminderTime(minutesSinceMidnight: wakeMinutes + max(120, awakeSpan - 120))
        return [
            ReminderRule(id: "meal.first", kind: .meal, schedule: .daily(after(60)), isEnabled: false),
            ReminderRule(id: "meal.second", kind: .meal, schedule: .daily(after(5 * 60)), isEnabled: false),
            ReminderRule(id: "meal.third", kind: .meal, schedule: .daily(after(10 * 60)), isEnabled: false),
            ReminderRule(id: "hydration", kind: .hydration, schedule: .interval(everyMinutes: 120, from: after(60), to: hydrationEnd), isEnabled: false),
            ReminderRule(id: "weighIn", kind: .weighIn, schedule: .daily(after(15)), isEnabled: false),
            ReminderRule(id: "workout", kind: .workout, schedule: .weekly(weekdays: [2, 4, 6], time: after(8 * 60)), isEnabled: false),
            ReminderRule(id: "prep", kind: .prep, schedule: .weekly(weekdays: [1, 4], time: after(3 * 60)), isEnabled: false),
            ReminderRule(id: "grocery", kind: .grocery, schedule: .weekly(weekdays: [7], time: after(2 * 60)), isEnabled: false),
            ReminderRule(id: "sleep", kind: .sleep, schedule: .daily(ReminderTime(minutesSinceMidnight: bedtimeMinutes - 30)), isEnabled: false),
            ReminderRule(id: "move", kind: .move, schedule: .daily(after(7 * 60)), isEnabled: false),
            ReminderRule(id: "streak", kind: .streak, schedule: .daily(ReminderTime(minutesSinceMidnight: bedtimeMinutes - 3 * 60)), isEnabled: false),
            ReminderRule(id: "weeklyReport", kind: .weeklyReport, schedule: .weekly(weekdays: [1], time: ReminderTime(minutesSinceMidnight: wake.minutesSinceMidnight + 120)), isEnabled: false),
        ]
    }
}

/// Everything the user chose about reminders, saved by the app as one small JSON file.
public struct ReminderSettings: Codable, Sendable, Equatable {
    public static let currentSchema = 1
    public var schemaVersion: Int
    public var rules: [ReminderRule]
    public var policy: ReminderPolicy

    public init(schemaVersion: Int = ReminderSettings.currentSchema, rules: [ReminderRule], policy: ReminderPolicy) {
        self.schemaVersion = schemaVersion; self.rules = rules; self.policy = policy
    }

    /// Defaults from the user's sleep window: every rule off, quiet hours = bedtime to wake.
    public static func defaults(wakeMinutes: Int, bedtimeMinutes: Int) -> ReminderSettings {
        ReminderSettings(rules: ReminderDefaults.rules(wakeMinutes: wakeMinutes, bedtimeMinutes: bedtimeMinutes),
                         policy: ReminderPolicy(quietHours: .fromSleep(bedtimeMinutes: bedtimeMinutes, wakeMinutes: wakeMinutes)))
    }

    public var hasEnabledRules: Bool { rules.contains(where: \.isEnabled) }

    /// Settings saved before a release added new default rules gain them, switched off.
    public func addingMissingRules(wakeMinutes: Int, bedtimeMinutes: Int) -> ReminderSettings {
        let known = Set(rules.map(\.id))
        var copy = self
        copy.rules += ReminderDefaults.rules(wakeMinutes: wakeMinutes, bedtimeMinutes: bedtimeMinutes).filter { !known.contains($0.id) }
        return copy
    }
}
