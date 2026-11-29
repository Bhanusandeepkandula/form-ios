import SwiftUI
import WidgetKit

/// Watch face complications. Both read only the snapshot the watch app caches.
@main
struct FORMComplicationsBundle: WidgetBundle {
    var body: some Widget {
        EnergyComplication()
        WaterComplication()
    }
}
