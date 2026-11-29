import Foundation

/// Water: daily goal, day totals, streaks, chart series, pace through the waking day and the
/// one decision worth showing. Entries are `DatedValue`s whose value is millilitres.
public enum Hydration {
    /// About 35 ml per kg of body weight, a common adult starting point.
    public static let mlPerKg = 35.0
    public static let minGoalMl = 1_500.0
    public static let maxGoalMl = 4_000.0
    /// Extra on a day with a workout.
    public static let trainingBonusMl = 500.0
    /// Used when body weight is unknown.
    public static let defaultGoalMl = 2_500.0
    /// The quick-add sizes, smallest first.
    public static let quickAddsMl: [Double] = [150, 250, 350, 500]
    /// Limits for a single custom entry.
    public static let entryRangeMl: ClosedRange<Double> = 50...2_000
    /// The last hour before bed is left dry, so the goal is planned to land an hour early.
    public static let windDownMinutes = 60

    // MARK: Goal

    /// Daily goal in ml, rounded to 50 ml. Weight-based goal clamped to 1.5–4 L, then +500 ml on
    /// a training day (so a training day can reach 4.5 L).
    public static func dailyGoal(weightKg: Double?, isTrainingDay: Bool = false) -> Double {
        let base: Double
        if let kg = weightKg, kg > 0 {
            base = min(max(kg * mlPerKg, minGoalMl), maxGoalMl)
        } else {
            base = defaultGoalMl
        }
        return roundTo50(base + (isTrainingDay ? trainingBonusMl : 0))
    }

    // MARK: Totals

    /// Sum of entries on the calendar day containing `day`.
    public static func total(_ entries: [DatedValue], on day: Date, calendar: Calendar = .gregorianUTC) -> Double {
        entries.reduce(0) { calendar.isDate($1.date, inSameDayAs: day) ? $0 + max($1.value, 0) : $0 }
    }

    /// One total per day for `days` days ending on the day of `now`, oldest first. A day with
    /// no entries is 0 here; callers decide whether that day counts as logged.
    public static func dailyTotals(_ entries: [DatedValue], days: Int, endingAt now: Date,
                                   calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        guard days > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        var sums: [Date: Double] = [:]
        for e in entries { sums[calendar.startOfDay(for: e.date), default: 0] += max(e.value, 0) }
        return (0..<days).compactMap { i in
            calendar.date(byAdding: .day, value: i - days + 1, to: today).map { DatedValue(date: $0, value: sums[$0] ?? 0) }
        }
    }

    public enum Period: String, Sendable, CaseIterable {
        case week, month
        public var days: Int { self == .week ? 7 : 30 }
    }

    /// Chart series for the week (7 days) or month (30 days) ending today.
    public static func series(_ entries: [DatedValue], period: Period, endingAt now: Date,
                              calendar: Calendar = .gregorianUTC) -> [DatedValue] {
        dailyTotals(entries, days: period.days, endingAt: now, calendar: calendar)
    }

    /// Whole percent of the goal, may pass 100.
    public static func percent(consumed: Double, goal: Double) -> Int {
        guard goal > 0 else { return 0 }
        return Int((max(consumed, 0) / goal * 100).rounded(.down))
    }

    /// 0...1 fill for a bottle or ring.
    public static func fraction(consumed: Double, goal: Double) -> Double {
        guard goal > 0 else { return 0 }
        return min(max(consumed / goal, 0), 1)
    }

    // MARK: Streaks

    public struct Streak: Sendable, Equatable {
        /// Consecutive days meeting the goal, ending today (or yesterday while today is still open).
        public var current: Int
        public var longest: Int
        public init(current: Int, longest: Int) { self.current = current; self.longest = longest }
    }

    /// Streaks of days meeting `goalMl`. Today not being met yet does not break the run.
    public static func streak(_ entries: [DatedValue], goalMl: Double, asOf now: Date,
                              calendar: Calendar = .gregorianUTC) -> Streak {
        guard goalMl > 0 else { return Streak(current: 0, longest: 0) }
        var sums: [Date: Double] = [:]
        for e in entries { sums[calendar.startOfDay(for: e.date), default: 0] += max(e.value, 0) }
        let today = calendar.startOfDay(for: now)
        let metDays = Set(sums.filter { $0.value >= goalMl && $0.key <= today }.map(\.key))

        var current = 0
        var cursor = metDays.contains(today) ? today : calendar.date(byAdding: .day, value: -1, to: today)
        while let d = cursor, metDays.contains(d) {
            current += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: d)
        }

