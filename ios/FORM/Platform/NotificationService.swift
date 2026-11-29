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
    /// The hydration reminder's "Add 250 ml" action. Not a `ReminderAction`, so it is matched first.
    static let addWaterAction = "form.water.add250"
    static let addWaterMl = 250.0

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
                                   actions: (kind == .hydration ? [addWaterNotificationAction] : [])
                                       + kind.actions.map { action(for: $0, kind: kind) },
                                   intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: "Reminder",
                                   options: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories))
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

    /// Logs a glass without opening the app. It changes a health record, so it asks for unlock.
    static var addWaterNotificationAction: UNNotificationAction {
        UNNotificationAction(identifier: addWaterAction, title: "Add 250 ml", options: [.authenticationRequired],
                             icon: UNNotificationActionIcon(systemImageName: "drop.fill"))
    }

    static func actionLabel(_ action: ReminderAction, kind: ReminderKind) -> (title: String, symbol: String) {
        switch (kind, action) {
        case (.meal, .log): ("Ate it", "checkmark")
        case (.weighIn, .log): ("Log", "scalemass")
        case (_, .log): ("Log", "plus")
        case (_, .skip): ("Skip", "forward")
        case (_, .snooze): ("Snooze", "clock.arrow.circlepath")
        case (.prep, .start): ("Start", "frying.pan")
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
        var added = 0
        for item in plan {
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
        content.threadIdentifier = "form.\(kind.rawValue)"
        content.interruptionLevel = interruptionLevel(for: kind)
        content.relevanceScore = Double(kind.priority) / 10
        content.userInfo = ["kind": kind.rawValue, "ruleID": ruleID, "targetID": targetID ?? ""]
        return content
    }

    /// Only the workout start window breaks through Focus (needs the Time Sensitive capability;
    /// without it iOS delivers it as active). Water is passive; everything else active.
    static func interruptionLevel(for kind: ReminderKind) -> UNNotificationInterruptionLevel {
        switch kind {
        case .workout: .timeSensitive
        case .hydration: .passive
        default: .active
        }
    }
}

/// Notification words: titles of four words or fewer, bodies on one line. Numbers appear only
/// when the person allowed details on the Lock Screen and the number belongs to that day.
enum NotificationCopy {
    static func text(for kind: ReminderKind, detail: String?, policy: ReminderPolicy, snapshot: WidgetSnapshot?,
                     fireDate: Date, calendar: Calendar) -> ReminderText {
        let base = ReminderCopy.text(for: kind, detail: detail, policy: policy)
        let shown = policy.showsDetailOnLockScreen ? detail?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let name = (shown?.isEmpty ?? true) ? nil : shown
        let sameDay = snapshot.map { calendar.isDate($0.day, inSameDayAs: fireDate) } ?? false
        // ReminderText has no public initialiser, so start from FormCore's copy and replace it.
        func make(_ title: String, _ body: String) -> ReminderText {
            var t = base
            t.title = title
            t.body = body
            return t
        }
        switch kind {
        case .meal:
            return make("Meal time", name.map { "\($0) is next" } ?? "Your next meal is planned")
        case .prep:
            return make("Prep time", name.map { "\($0) is ready to start" } ?? "Your prep is ready to start")
        case .hydration:
            return make("Water break", "Time for a glass of water")
        case .workout:
            if policy.showsDetailOnLockScreen, sameDay, let w = snapshot?.nextWorkout,
               let date = w.date, calendar.isDate(date, inSameDayAs: fireDate), let minutes = w.durationMinutes, minutes > 0 {
                return make("Workout time", "\(w.name), \(minutes) min")
            }
            return make("Workout time", name.map { "\($0) is ready" } ?? "Your session is ready")
        case .grocery:
            return make("Grocery list", "Your list is ready")
        case .weighIn:
            return policy.showsDetailOnLockScreen
                ? make("Weigh-in", "Same time as usual")
                : make("Check-in", "A quick check-in is ready")
        case .sleep:
            return make("Wind down", "Bedtime is coming up")
        case .expiry:
            return make("Use it soon", name.map { "\($0) needs using" } ?? "Something needs using soon")
        case .weeklyReport:
            return make("Your week", "Your review is ready")
        case .appointment:
            return base
        }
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
        [.banner, .list, .sound]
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

        if route.action == NotificationScheduler.addWaterAction {
            WaterShared.add(ml: NotificationScheduler.addWaterMl, origin: "notification", now: now)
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
        case (.weighIn, ReminderAction.log.rawValue):
            await open(.journey, request: .weighIn)
        case (.appointment, ReminderAction.reschedule.rawValue):
            await open(.today, request: .notificationSettings)
        case (_, ReminderAction.skip.rawValue), (_, ReminderAction.complete.rawValue):
            // Nothing to record: skipping a workout never schedules a make-up session.
            PendingActionStore.shared.enqueue(SnapshotPendingAction(kind: .completeReminder(ruleID: route.ruleID), createdAt: now, origin: "notification"))
        case (_, UNNotificationDefaultActionIdentifier):
            await open(defaultDestination(for: kind), request: kind == .weeklyReport ? .weeklyReview : nil)
        default:
            break
        }
    }

    static func defaultDestination(for kind: ReminderKind) -> PlatformRouter.Destination {
        switch kind {
        case .meal, .hydration, .sleep, .appointment: .today
        case .prep, .grocery, .expiry: .nutrition
        case .workout: .training
        case .weighIn, .weeklyReport: .journey
        }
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
