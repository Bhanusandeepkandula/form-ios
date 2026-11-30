import Foundation

// Smart nudges: notifications worked out from the person's own day (how they slept, where
// water, steps and protein stand against the time of day), not fixed alarms. Each one names a
// number and one small action. They are planned again every time the app learns something new
// (a log, a night, a background refresh), so a nudge never outlives the state it describes for
// long, and one that no longer applies is simply not planned. At most `dailyCap` a day, never
// in quiet hours. Foundation only.

public enum SmartNudgeKind: String, Codable, Sendable, CaseIterable {
    case sleepRecap, bedtime, waterPace, stepsPace, protein

    /// The reminder family it belongs to, for notification actions, grouping and taps.
    public var reminderKind: ReminderKind {
        switch self {
        case .sleepRecap, .bedtime: .sleep
        case .waterPace: .hydration
        case .stepsPace: .move
        case .protein: .meal
        }
    }

    public var title: String {
        switch self {
        case .sleepRecap: "Sleep recap"
        case .bedtime: "Bedtime coach"
        case .waterPace: "Water pace"
        case .stepsPace: "Step pace"
        case .protein: "Protein check"
        }
    }

    /// Higher wins when the daily cap bites.
    var priority: Int {
        switch self {
        case .sleepRecap: 5
        case .bedtime: 4
        case .waterPace: 3
        case .stepsPace: 2
        case .protein: 1
        }
    }
}

/// What the planner knows right now. Any part can be missing; a nudge without its data is skipped.
public struct SmartNudgeContext: Sendable {
    public var now: Date
    public var wakeMinutes: Int
    public var bedtimeMinutes: Int
    public var sleepLastNightMinutes: Double?
    public var sleepGoalMinutes: Double
    /// Minutes asleep on recent nights (up to 7), any order, for the sleep debt.
    public var recentSleepMinutes: [Double]
    public var steps: Double?
    public var stepGoal: Double?
    public var waterMl: Double?
    public var waterGoalMl: Double?
    public var proteinG: Double?
    public var proteinTargetG: Double?
    /// Today's planned workout, by name.
    public var workoutToday: String?
    public var enabled: Set<SmartNudgeKind>

    public init(now: Date, wakeMinutes: Int, bedtimeMinutes: Int, sleepLastNightMinutes: Double? = nil,
                sleepGoalMinutes: Double = 8 * 60, recentSleepMinutes: [Double] = [], steps: Double? = nil,
                stepGoal: Double? = nil, waterMl: Double? = nil, waterGoalMl: Double? = nil, proteinG: Double? = nil,
                proteinTargetG: Double? = nil, workoutToday: String? = nil,
                enabled: Set<SmartNudgeKind> = Set(SmartNudgeKind.allCases)) {
        self.now = now; self.wakeMinutes = wakeMinutes; self.bedtimeMinutes = bedtimeMinutes
        self.sleepLastNightMinutes = sleepLastNightMinutes; self.sleepGoalMinutes = sleepGoalMinutes
        self.recentSleepMinutes = recentSleepMinutes; self.steps = steps; self.stepGoal = stepGoal
        self.waterMl = waterMl; self.waterGoalMl = waterGoalMl; self.proteinG = proteinG
        self.proteinTargetG = proteinTargetG; self.workoutToday = workoutToday; self.enabled = enabled
    }
}

public struct SmartNudge: Sendable, Equatable, Identifiable {
    public var kind: SmartNudgeKind
    public var fireDate: Date
    public var title: String
    public var body: String
    /// "smart.<kind>@yyyy-MM-dd", one per kind and day.
    public var id: String
}

public enum SmartNudgePlanner {
    public static let dailyCap = 3

