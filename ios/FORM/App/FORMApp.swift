import SwiftUI
import SwiftData
import UIKit

@main
struct FORMApp: App {
    @State private var model: AppModel
    @State private var ai = AIServices()
    private let container: ModelContainer

    init() {
        let launch = LaunchOptions.current
        // The person's own store. Sample data lives in its own in-memory store (`AppModel`), so
        // rows an older version seeded here are removed. -demo runs keep this store in memory too.
        container = Store.container(inMemory: launch.demo)
        if !launch.demo { Store.clearDemo(in: container.mainContext) }
        let model = AppModel(launch: launch)
        model.personalContainer = container
        _model = State(initialValue: model)
        // Scrolling: the native elastic edges stay (pull to refresh needs them), with a glide that
        // slows a little sooner than `.fast` (0.99), so a fling reaches the end slower and its
        // spring back is smaller.
        UIScrollView.appearance().decelerationRate = UIScrollView.DecelerationRate(rawValue: 0.985)
        NotificationDelegate.activate()
        WatchBridge.shared.activate()
        MealPrepLiveActivity.update = { state in
            let driver = LiveMealPrepActivityDriver.shared
            let step = min(state.completedSteps + 1, max(state.totalSteps, 1))
            if driver.isRunning {
                driver.update(stepTitle: state.stepText, stepNumber: step, stepCount: state.totalSteps, timerEndsAt: state.stepEndsAt)
            } else {
                driver.start(sessionName: state.sessionTitle, stepTitle: state.stepText, stepNumber: step,
                             stepCount: state.totalSteps, timerEndsAt: state.stepEndsAt)
            }
        }
        MealPrepLiveActivity.end = { LiveMealPrepActivityDriver.shared.end() }
    }

    var body: some Scene {
        // The closure only builds `AppWindow` and reads no state that changes. SwiftUI can re-run
        // it on its async render thread, where Swift 6's main-actor check stopped the app at
        // launch when the splash finished and the content depended on it.
        WindowGroup {
            #if DEBUG
            // TEMPORARY: Live Activity gallery for screenshot checks. Not for commit.
            if let kind = LiveActivityGallery.requested {
                LiveActivityGalleryView(kind: kind)
            } else {
                AppWindow(model: model, ai: ai, container: container)
            }
            #else
            AppWindow(model: model, ai: ai, container: container)
            #endif
        }
        // A background refresh plans the smart nudges again with fresh steps and water.
        .backgroundTask(.appRefresh(SmartNudgeScheduler.refreshTaskID)) {
            SmartNudgeScheduler.scheduleRefresh()
            await SmartNudgeScheduler.replan()
        }
    }
}

/// The window's content: the root, the stores, the Health prompt and the launch splash.
private struct AppWindow: View {
    let model: AppModel
    let ai: AIServices
    let container: ModelContainer
    /// Lives as long as the window, so the splash shows on cold launch only.
    @State private var showSplash = !LaunchOptions.current.skipsSplash
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        RootView()
            .formPlatform()
            // Turning sample data on or off rebuilds every page on the matching store.
            .id(model.isDemo)
            .environment(model)
            .environment(ai)
            .modelContainer(model.sampleContainer ?? container)
            .task { await ai.start() }
            // Steps, sleep and workouts come from Apple Health: ask once the person is in the
            // app (onboarding may have been skipped, and updates add new data types).
            .task(id: model.hasCompletedOnboarding) {
                guard model.hasCompletedOnboarding, !model.isDemo, !model.launch.skipsSplash else { return }
                if await HealthKitService.shared.requestAuthorizationIfNeeded() { await model.refreshActivity() }
            }
            .overlay {
                if showSplash { SplashView { showSplash = false } }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active: SmartNudgeScheduler.replanSoon()
                case .background: SmartNudgeScheduler.scheduleRefresh()
                default: break
                }
            }
    }
}

/// Root swap: onboarding *replaces* the app's root, never a sheet over real content.
/// A theme change repaints in place (`Palette` is observed) under `ThemeStore`'s crossfade.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.hasCompletedOnboarding {
                MainTabView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else {
                OnboardingRootView { profile, demo in
                    withAnimation(Motion.resolve(.smooth(duration: 0.6), reduceMotion: reduceMotion)) {
                        model.completeOnboarding(with: profile, demo: demo)
                    }
                }
                .transition(.opacity)
            }
        }
        // Accent follows the surface: panelAccent by default, canvas views use `tone.accent` explicitly.
        .tint(Palette.panelAccent)
        // No uppercase anywhere: grouped Form/List section headers keep sentence case (inherited by every screen).
        .textCase(nil)
    }
}
