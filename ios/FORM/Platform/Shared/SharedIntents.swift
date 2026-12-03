import AppIntents
import Foundation
import WidgetKit
import FormCore

// Compiled into both the app and FORMWidgets: the widget's skip button runs this intent in the
// extension, Siri and Shortcuts run it in the app. Either way the skip is queued in the App
// Group and applied to the meal log exactly once by the app.

/// Lets the app hear about actions queued while it is running. Nil inside the extension.
@MainActor
enum PlatformActionBridge {
    static var onActionQueued: (@MainActor () -> Void)?
    /// Set by the app's platform host to route `formcoach://` links. A link that arrives before
    /// the host is up (a control cold-launching the app) waits in `pendingURL`.
    static var onOpenURL: (@MainActor (URL) -> Void)? {
        didSet {
            guard let onOpenURL, let url = pendingURL else { return }
            pendingURL = nil
            onOpenURL(url)
        }
    }
    private static var pendingURL: URL?

    static func notify() { onActionQueued?() }

    static func open(_ url: URL) {
        if let onOpenURL { onOpenURL(url) } else { pendingURL = url }
    }
}

struct LogMealSkippedIntent: AppIntent {
    static var title: LocalizedStringResource { "Skip next meal" }
    static var description: IntentDescription {
        IntentDescription("Marks your next planned meal as skipped. A skipped meal adds nothing to today.")
    }
    static var openAppWhenRun: Bool { false }

    /// The planned meal to skip. Empty means the next planned meal.
    @Parameter(title: "Meal")
    var mealID: String?

    init() {}

    init(mealID: UUID) {
        self.mealID = mealID.uuidString
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = SnapshotStore.shared
        let now = Date.now
        guard let snapshot = store.read(), snapshot.isCurrent(at: now, calendar: .current) else {
            return .result(dialog: "Open FORM to see today's meals.")
        }
        let requested = mealID.flatMap { UUID(uuidString: $0) }
        guard let meal = snapshot.upcomingMeals.first(where: { $0.id == (requested ?? snapshot.nextMeal?.id) }) else {
            return .result(dialog: "No planned meals left today.")
        }
        PendingActionStore.shared.enqueue(SnapshotPendingAction(kind: .skipMeal(mealID: meal.id), createdAt: now, origin: "intent"))
        try? store.write(snapshot.applyingSkip(mealID: meal.id, at: now))
        WidgetCenter.shared.reloadAllTimelines()
        PlatformActionBridge.notify()
        return .result(dialog: "Skipped \(meal.name). It adds nothing to today.")
    }
}

/// "Start walk" from Control Center, the Action button or Shortcuts. Opens FORM on Steps and
/// starts the walk there (the walk needs the app for live step counts).
/// "Log food in FORM", and the Log food control: opens Today's Food page with Log food
/// (fud-ai's Siri shortcut and widget).
struct LogFoodIntent: AppIntent {
    static var title: LocalizedStringResource { "Log food" }
    static var description: IntentDescription { IntentDescription("Opens FORM to log what you ate.") }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        PlatformActionBridge.open(FormLink.logFood)
        return .result()
    }
}

struct StartWalkIntent: AppIntent {
    static var title: LocalizedStringResource { "Start walk" }
    static var description: IntentDescription { IntentDescription("Opens FORM and starts a walk.") }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        PlatformActionBridge.open(FormLink.walk)
        return .result()
    }
}
