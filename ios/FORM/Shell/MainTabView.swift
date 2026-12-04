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
                // Its pages take the bar's room themselves, so they can run under the floating bar.
                RecipesTab(barSpace: MainTabView.barSpace(shown: !keyboardShown, banner: model.isDemo))
                    .toolbar(.hidden, for: .tabBar)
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
                    FormTabBar(selection: tabSelection, selectSilently: { selection = $0 },
                               onCoach: { Haptics.press(); openCoach() })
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

/// The bar: a glass capsule with the four tabs (icon over a small label) and, 12 pt to its right,
/// the round glass Coach button. Like the system tab bar, a touch lifts the selected capsule into a
/// glass lens under the finger, and sliding along the bar carries the lens from tab to tab; lifting
/// the finger picks the tab it is on. A plain tap is the same gesture with no sliding.
private struct FormTabBar: View {
    @Binding var selection: MainTabView.TabID
    /// Picks a tab without the selection haptic: a slide already played one for each tab it crossed.
    let selectSilently: (MainTabView.TabID) -> Void
    let onCoach: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The finger's x inside the tab group while it is down; resets itself if the touch is cancelled.
    @GestureState private var fingerX: CGFloat?
    @State private var lastIndex: Int?
    @State private var crossed = false

    private let tabs: [MainTabView.TabID] = [.today, .overview, .recipes, .you]
    private let height: CGFloat = 62
    @Environment(\.colorScheme) private var colorScheme
    /// Daylight in light mode: a black bar with white icons (owner's call, 2026-12-02), so the
    /// bar keeps its edge on the near-white canvas.
    private var blackBar: Bool { ThemeStore.shared.theme == .daylight && colorScheme == .light }

    var body: some View {
        HStack(spacing: 12) {
            tabGroup
                .padding(4)
                .frame(height: height)
                .modifier(BarGlass(circle: false, black: blackBar))

            Button(action: onCoach) {
                CoachGlyph(size: 28)
                    .foregroundStyle(Color.primary)
                    .frame(width: height, height: height)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(BarGlass(circle: true, black: blackBar))
            .accessibilityLabel("Coach")
            .accessibilityHint("Opens the coach chat")
            .accessibilityIdentifier("tab.coach")
        }
        .padding(.horizontal, Space.gutter)
        // Black bar: everything on it draws as on a dark surface (white icons and labels).
        .environment(\.colorScheme, blackBar ? .dark : colorScheme)
        .padding(.bottom, Space.xxs)
        .accessibilityElement(children: .contain)
    }

    private var tabGroup: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let slot = width / CGFloat(tabs.count)
            let pressing = fingerX != nil
            let selectedIndex = tabs.firstIndex(of: selection) ?? 0
            let hoveredIndex = fingerX.map { index(at: $0, slot: slot) } ?? selectedIndex
            // The lens follows the finger (kept inside the bar), else rests on the selected tab.
            let lensCenter = fingerX.map { min(max($0, slot / 2), width - slot / 2) } ?? (CGFloat(selectedIndex) + 0.5) * slot
            ZStack(alignment: .leading) {
                lens(width: slot, height: geo.size.height, pressing: pressing)
                    .offset(x: lensCenter - slot / 2)
                    .animation(reduceMotion ? nil : (pressing ? .interactiveSpring(response: 0.2, dampingFraction: 0.85)
                                                              : .spring(response: 0.35, dampingFraction: 0.82)), value: lensCenter)
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.65), value: pressing)
                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element) { i, tab in
                        item(tab, index: i, highlighted: i == hoveredIndex, magnified: pressing && i == hoveredIndex)
                            .frame(width: slot)
                    }
                }
            }
            .contentShape(Capsule())
            .gesture(slide(width: width, slot: slot))
            .onChange(of: fingerX == nil) { _, released in
                // A cancelled touch leaves no end event: forget it so the next one starts clean.
                if released { lastIndex = nil }
            }
        }
    }

    private func index(at x: CGFloat, slot: CGFloat) -> Int {
        min(max(Int(x / max(slot, 1)), 0), tabs.count - 1)
    }

    private func slide(width: CGFloat, slot: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($fingerX) { value, state, _ in state = min(max(value.location.x, 0), width) }
            .onChanged { value in
                let i = index(at: min(max(value.location.x, 0), width), slot: slot)
                if let last = lastIndex, last != i {
                    crossed = true
                    Haptics.selection()
                }
                lastIndex = i
            }
            .onEnded { value in
                let tab = tabs[index(at: min(max(value.location.x, 0), width), slot: slot)]
                let slid = crossed
                lastIndex = nil
                crossed = false
                guard tab != selection else { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.82)) {
                    if slid { selectSilently(tab) } else { selection = tab }
                }
            }
    }

    /// The selected capsule. Pressed, it lifts into a glass lens a little larger than the bar's
    /// content, like the system bar's.
    @ViewBuilder
    private func lens(width: CGFloat, height: CGFloat, pressing: Bool) -> some View {
        ZStack {
            Capsule().fill(Color.primary.opacity(pressing ? 0.03 : 0.1))
            if pressing {
                if #available(iOS 26.0, *) {
                    Capsule().fill(.clear).glassEffect(.regular.tint(Color.white.opacity(0.18)), in: Capsule())
                } else {
                    Capsule().fill(.white.opacity(0.4))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 0.5))
                }
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(pressing ? 1.14 : 1)
        .shadow(color: .black.opacity(pressing ? 0.16 : 0), radius: 8, y: 3)
    }

    private func item(_ tab: MainTabView.TabID, index: Int, highlighted: Bool, magnified: Bool) -> some View {
        let selected = tab == selection
        return VStack(spacing: 2) {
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
        .foregroundStyle(itemColor(selected: highlighted))
        .scaleEffect(magnified ? 1.1 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: magnified)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title)
        .accessibilityValue("Tab \(index + 1) of \(tabs.count)")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction {
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.82)) { selection = tab }
        }
        .accessibilityIdentifier("tab.\(tab.rawValue)")
        .accessibilityShowsLargeContentViewer { Label(tab.title, systemImage: tab.symbol) }
    }

    /// The tab under the lens (the selected one at rest) in `panelAccent`. The bar is frosted
    /// whatever the tinted glass setting.
    private func itemColor(selected: Bool) -> Color {
        if blackBar { return selected ? .white : .white.opacity(0.7) }
        return selected ? Palette.panelAccent : Color.primary
    }
}

