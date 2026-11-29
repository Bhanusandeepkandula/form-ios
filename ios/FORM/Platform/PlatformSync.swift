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
    /// Applies queued actions exactly once. Returns true when a record changed.
    @discardableResult
    static func applyPendingActions(in context: ModelContext, isDemo: Bool) -> Bool {
        let store = PendingActionStore.shared
        guard !store.peek().pending.isEmpty else { return false }
        var applied: [UUID] = []
        store.update { queue in
            applied = queue.drain { action in apply(action, in: context, isDemo: isDemo) }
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
    static func writeSnapshot(context: ModelContext, model: AppModel, settings: ReminderSettings?, now: Date = .now) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let since = calendar.date(byAdding: .day, value: -60, to: start) else { return }
        let meals = (try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= start && $0.day < end }))) ?? []
        let weightDescriptor = FetchDescriptor<WeightLog>(predicate: #Predicate { $0.date >= since && $0.supersededBy == nil },
                                                          sortBy: [SortDescriptor(\.date)])
        let weights = (try? context.fetch(weightDescriptor)) ?? []
        let plan = model.plan
        let milestone = plan?.milestones.first { $0.percent == model.profile?.milestonePercent } ?? plan?.milestones.first

        let snapshot = SnapshotBuilder.make(
            meals: meals.map { (entry: $0.entry, slot: $0.slot) },
            calorieTarget: plan?.calories, proteinTarget: plan?.protein,
            weights: weights.map { DatedValue(date: $0.date, value: $0.kg) },
            startWeightKg: model.profile?.weightKg, milestone: milestone,
            nextWorkout: PlatformRouter.shared.nextWorkout,
            prefersMetric: model.profile?.prefersMetric ?? true,
            showsDetailOnLockScreen: settings?.policy.showsDetailOnLockScreen ?? false,
            isDemo: model.isDemo, now: now, calendar: calendar)

        let store = SnapshotStore.shared
        if var old = store.read() {
            old.generatedAt = snapshot.generatedAt
            if old == snapshot { return }
        }
        try? store.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// For "Delete all my data": removes everything FORM put outside the SwiftData store.
    static func eraseShared() {
        SnapshotStore.shared.delete()
        PendingActionStore.shared.update { $0 = SnapshotActionQueue() }
        ReminderSettingsStore.live.delete()
        NotificationScheduler.removeAll()
        WidgetCenter.shared.reloadAllTimelines()
        Task { await LiveWorkoutActivityDriver.shared.endAll() }
        Task { await LiveMealPrepActivityDriver.shared.endAll() }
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
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
        let start = Calendar.current.startOfDay(for: .now)
        let since = Calendar.current.date(byAdding: .day, value: -60, to: start) ?? start
        _todaysMeals = Query(filter: #Predicate<MealLog> { $0.day >= start }, sort: \MealLog.slot)
        _recentWeights = Query(filter: #Predicate<WeightLog> { $0.date >= since }, sort: \WeightLog.date)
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
        refresh(reschedule: true)
    }

    private func refresh(reschedule: Bool) {
        PlatformSync.applyPendingActions(in: context, isDemo: model.isDemo)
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
