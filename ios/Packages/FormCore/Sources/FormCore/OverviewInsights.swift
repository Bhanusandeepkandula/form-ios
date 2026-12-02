import Foundation

// Overview insight cards: deterministic, numbers first, each shown only with enough data.

public enum OverviewCard: Sendable, Equatable, Identifiable {
    case todayVsUsual(TodayVsUsual)
    case weekSteps(WeekSteps)
    case yearSteps(YearSteps)
    case water(WaterWeek)
    case stepCapsules(StepCapsules)
    case sleep(SleepConsistency)
    case protein(ProteinDays)

    public var id: String {
        switch self {
        case .todayVsUsual: "today"
        case .weekSteps: "week"
        case .yearSteps: "year"
        case .water: "water"
        case .stepCapsules: "capsules"
        case .sleep: "sleep"
        case .protein: "protein"
        }
    }

    /// Steps so far today against the person's average by the same hour.
    public struct TodayVsUsual: Sendable, Equatable {
        /// Cumulative steps by the end of each hour, today, up to the current hour.
        public var today: [Double]
        /// Average cumulative steps by the end of each hour (24 values) over recent days.
        public var usual: [Double]
        public var hour: Int
        public var daysCompared: Int
        public var sentence: String
    }

    /// The last 7 full days against the 7 before them.
    public struct WeekSteps: Sendable, Equatable {
        public var days: [DatedValue?]
        public var dates: [Date]
        public var average: Double
        public var previousAverage: Double
        public var sentence: String
    }

    public struct YearSteps: Sendable, Equatable {
        public var year: Int
        public var average: Double
        public var previousAverage: Double
        public var sentence: String
    }

    public struct WaterWeek: Sendable, Equatable {
        public var dates: [Date]
        public var days: [Double?]
        public var average: Double
        public var loggedDays: Int
        public var sentence: String
    }

    /// This week, Monday first: each day's share of the step goal (nil = no data or not yet).
    public struct StepCapsules: Sendable, Equatable, Identifiable {
        public var id: Date { dates.first ?? .distantPast }
        public var dates: [Date]
        public var fractions: [Double?]
        public var steps: [Double?]
        public var goal: Double
        public var daysAtGoal: Int
        public var daysSoFar: Int
        public var sentence: String
    }

    public struct SleepConsistency: Sendable, Equatable {
        public var averageHours: Double
        /// Standard deviation of nightly sleep, minutes.
        public var spreadMinutes: Double
        public var nightsInRange: Int
        public var nights: Int
        public var range: ValueRange
        public var sentence: String
    }

    public struct ProteinDays: Sendable, Equatable {
        public var daysHit: Int
        public var loggedDays: Int
        public var target: ValueRange
        public var sentence: String
    }
}

public enum OverviewInsights {
    public static func cards(_ context: OverviewContext, sleepRange: ValueRange, calendar: Calendar) -> [OverviewCard] {
        [
            todayVsUsual(context, calendar: calendar).map(OverviewCard.todayVsUsual),
            stepCapsules(context, calendar: calendar).map(OverviewCard.stepCapsules),
            weekSteps(context, calendar: calendar).map(OverviewCard.weekSteps),
            yearSteps(context, calendar: calendar).map(OverviewCard.yearSteps),
            water(context, calendar: calendar).map(OverviewCard.water),
            sleep(context, range: sleepRange, calendar: calendar).map(OverviewCard.sleep),
            protein(context, calendar: calendar).map(OverviewCard.protein),
        ].compactMap { $0 }
    }

    // MARK: Today vs usual

    public static let minimumHourlyDays = 5

