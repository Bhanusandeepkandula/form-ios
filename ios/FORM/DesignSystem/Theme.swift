import SwiftUI
import UIKit
import WidgetKit

/// The selected colour theme. Persists to the App Group (so widgets follow), switches the
/// matching alternate app icon and reloads widget timelines.
///
/// `Palette` reads `theme` from here, so every view body that draws a token is observed and
/// repaints in place on a change: tabs, navigation and scroll positions are kept. Not
/// main-actor isolated so the nonisolated `Palette` can read it; it is only written on the
/// main actor, in `select`.
@Observable
final class ThemeStore: @unchecked Sendable {
    static let shared = ThemeStore()

    private(set) var theme: ThemeID = .current
    /// Bumped when the icon sticker changes, so pickers showing icon previews redraw.
    private(set) var logoRevision = 0

    /// Crossfades from a snapshot of the current screen to the new theme, then changes the
    /// app icon once the fade is over, so the system's icon alert does not cut into it.
    @MainActor
    func select(_ theme: ThemeID) async {
        guard theme != self.theme else { return }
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
        await Self.applyIcon(theme: theme, logo: .current)
    }

    /// Switches the app icon sticker; the current theme keeps its colour.
    @MainActor
    func selectLogo(_ logo: AppLogo) async {
        ThemeID.defaults?.set(logo.rawValue, forKey: AppLogo.storageKey)
        logoRevision += 1
        await Self.applyIcon(theme: theme, logo: logo)
    }

    @MainActor
    private static func applyIcon(theme: ThemeID, logo: AppLogo) async {
        let app = UIApplication.shared
        let name = theme.alternateIconName(logo: logo)
        guard app.supportsAlternateIcons, app.alternateIconName != name else { return }
        // Fails quietly when the icon asset is missing; the theme itself has already changed.
        try? await app.setAlternateIconName(name)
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