        var longest = 0
        var run = 0
        var previous: Date?
        for d in metDays.sorted() {
            if let p = previous, calendar.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else { run = 1 }
            longest = max(longest, run)
            previous = d
        }
        return Streak(current: current, longest: max(longest, current))
    }

    // MARK: Pace

    public struct Pace: Sendable, Equatable {
        public enum State: String, Sendable { case resting, ahead, onPace, behind, done }
        public var state: State
        /// What the goal spread evenly over the waking day says should be in by now.
        public var expectedMl: Double
        /// Next whole-hour checkpoint (nil when resting or done).
        public var checkpoint: Date?
        /// Drink this much (rounded up to 50 ml) to be on pace at the checkpoint.
        public var catchUpMl: Double
        public var checkpointHour: Int?
    }

    /// Where intake stands against an even spread from wake until an hour before bed.
    /// `wakeMinutes` and `bedMinutes` are minutes after midnight; bed may be after midnight.
    /// Behind means more than 250 ml short of the expected amount.
    public static func pace(consumed: Double, goal: Double, now: Date, wakeMinutes: Int, bedMinutes: Int,
                            calendar: Calendar = .gregorianUTC) -> Pace {
        if consumed >= goal, goal > 0 {
            return Pace(state: .done, expectedMl: goal, checkpoint: nil, catchUpMl: 0, checkpointHour: nil)
        }
        let window = drinkingWindowMinutes(wakeMinutes: wakeMinutes, bedMinutes: bedMinutes)
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let sinceWake = (nowMinutes - wakeMinutes + 1_440) % 1_440
        let awake = window + windDownMinutes
        guard sinceWake < awake else {
            return Pace(state: .resting, expectedMl: 0, checkpoint: nil, catchUpMl: 0, checkpointHour: nil)
        }
        func expected(atMinutesSinceWake m: Int) -> Double {
            goal * min(Double(m) / Double(max(window, 1)), 1)
        }
        let expectedNow = expected(atMinutesSinceWake: sinceWake)

        // Next whole hour, at least 30 minutes away so the ask is doable.
        let minutesToHour = 60 - (parts.minute ?? 0)
        let ahead = minutesToHour < 30 ? minutesToHour + 60 : minutesToHour
        let checkpoint = calendar.date(byAdding: .minute, value: ahead, to: now)
            .map { calendar.date(bySetting: .second, value: 0, of: $0) ?? $0 }
        let atCheckpoint = expected(atMinutesSinceWake: min(sinceWake + ahead, awake))
        let catchUp = max(0, roundUpTo50(atCheckpoint - consumed))
        let hour = checkpoint.map { calendar.component(.hour, from: $0) }

        let gap = expectedNow - consumed
        let state: Pace.State = gap > 250 ? .behind : (gap < -250 ? .ahead : .onPace)
        return Pace(state: state, expectedMl: roundTo50(expectedNow), checkpoint: checkpoint,
                    catchUpMl: catchUp, checkpointHour: hour)
    }

    /// Minutes from waking until an hour before bed (at least 6 hours).
    public static func drinkingWindowMinutes(wakeMinutes: Int, bedMinutes: Int) -> Int {
        let span = (bedMinutes - wakeMinutes + 1_440) % 1_440
        return max(span - windDownMinutes, 360)
    }

    // MARK: Insight

    public struct Insight: Sendable, Equatable {
        public enum Kind: String, Sendable { case good, watch, info }
        public var kind: Kind
        /// SF Symbol name.
        public var symbol: String
        public var headline: String
        public var evidence: String?
        /// Oldest first, for a sparkline.
        public var series: [Double]
    }

    public struct InsightInput: Sendable {
        public var consumedMl: Double
        public var goalMl: Double
        public var now: Date
        public var wakeMinutes: Int
        public var bedMinutes: Int
        /// Every entry for at least the last 7 days, today included.
        public var entries: [DatedValue]
        public var calendar: Calendar
        public var locale: Locale
        public var unit: WaterUnit

        public init(consumedMl: Double, goalMl: Double, now: Date, wakeMinutes: Int, bedMinutes: Int,
                    entries: [DatedValue], calendar: Calendar = .gregorianUTC, locale: Locale = .current,
                    unit: WaterUnit = .ml) {
            self.consumedMl = consumedMl; self.goalMl = goalMl; self.now = now
            self.wakeMinutes = wakeMinutes; self.bedMinutes = bedMinutes; self.entries = entries
            self.calendar = calendar; self.locale = locale; self.unit = unit
        }
    }

    /// The single most useful water decision right now, ranked: goal met, behind pace, weekly gap,
    /// weekly win, on pace. Fewer than 3 logged past days gives a short "log 3 days" state.
    public static func insight(_ i: InsightInput) -> Insight {
        // ml keeps the original wording; oz uses the person's unit throughout.
        let vol: (Double, Locale) -> String = { i.unit == .ml ? volume($0, $1) : i.unit.total($0, $1) }
        let lit: (Double, Locale) -> String = { i.unit == .ml ? litres($0, $1) : i.unit.total($0, $1) }
        let past = dailyTotals(i.entries, days: 8, endingAt: i.now, calendar: i.calendar).dropLast()
        let logged = past.filter { $0.value > 0 }
        let week = Array(past.suffix(7)).map(\.value)

        if i.consumedMl >= i.goalMl, i.goalMl > 0 {
            return Insight(kind: .good, symbol: "checkmark.circle.fill", headline: "Goal reached today",
                           evidence: "\(vol(i.consumedMl, i.locale)) of \(lit(i.goalMl, i.locale))", series: week)
        }

        let p = pace(consumed: i.consumedMl, goal: i.goalMl, now: i.now, wakeMinutes: i.wakeMinutes,
                     bedMinutes: i.bedMinutes, calendar: i.calendar)
        if p.state == .behind, let hour = p.checkpointHour, p.catchUpMl > 0 {
            return Insight(kind: .watch, symbol: "drop.fill",
                           headline: "Drink \(vol(p.catchUpMl, i.locale)) by \(hourText(hour))",
                           evidence: "\(vol(i.consumedMl, i.locale)) of \(vol(p.expectedMl, i.locale)) due by now",
                           series: week)
        }

        guard logged.count >= 3 else {
            if i.consumedMl == 0 {
                return Insight(kind: .info, symbol: "drop.fill", headline: "Log your first glass",
                               evidence: "Goal \(lit(i.goalMl, i.locale))", series: [])
            }
            return Insight(kind: .info, symbol: "calendar", headline: "Log 3 days to see trends",
                           evidence: "\(logged.count) of 3 days", series: [])
        }

        let average = logged.map(\.value).reduce(0, +) / Double(logged.count)
        let metDays = logged.filter { $0.value >= i.goalMl }.count
        if average < i.goalMl * 0.9 {
            let gap = roundUpTo50(i.goalMl - average)
            return Insight(kind: .watch, symbol: "chart.bar.fill", headline: "Add \(vol(gap, i.locale)) a day",
                           evidence: "Average \(lit(average, i.locale)) of \(lit(i.goalMl, i.locale))", series: week)
        }
        if metDays * 2 >= logged.count {
            return Insight(kind: .good, symbol: "flame.fill", headline: "Keep the streak going",
                           evidence: "Goal met \(metDays) of \(logged.count) days", series: week)
        }
        return Insight(kind: .info, symbol: "drop.fill", headline: p.state == .ahead ? "Ahead of pace" : "On pace today",
                       evidence: "\(vol(i.consumedMl, i.locale)) of \(vol(p.expectedMl, i.locale)) due by now",
                       series: week)
    }

    // MARK: Formatting

    /// "350 ml" under a litre, "1.2 L" from a litre up.
    public static func volume(_ ml: Double, _ locale: Locale = .current) -> String {
        ml < 1_000 ? "\(number(ml, locale, 0)) ml" : litres(ml, locale)
    }

    /// "2.8 L".
    public static func litres(_ ml: Double, _ locale: Locale = .current) -> String {
        "\(number(ml / 1_000, locale, 1)) L"
    }

    /// "1.2" (litres, no unit).
    public static func litresValue(_ ml: Double, _ locale: Locale = .current) -> String {
        number(ml / 1_000, locale, 1)
    }

    /// "3 pm", "12 pm", "9 am".
    public static func hourText(_ hour: Int) -> String {
        let h = ((hour % 24) + 24) % 24
        let twelve = h % 12 == 0 ? 12 : h % 12
        return "\(twelve) \(h < 12 ? "am" : "pm")"
    }

    static func number(_ value: Double, _ locale: Locale, _ decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic).locale(locale))
    }

    static func roundTo50(_ ml: Double) -> Double { (ml / 50).rounded() * 50 }
    static func roundUpTo50(_ ml: Double) -> Double { (ml / 50).rounded(.up) * 50 }
}

