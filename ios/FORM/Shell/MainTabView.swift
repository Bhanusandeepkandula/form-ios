import SwiftUI
import UIKit

/// Four tabs (Today, Overview, Recipes, You) in a Liquid Glass bar, and Coach as its own round
/// glass button detached beside it, like Search in Apple's apps. iOS 27 no longer splits a
/// `.search` role tab out of the system bar, so the bar is drawn here with Apple's own glass
/// material (`glassEffect`, ultra thin material before iOS 26); the system `TabView` still owns
/// selection, state restoration and each tab's navigation. Coach opens as a full-screen chat, so
/// its composer never shares the bottom edge with the bar.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @SceneStorage("form.tab") private var selection: TabID = .today
    @State private var trackers = TrackerSelection()
    @State private var showsCoach = false
    @State private var keyboardShown = false

    enum TabID: String, CaseIterable { case today, overview, recipes, coach, you }

    /// `@AppStorage` key for the tab the app opens on (a `TabID` raw value; empty means the last
    /// tab you were on). Set in You, Settings.
    static let landingKey = "form.app.landing"

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: TabID.today.symbol, value: TabID.today) {
                // Tracker pages keep the bar inside their floating white card, so no reserved space.
                TodayView().toolbar(.hidden, for: .tabBar)
            }
            Tab("Overview", systemImage: TabID.overview.symbol, value: TabID.overview) {
                NavigationStack { OverviewView() }
                    .toolbar(.hidden, for: .tabBar)
                    .tabBarSpace(!keyboardShown, banner: model.isDemo)
            }
            Tab("Recipes", systemImage: TabID.recipes.symbol, value: TabID.recipes) {
                RecipesTab().toolbar(.hidden, for: .tabBar).tabBarSpace(!keyboardShown, banner: model.isDemo)
            }
            Tab("You", systemImage: TabID.you.symbol, value: TabID.you) {
                YouView().toolbar(.hidden, for: .tabBar).tabBarSpace(!keyboardShown, banner: model.isDemo)
            }
        }
        .tint(Palette.panelAccent)
        // The bar floats over the tabs; each tab reserves its height with `tabBarSpace`, because a
        // safe-area inset on the TabView itself does not reach the tabs' scroll views.
        .overlay(alignment: .bottom) {
            if !keyboardShown {
                VStack(spacing: Space.xs) {
                    // Sample data is labelled on every tab and every page pushed inside one.
                    DemoBanner().allowsHitTesting(false)
                    FormTabBar(selection: tabSelection, onCoach: { Haptics.press(); openCoach() })
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: keyboardShown)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
        .fullScreenCover(isPresented: $showsCoach) {
            CoachView(host: .live(model: model, context: context), onClose: { showsCoach = false })
                .environment(trackers)
                .swipeDownToDismiss()
        }
        .environment(trackers)
        .onAppear {
            // Coach used to be a tab; a restored selection of it lands on Today.
            if selection == .coach { selection = .today }
            // The tab chosen in Settings (App opens on); a launch route or deep link still wins.
            let landing = UserDefaults.standard.string(forKey: MainTabView.landingKey) ?? ""
            if !landing.isEmpty, let tab = TabID(rawValue: landing), tab != .coach { selection = tab }
            if let start = model.launch.startTab { route(start) }
        }
        .task { await model.refreshActivity() }
        .onChange(of: PlatformRouter.shared.destination, initial: true) { _, _ in
            if let destination = PlatformRouter.shared.consumeDestination() { route(destination.rawValue) }
        }
    }

    private func openCoach() { showsCoach = true }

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
        case "coach": showsCoach = true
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

    /// Filled symbols (SF Symbols 6). One family: solid glyphs of similar weight.
    var symbol: String {
        switch self {
        case .today: "figure.walk"
        case .overview: "chart.pie.fill"
        case .recipes: "fork.knife"
        case .coach: "sparkles"
        case .you: "person.fill"
        }
    }
}

/// The bar: a glass capsule with the four tabs (icon over a small label, the selected one on a
/// lighter capsule that slides) and, 12 pt to its right, the round glass Coach button.
private struct FormTabBar: View {
    @Binding var selection: MainTabView.TabID
    let onCoach: () -> Void
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tabs: [MainTabView.TabID] = [.today, .overview, .recipes, .you]
    private let height: CGFloat = 62

