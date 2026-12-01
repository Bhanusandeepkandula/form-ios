import Foundation
import UserNotifications
import WidgetKit
import FormCore

/// Saved reminder choices. Readable after first unlock so a snooze tapped on the Lock Screen
/// can read the policy; excluded from backup like the profile.
struct ReminderSettingsStore: Sendable {
    let url: URL

    static var live: ReminderSettingsStore {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return ReminderSettingsStore(url: dir.appending(path: "reminders.json"))
    }

    func load() -> ReminderSettings? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ReminderSettings.self, from: data)
    }

    func save(_ settings: ReminderSettings) throws {
        try JSONEncoder().encode(settings).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try mutable.setResourceValues(values)
        let bedtime = settings.policy.quietHours.start
        try? BedtimeStore.shared.write(BedtimeSnapshot(hour: bedtime.hour, minute: bedtime.minute))
    }

    func delete() { try? FileManager.default.removeItem(at: url) }
}

enum NotificationAuthorization: Sendable, Equatable {
    case notDetermined, denied, allowed
}

/// Talks to `UNUserNotificationCenter`. Nonisolated on purpose: only Sendable values go in and
/// out, so no notification objects cross actors.
enum NotificationScheduler {
    /// Only these ids are ever replaced, so other features' notifications (like onboarding's
    /// "form.start") are left alone.
    static let prefix = "form.reminder."
    static let snoozePrefix = "form.snooze."
    /// Water actions on the hydration and streak reminders. Not `ReminderAction`s, so they are
    /// matched first. They log in the background, without opening the app.
    static let addWaterActions: [String: Double] = ["form.water.add250": 250, "form.water.add500": 500]

    static func categoryID(_ kind: ReminderKind) -> String { "form.\(kind.rawValue)" }