    public static func todayVsUsual(_ c: OverviewContext, calendar: Calendar) -> OverviewCard.TodayVsUsual? {
        let today = calendar.startOfDay(for: c.now)
        let hour = calendar.component(.hour, from: c.now)
        var perDay: [Date: [Double]] = [:]
        for v in c.hourlySteps where v.value.isFinite && v.value >= 0 {
            let day = calendar.startOfDay(for: v.date)
            var hours = perDay[day] ?? Array(repeating: 0, count: 24)
            let h = calendar.component(.hour, from: v.date)
            if (0..<24).contains(h) { hours[h] += v.value }
            perDay[day] = hours
        }
        guard let todayHours = perDay[today] else { return nil }
        let past = perDay.filter { $0.key < today && $0.key >= (calendar.date(byAdding: .day, value: -28, to: today) ?? today) }
        guard past.count >= minimumHourlyDays else { return nil }
        let cumulative = past.values.map(running)
        let usual = (0..<24).map { h in cumulative.reduce(0) { $0 + $1[h] } / Double(cumulative.count) }
        let todaySoFar = Array(running(todayHours).prefix(hour + 1))
        let now = todaySoFar.last ?? 0
        let typical = usual[hour]
        let diff = now - typical
        let by = hourLabel(hour + 1)
        let sentence: String
        if abs(diff) < max(100, typical * 0.05) {
            sentence = "\(n(now)) steps so far, right on your usual for \(by)."
        } else if diff > 0 {
            sentence = "\(n(now)) steps so far, \(n(diff)) ahead of your usual for \(by)."
        } else {
            sentence = "\(n(now)) steps so far. Your usual by \(by) is \(n(typical)), a short walk closes the gap."
        }
        return .init(today: todaySoFar, usual: usual, hour: hour, daysCompared: past.count, sentence: sentence)
    }

    static func running(_ hours: [Double]) -> [Double] {
        var total = 0.0
        return hours.map { total += $0; return total }
    }

    /// "9 am", "noon", "midnight". `hour` is 1...24 (the end of the current hour).
    public static func hourLabel(_ hour: Int) -> String {
        switch hour % 24 {
        case 0: "midnight"
        case 12: "noon"
        case let h where h < 12: "\(h) am"
        case let h: "\(h - 12) pm"
        }
    }

    // MARK: Steps, week and year

    public static func weekSteps(_ c: OverviewContext, calendar: Calendar) -> OverviewCard.WeekSteps? {
        let today = calendar.startOfDay(for: c.now)
        guard let start = calendar.date(byAdding: .day, value: -7, to: today),
              let previous = calendar.date(byAdding: .day, value: -14, to: today) else { return nil }
        let byDay = OverviewDates.byDay(c.steps, calendar: calendar)
        let recent = OverviewDates.values(c.steps, from: start, to: today, calendar: calendar)
        let before = OverviewDates.values(c.steps, from: previous, to: start, calendar: calendar)
        guard recent.count >= 4, before.count >= 4, let avg = OverviewDates.mean(recent), let prev = OverviewDates.mean(before) else { return nil }
        let dates = OverviewDates.days(from: start, calendar: calendar)
        let change = prev > 0 ? (avg - prev) / prev * 100 : 0
        let sentence: String
        if abs(change) < 3 {
            sentence = "\(n(avg)) steps a day this week, steady with the week before."
        } else if change > 0 {
            sentence = "\(n(avg)) steps a day this week, \(n(change.rounded()))% up on the week before."
        } else {
            sentence = "\(n(avg)) steps a day this week, \(n(-change.rounded()))% under the week before. Busy one?"
        }
        return .init(days: dates.map { d in byDay[d].map { DatedValue(date: d, value: $0) } }, dates: dates,
                     average: avg, previousAverage: prev, sentence: sentence)
    }

    public static let minimumYearDays = 30

