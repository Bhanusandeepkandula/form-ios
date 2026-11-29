import SwiftUI
import WidgetKit

/// Every widget reads only the App Group snapshots; none touches health records. Split into
/// groups because a bundle body takes a limited number of widgets.
@main
struct FORMWidgetsBundle: WidgetBundle {
    var body: some Widget {
        HomeWidgets().body
        LiveWidgets().body
    }
}

struct HomeWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        TrackerWidget(tracker: .steps)
        TrackerWidget(tracker: .water)
        TrackerWidget(tracker: .food)
        TrackerWidget(tracker: .exercise)
        TrackerWidget(tracker: .sleep)
        WeekWidget()
        WeightTrendWidget()
        LockScreenWidget()
    }
}

struct LiveWidgets: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        MealPrepLiveActivity()
        WalkLiveActivity()
        BedtimeLiveActivity()
        LogWaterControl()
        StartWalkControl()
    }
}
