import Foundation

// The weekly plan's numbers. Deterministic guardrails decide every target from the person's own
// last four weeks; the AI (OverviewPlanWriter) only writes the words. Sources are in
// docs/revamp/OVERVIEW.md.

/// One day of the plan.
public struct OverviewDayTarget: Sendable, Codable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Codable, CaseIterable {
        /// Steps and active minutes.
        case walk
        /// Walking plus muscle strengthening (only when cleared for exercise).
        case strength
        /// Walking plus gentle mobility (strength waits for clearance or a clinician's limits).
        case mobility
        /// The easier day: fewer steps, no minutes target.
        case recovery
    }

    public var id: Date { date }
    public var date: Date
    public var kind: Kind
    public var steps: Double
    public var minutes: Double
    /// Estimated from steps and stride length.
    public var distanceMeters: Double

    public init(date: Date, kind: Kind, steps: Double, minutes: Double, distanceMeters: Double) {
        self.date = date; self.kind = kind; self.steps = steps; self.minutes = minutes; self.distanceMeters = distanceMeters
    }
}

/// The week's targets and why they are what they are.
public struct OverviewTargets: Sendable, Codable, Equatable {
    public enum Note: String, Sendable, Codable, CaseIterable {
        /// Under 7 days of steps in the last 4 weeks: a starter target, refined next week.
        case starterSteps
        /// Under 7 days of exercise minutes: a starter minutes target.
        case starterMinutes
        /// Already past the range where more steps keep adding benefit: hold, don't push.
        case maintainSteps
        /// Already at 300 min a week: hold.
        case maintainMinutes
        /// Clinician gave limits: FORM holds the current level and adds no strength.
        case restricted
        /// Not cleared for exercise yet: walking and mobility only.
        case notCleared
        case pregnancy
        case under18
        /// 60 and over: the steps range tops out lower (6,000 to 8,000).
        case olderAdult
    }

    public var weekStart: Date
    public var days: [OverviewDayTarget]
    /// Daily step average over the 4 weeks before this one (nil when too little data).
    public var baselineSteps: Double?
    /// Weekly active minutes over the same 4 weeks (nil when too little data).
    public var baselineWeeklyMinutes: Double?
    /// Average daily step target for the week.
    public var dailySteps: Double
    public var weeklyMinutes: Double
    public var strengthDays: Int
    public var sleepHours: ValueRange
    public var waterMl: Double
    /// FORM's energy range, nil when withheld or when food talk is off (eating-disorder history).
    public var calories: ValueRange?
    public var proteinG: ValueRange?
    /// Metres per step used for distance (always an estimate).
    public var strideMeters: Double
    public var notes: [Note]

    public var weeklySteps: Double { days.reduce(0) { $0 + $1.steps } }
    public var weeklyDistanceMeters: Double { days.reduce(0) { $0 + $1.distanceMeters } }
}

public enum OverviewPlanner {
    /// Weekly growth from the person's own average. A common conservative rule; Buist 2008
    /// found no injury benefit over a faster programme, so it is a ceiling, not a magic number.
    public static let growth = 0.10
    /// Paluch et al. 2022: benefits level off at 8,000 to 10,000 steps (under 60) and 6,000 to 8,000 (60+).
    public static func stepCeiling(ageYears: Int?) -> Double { (ageYears ?? 0) >= 60 ? 8_000 : 10_000 }
    /// WHO 2020: 150 to 300 min moderate a week. FORM never plans past the top of the range.
    public static let minutesCeiling = 300.0
    public static let whoMinimumMinutes = 150.0
    /// Days of data needed in the 4-week window before the plan uses the person's average.
    public static let minimumDays = 7
    public static let starterSteps = 4_000.0
    public static let starterWeeklyMinutes = 60.0
    /// The easier day's share of an average day's steps.
    public static let recoveryShare = 0.6

