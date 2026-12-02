import SwiftUI

/// The Recipes tab: two swipe pages, today's meal plan and the recipe library, on their own
/// nutrition store. Recipe pages and the log flow open as sheets, so the tab needs no
/// NavigationStack.
struct RecipesTab: View {
    enum Page: Hashable { case today, library }

    /// Room for the floating tab bar, taken inside each page so the pages run under the bar.
    let barSpace: CGFloat
    @State private var store = NutritionStore()
    @State private var page = Page.today
    /// A button switched the page and already played its tap: skip the swipe haptic once.
    @State private var switchedByButton = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The bottom inset (home indicator, or the keyboard) is read before the pages go edge to
        // edge: the pages don't get it back, so their bar room adds it, as the other tabs have it.
        GeometryReader { proxy in
            let room = barSpace + proxy.safeAreaInsets.bottom
            TabView(selection: $page) {
                RecipesTodayView { show(.library) }
                    .modifier(BarRoom(height: room))
                    .tag(Page.today)
                RecipeLibraryView(onToday: { show(.today) })
                    .modifier(BarRoom(height: room))
                    .tag(Page.library)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // Edge to edge: each page draws its canvas under the status bar and the floating bar,
            // and keeps its content (and "Create with AI") clear of both.
            .ignoresSafeArea()
        }
        .onChange(of: page) {
            if switchedByButton { switchedByButton = false } else { Haptics.snap() }
        }
        .environment(store)
    }

    private func show(_ next: Page) {
        switchedByButton = true
        withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { page = next }
    }
}

/// The tab bar's room at the bottom of a page: content scrolls under the floating bar and its
/// last row, like the other tabs, while bottom overlays stay above it.
private struct BarRoom: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: height).allowsHitTesting(false)
        }
    }
}

/// Search capsule on the canvas. Return (Search) or a scroll ends editing; the clear button
/// empties the query and keeps the keyboard up.
struct RecipeSearchField: View {
    @Environment(\.surfaceTone) private var tone
    @Binding var text: String
    var prompt = "Search recipes"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.semibold))
                .foregroundStyle(tone.ink2)
                .accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(tone.ink2))
                .textStyle(.body)
                .foregroundStyle(tone.ink)
                .tint(tone.ink)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { focused = false }
                .accessibilityIdentifier("recipeSearch.field")
            if !text.isEmpty {
                Button {
                    Haptics.tap()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(tone.ink2)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier("recipeSearch.clear")
                .transition(.opacity)
            } else {
                VoiceInputButton(text: $text)
                    .accessibilityIdentifier("recipeSearch.mic")
            }
        }
        .padding(.leading, Space.m)
        .frame(minHeight: Size.pill + 4)
        .background(Capsule().fill(tone.unselected))
        .contentShape(Capsule())
        .onTapGesture { focused = true }
    }
}
