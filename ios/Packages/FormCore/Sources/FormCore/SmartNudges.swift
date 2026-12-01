import Foundation

// Smart nudges: notifications worked out from the person's own day (how they slept, where
// water, steps and protein stand against the time of day), not fixed alarms. Each one names a
// number and one small action. They are planned again every time the app learns something new
// (a log, a night, a background refresh), so a nudge never outlives the state it describes for
// long, and one that no longer applies is simply not planned. Goal nudges repeat on their
// cooldown until the goal is met; the rest share `dailyCap` a day. Never in quiet hours. Foundation only.

public enum SmartNudgeKind: String, Codable, Sendable, CaseIterable {
    case sleepRecap, bedtime, waterPace, stepsPace, protein
    case usualPace, streakRisk, afterActivity, celebration, weeklyRecap, mealGap, weightMilestone

    /// The reminder family it belongs to, for notification actions, grouping and taps. Water
    /// kinds get the "+250 ml" buttons, move kinds "Start walk", sleep kinds "Wind down".
    public var reminderKind: ReminderKind {
        switch self {
        case .sleepRecap, .bedtime: .sleep
        case .waterPace, .afterActivity: .hydration
        case .stepsPace, .usualPace, .streakRisk, .celebration: .move
        case .protein, .mealGap: .meal
        case .weeklyRecap: .weeklyReport
        case .weightMilestone: .weighIn
        }
    }

    public var title: String {
        switch self {
        case .sleepRecap: "Sleep recap"
        case .bedtime: "Bedtime coach"
        case .waterPace: "Water pace"
        case .stepsPace: "Step goal"
        case .protein: "Protein check"
        case .usualPace: "Usual pace"
        case .streakRisk: "Streak at risk"
        case .afterActivity: "Water after activity"
        case .celebration: "Goal reached"
        case .weeklyRecap: "Weekly recap"
        case .mealGap: "Meal not logged"
        case .weightMilestone: "Weight milestone"
        }
    }

    /// One line for the settings list.
    public var summary: String {
        switch self {
        case .sleepRecap: "Last night's sleep, half an hour after waking."
        case .bedtime: "When to wind down, earlier after short nights."
        case .waterPace: "When water falls behind the pace for your goal."
        case .stepsPace: "Steps left in the evening until the goal is met."
        case .protein: "Protein left late in the day, with one of your recipes."
        case .usualPace: "When you're behind the steps you usually have by now."
        case .streakRisk: "In the evening, what keeps your step streak going."
        case .afterActivity: "A drink after a workout, while water is short."
        case .celebration: "Step goal reached or your best day this week."
        case .weeklyRecap: "Sunday evening, this week against last week."
        case .mealGap: "Your usual lunch or dinner time passed with nothing logged."
        case .weightMilestone: "Your trend weight crosses a whole number toward your milestone."
        }
    }

    /// Goal kinds repeat until the goal is met (no daily cap, only their cooldown). The rest
    /// share the daily cap.
    public var isGoal: Bool {
        switch self {
        case .waterPace, .stepsPace, .protein, .usualPace, .streakRisk, .afterActivity: true
        default: false
        }
    }

    /// The shortest gap between two of this kind.
    public var cooldown: TimeInterval {
        switch self {
        case .waterPace, .stepsPace, .usualPace, .streakRisk, .afterActivity: 90 * 60
        case .protein: 120 * 60
        case .mealGap: 4 * 3600
        case .weeklyRecap, .weightMilestone: 6 * 86400
        case .sleepRecap, .bedtime, .celebration: 20 * 3600
        }
    }

    /// Higher wins when the daily cap bites.
    var priority: Int {
        switch self {
        case .sleepRecap: 9
        case .bedtime: 8
        case .weeklyRecap: 7
        case .weightMilestone: 6
        case .celebration: 5
        case .mealGap: 4
        case .streakRisk: 3
        case .usualPace, .afterActivity, .waterPace: 2
        case .stepsPace, .protein: 1
        }
    }
}