    public static func make(_ context: OverviewContext, calendar: Calendar) -> OverviewTargets {
        let weekStart = OverviewDates.weekStart(context.now, calendar: calendar)
        let windowStart = calendar.date(byAdding: .day, value: -28, to: weekStart) ?? weekStart
        let person = context.person
        var notes: [OverviewTargets.Note] = []

        // Steps
        let stepDays = OverviewDates.values(context.steps, from: windowStart, to: weekStart, calendar: calendar)
        let ceiling = stepCeiling(ageYears: person.ageYears)
        if (person.ageYears ?? 0) >= 60 { notes.append(.olderAdult) }
        let baselineSteps = stepDays.count >= minimumDays ? OverviewDates.mean(stepDays) : nil
        let daily: Double
        if person.clearance == .restricted {
            daily = roundDown(baselineSteps ?? OverviewDates.mean(stepDays) ?? starterSteps, to: 100)
        } else if let base = baselineSteps {
            if base >= ceiling {
                daily = roundDown(base, to: 100)
                notes.append(.maintainSteps)
            } else {
                daily = max(roundDown(min(base * (1 + growth), ceiling), to: 100), roundDown(base, to: 100))
            }
        } else {
            // A few days of data: grow from what there is, never above the starter.
            let partial = OverviewDates.mean(stepDays)
            daily = roundDown(min(partial.map { $0 * (1 + growth) } ?? starterSteps, starterSteps), to: 100)
            notes.append(.starterSteps)
        }

        // Active minutes
        let minuteDays = OverviewDates.values(context.activeMinutes, from: windowStart, to: weekStart, calendar: calendar)
        let baselineMinutes = minuteDays.count >= minimumDays ? OverviewDates.mean(minuteDays).map { $0 * 7 } : nil
        let weeklyMinutes: Double
        if person.clearance == .restricted {
            weeklyMinutes = roundDown(baselineMinutes ?? starterWeeklyMinutes, to: 5)
        } else if let base = baselineMinutes {
            if base >= minutesCeiling {
                weeklyMinutes = roundDown(base, to: 5)
                notes.append(.maintainMinutes)
            } else {
                weeklyMinutes = max(roundDown(min(max(base * (1 + growth), base + 10), minutesCeiling), to: 5), roundDown(base, to: 5))
            }
        } else {
            weeklyMinutes = starterWeeklyMinutes
            notes.append(.starterMinutes)
        }

        if person.clearance == .restricted { notes.append(.restricted) }
        if person.clearance == .notYet { notes.append(.notCleared) }
        if person.isPregnantOrBreastfeeding { notes.append(.pregnancy) }
        if let age = person.ageYears, age < 18 { notes.append(.under18) }

        // Days: the easier day falls on the person's quietest weekday; strength sits two and
        // four days after it, so there's always a day between.
        let dates = OverviewDates.days(from: weekStart, calendar: calendar)
        let recovery = quietestWeekdayIndex(context.steps, before: weekStart, calendar: calendar)
        let strengthIndexes: Set<Int> = [(recovery + 2) % 7, (recovery + 4) % 7]
        let strengthKind: OverviewDayTarget.Kind = person.clearance == .cleared ? .strength : .mobility
        let stride = strideMeters(context, calendar: calendar)
        let recoverySteps = roundDown(daily * recoveryShare, to: 100)
        let otherSteps = roundDown((daily * 7 - recoverySteps) / 6, to: 100)
        let otherMinutes = roundDown(weeklyMinutes / 6, to: 5)
        let days = dates.enumerated().map { i, date -> OverviewDayTarget in
            let kind: OverviewDayTarget.Kind = i == recovery ? .recovery : (strengthIndexes.contains(i) ? strengthKind : .walk)
            let steps = kind == .recovery ? recoverySteps : otherSteps
            return OverviewDayTarget(date: date, kind: kind, steps: steps, minutes: kind == .recovery ? 0 : otherMinutes,
                                     distanceMeters: (steps * stride).rounded())
        }

        return OverviewTargets(
            weekStart: weekStart, days: days, baselineSteps: baselineSteps.map { $0.rounded() },
            baselineWeeklyMinutes: baselineMinutes.map { $0.rounded() }, dailySteps: daily,
            weeklyMinutes: otherMinutes * 6, strengthDays: person.clearance == .cleared ? 2 : 0,
            sleepHours: sleepRange(ageYears: person.ageYears), waterMl: waterMl(person),
            calories: person.hasEatingDisorderHistory ? nil : person.calories,
            proteinG: person.kidneyImpaired ? nil : person.proteinG,
            strideMeters: stride, notes: notes)
    }

    /// NSF 2015: 7 to 9 h for adults 18 to 64, 7 to 8 h at 65+, 8 to 10 h for teens.
    /// AASM/SRS 2015: adults 7 h or more.
    public static func sleepRange(ageYears: Int?) -> ValueRange {
        guard let age = ageYears else { return ValueRange(7, 9) }
        if age < 18 { return ValueRange(8, 10) }
        if age >= 65 { return ValueRange(7, 8) }
        return ValueRange(7, 9)
    }

    /// The Water page's goal, never under EFSA 2010's adequate intake from drinks (2.0 L women,
    /// 2.5 L men in total, about 80 % of it from drinks; +300 ml in pregnancy).
    public static func waterMl(_ person: OverviewContext.Person) -> Double {
        let total: Double = person.sex == .female ? 2_000 : 2_500
        let efsaDrinks = total * 0.8 + (person.isPregnantOrBreastfeeding ? 300 : 0)
        let page = person.waterGoalMl ?? Hydration.dailyGoal(weightKg: person.weightKg)
        return roundDown(max(page, efsaDrinks) + 49, to: 50)
    }

