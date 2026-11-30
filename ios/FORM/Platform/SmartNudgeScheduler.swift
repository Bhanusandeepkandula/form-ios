import BackgroundTasks
import Foundation
import UserNotifications
import FormCore

/// Plans FormCore's smart nudges (sleep recap, bedtime coach, water and step pace, protein) as
/// local notifications. Planned again after every snapshot write (any log, a night, a goal
/// change), on launch and from a background app refresh, so each nudge reflects the latest
/// numbers and one that no longer applies is removed. Off for sample data.
enum SmartNudgeScheduler {
    static let prefix = "form.smart."
    static let refreshTaskID = "app.form.nudges"
    static let enabledKey = "form.smartNudges.enabled"
    static let disabledKindsKey = "form.smartNudges.disabledKinds"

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
        let context = SmartNudgeContext(
            now: now, wakeMinutes: wake, bedtimeMinutes: bed,
            sleepLastNightMinutes: trackers?.sleepMinutesLastNight,
            sleepGoalMinutes: trackers?.sleepGoalMinutes ?? 8 * 60,
            recentSleepMinutes: (snapshot?.trackers?.week ?? []).compactMap(\.sleepMinutes),
            steps: steps, stepGoal: trackers?.stepGoal ?? snapshot?.trackers?.stepGoal,
            waterMl: water?.consumedMl, waterGoalMl: water?.goalMl,
            proteinG: isToday ? snapshot?.eatenProteinG : nil,
            proteinTargetG: isToday ? snapshot?.proteinTarget?.lower : nil,
            workoutToday: workout, enabled: enabledKinds)

        var added = 0
        for nudge in SmartNudgePlanner.plan(context, calendar: calendar) {
            let content = UNMutableNotificationContent()
            content.title = nudge.title
            content.body = nudge.body
            content.sound = .default
            let kind = nudge.kind.reminderKind
            content.categoryIdentifier = NotificationScheduler.categoryID(kind)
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
