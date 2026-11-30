import SwiftUI

// A horizontal pager whose background never moves: only the elements on each page travel, each
// at its own depth, and each page plays a one-time arrival the first time it is shown.
//
//     LayeredPager(pages: items, selection: $item, dotLabel: { "\($0.title) card" }) { item in
//         VStack {
//             Text(item.title).pageLayer(.label, step: 0)
//             Chart(item).pageLayer(.picture, step: 1)
//         }
//     }
//
// The swipe itself is the system's paging scroll. Parallax runs in `visualEffect`, so it is
// computed from each element's position in the scroll view on the render path, with no state
// writes while scrolling.

// MARK: - Page environment

extension EnvironmentValues {
    /// True once the enclosing `LayeredPager` page has been shown. It flips to true once and never
    /// back, so a page swiped away and back shows its final state. Outside a pager it is always true.
    @Entry var pageHasArrived: Bool = true
    /// True inside a `LayeredPager` page. Parallax is a no-op elsewhere.
    @Entry var isLayeredPage: Bool = false
}

// MARK: - Depth

/// How fast an element travels relative to the finger. Above 1 moves ahead of the swipe, below 1
/// lags behind it.
struct ParallaxDepth: Equatable, Sendable {
    var rate: Double

    /// Small title line: fastest.
    static let label = ParallaxDepth(rate: 1.35)
    /// The big number.
    static let number = ParallaxDepth(rate: 1.1)
    /// Sub line and stats: with the finger.
    static let detail = ParallaxDepth(rate: 1.0)
    /// Buttons and chips next to the picture.
    static let control = ParallaxDepth(rate: 0.9)
    /// Bars, rings and illustrations: slowest.
    static let picture = ParallaxDepth(rate: 0.6)
}

// MARK: - Arrival timing

/// Timing for a page's first appearance. Everything is an Apple spring; `step` staggers elements.
enum PageArrival {
    /// How far an element rises as it fades in.
    static let riseDistance: CGFloat = 14
    /// Gap between consecutive elements.
    static let stagger: Double = 0.075

    /// Fade and rise for the element at `step`.
    static func rise(step: Int, extra: Double = 0) -> Animation {
        .spring(duration: 0.5, bounce: 0.15).delay(delay(step: step, extra: extra))
    }

    /// Count-ups, bar fills and level rises for the element at `step`. No bounce, so a bar never
    /// overshoots its value.
    static func fill(step: Int, extra: Double = 0) -> Animation {
        .smooth(duration: 0.8).delay(delay(step: step, extra: extra) + 0.05)
    }

    private static func delay(step: Int, extra: Double) -> Double {
        Double(max(step, 0)) * stagger + extra
    }
}

// MARK: - Modifiers

extension View {
    /// Moves this element at `depth` while its page is dragged, fading it as it leaves.
    func parallax(_ depth: ParallaxDepth) -> some View {
        modifier(ParallaxModifier(rate: depth.rate))
    }

    /// Moves this element at `depth` times the finger while its page is dragged.
    func parallax(depth: Double) -> some View {
        modifier(ParallaxModifier(rate: depth))
    }

    /// Fades and rises this element in the first time its page is shown, `step` places it in the
    /// stagger. Children that count up or fill read `pageHasArrived` and use `PageArrival.fill`.
    func arrival(step: Int) -> some View {
        modifier(ArrivalModifier(step: step))
    }

    /// One layer of a pager page: parallax at `depth` plus the staggered arrival.
    func pageLayer(_ depth: ParallaxDepth, step: Int) -> some View {
        parallax(depth).arrival(step: step)
    }
}

/// The page's own coordinate space. Each page declares it, and a lookup resolves to the nearest
/// ancestor, so sibling pages and nested pagers do not clash.
private enum LayeredPagerSpace {
    static let page = "LayeredPager.page"
}

private struct ParallaxModifier: ViewModifier {
    let rate: Double
    @Environment(\.isLayeredPage) private var isLayeredPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How much of the opacity an element loses one full page away.
    private static let fade = 0.9

    func body(content: Content) -> some View {
        // Copied out so the Sendable effect closure captures plain values, not the view.
        let active = isLayeredPage
        let extra = reduceMotion ? 0 : rate - 1
        let fade = Self.fade
        return content.visualEffect { effect, proxy in
            // Where the page sits in the visible scroll area: 0 at rest, ±width one page away.
            let inScroll = proxy.frame(in: .scrollView(axis: .horizontal)).minX
            let inPage = proxy.frame(in: .named(LayeredPagerSpace.page)).minX
            let shift = active ? inScroll - inPage : 0
            let width = proxy.bounds(of: .scrollView(axis: .horizontal))?.width ?? 0
            let progress: Double = width > 0 ? Double(min(abs(shift) / width, 1)) : 0
            // Reduce Motion keeps the fade (a crossfade) and drops the travel.
            return effect
                .offset(CGSize(width: shift * CGFloat(extra), height: 0))
                .opacity(1 - progress * fade)
        }
    }
}

