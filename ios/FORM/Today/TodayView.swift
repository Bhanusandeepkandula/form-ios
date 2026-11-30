import SwiftUI
import FormCore

/// The Today tab: one screen that shows one tracker page at a time. A horizontal swipe, a page-dot
/// tap or a deep link changes `TrackerSelection.current`; the screen stays put while the canvas
/// colour cross-fades and the page content slides out one way and in from the other. Only the
/// page on screen (and, during a change, the one leaving) is built. Each page keeps its own
/// vertical scroll and overscroll.
struct TodayView: View {
    @Environment(TrackerSelection.self) private var selection
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The page on screen. Follows `selection.current` with the change animation.
    @State private var shown: Tracker?
    /// The last change went to a later page (content leaves to the left).
    @State private var forward = true
    /// Direction of the last swipe, so a loop from the last page to the first still moves forward.
    @State private var swipeDirection: Bool?
    /// Live swipe feedback: the content follows the finger with resistance.
    @State private var dragOffset: CGFloat = 0
    @State private var dragStart: CGPoint?
    @State private var dragIsSwipe = false
    /// The drag already snapped through to the next page; the rest of it is ignored.
    @State private var dragBroke = false
    /// Continuous vibration that grows with the pull.
    @State private var tension = TensionHaptic()
    /// Travel at which the swipe breaks through to the next page.
    private static let breakPoint: CGFloat = 110
    @GestureState private var dragging = false

    /// Snappy change spring, about 0.35 s.
    /// The page change, as a physical spring (mass, stiffness, damping) rather than a timed curve.
    private static var change: Animation { .interpolatingSpring(mass: 1, stiffness: 240, damping: 26) }
    /// Spring back after a released pull, carrying the finger's speed into the motion.
    private static func release(velocity: CGFloat) -> Animation {
        .interpolatingSpring(mass: 0.9, stiffness: 300, damping: 22, initialVelocity: Double(velocity / 300))
    }
    /// How far the content travels as it slides out and in.
    private static let travel: CGFloat = 56

    var body: some View {
        NavigationStack {
          // Read the real top inset here, before the page ignores the safe area, and hand it back
          // to the page: the colour runs under the status bar, the buttons stay below it.
          GeometryReader { outer in
            let tracker = shown ?? selection.current
            ZStack {
                canvas(tracker)
                ZStack {
                    pageView(tracker)
                        .id(tracker)
                        .transition(pageTransition)
                }
                .safeAreaPadding(.top, outer.safeAreaInsets.top)
                .offset(x: reduceMotion ? 0 : dragOffset)
                .opacity(1 - min(abs(dragOffset) / 200, 0.2))
            }
            // The title and dots stay put above the changing page: only the dots slide and the
            // name cross-fades. They scroll away with the page's own scroll.
            .overlay(alignment: .top) {
                TodayFixedHeader(tracker: tracker, topInset: outer.safeAreaInsets.top, change: reduceMotion ? nil : Self.change)
            }
            // The page fills the whole screen (status bar included) on its own canvas.
            .ignoresSafeArea(edges: [.top, .bottom])
            .environment(\.trackerCanvasHosted, true)
            // Each layer of the page adds its own depth to the swipe (parallax).
            .environment(\.trackerDrag, reduceMotion ? 0 : dragOffset)
            .simultaneousGesture(swipe)
          }
            .onChange(of: selection.current, initial: true) { _, tracker in show(tracker) }
            .onChange(of: dragging) { _, isDragging in
                // A swipe the system cancelled (no end event) springs back too.
                if !isDragging {
                    tension.stop()
                    selection.isSwipingPages = false
                    if dragOffset != 0 { withAnimation(Self.change) { dragOffset = 0 } }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .logToastHost()
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                // .mealPrep is left for FoodTrackerPage, .weighIn and friends for YouView.
                switch request {
                case .water?:
                    _ = PlatformRouter.shared.consumeRequest()
                    selection.current = .water
                case .sleep?:
                    _ = PlatformRouter.shared.consumeRequest()
                    selection.current = .sleep
                case .startWalk?:
                    _ = PlatformRouter.shared.consumeRequest()
                    selection.current = .steps
                    let today = model.stepsWeek.last { Calendar.current.isDateInToday($0.date) }?.value ?? 0
                    WalkSession.shared.start(todaySteps: Int(today), goal: Int(StepGoal.current))
                default:
                    break
                }
            }
            .accessibilityIdentifier("today.pager")
        }
    }

    /// Outgoing content slides a short way in the swipe direction and fades; incoming content
    /// comes from the other side, fading and growing into place. Reduce Motion: cross-fade only.
    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let d: CGFloat = forward ? 1 : -1
        return .asymmetric(
            insertion: .offset(x: Self.travel * d).combined(with: .scale(scale: 0.96)).combined(with: .opacity),
            removal: .offset(x: -Self.travel * d).combined(with: .opacity)
        )
    }