    /// Year to date (to yesterday) against the same dates last year.
    public static func yearSteps(_ c: OverviewContext, calendar: Calendar) -> OverviewCard.YearSteps? {
        let today = calendar.startOfDay(for: c.now)
        let year = calendar.component(.year, from: today)
        guard let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let lastJan1 = calendar.date(byAdding: .year, value: -1, to: jan1),
              let lastToday = calendar.date(byAdding: .year, value: -1, to: today) else { return nil }
        let now = OverviewDates.values(c.steps, from: jan1, to: today, calendar: calendar)
        let then = OverviewDates.values(c.steps, from: lastJan1, to: lastToday, calendar: calendar)
        guard now.count >= minimumYearDays, then.count >= minimumYearDays,
              let avg = OverviewDates.mean(now), let prev = OverviewDates.mean(then) else { return nil }
        let diff = avg - prev
        let sentence = abs(diff) < 100
            ? "\(n(avg)) steps a day this year, about the same as this time last year."
            : "\(n(avg)) steps a day this year, \(n(abs(diff))) \(diff > 0 ? "more" : "fewer") than this time last year."
        return .init(year: year, average: avg, previousAverage: prev, sentence: sentence)
    }

    // MARK: Water

    public static func water(_ c: OverviewContext, calendar: Calendar) -> OverviewCard.WaterWeek? {
        let today = calendar.startOfDay(for: c.now)
        guard let start = calendar.date(byAdding: .day, value: -7, to: today) else { return nil }
        let byDay = OverviewDates.byDay(c.waterMl, calendar: calendar).filter { $0.value > 0 }
        let dates = OverviewDates.days(from: start, calendar: calendar)
        let days = dates.map { byDay[$0] }
        let logged = days.compactMap { $0 }
        guard logged.count >= 3, let avg = OverviewDates.mean(logged) else { return nil }
        let litres = (avg / 100).rounded() / 10
        let sentence = "\(n(litres)) L a day on average, on the \(logged.count) of the last 7 days you logged."
        return .init(dates: dates, days: days, average: avg, loggedDays: logged.count, sentence: sentence)
    }

    // MARK: Capsules

    public static func stepCapsules(_ c: OverviewContext, calendar: Calendar) -> OverviewCard.StepCapsules? {
        guard c.stepGoal > 0 else { return nil }
        let today = calendar.startOfDay(for: c.now)
        let dates = OverviewDates.days(from: OverviewDates.weekStart(c.now, calendar: calendar), calendar: calendar)
        let byDay = OverviewDates.byDay(c.steps, calendar: calendar)
        let steps = dates.map { $0 <= today ? byDay[$0] : nil }
        guard steps.contains(where: { $0 != nil }) else { return nil }
        let fractions = steps.map { $0.map { min($0 / c.stepGoal, 1) } }
        let hit = steps.compactMap { $0 }.filter { $0 >= c.stepGoal }.count
        let soFar = dates.filter { $0 <= today }.count
        let sentence = hit == 0
            ? "Your week so far. The \(n(c.stepGoal)) goal is still up for grabs."
            : "\(hit) of \(soFar) days at your \(n(c.stepGoal)) step goal this week."
        return .init(dates: dates, fractions: fractions, steps: steps, goal: c.stepGoal, daysAtGoal: hit, daysSoFar: soFar, sentence: sentence)
    }

    // MARK: Sleep

    public static func sleep(_ c: OverviewContext, range: ValueRange, calendar: Calendar) -> OverviewCard.SleepConsistency? {
        let today = calendar.startOfDay(for: c.now)
        guard let start = calendar.date(byAdding: .day, value: -13, to: today) else { return nil }
        let nights = OverviewDates.values(c.sleepHours, from: start, to: today.addingTimeInterval(86_400), calendar: calendar)
            .filter { $0 > 0 && $0 < 20 }
        guard nights.count >= 5, let avg = OverviewDates.mean(nights) else { return nil }
        let variance = nights.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / Double(nights.count)
        let spread = (variance.squareRoot() * 60).rounded()
        let inRange = nights.filter { $0 >= range.lower && $0 <= range.upper }.count
        let sentence = "\(n((avg * 10).rounded() / 10)) h a night, give or take \(n(spread)) min. "
            + "\(inRange) of \(nights.count) nights in your \(n(range.lower)) to \(n(range.upper)) h range."
        return .init(averageHours: avg, spreadMinutes: spread, nightsInRange: inRange, nights: nights.count, range: range, sentence: sentence)
    }

