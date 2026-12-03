import SwiftUI
import WidgetKit

/// Every widget reads only the App Group snapshots; none touches health records. Split into
/// groups because a bundle body takes a limited number of widgets.
@main
struct FORMWidgetsBundle: WidgetBundle {
    var body: some Widget {
        HomeWidgets().body
        MoreHomeWidgets().body
        LiveWidgets().body
    }
}

struct HomeWidgets: WidgetBundle {
    var body: some Widget {
        StepsWidget()
        StepsWeekWidget()
        StepsRulerWidget()
        WaterWidget()
        WaterGlassesWidget()
        SleepWidget()
        FoodWidget()
        TodayWidget()
    }
}

struct MoreHomeWidgets: WidgetBundle {
    var body: some Widget {
        ExerciseWidget()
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
        NightLiveActivity()
        LogWaterControl()
        StartWalkControl()
        LogFoodControl()
    }
}