/// Liquid Glass on iOS 26+ over a frosted material layer, so what scrolls behind the bar is
/// heavily blurred; regular material before iOS 26. Both go solid with Reduce Transparency.
/// Only the bar and the Coach button are frosted; tinted glass never changes them (owner's call,
/// 2026-11-30). Every other glass control keeps Apple's own glass.
private struct BarGlass: ViewModifier {
    let circle: Bool
    /// Near-black glass (Daylight in light mode).
    var black = false
    @Environment(\.colorScheme) private var colorScheme
    /// A deeper grey in light mode, so the bar stands out over white and colour alike. In dark mode
    /// a lighter grey, so the bar lifts off the dark canvas while white labels still hold.
    private var tint: Color {
        if black { return Color.black.opacity(0.85) }
        return colorScheme == .dark ? Color(white: 0.42).opacity(0.5) : Color(white: 0.3).opacity(0.32)
    }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // A light grey tint and a soft shadow, so the bar keeps its edge over white cards
            // and pastel content as well as over the canvas.
            if circle {
                content.background(.regularMaterial, in: Circle())
                    .glassEffect(.regular.tint(tint).interactive(), in: Circle())
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            } else {
                content.background(.regularMaterial, in: Capsule())
                    .glassEffect(.regular.tint(tint), in: Capsule())
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            }
        } else {
            if circle {
                content
                    .background(.regularMaterial, in: Circle())
                    .background(tint, in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            } else {
                content
                    .background(.regularMaterial, in: Capsule())
                    .background(tint, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 10, y: 4)
            }
        }
    }
}

extension MainTabView {
    /// The floating bar's room (62 pt plus its 4 pt gap) and the sample data label above it.
    static func barSpace(shown: Bool, banner: Bool) -> CGFloat { shown ? (banner ? 104 : 70) : 0 }
}

private extension View {
    /// Room at the bottom of a tab for the floating bar (62 pt plus its 4 pt gap), and for the
    /// sample data label above it, so every scroll view in the tab can scroll its last content
    /// clear of them. Gone with the keyboard.
    func tabBarSpace(_ shown: Bool, banner: Bool) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: MainTabView.barSpace(shown: shown, banner: banner)).allowsHitTesting(false)
        }
    }
}