/// What the planner knows right now. Any part can be missing; a nudge without its data is skipped.
public struct SmartNudgeContext: Sendable {
    public struct Activity: Sendable, Equatable {
        public var name: String
        public var minutes: Int
        public var endedAt: Date
        public init(name: String, minutes: Int, endedAt: Date) { self.name = name; self.minutes = minutes; self.endedAt = endedAt }
    }
    public struct Recipe: Sendable, Equatable {
        public var name: String
        public var proteinG: Double
        public init(name: String, proteinG: Double) { self.name = name; self.proteinG = proteinG }
    }
    /// Daily averages this week and last week. Nil where there is no data.
    public struct WeekCompare: Sendable, Equatable {
        public var steps: (this: Double?, last: Double?)
        public var sleepMinutes: (this: Double?, last: Double?)
        public var waterMl: (this: Double?, last: Double?)
        public init(steps: (Double?, Double?) = (nil, nil), sleepMinutes: (Double?, Double?) = (nil, nil),
                    waterMl: (Double?, Double?) = (nil, nil)) {
            self.steps = steps; self.sleepMinutes = sleepMinutes; self.waterMl = waterMl
        }
        public static func == (a: Self, b: Self) -> Bool {
            a.steps == b.steps && a.sleepMinutes == b.sleepMinutes && a.waterMl == b.waterMl
        }
    }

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

    // Set after init; all optional.
    /// When each kind was last delivered.
    public var lastSent: [SmartNudgeKind: Date] = [:]
    /// Capped (non-goal) nudges already delivered today.
    public var cappedSentToday = 0
    /// Usual cumulative steps at the end of each hour (24 values), from prior days.
    public var usualStepsByHour: [Double]?
    /// Days in a row before today that met the step goal.
    public var stepStreakDays = 0
    /// The most steps on one of the 6 days before today.
    public var bestStepsThisWeek: Double?
    public var week: WeekCompare?
    /// The latest finished workout or walk.
    public var lastActivity: Activity?
    public var lastWaterAt: Date?
    /// Usual times lunch and dinner get logged, minutes since midnight.
    public var usualLunchMinutes: Int?
    public var usualDinnerMinutes: Int?
    public var lastMealLoggedAt: Date?
    /// A saved recipe high in protein, to suggest.
    public var proteinRecipe: Recipe?
    /// Trend weight, oldest first, and the next milestone target.
    public var weightTrend: [DatedValue] = []
    public var weightGoalKg: Double?
    public var prefersMetric = true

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
    /// Cap for the non-goal kinds (recaps, celebrations, milestones, meal gaps). Goal kinds are
    /// uncapped: they repeat on their cooldown until the goal is met.
    public static let dailyCap = 4

