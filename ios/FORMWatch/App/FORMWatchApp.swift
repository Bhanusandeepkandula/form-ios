import SwiftUI

@main
struct FORMWatchApp: App {
    @State private var model = WatchModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WatchModel.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .tint(WatchPalette.volt)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh() }
        }
        // The iPhone's updates can arrive while FORM isn't running. Stay awake until delivered.
        .backgroundTask(.watchConnectivity) {
            await WatchModel.shared.finishBackgroundDelivery()
        }
    }
}
