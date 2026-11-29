import SwiftUI

/// Five tabs from the brief. On iOS 26+ the system tab bar is Liquid Glass automatically.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: TabID = .today

    enum TabID: String { case today, nutrition, training, journey, coach }

    var body: some View {
        TabView(selection: $selection) {
            Tab("today", systemImage: "sun.max", value: TabID.today) { TodayView() }
            Tab("nutrition", systemImage: "fork.knife", value: TabID.nutrition) { NutritionView() }
            Tab("training", systemImage: "figure.strengthtraining.traditional", value: TabID.training) { TrainingView() }
            Tab("journey", systemImage: "chart.line.downtrend.xyaxis", value: TabID.journey) { JourneyView() }
            Tab("coach", systemImage: "bubble.left.and.text.bubble.right", value: TabID.coach) { CoachView() }
        }
        .tint(Palette.heroCanvas)
        .onAppear {
            if let start = model.launch.startTab, let tab = TabID(rawValue: start) { selection = tab }
        }
        .task { await model.refreshActivity() }
    }
}

/// Banner that labels sample data everywhere it appears.
struct DemoBanner: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.isDemo {
            Label("sample data — not yours", systemImage: "eyeglasses")
                .textStyle(.label)
                .foregroundStyle(Palette.onHero)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Palette.onHero.opacity(0.16)))
                .accessibilityIdentifier("demo.banner")
        }
    }
}
