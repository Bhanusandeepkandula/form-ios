import SwiftUI
import UIKit
import WidgetKit

/// The selected colour theme. Persists to the App Group (so widgets follow) and reloads widget
/// timelines. The theme never changes the app icon (that is `AppIconChoice`), except when
/// onboarding asks for a matching first icon.
///
/// `Palette` reads `theme` from here, so every view body that draws a token is observed and
/// repaints in place on a change: tabs, navigation and scroll positions are kept. Not
/// main-actor isolated so the nonisolated `Palette` can read it; it is only written on the
/// main actor, in `select`.
@Observable
final class ThemeStore: @unchecked Sendable {
    static let shared = ThemeStore()

    private(set) var theme: ThemeID = .current
    /// An accent that replaces the theme's own; `.theme` keeps the theme's.
    private(set) var accent: AccentChoice = .current
    /// Photos-style accent-tinted glass on action buttons and the floating bar.
    private(set) var tintedGlass: Bool = ThemeID.defaults?.bool(forKey: ThemeStore.tintedGlassKey) ?? false

    static let tintedGlassKey = "form.tintedGlass"

    @MainActor
    func selectAccent(_ accent: AccentChoice) {
        guard accent != self.accent else { return }
        ThemeID.defaults?.set(accent.rawValue, forKey: AccentChoice.storageKey)
        self.accent = accent
        WidgetCenter.shared.reloadAllTimelines()
    }

    @MainActor
    func setTintedGlass(_ on: Bool) {
        ThemeID.defaults?.set(on, forKey: Self.tintedGlassKey)
        tintedGlass = on
    }

    /// Crossfades from a snapshot of the current screen to the new theme. `matchingIcon` (first
    /// run only) then sets the Classic icon in that colour, after the fade so the system's icon
    /// alert does not cut into it.
    @MainActor
    func select(_ theme: ThemeID, matchingIcon: Bool = false) async {
        if theme != self.theme {
            let cover = Self.coverKeyWindow()
            ThemeID.defaults?.set(theme.rawValue, forKey: ThemeID.storageKey)
            self.theme = theme
            WidgetCenter.shared.reloadAllTimelines()
            WatchBridge.shared.pushFromSharedStores()
            if let cover {
                // Reduce Motion: a quick plain fade. Otherwise an eased 0.4 s crossfade.
                let duration = UIAccessibility.isReduceMotionEnabled ? 0.2 : 0.4
                _ = await UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut]) {
                    cover.alpha = 0
                }
                cover.removeFromSuperview()
            }
        }
        // Fails quietly: the theme itself has already changed.
        if matchingIcon, let icon = AppIconChoice.classic(theme, sticker: .current) {
            await AppIconStore.shared.select(icon)
        }
    }

    /// Lays a still image of the key window (sheets included) over it, so the new theme can
    /// be revealed underneath. Touch-blocking and hidden from VoiceOver while it fades.
    @MainActor
    private static func coverKeyWindow() -> UIView? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        guard let window, let snapshot = window.snapshotView(afterScreenUpdates: false) else { return nil }
        snapshot.frame = window.bounds
        snapshot.isUserInteractionEnabled = true
        snapshot.accessibilityElementsHidden = true
        window.addSubview(snapshot)
        return snapshot
    }
}