    /// The person's own metres per step when Apple Health has both for 7+ days, else from height
    /// (about 0.415 of height), else 0.75 m.
    public static func strideMeters(_ context: OverviewContext, calendar: Calendar) -> Double {
        let steps = OverviewDates.byDay(context.steps, calendar: calendar)
        let metres = OverviewDates.byDay(context.distanceMeters, calendar: calendar)
        let shared = steps.keys.filter { (steps[$0] ?? 0) > 500 && (metres[$0] ?? 0) > 0 }
        if shared.count >= minimumDays {
            let s = shared.reduce(0) { $0 + steps[$1]! }, m = shared.reduce(0) { $0 + metres[$1]! }
            return min(max(m / s, 0.4), 1.0)
        }
        if let h = context.person.heightCm, h > 100 { return h * 0.415 / 100 }
        return 0.75
    }

    /// Index (0 = Monday) of the weekday with the lowest average steps in the 4 weeks before
    /// `weekStart`. Sunday when there's not enough data.
    static func quietestWeekdayIndex(_ steps: [DatedValue], before weekStart: Date, calendar: Calendar) -> Int {
        let from = calendar.date(byAdding: .day, value: -28, to: weekStart) ?? weekStart
        var buckets: [Int: [Double]] = [:]
        for (day, value) in OverviewDates.byDay(steps, calendar: calendar) where day >= from && day < weekStart {
            let index = ((calendar.dateComponents([.day], from: from, to: day).day ?? 0) % 7 + 7) % 7
            buckets[index, default: []].append(value)
        }
        // `from` is a Monday, so the bucket index is the weekday index.
        let averaged = buckets.filter { $0.value.count >= 2 }.compactMapValues(OverviewDates.mean)
        guard averaged.count == 7, let quietest = averaged.min(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) else { return 6 }
        return quietest.key
    }

    static func roundDown(_ value: Double, to step: Double) -> Double {
        guard value.isFinite, value > 0 else { return 0 }
        return (value / step).rounded(.down) * step
    }
}

// MARK: - Progress

/// How the week is going, from measured data only.
public struct OverviewDayProgress: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable { case done, lighter, noData, today, upcoming }
    public var id: Date { target.date }
    public var target: OverviewDayTarget
    public var steps: Double?
    public var minutes: Double?
    public var status: Status
    /// 0...1 of the day's step target, nil when there is no data.
    public var fraction: Double?
}

public struct OverviewWeekProgress: Sendable, Equatable {
    public var days: [OverviewDayProgress]
    /// 0...1 of the week's plan. Each day counts up to its own target, so one big day can't
    /// fill the week.
    public var fraction: Double
    public var stepsSoFar: Double?
    public var distanceMetersSoFar: Double?
    public var activeKcalSoFar: Double?
    public var minutesSoFar: Double?
    public var todayIndex: Int?

    public static func make(_ targets: OverviewTargets, context: OverviewContext, calendar: Calendar) -> OverviewWeekProgress {
        let steps = OverviewDates.byDay(context.steps, calendar: calendar)
        let minutes = OverviewDates.byDay(context.activeMinutes, calendar: calendar)
        let metres = OverviewDates.byDay(context.distanceMeters, calendar: calendar)
        let kcal = OverviewDates.byDay(context.activeKcal, calendar: calendar)
        let today = calendar.startOfDay(for: context.now)
        var stepCredit = 0.0, minuteCredit = 0.0, anyMinutes = false
        var todayIndex: Int?
        let days = targets.days.enumerated().map { i, target -> OverviewDayProgress in
            let day = calendar.startOfDay(for: target.date)
            let s = steps[day], m = minutes[day]
            if day <= today {
                stepCredit += min(s ?? 0, target.steps)
                if let m { anyMinutes = true; minuteCredit += min(m, target.minutes) }
            }
            let status: OverviewDayProgress.Status
            if day > today {
                status = .upcoming
            } else if day == today {
                status = .today
                todayIndex = i
            } else if let s {
                let minutesMet = target.minutes == 0 || m == nil || (m ?? 0) >= target.minutes
                status = s >= target.steps && minutesMet ? .done : .lighter
            } else {
                status = .noData
            }
            let fraction = s.map { target.steps > 0 ? min($0 / target.steps, 1) : 1 }
            return OverviewDayProgress(target: target, steps: s, minutes: m, status: status, fraction: day > today ? nil : fraction)
        }
        var parts: [Double] = []
        if targets.weeklySteps > 0 { parts.append(stepCredit / targets.weeklySteps) }
        if anyMinutes, targets.weeklyMinutes > 0 { parts.append(minuteCredit / targets.weeklyMinutes) }
        let fraction = parts.isEmpty ? 0 : min(parts.reduce(0, +) / Double(parts.count), 1)

        func sum(_ byDay: [Date: Double]) -> Double? {
            let values = targets.days.compactMap { byDay[calendar.startOfDay(for: $0.date)] }
            return values.isEmpty ? nil : values.reduce(0, +)
        }
        return OverviewWeekProgress(days: days, fraction: fraction, stepsSoFar: sum(steps), distanceMetersSoFar: sum(metres),
                                    activeKcalSoFar: sum(kcal), minutesSoFar: sum(minutes), todayIndex: todayIndex)
    }
}
