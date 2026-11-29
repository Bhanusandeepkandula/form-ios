import SwiftUI
import FormCore

/// The Today tab: a horizontal pager of the five tracker pages. The page in view, the tracker
/// page dots and deep links all share `TrackerSelection`, so a swipe, a tap or a link moves the
/// same state. Each page keeps its own vertical scroll and overscroll.
///
/// The scroll view owns `page` and is the only thing that writes it during a swipe. A swipe is
/// committed to `selection` once the pager comes to rest; a page-dot tap or deep link changes
/// `selection` and the pager scrolls there with one animation. Nothing writes back mid-gesture.
struct TodayView: View {
    @Environment(TrackerSelection.self) private var selection
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: Tracker?
    @State private var pageWidth: CGFloat = 390

    var body: some View {
        NavigationStack {
            ScrollView(.horizontal) {
                // Eager: all five pages stay built, so a swipe never waits on a page being made.
                HStack(spacing: 0) {
                    ForEach(Tracker.allCases, id: \.self) { tracker in
                        pageView(tracker)
                            .containerRelativeFrame(.horizontal)
                            // Smart animate: the page holds almost still while the next one
                            // fades in over it, so the frame stays and only its content changes.
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .opacity(1 - min(abs(phase.value), 1))
                                    .scaleEffect(reduceMotion ? 1 : 1 - 0.03 * min(abs(phase.value), 1))
                                    .offset(x: -phase.value * pageWidth * 0.92)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGSize.self) { geo in
                CGSize(width: geo.contentOffset.x, height: geo.containerSize.width)
            } action: { _, value in
                pageWidth = max(value.height, 1)
                selection.progress = value.width / pageWidth
            }
            .onScrollPhaseChange { _, phase in
                if phase == .idle { settle() }
            }
            .onChange(of: selection.current, initial: true) { _, tracker in
                guard page != tracker else { return }
                if page == nil || reduceMotion {
                    // First appearance, or Reduce Motion: no sliding across pages.
                    page = tracker
                    selection.settled = tracker
                } else {
                    withAnimation(Motion.step) { page = tracker }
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
                    WalkSession.shared.start(todaySteps: Int(today), goal: Int(DailyInsights.defaultStepGoal))
                default:
                    break
                }
            }
            .accessibilityIdentifier("today.pager")
        }
    }

    /// The pager has stopped: the page it rests on becomes the selection. A swipe to a new page
    /// plays the one selection haptic here; a page-dot tap already played it, and deep links
    /// play none.
    private func settle() {
        guard let page else { return }
        if selection.current != page {
            Haptics.selection()
            selection.current = page
        }
        selection.settled = page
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
