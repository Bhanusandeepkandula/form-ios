import Foundation
import Observation
import FormCore

/// App-wide state. Business state only, views own presentation.
@MainActor
@Observable
final class AppModel {
    private(set) var profile: Profile?
    private(set) var isDemo: Bool
    var stepsWeek: [DatedValue] = []

    let launch: LaunchOptions
    let health = HealthKitService.shared
    private let store: ProfileStore

    init(launch: LaunchOptions = .current, store: ProfileStore = .live) {
        self.launch = launch
        self.store = store
        self.isDemo = launch.demo
        if launch.resetOnboarding { store.delete() }
        if launch.demo, !launch.showOnboarding {
            profile = .demo
        } else if !launch.showOnboarding {
            profile = store.load()
        }
    }

    var hasCompletedOnboarding: Bool { profile != nil }
    var plan: EnergyPlan? { profile.map { EnergyPlanner.make($0.planInput) } }

    func completeOnboarding(with profile: Profile, demo: Bool) {
        isDemo = demo
        if !demo { try? store.save(profile) }
        self.profile = profile
    }

    func update(_ change: (inout Profile) -> Void) {
        guard var p = profile else { return }
        change(&p)
        if !isDemo { try? store.save(p) }
        profile = p
    }

    func resetEverything() {
        store.delete()
        profile = nil
        isDemo = false
    }

    func refreshActivity() async {
        if isDemo {
            stepsWeek = DemoSeries.weekSteps(calendar: .current)
            return
        }
        stepsWeek = await health.dailySteps()
    }
}

/// Launch arguments used by UI tests and screenshot runs.
struct LaunchOptions: Sendable {
    var demo = false
    var showOnboarding = false
    var resetOnboarding = false
    var startTab: String?
    /// Any argument a UI test or screenshot run passes: those launches skip the splash.
    var skipsSplash = false

    static var current: LaunchOptions {
        let args = ProcessInfo.processInfo.arguments
        var o = LaunchOptions()
        o.demo = args.contains("-demo")
        o.showOnboarding = args.contains("-showOnboarding")
        o.resetOnboarding = args.contains("-resetOnboarding")
        o.skipsSplash = args.contains { testArguments.contains($0) }
        if let i = args.firstIndex(of: "-tab"), args.indices.contains(i + 1) { o.startTab = args[i + 1] }
        return o
    }

    // Every UI test also passes -AppleLanguages, so this catches the plain launches too.
    private static let testArguments: Set<String> = [
        "-demo", "-showOnboarding", "-resetOnboarding", "-tab", "-resetAIConsent",
        "-resetCoachSession", "-seedOpenAIKey", "-stubOpenAI", "-AppleLanguages",
    ]
}
