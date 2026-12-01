import SwiftUI
import SwiftData
import UIKit
import Combine
import WidgetKit
import FormCore

/// Keeps the App Group in step with the app: applies actions queued by widgets, Siri and
/// notifications, and writes the widget snapshot after data changes.
@MainActor
enum PlatformSync {
    /// Steps, distance, exercise and sleep as last reported by their trackers. Steps fall back
    /// to `AppModel.stepsWeek`; anything unreported stays nil and widgets show a dash.
    private(set) static var trackers = SnapshotTrackers()
    /// When `trackers` was last reported, so yesterday's numbers never show as today's.
    private static var trackersReportedAt: Date?

    /// For tracker pages: report what you know, then the platform host rewrites the snapshot.
    /// `PlatformSync.updateTrackers { $0.sleepMinutesLastNight = 431 }`
    static func updateTrackers(_ change: (inout SnapshotTrackers) -> Void) {
        let before = trackers
        change(&trackers)
        trackersReportedAt = .now
        if trackers != before { PlatformRouter.shared.actionQueued() }
    }

    /// Applies queued actions exactly once. Returns true when a record changed.
    @discardableResult
    static func applyPendingActions(in context: ModelContext, isDemo: Bool) -> Bool {
        let water = applyPendingWater(in: context, isDemo: isDemo)
        let store = PendingActionStore.shared
        guard !store.peek().pending.isEmpty else { return water }
        var applied: [UUID] = []
        store.update { queue in
            applied = queue.drain { action in apply(action, in: context, isDemo: isDemo) }
        }
        return water || !applied.isEmpty
    }

    /// Drinks added by the widget, Siri or a notification become one `WaterLog` each, with the
    /// queued id, so a replay never doubles a glass.
    @discardableResult
    static func applyPendingWater(in context: ModelContext, isDemo: Bool) -> Bool {
        let store = WaterQueueStore.shared
        guard !store.peek().pending.isEmpty else { return false }
        var applied: [UUID] = []
        store.update { queue in
            applied = queue.drain { add in
                let id = add.id
                var descriptor = FetchDescriptor<WaterLog>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                if let count = try? context.fetchCount(descriptor), count > 0 { return true }
                context.insert(WaterLog(id: id, date: add.date, ml: add.ml, isDemo: isDemo))
                guard save(context) else { return false }
                // Same Health write as WaterActions.add, keyed by the queued id so undo finds it.
                if !isDemo {
                    let (ml, date) = (add.ml, add.date)
                    Task { await HealthKitService.shared.saveWater(ml: ml, at: date, id: id) }
                }
                return true
            }
        }
        return !applied.isEmpty
    }

    private static func apply(_ action: SnapshotPendingAction, in context: ModelContext, isDemo: Bool) -> Bool {
        switch action.kind {
        case .skipMeal(let id):
            return setMeal(id, to: .skipped, in: context)
        case .eatMealAsPlanned(let id):
            return setMeal(id, to: .eaten, in: context)
        case .logWeight(let kg, let date):
            context.insert(WeightLog(date: date, kg: kg, source: isDemo ? .demo : .manual))
            return save(context)
        case .completeReminder:
            return true
        }
    }

    /// Only a still-planned meal changes. If the user already logged it in the app, that wins.
    private static func setMeal(_ id: UUID, to status: MealEntry.Status, in context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<MealLog>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let meal = try? context.fetch(descriptor).first else { return true }
        guard meal.status == .planned else { return true }
        meal.status = status
        return save(context)
    }

    private static func save(_ context: ModelContext) -> Bool {
        do { try context.save(); return true } catch { return false }
    }

