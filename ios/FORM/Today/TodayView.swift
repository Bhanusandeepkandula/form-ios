import SwiftUI

/// The Today tab: a horizontal pager of the five tracker pages. The page in view, the tracker
/// switcher and deep links all share `TrackerSelection`, so a swipe, a tap or a link moves the
/// same state. Each page keeps its own vertical scroll and overscroll.
struct TodayView: View {
    @Environment(TrackerSelection.self) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Tracker.allCases) { tracker in
                        page(tracker)
                            .containerRelativeFrame(.horizontal)
                            .id(tracker)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: position)
            .scrollIndicators(.hidden)
            .toolbar(.hidden, for: .navigationBar)
            .logToastHost()
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                if request == .water {
                    _ = PlatformRouter.shared.consumeRequest()
                    selection.current = .water
                }
            }
            .accessibilityIdentifier("today.pager")
        }
    }

    /// Swipes write the page that settles; the switcher and deep links animate the scroll.
    private var position: Binding<Tracker?> {
        Binding {
            selection.current
        } set: { tracker in
            guard let tracker, tracker != selection.current else { return }
            withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { selection.current = tracker }
        }
    }

    @ViewBuilder
    private func page(_ tracker: Tracker) -> some View {
        switch tracker {
        case .steps: StepsTrackerPage()
        case .water: WaterTrackerPage()
        case .food: FoodTrackerPage()
        case .exercise: ExerciseTrackerPage()
        case .sleep: SleepTrackerPage()
        }
    }
}