    // MARK: Protein

    public static func protein(_ c: OverviewContext, calendar: Calendar) -> OverviewCard.ProteinDays? {
        guard let target = c.person.proteinG, !c.person.kidneyImpaired else { return nil }
        let today = calendar.startOfDay(for: c.now)
        guard let start = calendar.date(byAdding: .day, value: -7, to: today) else { return nil }
        let logged = OverviewDates.values(c.proteinG, from: start, to: today, calendar: calendar).filter { $0 > 0 }
        guard logged.count >= 3 else { return nil }
        let hit = logged.filter { $0 >= target.lower }.count
        let sentence = hit == 0
            ? "Protein under \(n(target.lower)) g on the \(logged.count) days you logged. A protein food at each meal gets you there."
            : "Protein of \(n(target.lower)) g or more on \(hit) of the \(logged.count) days you logged."
        return .init(daysHit: hit, loggedDays: logged.count, target: target, sentence: sentence)
    }

    /// Whole numbers from 20 up, one decimal below (hours, litres).
    static func n(_ v: Double) -> String { OverviewPlanWriter.n(v < 20 ? (v * 10).rounded() / 10 : v.rounded()) }
}

// MARK: - Streak

/// Days at the step goal in a row.
public struct OverviewStreak: Sendable, Equatable {
    public enum Dot: String, Sendable { case met, below, noData, today, upcoming }
    public struct MonthDay: Sendable, Equatable, Identifiable {
        public var id: Date { date }
        public var date: Date
        public var dot: Dot
    }

    public var current: Int
    public var longest: Int
    public var goal: Double
    public var todaySteps: Double?
    /// Steps still needed today to keep (or start) the streak; 0 when today is done.
    public var stepsLeftToday: Double
    /// Every day of the current month.
    public var month: [MonthDay]
    /// The last 7 days, today last.
    public var week: [MonthDay]

    public static func make(_ c: OverviewContext, calendar: Calendar) -> OverviewStreak {
        let goal = c.stepGoal
        let today = calendar.startOfDay(for: c.now)
        let byDay = OverviewDates.byDay(c.steps, calendar: calendar)
        let todaySteps = byDay[today]
        func met(_ d: Date) -> Bool { (byDay[d] ?? 0) >= goal && goal > 0 }

        var current = 0
        var day = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        while met(day) {
            current += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        if met(today) { current += 1 }

        var longest = 0, run = 0
        var last: Date?
        for d in byDay.keys.sorted() where d <= today {
            if met(d) {
                let consecutive = last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }.map { calendar.isDate($0, inSameDayAs: d) } ?? false
                run = consecutive ? run + 1 : 1
                last = d
                longest = max(longest, run)
            } else {
                run = 0
                last = nil
            }
        }

        var month: [MonthDay] = []
        if let interval = calendar.dateInterval(of: .month, for: today) {
            var d = interval.start
            while d < interval.end {
                let dot: Dot = d > today ? .upcoming : (d == today ? (met(d) ? .met : .today) : (byDay[d] == nil ? .noData : (met(d) ? .met : .below)))
                month.append(MonthDay(date: d, dot: dot))
                guard let next = calendar.date(byAdding: .day, value: 1, to: d) else { break }
                d = next
            }
        }
        let week: [MonthDay] = (0..<7).reversed().compactMap { back in
            guard let d = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let dot: Dot = d == today ? (met(d) ? .met : .today) : (byDay[d] == nil ? .noData : (met(d) ? .met : .below))
            return MonthDay(date: d, dot: dot)
        }
        return OverviewStreak(current: current, longest: max(longest, current), goal: goal, todaySteps: todaySteps,
                              stepsLeftToday: max(0, goal - (todaySteps ?? 0)), month: month, week: week)
    }
}
