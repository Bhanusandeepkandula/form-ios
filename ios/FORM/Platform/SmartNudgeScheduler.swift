import BackgroundTasks
import Foundation
import UserNotifications
import FormCore

/// Plans FormCore's smart nudges (sleep, water, steps, protein, meals, weekly recap, weight) as
/// local notifications. Planned again after every snapshot write (any log, a night, a goal
/// change), on launch and from a background app refresh, so each nudge reflects the latest
/// numbers and one that no longer applies is removed. Off for sample data.
enum SmartNudgeScheduler {
    static let prefix = "form.smart."
    static let refreshTaskID = "app.form.nudges"
    static let enabledKey = "form.smartNudges.enabled"
    static let disabledKindsKey = "form.smartNudges.disabledKinds"
    static let hintsKey = "form.smartNudges.hints"
    static let sentKey = "form.smartNudges.sent"
    /// Category with no buttons, for nudges that only report (celebration, recap, milestone).
    static let plainCategoryID = "form.smart.plain"

    /// What only SwiftData knows, written by `PlatformSync.writeSnapshot` so a background
    /// refresh can plan without the model container.
    struct Hints: Codable, Sendable {
        var usualLunchMinutes: Int?
        var usualDinnerMinutes: Int?
        var lastMealLoggedAt: Date?
        var recipeName: String?
        var recipeProteinG: Double?
        var activityName: String?
        var activityMinutes: Int?
        var activityEndedAt: Date?
    }

    static func saveHints(_ hints: Hints) {
        UserDefaults.standard.set(try? JSONEncoder().encode(hints), forKey: hintsKey)
    }

    static var hints: Hints? {
        UserDefaults.standard.data(forKey: hintsKey).flatMap { try? JSONDecoder().decode(Hints.self, from: $0) }
    }

    /// Usual log time of a meal in a window: the median minute of day of meals logged in it,
    /// over at least 5 days. Nil otherwise.
    static func usualMinutes(_ logged: [Date], within window: ClosedRange<Int>, calendar: Calendar) -> Int? {
        var perDay: [Date: Int] = [:]
        for date in logged {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            guard window.contains(m) else { continue }
            let day = calendar.startOfDay(for: date)
            perDay[day] = min(perDay[day] ?? m, m)
        }
        guard perDay.count >= 5 else { return nil }
        let sorted = perDay.values.sorted()
        return sorted[sorted.count / 2]
    }

    /// Delivered smart nudges by identifier, kept 8 days, so clearing Notification Center does
    /// not reset cooldowns or the daily cap.
    static func recordDelivered(now: Date) async -> [String: Date] {
        var log = (UserDefaults.standard.dictionary(forKey: sentKey) as? [String: Double] ?? [:]).mapValues { Date(timeIntervalSince1970: $0) }
        for n in await UNUserNotificationCenter.current().deliveredNotifications() where n.request.identifier.hasPrefix(prefix) {
            log[n.request.identifier] = n.date
        }
        log = log.filter { now.timeIntervalSince($0.value) < 8 * 86400 }
        UserDefaults.standard.set(log.mapValues(\.timeIntervalSince1970), forKey: sentKey)
        return log
    }

    /// "form.smart.smart.<kind>@..." back to its kind.
    static func kind(ofIdentifier id: String) -> SmartNudgeKind? {
        let rest = id.dropFirst(prefix.count + "smart.".count)
        return rest.split(separator: "@").first.flatMap { SmartNudgeKind(rawValue: String($0)) }
    }