// MARK: - Shared with widgets

/// Today's water for widgets and the Lock Screen. Written by the app to the App Group.
public struct WaterSnapshot: Codable, Sendable, Equatable {
    public static let currentSchema = 1
    public var schemaVersion: Int
    public var day: Date
    public var consumedMl: Double
    public var goalMl: Double
    public var currentStreak: Int
    public var lastAddedAt: Date?
    public var isDemo: Bool
    /// When false the numbers are redacted on the locked Lock Screen.
    public var showsDetailOnLockScreen: Bool
    public var generatedAt: Date

    public init(day: Date, consumedMl: Double, goalMl: Double, currentStreak: Int = 0, lastAddedAt: Date? = nil,
                isDemo: Bool = false, showsDetailOnLockScreen: Bool = false, generatedAt: Date = .now) {
        self.schemaVersion = Self.currentSchema
        self.day = day; self.consumedMl = max(consumedMl, 0); self.goalMl = goalMl
        self.currentStreak = currentStreak; self.lastAddedAt = lastAddedAt; self.isDemo = isDemo
        self.showsDetailOnLockScreen = showsDetailOnLockScreen; self.generatedAt = generatedAt
    }

    public func isCurrent(at date: Date, calendar: Calendar) -> Bool { calendar.isDate(day, inSameDayAs: date) }

