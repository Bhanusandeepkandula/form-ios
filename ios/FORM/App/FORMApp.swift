import SwiftUI
import SwiftData
import UIKit

@main
struct FORMApp: App {
    @State private var model = AppModel()
    @State private var ai = AIServices()
    /// App-level state lives for the process, so the splash shows on cold launch only.
    @State private var showSplash = !LaunchOptions.current.skipsSplash
    private let container: ModelContainer

    init() {
        let launch = LaunchOptions.current
        container = Store.container(inMemory: launch.demo)
        if launch.demo, !launch.showOnboarding {
            Store.seedDemo(in: container.mainContext)
        }
        // Scrolling: no rubber-band stretch at the edges, and a quicker, tighter glide.
        UIScrollView.appearance().bounces = false
        UIScrollView.appearance().decelerationRate = .fast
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
        WindowGroup {
            RootView()
                .formPlatform()
                .environment(model)
                .environment(ai)
                .modelContainer(container)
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
        }
    }
}

/// Root swap: onboarding *replaces* the app's root, never a sheet over real content.
/// A theme change repaints in place (`Palette` is observed) under `ThemeStore`'s crossfade.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.hasCompletedOnboarding {
                MainTabView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else {
                OnboardingRootView { profile, demo in
                    if demo { Store.seedDemo(in: context) }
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
