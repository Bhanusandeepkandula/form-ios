import SwiftUI

/// Four tabs (V4_BRIEF §1, plus Recipes at the owner's request). On iOS 26+ the system tab bar
/// is Liquid Glass automatically.
/// The tab bar is tinted with the panel accent locally; nothing app-wide uses the canvas accent.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @SceneStorage("form.tab") private var selection: TabID = .today
    @State private var trackers = TrackerSelection()

    enum TabID: String { case today, recipes, coach, you }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: TabID.today) { TodayView() }
            Tab("Recipes", systemImage: "book.closed", value: TabID.recipes) { RecipesTab() }
            Tab("Coach", systemImage: "sparkles", value: TabID.coach) { CoachView(host: .live(model: model, context: context)) }
            Tab("You", systemImage: "person.crop.circle", value: TabID.you) { YouView() }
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
        case "recipes": selection = .recipes
        case "journey", "you": selection = .you
        case "coach": selection = .coach
        default: break
        }
    }
}
