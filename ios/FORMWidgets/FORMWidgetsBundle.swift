import SwiftUI
import WidgetKit

/// Every widget reads only the App Group snapshot (`SnapshotStore`); none touches health records.
@main
struct FORMWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WeightTrendWidget()
        LockScreenWidget()
        WaterWidget()
        WorkoutLiveActivity()
        MealPrepLiveActivity()
    }
}