    /// The master switch, on by default.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static var enabledKinds: Set<SmartNudgeKind> {
        let off = Set((UserDefaults.standard.stringArray(forKey: disabledKindsKey) ?? []).compactMap(SmartNudgeKind.init(rawValue:)))
        return Set(SmartNudgeKind.allCases).subtracting(off)
    }

    static func setKind(_ kind: SmartNudgeKind, on: Bool) {
        var off = Set(UserDefaults.standard.stringArray(forKey: disabledKindsKey) ?? [])
        if on { off.remove(kind.rawValue) } else { off.insert(kind.rawValue) }
        UserDefaults.standard.set(Array(off).sorted(), forKey: disabledKindsKey)
    }

    nonisolated(unsafe) private static var pending: Task<Void, Never>?

    /// Coalesces bursts of writes (several logs in a row) into one plan a second later.
    static func replanSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await replan()
        }
    }

    /// Replaces every pending smart nudge with a fresh plan for the rest of today.
    @discardableResult
    static func replan(now: Date = .now, calendar: Calendar = .current) async -> Int {
        let center = UNUserNotificationCenter.current()
        let ours = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
        guard isEnabled, await NotificationScheduler.authorization() == .allowed else { return 0 }

        let snapshot = SnapshotStore.shared.read()
        guard snapshot?.isDemo != true else { return 0 }
        let settings = ReminderSettingsStore.live.load()
        let quiet = settings?.policy.quietHours
        let wake = quiet?.end.minutesSinceMidnight ?? 7 * 60
        let bed = quiet?.start.minutesSinceMidnight ?? 23 * 60
        let isToday = snapshot.map { calendar.isDate($0.day, inSameDayAs: now) } ?? false
        let trackers = isToday ? snapshot?.trackers : nil
        let water = WaterSnapshotStore.shared.read().flatMap { $0.isCurrent(at: now, calendar: calendar) && !$0.isDemo ? $0 : nil }

        // Steps move without the app open: read the motion chip now when it can answer.
        var steps = trackers?.steps
        let live = await PedometerHistory.daily(.steps, from: calendar.startOfDay(for: now), through: now, now: now)
        if let today = live.last(where: { calendar.isDate($0.date, inSameDayAs: now) }) { steps = max(steps ?? 0, today.value) }

        let workout = snapshot?.nextWorkout.flatMap { w in w.date.map { calendar.isDate($0, inSameDayAs: now) } == true ? w.name : nil }
        var context = SmartNudgeContext(
            now: now, wakeMinutes: wake, bedtimeMinutes: bed,
            sleepLastNightMinutes: trackers?.sleepMinutesLastNight,
            sleepGoalMinutes: trackers?.sleepGoalMinutes ?? 8 * 60,
            recentSleepMinutes: (snapshot?.trackers?.week ?? []).compactMap(\.sleepMinutes),
            steps: steps, stepGoal: trackers?.stepGoal ?? snapshot?.trackers?.stepGoal,
            waterMl: water?.consumedMl, waterGoalMl: water?.goalMl,
            proteinG: isToday ? snapshot?.eatenProteinG : nil,
            proteinTargetG: isToday ? snapshot?.proteinTarget?.lower : nil,
            workoutToday: workout, enabled: enabledKinds)

        // Cooldowns and today's cap from what was actually delivered.
        let sent = await recordDelivered(now: now)
        for (id, date) in sent {
            guard let sentKind = Self.kind(ofIdentifier: id) else { continue }
            if date > (context.lastSent[sentKind] ?? .distantPast) { context.lastSent[sentKind] = date }
            if !sentKind.isGoal, calendar.isDate(date, inSameDayAs: now) { context.cappedSentToday += 1 }
        }

        // Steps by hour (Health, or the motion chip's 7 days): the usual curve, the streak,
        // this week's best day and the week against last week.
        let today = calendar.startOfDay(for: now)
        let hourly = await OverviewHealthReader.shared.hourlySteps(from: calendar.date(byAdding: .day, value: -28, to: today) ?? today, now: now)
        if let pace = MovementInsights.stepsPace(hourly: hourly, now: now, calendar: calendar) { context.usualStepsByHour = pace.usual }
        var daily: [Date: Double] = [:]
        for v in hourly { daily[calendar.startOfDay(for: v.date), default: 0] += v.value }
        func dayOffset(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today) ?? today }
        if let goal = context.stepGoal, goal > 0 {
            var n = 1
            while let v = daily[dayOffset(n)], v >= goal { n += 1 }
            context.stepStreakDays = n - 1
        }
        context.bestStepsThisWeek = (1...6).compactMap { daily[dayOffset($0)] }.max()
        func average(_ values: [Double]) -> Double? { values.count >= 3 ? values.reduce(0, +) / Double(values.count) : nil }
        let week = snapshot?.trackers?.week ?? []
        context.week = SmartNudgeContext.WeekCompare(
            steps: (average((0...6).compactMap { daily[dayOffset($0)] }), average((7...13).compactMap { daily[dayOffset($0)] })),
            sleepMinutes: (average(week.compactMap(\.sleepMinutes)), nil),
            waterMl: (average(week.compactMap(\.waterMl).filter { $0 > 0 }), nil))

        // Meals, recipe and the last workout, from the hints the app wrote.
        if let h = hints {
            context.usualLunchMinutes = h.usualLunchMinutes
            context.usualDinnerMinutes = h.usualDinnerMinutes
            context.lastMealLoggedAt = h.lastMealLoggedAt
            if let name = h.recipeName, let protein = h.recipeProteinG { context.proteinRecipe = .init(name: name, proteinG: protein) }
            if let name = h.activityName, let minutes = h.activityMinutes, let end = h.activityEndedAt {
                context.lastActivity = .init(name: name, minutes: minutes, endedAt: end)
            }
        }
        context.lastWaterAt = water?.lastAddedAt
        context.weightTrend = snapshot?.weightAverages ?? []
        context.weightGoalKg = snapshot?.milestone?.targetKg
        context.prefersMetric = snapshot?.prefersMetric ?? true

        var added = 0
        for nudge in SmartNudgePlanner.plan(context, calendar: calendar) {
            let content = UNMutableNotificationContent()
            content.title = nudge.title
            content.body = nudge.body
            content.sound = .default
            let kind = nudge.kind.reminderKind
            switch nudge.kind {
            case .celebration, .weeklyRecap, .weightMilestone: content.categoryIdentifier = plainCategoryID
            default: content.categoryIdentifier = NotificationScheduler.categoryID(kind)
            }
            content.threadIdentifier = NotificationScheduler.threadID(for: kind)
            content.interruptionLevel = .active
            content.relevanceScore = 0.6
            content.userInfo = ["kind": kind.rawValue, "ruleID": "smart.\(nudge.kind.rawValue)", "targetID": ""]
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nudge.fireDate)
            let request = UNNotificationRequest(identifier: prefix + nudge.id, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            do { try await center.add(request); added += 1 } catch { continue }
        }
        return added
    }

    /// Asks iOS for a background refresh in about an hour, so step and water pace stay current
    /// while the app is closed. iOS decides when it actually runs.
    static func scheduleRefresh(now: Date = .now) {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = now.addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