    /// Today's nudges that are still ahead. Nothing in quiet hours (bedtime to wake), nothing in
    /// the next 2 minutes (a nudge right after opening the app is noise), nothing inside a kind's
    /// cooldown since it was last delivered.
    public static func plan(_ c: SmartNudgeContext, calendar: Calendar) -> [SmartNudge] {
        let day = calendar.startOfDay(for: c.now)
        func at(_ minutes: Int) -> Date { day.addingTimeInterval(Double(minutes) * 60) }
        let quiet = QuietHours.fromSleep(bedtimeMinutes: c.bedtimeMinutes, wakeMinutes: c.wakeMinutes)
        let dayKey = Self.dayKey(day, calendar: calendar)
        // The active day: wake to bedtime, bedtime after midnight counts as late tonight.
        let wake = c.wakeMinutes
        let bed = c.bedtimeMinutes > wake ? c.bedtimeMinutes : c.bedtimeMinutes + 1440
        let nowMinutes = Int((c.now.timeIntervalSince(day) / 60).rounded(.up))
        var nudges: [SmartNudge] = []
        /// Last fire date planned or delivered per kind, so repeats keep their cooldown.
        var last = c.lastSent

        func allowed(_ kind: SmartNudgeKind, _ minutes: Int) -> Bool {
            let date = at(minutes)
            guard c.enabled.contains(kind), date > c.now.addingTimeInterval(120),
                  !quiet.contains(ReminderTime(minutesSinceMidnight: minutes % 1440)) else { return false }
            if let prior = last[kind], date.timeIntervalSince(prior) < kind.cooldown { return false }
            return true
        }
        @discardableResult
        func add(_ kind: SmartNudgeKind, _ minutes: Int, _ title: String, _ body: String, suffix: String = "") -> Bool {
            guard allowed(kind, minutes) else { return false }
            let date = at(minutes)
            last[kind] = date
            nudges.append(SmartNudge(kind: kind, fireDate: date, title: title, body: body,
                                     id: "smart.\(kind.rawValue)@\(dayKey)\(suffix)"))
            return true
        }
        /// Goal kinds: every cooldown from `from` up to `to`, while `stillOpen` holds at that time.
        /// Repeats carry the time the numbers were read, so a stale count never reads as live.
        func repeating(_ kind: SmartNudgeKind, from: Int, to: Int, make: (Int) -> (String, String)?) {
            let step = Int(kind.cooldown / 60)
            var m = max(from, nowMinutes + 3)
            if let prior = last[kind] { m = max(m, Int((prior.timeIntervalSince(day) / 60).rounded(.up)) + step) }
            var first = true
            while m <= to {
                if let (title, body) = make(m) {
                    let stamped = first ? body : body + " Counted at \(clock(nowMinutes, calendar: calendar, day: day))."
                    if add(kind, m, title, stamped, suffix: String(format: "T%04d", m)) { first = false }
                }
                m += step
            }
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

        // 3. Water after activity: 15 minutes after a workout or walk ended (within 2 hours),
        // when no drink came after it and the goal is open.
        if let a = c.lastActivity, let water = c.waterMl, let goal = c.waterGoalMl, goal > 0, water < goal,
           c.lastWaterAt.map({ $0 < a.endedAt }) ?? true, calendar.isDate(a.endedAt, inSameDayAs: c.now) {
            let end = Int((a.endedAt.timeIntervalSince(day) / 60).rounded(.up))
            let fire = max(end + 15, nowMinutes + 3)
            if fire <= end + 120 {
                add(.afterActivity, fire, "Drink after your \(a.name.lowercased())",
                    "\(a.minutes) minutes done and no water logged since. You're at \(litres(water)) of \(litres(goal)).")
            }
        }

        // 4. Water pace: from 3 hours after waking, every 90 minutes while behind the pace that
        // finishes the goal two hours before bed.
        if let water = c.waterMl, let goal = c.waterGoalMl, goal > 0, water < goal {
            let finish = max(wake + 60, bed - 120)
            repeating(.waterPace, from: wake + 180, to: finish) { m in
                let due = goal * Double(m - wake) / Double(finish - wake)
                guard water < due * 0.8 else { return nil }
                return ("Water pace", "\(litres(goal - water)) to go today, about \(litres(due - water)) behind pace. One bottle now catches you up.")
            }
        }

        // 5. Steps. Daytime: behind the steps usually taken by that hour. Evening: what is left
        // of the goal, framed as the streak when one is running.
        let evening = 18 * 60
        if let steps = c.steps {
            if let usual = c.usualStepsByHour, usual.count == 24 {
                repeating(.usualPace, from: max(wake + 180, 10 * 60), to: min(evening - 1, bed - 90)) { m in
                    let hour = min(23, m / 60)
                    let typical = usual[hour]
                    let gap = typical - steps
                    guard steps < typical * 0.8, gap >= 800 else { return nil }
                    let minutes = Int((gap / 100).rounded(.up))
                    return ("Behind your usual pace",
                            "You usually have \(Int(typical).formatted()) steps by \(clock(hour * 60 + 59, calendar: calendar, day: day)). You're at \(Int(steps).formatted()). A \(minutes) minute walk gets you back on your usual.")
                }
            }
            if let goal = c.stepGoal, goal > 0, steps < goal {
                let left = goal - steps
                let minutes = Int((left / 100).rounded(.up))
                let streak = c.stepStreakDays >= 2 && c.enabled.contains(.streakRisk)
                let kind: SmartNudgeKind = streak ? .streakRisk : .stepsPace
                repeating(kind, from: evening, to: bed - 90) { _ in
                    streak
                        ? ("\(c.stepStreakDays + 1) day streak at risk",
                           "\(Int(left).formatted()) steps keep it going, about \(minutes) minutes of walking.")
                        : ("\(Int(left).formatted()) steps to go",
                           "About \(minutes) minutes of walking closes your goal. A walk after dinner does it.")
                }
            }
        }

        // 6. Celebration: step goal met today, called out as the best day this week when it is.
        if let steps = c.steps, let goal = c.stepGoal, goal > 0, steps >= goal {
            if let best = c.bestStepsThisWeek, best > 0, steps > best {
                add(.celebration, nowMinutes + 3, "Best day this week",
                    "\(Int(steps).formatted()) steps, \(Int(steps - best).formatted()) more than your next best day.")
            } else {
                add(.celebration, nowMinutes + 3, "Step goal done", "\(Int(steps).formatted()) steps today.")
            }
        }

        // 7. Protein: from 7 PM, every 2 hours until the target is met, with a saved recipe.
        if let protein = c.proteinG, let target = c.proteinTargetG, target > 0, protein < target {
            let left = target - protein
            let idea = c.proteinRecipe.flatMap { r in
                r.proteinG >= 15 ? "Your saved \(r.name) lists \(Int(r.proteinG)) g." : nil
            } ?? "A palm of chicken, fish, paneer or tofu, or a bowl of dal, covers a good part."
            repeating(.protein, from: 19 * 60, to: bed - 60) { _ in
                ("\(Int(left)) g protein to go", "You're at \(Int(protein)) of \(Int(target)) g. \(idea)")
            }
        }

        // 8. Meal gap: an hour after the usual lunch or dinner log time, nothing logged since
        // 90 minutes before it.
        for (name, usual) in [("lunch", c.usualLunchMinutes), ("dinner", c.usualDinnerMinutes)] {
            guard let usual else { continue }
            let windowStart = at(usual - 90)
            guard (c.lastMealLoggedAt ?? .distantPast) < windowStart else { continue }
            add(.mealGap, usual + 60, "No \(name) logged",
                "You usually log \(name) around \(clock(usual, calendar: calendar, day: day)). Log it now while you remember.",
                suffix: ".\(name)")
        }

        // 9. Weekly recap: Sunday at 7 PM.
        if calendar.component(.weekday, from: c.now) == 1, let w = c.week {
            var parts: [String] = []
            if let t = w.steps.this {
                parts.append("Steps \(Int(t).formatted()) a day\(change(t, w.steps.last) { Int(abs($0)).formatted() })")
            }
            if let t = w.sleepMinutes.this {
                parts.append("sleep \(SleepAnalysis.durationText(t * 60))\(change(t, w.sleepMinutes.last) { SleepAnalysis.durationText(abs($0) * 60) })")
            }
            if let t = w.waterMl.this {
                parts.append("water \(litres(t))\(change(t, w.waterMl.last) { litres(abs($0)) })")
            }
            if !parts.isEmpty {
                add(.weeklyRecap, 19 * 60, "Your week", parts.joined(separator: ", ") + ".")
            }
        }

        // 10. Weight milestone: trend weight crossed a whole kg (or lb) toward the goal in the
        // last week. Morning, an hour after waking.
        if let goal = c.weightGoalKg, let latest = c.weightTrend.last,
           let before = c.weightTrend.last(where: { $0.date <= latest.date.addingTimeInterval(-6 * 86400) }) {
            let scale = c.prefersMetric ? 1.0 : 2.20462
            let unit = c.prefersMetric ? "kg" : "lb"
            let (now, then, target) = (latest.value * scale, before.value * scale, goal * scale)
            let losing = target < then
            let mark = losing ? ceil(now) : floor(now)
            let crossed = losing ? (now < mark && then >= mark && now > target) : (now > mark && then <= mark && now < target)
            if crossed {
                let toGo = abs(target - now).formatted(.number.precision(.fractionLength(1)))
                add(.weightMilestone, max(wake + 60, nowMinutes + 3), "Trend weight \(losing ? "under" : "over") \(Int(mark)) \(unit)",
                    "\(losing ? "Down" : "Up") from \(then.formatted(.number.precision(.fractionLength(1)))) a week ago. \(toGo) \(unit) to your milestone.")
            }
        }

        // Goal kinds are uncapped; the rest share what is left of today's cap, by priority.
        let goals = nudges.filter(\.kind.isGoal)
        let capped = nudges.filter { !$0.kind.isGoal }.sorted { $0.kind.priority > $1.kind.priority }
            .prefix(max(0, dailyCap - c.cappedSentToday))
        return (goals + capped).sorted { $0.fireDate < $1.fireDate }
    }

    /// " (up 600)" against last week, or nothing without last week.
    static func change(_ this: Double, _ last: Double?, _ text: (Double) -> String) -> String {
        guard let last else { return "" }
        let d = this - last
        guard abs(d) >= max(1, abs(last) * 0.02) else { return " (same as last week)" }
        return " (\(d > 0 ? "up" : "down") \(text(d)))"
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
