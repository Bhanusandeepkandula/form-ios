import UIKit

/// One home screen icon. Icons and themes are separate choices: picking one never changes the
/// other (onboarding is the one place that matches a first icon to a first theme).
///
/// The system remembers the chosen alternate icon across launches and updates, so
/// `UIApplication.alternateIconName` is the stored choice. People who picked a theme before the
/// two were split keep the icon that theme set, now as their own pick.
///
/// Every `id` except "AppIcon" must be an appiconset listed in project.yml
/// (ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES). Gradient art: scripts/make_app_icons.py.
struct AppIconChoice: Identifiable, Hashable, Sendable {
    enum Kind: CaseIterable, Sendable {
        case classic, gradients, subtle

        var title: String {
            switch self {
            case .classic: "Classic"
            case .gradients: "Gradients"
            case .subtle: "Subtle"
            }
        }
    }

    /// The appiconset name. "AppIcon" is the primary icon (Cobalt, Strength).
    let id: String
    /// The colour or gradient name ("Cobalt", "Sunset").
    let colour: String
    let sticker: AppLogo
    let kind: Kind
    /// The in-app preview image (420 px, IconPreview folder).
    let previewImage: String

    private init(_ id: String, _ colour: String, _ sticker: AppLogo, _ kind: Kind, _ previewImage: String) {
        self.id = id
        self.colour = colour
        self.sticker = sticker
        self.kind = kind
        self.previewImage = previewImage
    }

    /// "Sunset Small steps".
    var name: String { "\(colour) \(sticker.title)" }

    /// nil for the primary icon, as `setAlternateIconName` expects.
    var alternateIconName: String? { id == "AppIcon" ? nil : id }

    static let all: [AppIconChoice] = [
        .init("AppIcon", "Cobalt", .strength, .classic, "IconPreview/Cobalt"),
        .init("AppIcon-Habits-Cobalt", "Cobalt", .habits, .classic, "IconPreview/Habits-Cobalt"),
        .init("AppIcon-Daylight", "Daylight", .strength, .classic, "IconPreview/Daylight"),
        .init("AppIcon-Habits-Daylight", "Daylight", .habits, .classic, "IconPreview/Habits-Daylight"),
        .init("AppIcon-Ember", "Ember", .strength, .classic, "IconPreview/Ember"),
        .init("AppIcon-Habits-Ember", "Ember", .habits, .classic, "IconPreview/Habits-Ember"),
        .init("AppIcon-Jade", "Jade", .strength, .classic, "IconPreview/Jade"),
        .init("AppIcon-Habits-Jade", "Jade", .habits, .classic, "IconPreview/Habits-Jade"),
        .init("AppIcon-Berry", "Berry", .strength, .classic, "IconPreview/Berry"),
        .init("AppIcon-Habits-Berry", "Berry", .habits, .classic, "IconPreview/Habits-Berry"),
        .init("AppIcon-Midnight", "Midnight", .strength, .classic, "IconPreview/Midnight"),
        .init("AppIcon-Habits-Midnight", "Midnight", .habits, .classic, "IconPreview/Habits-Midnight"),

        .init("AppIcon-Sunset", "Sunset", .strength, .gradients, "IconPreview/Sunset"),
        .init("AppIcon-Habits-Sunset", "Sunset", .habits, .gradients, "IconPreview/Habits-Sunset"),
        .init("AppIcon-Aurora", "Aurora", .strength, .gradients, "IconPreview/Aurora"),
        .init("AppIcon-Habits-Aurora", "Aurora", .habits, .gradients, "IconPreview/Habits-Aurora"),
        .init("AppIcon-Neon", "Neon", .strength, .gradients, "IconPreview/Neon"),
        .init("AppIcon-Habits-Neon", "Neon", .habits, .gradients, "IconPreview/Habits-Neon"),
        .init("AppIcon-Candy", "Candy", .strength, .gradients, "IconPreview/Candy"),
        .init("AppIcon-Habits-Candy", "Candy", .habits, .gradients, "IconPreview/Habits-Candy"),

        .init("AppIcon-Sand", "Sand", .strength, .subtle, "IconPreview/Sand"),
        .init("AppIcon-Habits-Sand", "Sand", .habits, .subtle, "IconPreview/Habits-Sand"),
        .init("AppIcon-Sky", "Sky", .strength, .subtle, "IconPreview/Sky"),
        .init("AppIcon-Habits-Sky", "Sky", .habits, .subtle, "IconPreview/Habits-Sky"),
        .init("AppIcon-Lilac", "Lilac", .strength, .subtle, "IconPreview/Lilac"),
        .init("AppIcon-Habits-Lilac", "Lilac", .habits, .subtle, "IconPreview/Habits-Lilac"),
        .init("AppIcon-Graphite", "Graphite", .strength, .subtle, "IconPreview/Graphite"),
        .init("AppIcon-Habits-Graphite", "Graphite", .habits, .subtle, "IconPreview/Habits-Graphite"),
    ]

    /// The icon on the home screen now.
    @MainActor static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return all.first { $0.alternateIconName == name } ?? all[0]
    }

    /// The Classic icon in a theme's colour, if that theme has one (Sun and Lagoon do not).
    static func classic(_ theme: ThemeID, sticker: AppLogo) -> AppIconChoice? {
        all.first { $0.kind == .classic && $0.colour == theme.displayName && $0.sticker == sticker }
    }

    /// Sets the home screen icon. The system shows its own confirmation alert.
    @MainActor func apply() async throws {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons else { throw CocoaError(.featureUnsupported) }
        guard app.alternateIconName != alternateIconName else { return }
        try await app.setAlternateIconName(alternateIconName)
    }
}

/// The current home screen icon, observable so the You row and the icon page update together.
@MainActor @Observable
final class AppIconStore {
    static let shared = AppIconStore()

    private(set) var current: AppIconChoice = .current

    /// Sets the icon. Returns false (and keeps the real current icon) when the system refuses.
    @discardableResult
    func select(_ icon: AppIconChoice) async -> Bool {
        do {
            try await icon.apply()
            current = icon
            return true
        } catch {
            current = .current
            return false
        }
    }
}
