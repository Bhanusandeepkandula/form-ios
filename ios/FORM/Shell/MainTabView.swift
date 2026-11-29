import SwiftUI

/// The native tab bar: Today, Overview, Recipes and You, with filled symbols. Coach is the round
/// button detached at the trailing side of the bar on iOS 26 (a `.search` role tab with its own
/// title and symbol; nothing is searchable, so selecting it just shows the Coach screen). Before
/// iOS 26 Coach is a normal fifth tab. The system bar sets the bottom safe area, so screens add no
/// padding for it and the Coach composer sits above it (or above the keyboard).
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @SceneStorage("form.tab") private var selection: TabID = .today
    @State private var trackers = TrackerSelection()

    enum TabID: String, CaseIterable { case today, overview, recipes, coach, you }

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Today", systemImage: TabID.today.symbol, value: TabID.today) {
                TodayView()
            }
            Tab("Overview", systemImage: TabID.overview.symbol, value: TabID.overview) {
                NavigationStack { OverviewView(onAskCoach: { selection = .coach }) }
            }
            Tab("Recipes", systemImage: TabID.recipes.symbol, value: TabID.recipes) {
                RecipesTab()
            }
            Tab("You", systemImage: TabID.you.symbol, value: TabID.you) {
                YouView()
            }
            Tab("Coach", systemImage: TabID.coach.symbol, value: TabID.coach, role: Self.coachRole) {
                CoachView(host: .live(model: model, context: context))
            }
        }
        .tint(Palette.panelAccent)
        .environment(trackers)
        .onAppear {
            if let start = model.launch.startTab { route(start) }
        }
        .task { await model.refreshActivity() }
        .onChange(of: PlatformRouter.shared.destination, initial: true) { _, _ in
            if let destination = PlatformRouter.shared.consumeDestination() { route(destination.rawValue) }
        }
    }

    /// The person's tab taps: one selection haptic per change. Programmatic routing sets
    /// `selection` directly and plays nothing.
    private var tabSelection: Binding<TabID> {
        Binding(
            get: { selection },
            set: { tab in
                guard tab != selection else { return }
                Haptics.selection()
                selection = tab
            }
        )
    }

    /// iOS 26 detaches a `.search` tab into a round button beside the bar. Earlier systems get a
    /// plain tab.
    private static var coachRole: TabRole? {
        if #available(iOS 26.0, *) { return .search }
        return nil
    }

    /// Deep links and `-tab` launch arguments. v3 tab names map onto their v4 homes.
    /// Requests (`PlatformRouter.request`) stay queued for the destination screen to consume.
    private func route(_ name: String) {
        switch name {
        case "today":
            selection = .today
            switch PlatformRouter.shared.request {
            case .water?: trackers.current = .water
            case .sleep?: trackers.current = .sleep
            default: trackers.current = .steps
            }
        case "water": selection = .today; trackers.current = .water
        case "nutrition", "food": selection = .today; trackers.current = .food
        case "training", "exercise": selection = .today; trackers.current = .exercise
        case "sleep": selection = .today; trackers.current = .sleep
        case "overview": selection = .overview
        case "recipes": selection = .recipes
        case "journey", "you": selection = .you
        case "coach": selection = .coach
        default: break
        }
    }
}

extension MainTabView.TabID {
    /// Filled symbols (SF Symbols 6).
    var symbol: String {
        switch self {
        // One family: solid glyphs of similar weight, each saying what the tab is for.
        case .today: "figure.walk"
        case .overview: "chart.pie.fill"
        case .recipes: "fork.knife"
        case .coach: "sparkles"
        case .you: "person.fill"
        }
    }
}