    /// Rebuilds the snapshot from SwiftData and the plan. Reloads widgets only when it changed.
    static func writeSnapshot(context: ModelContext, model: AppModel, settings: ReminderSettings?, now: Date = .now,
                              trackers reported: SnapshotTrackers? = nil) {
        if let reported {
            trackers = reported
            trackersReportedAt = now
        }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let since = calendar.date(byAdding: .day, value: -60, to: start) else { return }
        defer {
            WatchBridge.shared.pushFromSharedStores(now: now)
            // Smart nudges follow the numbers just written.
            SmartNudgeScheduler.replanSoon()
        }
        let meals = (try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= start && $0.day < end }))) ?? []
        writeNudgeHints(context: context, isDemo: model.isDemo, since: since, now: now, calendar: calendar)
        let weightDescriptor = FetchDescriptor<WeightLog>(predicate: #Predicate { $0.date >= since && $0.supersededBy == nil },
                                                          sortBy: [SortDescriptor(\.date)])
        let weights = (try? context.fetch(weightDescriptor)) ?? []
        let plan = model.plan
        let milestone = plan?.milestones.first { $0.percent == model.profile?.milestonePercent } ?? plan?.milestones.first
        let weekTrackers = widgetTrackers(context: context, model: model, now: now, calendar: calendar)

        let snapshot = SnapshotBuilder.make(
            meals: meals.map { (entry: $0.entry, slot: $0.slot) },
            calorieTarget: plan?.calories, proteinTarget: plan?.protein,
            weights: weights.map { DatedValue(date: $0.date, value: $0.kg) },
            startWeightKg: model.profile?.weightKg, milestone: milestone,
            nextWorkout: PlatformRouter.shared.nextWorkout,
            prefersMetric: model.profile?.prefersMetric ?? true,
            showsDetailOnLockScreen: settings?.policy.showsDetailOnLockScreen ?? false,
            isDemo: model.isDemo, trackers: weekTrackers, now: now, calendar: calendar)

        let waterChanged = writeWaterSnapshot(context: context, model: model, settings: settings,
                                              latestWeightKg: weights.last?.kg, now: now)

        let store = SnapshotStore.shared
        if var old = store.read() {
            old.generatedAt = snapshot.generatedAt
            if old == snapshot {
                if waterChanged { WidgetCenter.shared.reloadAllTimelines() }
                return
            }
        }
        try? store.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Meal log times, a high protein recipe and today's last workout for the smart nudges.
    private static func writeNudgeHints(context: ModelContext, isDemo: Bool, since: Date, now: Date, calendar: Calendar) {
        let eaten = MealEntry.Status.eaten.rawValue
        let logged = ((try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= since && $0.statusRaw == eaten && $0.isDemo == isDemo }))) ?? [])
            .map(\.updatedAt)
        var recipes = FetchDescriptor<UserRecipe>(predicate: #Predicate { $0.isDemo == isDemo }, sortBy: [SortDescriptor(\.proteinG, order: .reverse)])
        recipes.fetchLimit = 1
        let recipe = (try? context.fetch(recipes))?.first
        let start = calendar.startOfDay(for: now)
        let sessions = FetchDescriptor<WorkoutSessionRecord>(predicate: #Predicate { $0.startedAt >= start && $0.isDemo == isDemo })
        let last = ((try? context.fetch(sessions)) ?? []).filter { $0.endedAt != nil }.max { $0.endedAt! < $1.endedAt! }
        SmartNudgeScheduler.saveHints(.init(
            usualLunchMinutes: SmartNudgeScheduler.usualMinutes(logged, within: 11 * 60...15 * 60, calendar: calendar),
            usualDinnerMinutes: SmartNudgeScheduler.usualMinutes(logged, within: 17 * 60...22 * 60, calendar: calendar),
            lastMealLoggedAt: logged.filter { calendar.isDate($0, inSameDayAs: now) }.max(),
            recipeName: recipe?.name, recipeProteinG: recipe?.proteinG,
            activityName: last?.title,
            activityMinutes: last.flatMap { s in s.endedAt.map { Int(($0.timeIntervalSince(s.startedAt) - s.pausedSeconds) / 60) } },
            activityEndedAt: last?.endedAt))
    }

    /// Reported trackers plus what the app can see itself: steps from Health, and the week's
    /// water and eaten energy from the logs. Planned meals never count.
    private static func widgetTrackers(context: ModelContext, model: AppModel, now: Date, calendar: Calendar) -> SnapshotTrackers {
        var t = trackers
        if let reportedAt = trackersReportedAt, !calendar.isDate(reportedAt, inSameDayAs: now) {
            // Keep goals and the dated week; today's values start unknown.
            t = SnapshotTrackers(stepGoal: t.stepGoal, exerciseGoalMinutes: t.exerciseGoalMinutes,
                                 sleepGoalMinutes: t.sleepGoalMinutes, week: t.week)
        }
        let today = calendar.startOfDay(for: now)
        guard let since = calendar.date(byAdding: .day, value: -6, to: today) else { return t }
        let demo = model.isDemo
        let water = (try? context.fetch(FetchDescriptor<WaterLog>(predicate: #Predicate { $0.date >= since && $0.isDemo == demo }))) ?? []
        let meals = (try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= since }))) ?? []
        let kcal = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.day) }.compactMap { day, logs -> DatedValue? in
            let entries = logs.map(\.entry).filter { $0.status == .eaten }
            return entries.isEmpty ? nil : DatedValue(date: day, value: DayLedger(entries: entries).eatenKcal)
        }
        let steps = model.stepsWeek.filter { $0.date >= since }
        if t.steps == nil { t.steps = steps.last { calendar.isDate($0.date, inSameDayAs: now) }?.value }
        if t.stepGoal == nil { t.stepGoal = StepGoal.current }
        t.week = SnapshotTrackers.week(endingAt: now, calendar: calendar, steps: steps,
                                       waterMl: water.map { DatedValue(date: $0.date, value: $0.ml) }, kcal: kcal,
                                       exerciseMinutes: t.series(\.exerciseMinutes), sleepMinutes: t.series(\.sleepMinutes))
        return t
    }

    /// Today's water for the water widgets. Drinks still in the queue are counted, so a write
    /// before the queue drains never takes a glass back off the widget. Returns true when it changed.
    @discardableResult
    static func writeWaterSnapshot(context: ModelContext, model: AppModel, settings: ReminderSettings?,
                                   latestWeightKg: Double?, now: Date = .now) -> Bool {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let since = calendar.date(byAdding: .day, value: -60, to: start) else { return false }
        defer { WatchBridge.shared.pushFromSharedStores(now: now) }
        let demo = model.isDemo
        let descriptor = FetchDescriptor<WaterLog>(predicate: #Predicate { $0.date >= since && $0.date < end && $0.isDemo == demo })
        let entries = ((try? context.fetch(descriptor)) ?? []).map { DatedValue(date: $0.date, value: $0.ml) }
        let sessions = FetchDescriptor<WorkoutSessionRecord>(predicate: #Predicate { $0.startedAt >= start && $0.startedAt < end && $0.isDemo == demo })
        let trained = WaterGoal.isTrainingDay(sessionStatuses: ((try? context.fetch(sessions)) ?? []).map(\.statusRaw),
                                              nextWorkoutDate: PlatformRouter.shared.nextWorkout?.date, now: now, calendar: calendar)
        let weight = latestWeightKg ?? model.profile?.weightKg
        let goal = WaterGoal.goal(weightKg: weight, isTrainingDay: trained)
        let pending = WaterQueueStore.shared.peek().pendingMl(on: now, calendar: calendar)
        let consumed = Hydration.total(entries, on: now, calendar: calendar) + pending
        let streak = Hydration.streak(entries, goalMl: WaterGoal.goal(weightKg: weight, isTrainingDay: false),
                                      asOf: now, calendar: calendar)
        let snapshot = WaterSnapshot(day: start, consumedMl: consumed, goalMl: goal, currentStreak: streak.current,
                                     lastAddedAt: entries.map(\.date).filter { $0 >= start }.max(), isDemo: demo,
                                     showsDetailOnLockScreen: settings?.policy.showsDetailOnLockScreen ?? false,
                                     generatedAt: now)
        let store = WaterSnapshotStore.shared
        if var old = store.read() {
            old.generatedAt = snapshot.generatedAt
            if old == snapshot { return false }
        }
        try? store.write(snapshot)
        // Goal reached: tonight's "streak check" has nothing left to say.
        if consumed >= goal { NotificationScheduler.cancelStreakNudge() }
        return true
    }

    /// For "Delete all my data": removes everything FORM put outside the SwiftData store.
    static func eraseShared() {
        SnapshotStore.shared.delete()
        WaterSnapshotStore.shared.delete()
        WaterQueueStore.shared.delete()
        PendingActionStore.shared.update { $0 = SnapshotActionQueue() }
        ReminderSettingsStore.live.delete()
        // Tracked nights and any kept sound clips (Application Support/Night).
        NightStore.deleteAll()
        // Every coach chat, both coaches (Application Support/CoachChats).
        CoachChatStore.eraseAll()
        NotificationScheduler.removeAll()
        WidgetCenter.shared.reloadAllTimelines()
        Task { await LiveWorkoutActivityDriver.shared.endAll() }
        Task { await LiveMealPrepActivityDriver.shared.endAll() }
        Task { await WalkActivityDriver.shared.endAll() }
        Task { await BedtimeActivityDriver.shared.endAll() }
        Task { await NightActivityDriver.shared.endAll() }
        trackers = SnapshotTrackers()
        trackersReportedAt = nil
        WatchBridge.shared.pushFromSharedStores()
    }

    static func rescheduleReminders() {
        guard let settings = ReminderSettingsStore.live.load(), settings.hasEnabledRules else { return }
        Task { await NotificationScheduler.reschedule(settings) }
    }
}

/// Wraps the app's root: deep links, notification routing, queue draining, snapshot writes and
/// reminder rescheduling on time zone or clock changes. Attach once with `.formPlatform()`.
struct PlatformHost<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var todaysMeals: [MealLog]
    @Query private var recentWeights: [WeightLog]
    @Query private var todaysWater: [WaterLog]
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
        let start = Calendar.current.startOfDay(for: .now)
        let since = Calendar.current.date(byAdding: .day, value: -60, to: start) ?? start
        _todaysMeals = Query(filter: #Predicate<MealLog> { $0.day >= start }, sort: \MealLog.slot)
        _recentWeights = Query(filter: #Predicate<WeightLog> { $0.date >= since }, sort: \WeightLog.date)
        _todaysWater = Query(filter: #Predicate<WaterLog> { $0.date >= start }, sort: \WaterLog.date)
    }

    var body: some View {
        content
            // Training reads this to drive the workout Live Activity.
            .environment(\.workoutActivityDriver, LiveWorkoutActivityDriver.shared)
            .onOpenURL { url in _ = PlatformRouter.shared.handle(url: url) }
            .task { activate() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refresh(reschedule: true) }
            }
            .onChange(of: PlatformRouter.shared.queuedActionCount) { _, _ in refresh(reschedule: false) }
            .task(id: signature) {
                // Debounce bursts of edits into one snapshot write.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                PlatformSync.writeSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load())
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                PlatformSync.rescheduleReminders()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                refresh(reschedule: true)
            }
    }

    private var signature: Int {
        var h = Hasher()
        for m in todaysMeals {
            h.combine(m.id); h.combine(m.statusRaw); h.combine(m.kcal); h.combine(m.proteinG)
        }
        for w in recentWeights where w.supersededBy == nil {
            h.combine(w.id); h.combine(w.kg)
        }
        for w in todaysWater {
            h.combine(w.id); h.combine(w.ml)
        }
        h.combine(model.isDemo)
        h.combine(model.profile?.milestonePercent)
        h.combine(model.plan?.calories?.lower)
        h.combine(model.plan?.protein?.lower)
        h.combine(PlatformRouter.shared.nextWorkout?.name)
        return h.finalize()
    }

    private func activate() {
        NotificationDelegate.activate()
        PlatformActionBridge.onActionQueued = { PlatformRouter.shared.actionQueued() }
        PlatformActionBridge.onOpenURL = { _ = PlatformRouter.shared.handle(url: $0) }
        refresh(reschedule: true)
    }

    private func refresh(reschedule: Bool) {
        PlatformSync.applyPendingActions(in: context, isDemo: model.isDemo)
        let todaySteps = model.stepsWeek.last { Calendar.current.isDateInToday($0.date) }?.value
        WatchBridge.shared.setSteps(todaySteps)
        PlatformSync.writeSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load())
        if reschedule { PlatformSync.rescheduleReminders() }
    }
}

extension View {
    /// Attach once to the app's root view, inside `.environment(model)` and `.modelContainer(_:)`.
    func formPlatform() -> some View {
        PlatformHost { self }
    }
}