    /// Horizontal swipes only: a drag that starts mostly vertical belongs to the page's scroll
    /// view, and one that starts on a control that drags sideways (the water slider) is ignored.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                if dragStart != value.startLocation {
                    // A new drag: decide once whether it is a page swipe.
                    dragStart = value.startLocation
                    dragBroke = false
                    let t = value.translation
                    dragIsSwipe = abs(t.width) > abs(t.height) * 1.2 && !selection.swipeLocked
                    if dragIsSwipe { selection.isSwipingPages = true }
                }
                // A control that drags sideways took the touch after all: give the drag back.
                if dragIsSwipe, selection.swipeLocked {
                    dragIsSwipe = false
                    selection.isSwipingPages = false
                    tension.stop()
                    if dragOffset != 0 { withAnimation(Self.change) { dragOffset = 0 } }
                }
                guard dragIsSwipe, !dragBroke else { return }
                let dx = value.translation.width
                guard let next = neighbour(dx < 0 ? 1 : -1) else {
                    // First or last page: a stiff rubber band, no tension.
                    dragOffset = dx * 0.08
                    return
                }
                // Tension: the content follows less and less as the pull grows (rubber band),
                // with a continuous vibration that grows on the way to the break point.
                let pull = min(abs(dx) / Self.breakPoint, 1)
                dragOffset = (dx < 0 ? -1 : 1) * Self.breakPoint * 0.45 * (1 - pow(1 - pull, 2))
                tension.update(pull, speed: abs(value.velocity.width))
                if abs(dx) >= Self.breakPoint {
                    // Past the break point: snap through now, without waiting for the finger.
                    dragBroke = true
                    tension.snapWithTicks()
                    selection.current = next
                }
            }
            .onEnded { value in
                defer { dragStart = nil; dragIsSwipe = false; dragBroke = false; selection.isSwipingPages = false }
                guard dragIsSwipe, !dragBroke else { tension.stop(); return }
                // A committed fling gets its one snap below; a released slow pull just goes quiet.
                tension.stop()
                let dx = value.translation.width
                let flung = value.predictedEndTranslation.width
                let delta = dx < 0 ? 1 : -1
                if abs(flung) > 220 && (flung < 0) == (dx < 0), let next = neighbour(delta) {
                    // A quick flick breaks through even before the break point: one snap.
                    tension.snapWithTicks()
                    selection.current = next
                } else {
                    swipeDirection = nil
                    withAnimation(Self.release(velocity: value.velocity.width)) { dragOffset = 0 }
                }
            }
    }

    /// The page before or after, looping round: after the last comes the first again.
    private func neighbour(_ delta: Int) -> Tracker? {
        let all = Tracker.allCases
        let i = ((selection.current.index + delta) % all.count + all.count) % all.count
        swipeDirection = delta > 0
        return all[i]
    }

    /// Plays the change to `tracker`. The direction is set first, in its own update, so the page
    /// leaving picks up the new direction before it is removed. `settled` follows once the change
    /// has finished, so it always names the page on screen.
    private func show(_ tracker: Tracker) {
        guard let from = shown, from != tracker else {
            shown = tracker
            finish(tracker)
            return
        }
        // A swipe knows its direction (it may loop round); dots and deep links go by position.
        forward = swipeDirection ?? (tracker.index > from.index)
        swipeDirection = nil
        Task { @MainActor in
            withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : Self.change) {
                shown = tracker
                dragOffset = 0
                selection.progress = Double(tracker.index)
            } completion: {
                if selection.current == tracker { finish(tracker) }
            }
        }
    }

    private func finish(_ tracker: Tracker) {
        selection.headerOffset = 0
        selection.progress = Double(tracker.index)
        selection.settled = tracker
    }

    /// One solid layer whose colour animates (so nothing behind it ever shows through), with the
    /// night glow fading in and out over it for Sleep.
    private func canvas(_ tracker: Tracker) -> some View {
        ZStack {
            // The theme's gradient on the colour pages; the night pages keep their own.
            ThemeCanvasBackground()
            Rectangle().fill(tracker.tone.background).opacity(tracker.usesNightCanvas ? 1 : 0)
        }
            .overlay {
                if tracker.usesNightCanvas { GlowBackground(.dusk).transition(.opacity) }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func pageView(_ tracker: Tracker) -> some View {
        switch tracker {
        case .steps: StepsTrackerPage()
        case .water: WaterTrackerPage()
        case .food: FoodTrackerPage()
        case .exercise: ExerciseTrackerPage()
        case .sleep: SleepTrackerPage()
        }
    }
}

/// Today's fixed title and dots. Its own view so the per-frame reads of `headerOffset` (the
/// page's scroll) invalidate only this small header, not all of TodayView's body.
private struct TodayFixedHeader: View {
    @Environment(TrackerSelection.self) private var selection
    let tracker: Tracker
    let topInset: CGFloat
    let change: Animation?

    var body: some View {
        TrackerTopBar(tracker: tracker, period: selection.headerPeriod, onTrends: selection.headerTrends, fixed: true)
            .padding(.horizontal, Space.gutter)
            .tone(tracker.tone)
            .animation(change, value: tracker)
            .frame(minHeight: Size.glassControl)
            .padding(.top, topInset + Space.xs)
            .modifier(HeaderScrollAway())
    }
}

/// Reads `headerOffset` in the narrowest possible body, so a scroll frame re-renders only this.
private struct HeaderScrollAway: ViewModifier {
    @Environment(TrackerSelection.self) private var selection

    func body(content: Content) -> some View {
        let offset = selection.headerOffset
        content
            .offset(y: -offset)
            .opacity(offset > Size.glassControl ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: offset > Size.glassControl)
    }
}
