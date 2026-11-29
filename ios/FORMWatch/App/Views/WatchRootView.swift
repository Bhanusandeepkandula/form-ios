import SwiftUI
import FormCore

/// Four vertical pages, one glance each, paged with the Digital Crown or a swipe.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.calendar) private var calendar

    var body: some View {
        TabView {
            if let snapshot = model.today(calendar: calendar) {
                RingsPage(snapshot: snapshot)
                    .containerBackground(WatchPalette.canvas, for: .tabView)
                WaterPage(snapshot: snapshot)
                    .containerBackground(WatchPalette.canvas, for: .tabView)
                MealPage(snapshot: snapshot)
                    .containerBackground(WatchPalette.canvas, for: .tabView)
                WorkoutPage(snapshot: snapshot)
                    .containerBackground(WatchPalette.canvas, for: .tabView)
            } else {
                WatchEmptyState(symbol: "iphone", title: "Open FORM on iPhone")
                    .containerBackground(WatchPalette.canvas, for: .tabView)
                    .accessibilityIdentifier("watch.waitingForPhone")
            }
        }
        .tabViewStyle(.verticalPage)
    }
}
