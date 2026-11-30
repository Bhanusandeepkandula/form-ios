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
    /// Live swipe feedback: the content follows the finger with resistance.
    @State private var dragOffset: CGFloat = 0
    @State private var dragStart: CGPoint?
    @State private var dragIsSwipe = false
    @GestureState private var dragging = false

    /// Snappy change spring, about 0.35 s.
    private static var change: Animation { .spring(response: 0.35, dampingFraction: 0.86) }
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
                    .id(tracker)
                    .transition(.opacity)
                ZStack {
                    pageView(tracker)
                        .id(tracker)
                        .transition(pageTransition)
                }
                .safeAreaPadding(.top, outer.safeAreaInsets.top)
                .offset(x: dragOffset)
                .opacity(1 - min(abs(dragOffset) / 200, 0.2))
            }
            // The page fills the whole screen (status bar included) on its own canvas.
            .ignoresSafeArea(edges: [.top, .bottom])
            .environment(\.trackerCanvasHosted, true)
            .simultaneousGesture(swipe)
            .accessibilityScrollAction { edge in
                switch edge {
                case .trailing: step(1)
                case .leading: step(-1)
                default: break
                }
            }
          }
            .onChange(of: selection.current, initial: true) { _, tracker in show(tracker) }
            .onChange(of: dragging) { _, isDragging in
                // A swipe the system cancelled (no end event) springs back too.
                if !isDragging, dragOffset != 0 { withAnimation(Self.change) { dragOffset = 0 } }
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
                    let t = value.translation
                    dragIsSwipe = abs(t.width) > abs(t.height) * 1.2 && !selection.swipeLocked
                }
                guard dragIsSwipe else { return }
                let dx = value.translation.width
                // Resistance; much stiffer past the first or last page (no wrap).
                dragOffset = dx * (neighbour(dx < 0 ? 1 : -1) == nil ? 0.08 : 0.25)
            }
            .onEnded { value in
                defer { dragStart = nil; dragIsSwipe = false }
                guard dragIsSwipe else { return }
                let dx = value.translation.width
                let flung = value.predictedEndTranslation.width
                let delta = dx < 0 ? 1 : -1
                if abs(dx) > 70 || (abs(flung) > 180 && (flung < 0) == (dx < 0)), let next = neighbour(delta) {
                    Haptics.selection()
                    selection.current = next
                } else {
                    withAnimation(Self.change) { dragOffset = 0 }
                }
            }
    }

    private func neighbour(_ delta: Int) -> Tracker? {
        let all = Tracker.allCases
        let i = (shown ?? selection.current).index + delta
        return all.indices.contains(i) ? all[i] : nil
    }

    /// VoiceOver three-finger swipe: same as a swipe, with its haptic.
    private func step(_ delta: Int) {
        guard let next = neighbour(delta) else { return }
        Haptics.selection()
        selection.current = next
    }

    /// Plays the change to `tracker`. The direction is set first, in its own update, so the page
    /// leaving picks up the new direction before it is removed. `settled` follows once the change
    /// has finished, so it always names the page on screen.
    private func show(_ tracker: Tracker) {
        guard let from = shown, from != tracker, !reduceMotion || true else {
            shown = tracker
            finish(tracker)
            return
        }
        forward = tracker.index > from.index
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
        selection.progress = Double(tracker.index)
        selection.settled = tracker
        UserDefaults.standard.set(tracker.rawValue, forKey: TrackerSelection.lastViewedKey)
    }

    private func canvas(_ tracker: Tracker) -> some View {
        ZStack {
            tracker.tone.background
            if tracker.usesNightCanvas { GlowBackground(.dusk) }
        }
        .ignoresSafeArea()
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