    /// Today's nudges that are still ahead, newest state first. Nothing in quiet hours (bedtime
    /// to wake) and nothing in the next 2 minutes (a nudge right after opening the app is noise).
    public static func plan(_ c: SmartNudgeContext, calendar: Calendar) -> [SmartNudge] {
        let day = calendar.startOfDay(for: c.now)
        func at(_ minutes: Int) -> Date { day.addingTimeInterval(Double(minutes) * 60) }
        let quiet = QuietHours.fromSleep(bedtimeMinutes: c.bedtimeMinutes, wakeMinutes: c.wakeMinutes)
        let dayKey = Self.dayKey(day, calendar: calendar)
        // The active day: wake to bedtime, bedtime after midnight counts as late tonight.
        let wake = c.wakeMinutes
        let bed = c.bedtimeMinutes > wake ? c.bedtimeMinutes : c.bedtimeMinutes + 1440
        var nudges: [SmartNudge] = []
        func add(_ kind: SmartNudgeKind, _ minutes: Int, _ title: String, _ body: String) {
            guard c.enabled.contains(kind) else { return }
            let date = at(minutes)
            guard date > c.now.addingTimeInterval(120),
                  !quiet.contains(ReminderTime(minutesSinceMidnight: minutes)) else { return }
            nudges.append(SmartNudge(kind: kind, fireDate: date, title: title, body: body, id: "smart.\(kind.rawValue)@\(dayKey)"))
        }

        // 1. Sleep recap, half an hour after waking.
        if let slept = c.sleepLastNightMinutes, slept > 0 {
            let gap = c.sleepGoalMinutes - slept
            let asleep = SleepAnalysis.durationText(slept * 60)
            let body: String
            if gap > 60 {
                let workout = c.workoutToday.map { " Keep \($0) on the easy side." } ?? " Keep training easy today."
                body = "\(SleepAnalysis.durationText(gap * 60)) under your goal.\(workout) Aim for bed by \(clock(bed - Int(c.sleepGoalMinutes) + gapCredit(gap), calendar: calendar, day: day))."
            } else if gap > 15 {
                body = "A little under your goal. A steady day and a regular bedtime make it up."
            } else {
                body = "Right on your goal. A good base for today."
            }
            add(.sleepRecap, wake + 30, "\(asleep) asleep", body)
        }

        // 2. Bedtime coach, 45 minutes before bedtime, with this week's sleep debt.
        let debt = c.recentSleepMinutes.prefix(7).map { max(0, c.sleepGoalMinutes - $0) }.reduce(0, +)
        let lightsOut = debt >= 120 ? bed - 30 : bed
        let wakeTomorrow = wake + 1440
        let windowText = SleepAnalysis.durationText(Double(wakeTomorrow - lightsOut) * 60)
        let bedtimeBody = debt >= 120
            ? "You're \(SleepAnalysis.durationText(debt * 60)) short this week. Lights out by \(clock(lightsOut, calendar: calendar, day: day)) for \(windowText) before your alarm."
            : "Lights out by \(clock(lightsOut, calendar: calendar, day: day)) gives you \(windowText) before your alarm."
        add(.bedtime, lightsOut - 45, "Wind down", bedtimeBody)

        // 3. Water pace: at 1 PM and 5 PM (inside the day), if behind the pace that finishes the
        // goal two hours before bed.
        if let water = c.waterMl, let goal = c.waterGoalMl, goal > 0, water < goal {
            let finish = max(wake + 60, bed - 120)
            for checkpoint in [13 * 60, 17 * 60] where checkpoint > wake && checkpoint < finish {
                let due = goal * Double(checkpoint - wake) / Double(finish - wake)
                guard water < due * 0.8 else { continue }
                let behind = due - water
                let toGo = goal - water
                add(.waterPace, checkpoint, "Water pace",
                    "\(litres(toGo)) to go today, about \(litres(behind)) behind pace. One bottle now catches you up.")
                break
            }
        }

        // 4. Step pace: 6 PM, if under 60% of the goal.
        if let steps = c.steps, let goal = c.stepGoal, goal > 0, steps < goal * 0.6 {
            let left = goal - steps
            let minutes = Int((left / 100).rounded(.up))
            add(.stepsPace, 18 * 60, "\(Int(left).formatted()) steps to go",
                "About \(minutes) minutes of walking closes your goal. A walk after dinner does it.")
        }

        // 5. Protein: 7 PM, if under half the target.
        if let protein = c.proteinG, let target = c.proteinTargetG, target > 0, protein < target * 0.5 {
            add(.protein, 19 * 60, "Protein at \(Int(protein)) of \(Int(target)) g",
                "Dinner is the place to catch up: a palm of chicken, fish, paneer or tofu, or a bowl of dal.")
        }

        let kept = nudges.sorted { $0.kind.priority > $1.kind.priority }.prefix(dailyCap)
        return kept.sorted { $0.fireDate < $1.fireDate }
    }

    /// Sleep debt over an hour pulls the suggested bedtime earlier, up to 30 minutes.
    static func gapCredit(_ gap: Double) -> Int { -min(30, Int(gap / 4)) }

    static func clock(_ minutes: Int, calendar: Calendar, day: Date) -> String {
        day.addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened)
    }

    static func litres(_ ml: Double) -> String {
        ml >= 1000 ? "\((ml / 1000).formatted(.number.precision(.fractionLength(1)))) L" : "\(Int((ml / 50).rounded()) * 50) ml"
    }

    static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
