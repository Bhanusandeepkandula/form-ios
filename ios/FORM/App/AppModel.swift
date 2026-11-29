import Foundation
import Observation
import SwiftData
import FormCore

/// App-wide state. Business state only, views own presentation.
@MainActor
@Observable
final class AppModel {
    private(set) var profile: Profile?
    /// Sample mode: every page reads two months of labelled sample data from its own in-memory
    /// store (`sampleContainer`) and sample Health series; the person's own records stay untouched
    /// in the on-disk store and come back when it is turned off.
    private(set) var isDemo: Bool
    /// The profile itself is the sample one (the -demo launch, or trying FORM with sample data in
    /// onboarding). Otherwise sample mode keeps the person's own profile and saves its changes.
    private(set) var usesSampleProfile = false
    /// Sample mode's store, seeded once when sample mode starts. nil while it is off.
    private(set) var sampleContainer: ModelContainer?
    /// The person's own store, set by the app at launch, for work that must reach it even in
    /// sample mode (deleting all data).
    @ObservationIgnored var personalContainer: ModelContainer?
    var personalContext: ModelContext? { personalContainer?.mainContext }
    var stepsWeek: [DatedValue] = []

    let launch: LaunchOptions
    let health = HealthKitService.shared
    private let store: ProfileStore
    private let defaults: UserDefaults

    /// The You > Settings switch, remembered across launches.
    static let sampleDataKey = "form.sampleData.enabled"

    init(launch: LaunchOptions = .current, store: ProfileStore = .live, defaults: UserDefaults = .standard) {
        self.launch = launch
        self.store = store
        self.defaults = defaults
        self.isDemo = false
        if launch.resetOnboarding { store.delete() }
        if launch.demo, !launch.showOnboarding {
            profile = .demo
            usesSampleProfile = true
        } else if !launch.showOnboarding {
            profile = store.load()
        }
        // -demo always runs on sample data (UI tests); otherwise the switch, once there's a profile.
        let remembered = !launch.showOnboarding && !launch.resetOnboarding && profile != nil
            && defaults.bool(forKey: Self.sampleDataKey)
        if launch.demo || remembered { openSampleData() }
    }

    var hasCompletedOnboarding: Bool { profile != nil }
    var plan: EnergyPlan? { profile.map { EnergyPlanner.make($0.planInput) } }

    func completeOnboarding(with profile: Profile, demo: Bool) {
        usesSampleProfile = demo
        if !demo { try? store.save(profile) }
        self.profile = profile
        if demo { openSampleData() } else { closeSampleData() }
    }

    /// Turns sample data on or off at once (no relaunch) and remembers the choice. Off: the sample
    /// store and its files are removed and the person's own data shows again; with the sample
    /// profile, the saved profile (or onboarding) comes back.
    func setSampleData(_ on: Bool) {
        guard on != isDemo else { return }
        if on {
            openSampleData()
        } else {
            closeSampleData()
            if usesSampleProfile {
                usesSampleProfile = false
                profile = store.load()
            }
        }
        if !launch.demo { defaults.set(on, forKey: Self.sampleDataKey) }
    }

    func update(_ change: (inout Profile) -> Void) {
        guard var p = profile else { return }
        change(&p)
        if !usesSampleProfile { try? store.save(p) }
        profile = p
    }

    func resetEverything() {
        store.delete()
        closeSampleData()
        profile = nil
        usesSampleProfile = false
        defaults.removeObject(forKey: Self.sampleDataKey)
    }

    func refreshActivity() async {
        if isDemo {
            stepsWeek = Self.sampleWeek()
            return
        }
        let steps = await health.dailySteps()
        // Sample data may have been turned on while Health answered: keep the sample week.
        if !isDemo { stepsWeek = steps }
    }

    // MARK: Sample data

    /// A fresh in-memory store seeded around the profile, relative to today. Night files go to
    /// their own sample folder. The container is in place before `isDemo` flips, so no page ever
    /// reads the person's store in sample mode.
    private func openSampleData(now: Date = .now) {
        guard sampleContainer == nil else { isDemo = true; return }
        NightStore.usesSampleFolder = true
        NightStore.deleteAll() // leftovers from a run that ended without turning it off
        let container = Store.container(inMemory: true, name: "sample")
        Store.seedDemo(in: container.mainContext, now: now, basis: SampleBasis(profile: profile))
        sampleContainer = container
        stepsWeek = Self.sampleWeek(now: now)
        isDemo = true
    }

    /// Drops the sample store, so every sample record goes with it, and deletes the files sample
    /// records pointed to (recipe and progress photos, tracked nights). Rows are not deleted one
    /// by one: pages still on screen may hold them until they rebuild. The person's own store was
    /// never touched.
    private func closeSampleData() {
        guard isDemo || sampleContainer != nil else { return }
        if let context = sampleContainer?.mainContext { Store.removeSampleFiles(in: context) }
        isDemo = false
        sampleContainer = nil
        stepsWeek = []
        NightStore.deleteAll()
        NightStore.usesSampleFolder = false
    }

    private static func sampleWeek(now: Date = .now) -> [DatedValue] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        return SampleActivity.steps(from: start, through: now, calendar: calendar)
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
