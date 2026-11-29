import SwiftUI
import UIKit

/// Five tabs: Today, Overview, Recipes, Coach, You. The system `TabView` keeps selection, state
/// restoration and deep links; its bar is hidden and a floating glass pill (GO Club style,
/// icons only) is drawn instead. The tab tint is local; nothing app-wide uses the canvas accent.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @SceneStorage("form.tab") private var selection: TabID = .today
    @State private var trackers = TrackerSelection()
    @State private var keyboardShown = false

    enum TabID: String, CaseIterable { case today, overview, recipes, coach, you }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: TabID.today.symbol, value: TabID.today) {
                TodayView().toolbar(.hidden, for: .tabBar)
            }
            Tab("Overview", systemImage: TabID.overview.symbol, value: TabID.overview) {
                NavigationStack { OverviewView(onAskCoach: { selection = .coach }) }
                    .toolbar(.hidden, for: .tabBar)
            }
            Tab("Recipes", systemImage: TabID.recipes.symbol, value: TabID.recipes) {
                RecipesTab().toolbar(.hidden, for: .tabBar)
            }
            Tab("Coach", systemImage: TabID.coach.symbol, value: TabID.coach) {
                CoachView(host: .live(model: model, context: context)).toolbar(.hidden, for: .tabBar)
            }
            Tab("You", systemImage: TabID.you.symbol, value: TabID.you) {
                YouView().toolbar(.hidden, for: .tabBar)
            }
        }
        .tint(Palette.panelAccent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !keyboardShown {
                FloatingTabBar(selection: $selection)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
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
        case "overview": selection = .overview
        case "recipes": selection = .recipes
        case "journey", "you": selection = .you
        case "coach": selection = .coach
        default: break
        }
    }
}

extension MainTabView.TabID {
    var title: String {
        switch self {
        case .today: "Today"
        case .overview: "Overview"
        case .recipes: "Recipes"
        case .coach: "Coach"
        case .you: "You"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .overview: "chart.bar.xaxis"
        case .recipes: "book.closed"
        case .coach: "bubble.left.and.text.bubble.right"
        case .you: "person.crop.circle"
        }
    }
}

/// GO Club's floating nav: a glass capsule of icons, the selected one inside a lighter capsule
/// that slides between items. Neutral glass so it reads on both the canvas and white sheets.
private struct FloatingTabBar: View {
    @Binding var selection: MainTabView.TabID
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tabs = MainTabView.TabID.allCases

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                item(tab, index: index)
            }
        }
        .padding(4)
        .modifier(PillGlass())
        .padding(.bottom, Space.xs)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    private func item(_ tab: MainTabView.TabID, index: Int) -> some View {
        let selected = tab == selection
        return Button {
            guard !selected else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) { selection = tab }
        } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: 20, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.72))
                .frame(width: 60, height: 48)
                .background {
                    if selected {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                            .matchedGeometryEffect(id: "selected", in: highlight)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityValue("Tab \(index + 1) of \(tabs.count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tab.\(tab.rawValue)")
        .accessibilityShowsLargeContentViewer {
            Label(tab.title, systemImage: tab.symbol)
        }
    }
}

/// Liquid Glass on iOS 26+, ultra thin material before. Both turn solid with Reduce Transparency.
private struct PillGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}
