import SwiftUI

/// Five tabs from the brief. On iOS 26+ the system tab bar is Liquid Glass automatically.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var selection: TabID = .today

    enum TabID: String { case today, nutrition, training, journey, coach }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: TabID.today) { TodayView() }
            Tab("Nutrition", systemImage: "fork.knife", value: TabID.nutrition) { NutritionHomeView() }
            Tab("Training", systemImage: "figure.strengthtraining.traditional", value: TabID.training) { TrainingHomeView() }
            Tab("Journey", systemImage: "chart.line.downtrend.xyaxis", value: TabID.journey) { JourneyView() }
            Tab("Coach", systemImage: "bubble.left.and.text.bubble.right", value: TabID.coach) { CoachView(host: .live(model: model, context: context)) }
        }
        .tint(Palette.volt)
        .onAppear {
            if let start = model.launch.startTab, let tab = TabID(rawValue: start) { selection = tab }
        }
        .task { await model.refreshActivity() }
        .onChange(of: PlatformRouter.shared.destination, initial: true) { _, _ in
            if let destination = PlatformRouter.shared.consumeDestination(), let tab = TabID(rawValue: destination.rawValue) {
                selection = tab
            }
        }
    }
}