private struct ArrivalModifier: ViewModifier {
    let step: Int
    @Environment(\.pageHasArrived) private var arrived

    func body(content: Content) -> some View {
        content
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived ? 0 : PageArrival.riseDistance)
            // `arrived` only ever goes false to true, so this runs once per page.
            .animation(PageArrival.rise(step: step), value: arrived)
    }
}

// MARK: - Pager

/// Full-width paged scroll view with page dots. Pages sit straight on whatever is behind the
/// pager, so the background never moves; only their `pageLayer` elements do.
///
/// Pages are laid out eagerly (an `HStack`, not lazy) so each keeps its state, and the set of
/// pages already shown lives here, so a page plays its arrival once per pager lifetime.
struct LayeredPager<ID: Hashable, Page: View>: View {
    let pages: [ID]
    @Binding var selection: ID
    /// Horizontal inset inside each page. Use it when the pager runs edge to edge.
    var pagePadding: CGFloat
    var dotsIdentifier: String
    /// What VoiceOver reads on the dots for a page, such as "Water card".
    let dotLabel: @MainActor (ID) -> String
    @ViewBuilder let page: @MainActor (ID) -> Page

    @State private var position: ID?
    @State private var shown: Set<ID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    init(pages: [ID], selection: Binding<ID>, pagePadding: CGFloat = 0,
         dotsIdentifier: String = "layeredPager.dots",
         dotLabel: @escaping @MainActor (ID) -> String,
         @ViewBuilder page: @escaping @MainActor (ID) -> Page) {
        self.pages = pages
        _selection = selection
        self.pagePadding = pagePadding
        self.dotsIdentifier = dotsIdentifier
        self.dotLabel = dotLabel
        self.page = page
        _position = State(initialValue: selection.wrappedValue)
    }

    /// Reduce Motion and VoiceOver get every page in its final state: no count-ups, nothing hidden.
    private var skipsArrival: Bool { reduceMotion || voiceOver }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(pages, id: \.self) { id in
                        page(id)
                            .padding(.horizontal, pagePadding)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .containerRelativeFrame(.horizontal)
                            .coordinateSpace(.named(LayeredPagerSpace.page))
                            .environment(\.isLayeredPage, true)
                            .environment(\.pageHasArrived, skipsArrival || shown.contains(id))
                    }
                }
                .scrollTargetLayout()
                // Room for elements rising in from below, so the scroll view does not clip them.
                .padding(.bottom, PageArrival.riseDistance)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $position)
            PageDots(pages: pages, selection: $selection, label: dotLabel)
                .accessibilityIdentifier(dotsIdentifier)
        }
        .onAppear { markShown(selection) }
        .onChange(of: position) { _, new in
            guard let new else { return }
            markShown(new)
            if new != selection { selection = new }
        }
        .onChange(of: selection) { _, new in
            // Dots (VoiceOver adjust) or the caller changed the page.
            guard position != new else { return }
            withAnimation(reduceMotion ? nil : Animation.smooth) { position = new }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func markShown(_ id: ID) {
        guard !shown.contains(id) else { return }
        shown.insert(id)
    }
}

// MARK: - Dots

/// Page dots; the active one is a short capsule that grows and shrinks with a snappy spring.
/// VoiceOver swipes up or down on it to change page.
struct PageDots<ID: Hashable>: View {
    let pages: [ID]
    @Binding var selection: ID
    let label: @MainActor (ID) -> String

    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var index: Int { pages.firstIndex(of: selection) ?? 0 }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(pages, id: \.self) { id in
                Capsule()
                    .fill(tone.ink.opacity(id == selection ? 1 : 0.4))
                    .frame(width: id == selection ? 22 : 6, height: 6)
            }
        }
        .animation(reduceMotion ? nil : Animation.snappy, value: selection)
        .frame(maxWidth: .infinity, minHeight: 16)
        .accessibilityElement()
        .accessibilityLabel(label(selection))
        .accessibilityValue("\(index + 1) of \(pages.count)")
        .accessibilityAdjustableAction { direction in
            guard !pages.isEmpty else { return }
            switch direction {
            case .increment: selection = pages[min(index + 1, pages.count - 1)]
            case .decrement: selection = pages[max(index - 1, 0)]
            @unknown default: break
            }
        }
    }
}