    public var fraction: Double { Hydration.fraction(consumed: consumedMl, goal: goalMl) }
    public var percent: Int { Hydration.percent(consumed: consumedMl, goal: goalMl) }

    /// Optimistic add from a widget, Siri or a notification. A snapshot from an earlier day
    /// starts the new day at `ml`.
    public func adding(_ ml: Double, at now: Date, calendar: Calendar) -> WaterSnapshot {
        var next = self
        if !isCurrent(at: now, calendar: calendar) {
            next.day = calendar.startOfDay(for: now)
            next.consumedMl = 0
        }
        next.consumedMl += max(ml, 0)
        next.lastAddedAt = now
        next.generatedAt = now
        return next
    }

    public static func sample(now: Date = .now, calendar: Calendar = .current) -> WaterSnapshot {
        WaterSnapshot(day: calendar.startOfDay(for: now), consumedMl: 1_250, goalMl: 2_800, currentStreak: 4,
                      isDemo: true, showsDetailOnLockScreen: true, generatedAt: now)
    }
}

/// A drink added outside the app (widget button, Siri, notification action). The app turns each
/// into exactly one log entry with the same id.
public struct WaterPendingAdd: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var ml: Double
    public var date: Date
    public var origin: String

    public init(id: UUID = UUID(), ml: Double, date: Date, origin: String) {
        self.id = id; self.ml = ml; self.date = date; self.origin = origin
    }
}

public struct WaterAddQueue: Codable, Sendable, Equatable {
    public var pending: [WaterPendingAdd]
    /// Recently applied ids, so a replayed add is never logged twice.
    public var appliedIDs: [UUID]
    public static let appliedMemory = 200

    public init(pending: [WaterPendingAdd] = [], appliedIDs: [UUID] = []) {
        self.pending = pending; self.appliedIDs = appliedIDs
    }

    public mutating func enqueue(_ add: WaterPendingAdd) {
        guard add.ml > 0, !appliedIDs.contains(add.id), !pending.contains(where: { $0.id == add.id }) else { return }
        pending.append(add)
    }

    /// Calls `apply` for each pending add in order; the ones it accepts are removed and remembered.
    @discardableResult
    public mutating func drain(_ apply: (WaterPendingAdd) -> Bool) -> [UUID] {
        var applied: [UUID] = []
        var kept: [WaterPendingAdd] = []
        for add in pending {
            if appliedIDs.contains(add.id) { continue }
            if apply(add) { applied.append(add.id) } else { kept.append(add) }
        }
        pending = kept
        appliedIDs = Array((appliedIDs + applied).suffix(Self.appliedMemory))
        return applied
    }

    /// Not yet applied ml on the day of `date`, so a snapshot written meanwhile keeps them.
    public func pendingMl(on date: Date, calendar: Calendar) -> Double {
        pending.filter { calendar.isDate($0.date, inSameDayAs: date) }.reduce(0) { $0 + $1.ml }
    }
}