    static func authorization() async -> NotificationAuthorization {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        default: return .allowed
        }
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func registerCategories() {
        let categories = ReminderKind.allCases.map { kind in
            UNNotificationCategory(identifier: categoryID(kind),
                                   actions: (kind == .hydration || kind == .streak ? addWaterNotificationActions : [])
                                       + kind.actions.map { action(for: $0, kind: kind) },
                                   intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: "Reminder",
                                   options: [])
        }
        let plain = UNNotificationCategory(identifier: SmartNudgeScheduler.plainCategoryID, actions: [], intentIdentifiers: [],
                                           hiddenPreviewsBodyPlaceholder: "Reminder", options: [])
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories + [plain]))
    }

    /// One short word or two, with an SF Symbol. Identifiers stay `ReminderAction` raw values,
    /// so `NotificationRoute.handle` routes them.
    static func action(for action: ReminderAction, kind: ReminderKind) -> UNNotificationAction {
        var options: UNNotificationActionOptions = []
        let label = actionLabel(action, kind: kind)
        if kind == .weighIn, action == .log { options.insert(.foreground) }
        if action.requiresAuthentication, !options.contains(.foreground) { options.insert(.authenticationRequired) }
        if action.opensApp { options.insert(.foreground) }
        if action == .skip { options.insert(.destructive) }
        return UNNotificationAction(identifier: action.rawValue, title: label.title, options: options,
                                    icon: UNNotificationActionIcon(systemImageName: label.symbol))
    }

    /// Logs a drink without opening the app. It changes a health record, so it asks for unlock.
    static var addWaterNotificationActions: [UNNotificationAction] {
        addWaterActions.sorted { $0.value < $1.value }.map { id, ml in
            UNNotificationAction(identifier: id, title: "+\(Int(ml)) ml", options: [.authenticationRequired],
                                 icon: UNNotificationActionIcon(systemImageName: "drop.fill"))
        }
    }

    static func actionLabel(_ action: ReminderAction, kind: ReminderKind) -> (title: String, symbol: String) {
        switch (kind, action) {
        case (.meal, .log): ("Ate it", "checkmark")
        case (.weighIn, .log): ("Log", "scalemass")
        case (_, .log): ("Log", "plus")
        case (_, .skip): ("Skip", "forward")
        case (_, .snooze): ("Snooze", "clock.arrow.circlepath")
        case (.prep, .start): ("Start", "frying.pan")
        case (.move, .start): ("Start walk", "figure.walk")
        case (.sleep, .start): ("Wind down", "moon.fill")
        case (_, .start): ("Start", "play.fill")
        case (_, .complete): ("Done", "checkmark")
        case (_, .reschedule): ("Reschedule", "calendar")
        }
    }

    /// Replaces every scheduled reminder (snoozes and other features' notifications are left alone)
    /// with the next 7 days.
    @discardableResult
    static func reschedule(_ settings: ReminderSettings, now: Date = .now, calendar: Calendar = .current) async -> Int {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
        guard await authorization() == .allowed else { return 0 }

        let plan = ReminderScheduler.plan(rules: settings.rules, policy: settings.policy, from: now, days: 7, calendar: calendar)
        let details = Dictionary(settings.rules.map { ($0.id, $0.detail) }, uniquingKeysWith: { a, _ in a })
        let snapshot = SnapshotStore.shared.read()
        let streakOpen = isStreakOpen(WaterSnapshotStore.shared.read(), now: now, calendar: calendar)
        var added = 0
        // A streak nudge is only true today, and only while the goal is still open.
        for item in plan where item.kind != .streak || (streakOpen && calendar.isDate(item.fireDate, inSameDayAs: now)) {
            let text = NotificationCopy.text(for: item.kind, detail: details[item.ruleID] ?? nil, policy: settings.policy,
                                             snapshot: snapshot, fireDate: item.fireDate, calendar: calendar)
            let request = UNNotificationRequest(identifier: prefix + item.id,
                                                content: content(text, kind: item.kind, ruleID: item.ruleID, targetID: item.targetID),
                                                trigger: UNCalendarNotificationTrigger(dateMatching: item.components, repeats: false))
            do { try await center.add(request); added += 1 } catch { continue }
        }
        return added
    }

    /// Brings a reminder back after the snooze interval, outside quiet hours.
    static func snooze(kind: ReminderKind, ruleID: String, targetID: String?, settings: ReminderSettings,
                       now: Date = .now, calendar: Calendar = .current) async {
        let date = ReminderScheduler.snoozeDate(from: now, policy: settings.policy, calendar: calendar)
        let detail = settings.rules.first { $0.id == ruleID }?.detail
        let text = NotificationCopy.text(for: kind, detail: detail, policy: settings.policy,
                                         snapshot: SnapshotStore.shared.read(), fireDate: date, calendar: calendar)
        let interval = max(60, date.timeIntervalSince(now))
        let request = UNNotificationRequest(identifier: snoozePrefix + ruleID,
                                            content: content(text, kind: kind, ruleID: ruleID, targetID: targetID),
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func isStreakOpen(_ water: WaterSnapshot?, now: Date, calendar: Calendar) -> Bool {
        guard let water, water.isCurrent(at: now, calendar: calendar) else { return false }
        return water.currentStreak > 0 && water.consumedMl < water.goalMl
    }

    /// Called when today's water goal is reached.
    static func cancelStreakNudge() {
        Task {
            let center = UNUserNotificationCenter.current()
            let ids = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(prefix + "streak@") || $0 == snoozePrefix + "streak" }
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    /// Removes every FORM notification, pending and delivered (delete all data).
    static func removeAll() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    private static func content(_ text: ReminderText, kind: ReminderKind, ruleID: String, targetID: String?) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.categoryIdentifier = categoryID(kind)
        content.threadIdentifier = threadID(for: kind)
        content.interruptionLevel = interruptionLevel(for: kind)
        content.relevanceScore = Double(kind.priority) / 10
        content.userInfo = ["kind": kind.rawValue, "ruleID": ruleID, "targetID": targetID ?? ""]
        return content
    }

    /// Only an appointment the person set for a fixed time breaks through Focus (needs the Time
    /// Sensitive capability; without it iOS delivers it as active). Nudges that can wait are
    /// passive, so they land quietly in the list.
    static func interruptionLevel(for kind: ReminderKind) -> UNNotificationInterruptionLevel {
        switch kind {
        case .appointment: .timeSensitive
        case .hydration, .move, .grocery, .weeklyReport: .passive
        default: .active
        }
    }

    /// One thread per tracker, so Notification Center groups water with water, food with food.
    static func threadID(for kind: ReminderKind) -> String {
        switch kind {
        case .hydration, .streak: "form.water"
        case .meal, .prep, .grocery, .expiry: "form.food"
        case .workout: "form.exercise"
        case .move: "form.steps"
        case .sleep: "form.sleep"
        case .weighIn, .weeklyReport, .appointment: "form.you"
        }
    }
}

/// Notification words come from FormCore's `ReminderCopy`. The app adds the one detail it alone
/// knows: today's workout length, only when the person allowed details on the Lock Screen.
enum NotificationCopy {
    static func text(for kind: ReminderKind, detail: String?, policy: ReminderPolicy, snapshot: WidgetSnapshot?,
                     fireDate: Date, calendar: Calendar) -> ReminderText {
        var text = ReminderCopy.text(for: kind, detail: detail, policy: policy)
        if kind == .workout, policy.showsDetailOnLockScreen, let w = snapshot?.nextWorkout,
           let date = w.date, calendar.isDate(date, inSameDayAs: fireDate), let minutes = w.durationMinutes, minutes > 0 {
            text.body = "\(w.name), \(minutes) min. Ready when you are."
        }
        return text
    }
}

/// The notification delegate. No mutable state, so it is safe to call from any thread; it pulls
/// plain strings out of the response and hands them to the main actor.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationDelegate()

    /// Call from `FORMApp.init` so a tap that launched the app is not missed.
    static func activate() {
        UNUserNotificationCenter.current().delegate = shared
        NotificationScheduler.registerCategories()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // A smart nudge while FORM is open is noise: the numbers are on screen. Not shown, so it
        // does not count against cooldowns or the cap either; the next plan reconsiders it.
        if notification.request.identifier.hasPrefix(SmartNudgeScheduler.prefix) { return [] }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let route = NotificationRoute(action: response.actionIdentifier,
                                      kind: (info["kind"] as? String).flatMap(ReminderKind.init(rawValue:)),
                                      ruleID: info["ruleID"] as? String ?? "",
                                      targetID: (info["targetID"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        await NotificationRoute.handle(route)
    }
}

struct NotificationRoute: Sendable, Equatable {
    var action: String
    var kind: ReminderKind?
    var ruleID: String
    var targetID: String?

    static func handle(_ route: NotificationRoute) async {
        guard let kind = route.kind else { return }
        let now = Date.now

        if let ml = NotificationScheduler.addWaterActions[route.action] {
            WaterShared.add(ml: ml, origin: "notification", now: now)
            await reloadWidgets()
            await queued()
            return
        }

        if route.action == ReminderAction.snooze.rawValue {
            let store = ReminderSettingsStore.live
            let settings = store.load() ?? .defaults(wakeMinutes: 9 * 60, bedtimeMinutes: 2 * 60)
            await NotificationScheduler.snooze(kind: kind, ruleID: route.ruleID, targetID: route.targetID, settings: settings, now: now)
            return
        }

        switch (kind, route.action) {
        case (.meal, ReminderAction.log.rawValue), (.meal, ReminderAction.skip.rawValue):
            guard let mealID = route.targetID.flatMap(UUID.init(uuidString:)) ?? SnapshotStore.shared.read()?.nextMeal?.id else {
                await open(.today)
                return
            }
            let skip = route.action == ReminderAction.skip.rawValue
            PendingActionStore.shared.enqueue(SnapshotPendingAction(kind: skip ? .skipMeal(mealID: mealID) : .eatMealAsPlanned(mealID: mealID),
                                                                    createdAt: now, origin: "notification"))
            if skip, let snapshot = SnapshotStore.shared.read() {
                try? SnapshotStore.shared.write(snapshot.applyingSkip(mealID: mealID, at: now))
                await reloadWidgets()
            }
            await queued()
        case (.workout, ReminderAction.start.rawValue):
            await open(.training, request: .startWorkout(id: route.targetID))
        case (.prep, ReminderAction.start.rawValue):
            await open(.nutrition, request: .mealPrep)
        case (.move, ReminderAction.start.rawValue):
            await open(.today, request: .startWalk)
        case (.sleep, ReminderAction.start.rawValue):
            let quiet = (ReminderSettingsStore.live.load() ?? .defaults(wakeMinutes: 9 * 60, bedtimeMinutes: 2 * 60)).policy.quietHours
            await windDown(bedtime: quiet.start, wake: quiet.end, now: now)
        case (.weighIn, ReminderAction.log.rawValue):
            await open(.journey, request: .weighIn)
        case (.appointment, ReminderAction.reschedule.rawValue):
            // YouView consumes .notificationSettings (pushes Reminders).
            await open(.journey, request: .notificationSettings)
        case (_, ReminderAction.skip.rawValue), (_, ReminderAction.complete.rawValue):
            // Nothing to record: skipping a workout never schedules a make-up session.
            PendingActionStore.shared.enqueue(SnapshotPendingAction(kind: .completeReminder(ruleID: route.ruleID), createdAt: now, origin: "notification"))
        case (_, UNNotificationDefaultActionIdentifier):
            await open(defaultDestination(for: kind), request: defaultRequest(for: kind))
        default:
            break
        }
    }

    static func defaultDestination(for kind: ReminderKind) -> PlatformRouter.Destination {
        switch kind {
        case .meal, .hydration, .sleep, .appointment, .move, .streak: .today
        case .prep, .grocery, .expiry: .nutrition
        case .workout: .training
        case .weighIn, .weeklyReport: .journey
        }
    }

    static func defaultRequest(for kind: ReminderKind) -> PlatformRouter.Request? {
        switch kind {
        case .weeklyReport: .weeklyReview
        case .hydration, .streak: .water
        case .sleep: .sleep
        default: nil
        }
    }

    /// Opens Sleep and starts the bedtime countdown. Quiet hours follow the sleep window, so
    /// their start and end are bedtime and wake.
    @MainActor
    private static func windDown(bedtime: ReminderTime, wake: ReminderTime, now: Date) {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .minute, value: -60, to: now) ?? now
        guard let bed = ReminderScheduler.nextOccurrence(of: bedtime, after: start, calendar: calendar),
              let up = ReminderScheduler.nextOccurrence(of: wake, after: bed, calendar: calendar) else { return }
        BedtimeActivityDriver.shared.start(bedtime: bed, wake: up)
        PlatformRouter.shared.open(.today, request: .sleep)
    }

    @MainActor
    private static func open(_ destination: PlatformRouter.Destination, request: PlatformRouter.Request? = nil) {
        PlatformRouter.shared.open(destination, request: request)
    }

    @MainActor
    private static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    @MainActor
    private static func queued() {
        PlatformRouter.shared.actionQueued()
    }
}
