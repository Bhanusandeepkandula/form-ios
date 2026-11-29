import SwiftUI
import SwiftData

@main
struct FORMApp: App {
    @State private var model = AppModel()
    private let container: ModelContainer

    init() {
        let launch = LaunchOptions.current
        container = Store.container(inMemory: launch.demo)
        if launch.demo, !launch.showOnboarding {
            Store.seedDemo(in: container.mainContext)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(container)
                .tint(Palette.heroCanvas)
        }
    }
}

/// Root swap: onboarding *replaces* the app's root — never a sheet over real content.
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
    }
}