    private var tinted: Bool { ThemeStore.shared.tintedGlass }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                    item(tab, index: index)
                }
            }
            .padding(4)
            .frame(height: height)
            .modifier(BarGlass(circle: false))

            Button(action: onCoach) {
                CoachGlyph(size: 28)
                    // On the tinted accent glass, the accent's on-colour like the tab labels.
                    .foregroundStyle(tinted ? Palette.onPanelAccent : Color.primary)
                    .frame(width: height, height: height)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(BarGlass(circle: true))
            .accessibilityLabel("Coach")
            .accessibilityHint("Opens the coach chat")
            .accessibilityIdentifier("tab.coach")
        }
        .padding(.horizontal, Space.gutter)
        .padding(.bottom, Space.xxs)
        .accessibilityElement(children: .contain)
    }

    private func item(_ tab: MainTabView.TabID, index: Int) -> some View {
        let selected = tab == selection
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.82)) { selection = tab }
        } label: {
            VStack(spacing: 2) {
                // FORM's own chunky filled icons (design/tabicons), drawn as template vectors.
                Image("TabIcons/\(tab.rawValue)")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                // The system tab bar's label size; scales with Dynamic Type through Large Content Viewer.
                Text(tab.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(itemColor(selected: selected))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if selected {
                    Capsule()
                        // Tinted glass: the selected tab sits on the bright canvas accent.
                        .fill(tinted ? Palette.volt : Color.primary.opacity(0.1))
                        .matchedGeometryEffect(id: "selected", in: highlight)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityValue("Tab \(index + 1) of \(tabs.count)")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityShowsLargeContentViewer { Label(tab.title, systemImage: tab.symbol) }
    }

    /// Plain: the selected tab in `panelAccent`. Tinted glass: on-colours of the accent under them.
    private func itemColor(selected: Bool) -> Color {
        if tinted { return selected ? Palette.onVolt : Palette.onPanelAccent }
        return selected ? Palette.panelAccent : Color.primary
    }
}

/// Liquid Glass on iOS 26+, ultra thin material before; both go solid with Reduce Transparency.
/// With tinted glass on, the Photos-style `panelAccent` glass instead.
private struct BarGlass: ViewModifier {
    let circle: Bool
    @Environment(\.colorScheme) private var colorScheme
    /// Soft grey in light mode, readable over white and colour alike. In dark mode a dark tint,
    /// so the glass never takes the colour of a pale card behind it and white labels hold.
    private var tint: Color {
        colorScheme == .dark ? Color(white: 0.08).opacity(0.6) : Color(white: 0.55).opacity(0.22)
    }

    func body(content: Content) -> some View {
        if ThemeStore.shared.tintedGlass {
            // Dark mode: a dark layer under the accent glass, so content behind cannot tint it.
            let under = colorScheme == .dark ? Color(white: 0.08).opacity(0.6) : Color.clear
            if circle {
                content.tintedGlass(Circle(), tint: Palette.panelAccent)
                    .background(Circle().fill(under))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0), radius: 12, y: 4)
            } else {
                content.tintedGlass(Capsule(), tint: Palette.panelAccent)
                    .background(Capsule().fill(under))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0), radius: 12, y: 4)
            }
        } else if #available(iOS 26.0, *) {
            // A light grey tint and a soft shadow, so the bar keeps its edge over white cards
            // and pastel content as well as over the canvas.
            if circle {
                content.glassEffect(.regular.tint(tint).interactive(), in: Circle())
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            } else {
                content.glassEffect(.regular.tint(tint).interactive(), in: Capsule())
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            }
        } else {
            if circle {
                content
                    .background(.thinMaterial, in: Circle())
                    .background(tint, in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            } else {
                content
                    .background(.thinMaterial, in: Capsule())
                    .background(tint, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            }
        }
    }
}

private extension View {
    /// Room at the bottom of a tab for the floating bar (62 pt plus its 4 pt gap), and for the
    /// sample data label above it, so every scroll view in the tab can scroll its last content
    /// clear of them. Gone with the keyboard.
    func tabBarSpace(_ shown: Bool, banner: Bool) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: shown ? (banner ? 104 : 70) : 0).allowsHitTesting(false)
        }
    }
}
