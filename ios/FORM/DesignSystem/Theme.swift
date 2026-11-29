import SwiftUI
import UIKit
import WidgetKit

/// The selected colour theme. Persists to the App Group (so widgets follow), switches the
/// matching alternate app icon and reloads widget timelines. `RootView` applies
/// `.id(ThemeStore.shared.theme)` so every computed `Palette` token refreshes.
@MainActor
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    private(set) var theme: ThemeID = .current

    func select(_ theme: ThemeID) async {
        guard theme != self.theme else { return }
        ThemeID.defaults?.set(theme.rawValue, forKey: ThemeID.storageKey)
        self.theme = theme
        WidgetCenter.shared.reloadAllTimelines()
        WatchBridge.shared.pushFromSharedStores()
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != theme.alternateIconName else { return }
        // Fails quietly when the icon asset is missing; the theme itself has already changed.
        try? await app.setAlternateIconName(theme.alternateIconName)
    }
}
