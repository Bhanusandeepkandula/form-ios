import UIKit

/// A sticker the app icon can carry. `prefix` names its icons: AppIcon-<prefix><Background>.
struct IconSticker: Identifiable, Hashable, Sendable {
    let prefix: String
    let title: String
    /// The sticker alone on a transparent icon canvas (IconSticker folder), for live previews.
    let image: String
    let group: Group

    enum Group: CaseIterable, Sendable {
        case people, objects, food

        var title: String {
            switch self {
            case .people: "People"
            case .objects: "Objects"
            case .food: "Food"
            }
        }
    }

    var id: String { image }

    static let all: [IconSticker] = [
        IconSticker(prefix: "", title: "Strength", image: "IconSticker/Strength", group: .people),
        IconSticker(prefix: "Habits-", title: "Small steps", image: "IconSticker/SmallSteps", group: .people),
        IconSticker(prefix: "Sneaker-", title: "Sneaker", image: "IconSticker/Sneaker", group: .objects),
        IconSticker(prefix: "Bottle-", title: "Water bottle", image: "IconSticker/Bottle", group: .objects),
        IconSticker(prefix: "Flame-", title: "Flame", image: "IconSticker/Flame", group: .objects),
        IconSticker(prefix: "Moon-", title: "Moon", image: "IconSticker/Moon", group: .objects),
        IconSticker(prefix: "Trophy-", title: "Trophy", image: "IconSticker/Trophy", group: .objects),
        IconSticker(prefix: "Pin-", title: "Map pin", image: "IconSticker/Pin", group: .objects),
        IconSticker(prefix: "Plane-", title: "Paper plane", image: "IconSticker/Plane", group: .objects),
        IconSticker(prefix: "Chat-", title: "Sparkle chat", image: "IconSticker/Chat", group: .objects),
        IconSticker(prefix: "Ready-", title: "Ready", image: "IconSticker/Ready", group: .people),
        IconSticker(prefix: "Heart-", title: "Heart", image: "IconSticker/Heart", group: .people),
        IconSticker(prefix: "Coach-", title: "Coach", image: "IconSticker/Coach", group: .people),
        IconSticker(prefix: "Thinker-", title: "Thinker", image: "IconSticker/Thinker", group: .people),
        IconSticker(prefix: "Apple-", title: "Apple", image: "IconSticker/Apple", group: .food),
        IconSticker(prefix: "Banana-", title: "Banana", image: "IconSticker/Banana", group: .food),
        IconSticker(prefix: "Burger-", title: "Burger", image: "IconSticker/Burger", group: .food),
        IconSticker(prefix: "Chai-", title: "Chai", image: "IconSticker/Chai", group: .food),
        IconSticker(prefix: "Shake-", title: "Protein shake", image: "IconSticker/Shake", group: .food),
        IconSticker(prefix: "Smoothie-", title: "Smoothie", image: "IconSticker/Smoothie", group: .food),
    ]

    static func logo(_ logo: AppLogo) -> IconSticker {
        logo == .strength ? all[0] : all[1]
    }
}

/// A background the app icon sits on: a Classic solid, a gradient or a bright theme canvas.
struct IconBackground: Identifiable, Hashable, Sendable {
    enum Kind: CaseIterable, Sendable {
        case classic, gradients, subtle, bright

        var title: String {
            switch self {
            case .classic: "Classic"
            case .gradients: "Gradients"
            case .subtle: "Subtle"
            case .bright: "Bright"
            }
        }
    }

    /// The name, and the end of the icon's asset name ("Sunset").
    let id: String
    let kind: Kind
    /// Stops, top-leading to bottom-trailing (the same values as scripts/make_app_icons.py).
    let stops: [UInt32]
    /// Diagonal (135 degrees) rather than top to bottom.
    let diagonal: Bool

    init(_ id: String, _ kind: Kind, _ stops: [UInt32], diagonal: Bool = false) {
        self.id = id
        self.kind = kind
        self.stops = stops
        self.diagonal = diagonal
    }

    static let all: [IconBackground] = [
        IconBackground("Cobalt", .classic, [0x3B2CF7, 0x291ED1]),
        IconBackground("Daylight", .classic, [0x99C2F7, 0x6B88D8]),
        IconBackground("Ember", .classic, [0xF76C25, 0xD84C1A]),
        IconBackground("Jade", .classic, [0x1AED99, 0x12A66B]),
        IconBackground("Berry", .classic, [0xEA1380, 0xA40D5A]),
        IconBackground("Midnight", .classic, [0x2D2D37, 0x202027]),

        IconBackground("Sunset", .gradients, [0xFF9A3C, 0xFF5468, 0xF23A93], diagonal: true),
        IconBackground("Aurora", .gradients, [0x3DE0A0, 0x2E8BFF, 0x7A4DFF], diagonal: true),
        IconBackground("Neon", .gradients, [0xD4FF3A, 0x5BF29A, 0x1ED8E6], diagonal: true),
        IconBackground("Candy", .gradients, [0xFF8AD0, 0xC46BFF, 0x7C5CFF], diagonal: true),

        IconBackground("Sand", .subtle, [0xF7EDDC, 0xE6D2B3]),
        IconBackground("Sky", .subtle, [0xEAF5FF, 0xBFDCFA]),
        IconBackground("Lilac", .subtle, [0xF2EDFF, 0xD3C6FA]),
        IconBackground("Graphite", .subtle, [0x5A5D68, 0x2A2B32]),

        // The light-theme canvases (ThemeTokens). The Sky theme's is "Azure": Subtle has a Sky.
        IconBackground("Peach", .bright, [0xFFB38A, 0xFF8FC0]),
        IconBackground("Mint", .bright, [0x6FEFB8, 0x7DD3FF]),
        IconBackground("Lavender", .bright, [0xB8A3FF, 0x9DC2FF]),
        IconBackground("Azure", .bright, [0x7FCBFF, 0xB3A3FF]),
        IconBackground("Lemon", .bright, [0xFFE84A, 0xFFB566]),
        IconBackground("Rose", .bright, [0xFF98C2, 0xD7A0FF]),
        IconBackground("Sage", .bright, [0xB6E38A, 0x74E0C2]),
        IconBackground("Sorbet", .bright, [0xFF9B7D, 0xFFD95E]),
    ]
}

/// One home screen icon: a sticker on a background. Icons and themes are separate choices:
/// picking one never changes the other (onboarding is the one place that matches a first icon to
/// a first theme).
///
/// The system remembers the chosen alternate icon across launches and updates, so
/// `UIApplication.alternateIconName` is the stored choice. iOS cannot draw an icon at runtime, so
/// every sticker and background pair ships as an appiconset (scripts/make_app_icons.py), and
/// every `id` except "AppIcon" is listed in project.yml (ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES).
/// The original names still work: AppIcon-<Background> is Strength, AppIcon-Habits-<Background>
/// is Small steps.
struct AppIconChoice: Identifiable, Hashable, Sendable {
    let sticker: IconSticker
    let background: IconBackground

    /// The appiconset name. "AppIcon" is the primary icon (Strength on Cobalt).
    var id: String {
        let name = "AppIcon-\(sticker.prefix)\(background.id)"
        return name == "AppIcon-Cobalt" ? "AppIcon" : name
    }

    /// "Sunset Small steps".
    var name: String { "\(background.id) \(sticker.title)" }

    /// nil for the primary icon, as `setAlternateIconName` expects.
    var alternateIconName: String? { id == "AppIcon" ? nil : id }

    static let all: [AppIconChoice] = IconSticker.all.flatMap { sticker in
        IconBackground.all.map { AppIconChoice(sticker: sticker, background: $0) }
    }

    /// The icon on the home screen now.
    @MainActor static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return all.first { $0.alternateIconName == name } ?? all[0]
    }

    /// The Classic icon in a theme's colour, if that theme has one (Sun and Lagoon do not).
    static func classic(_ theme: ThemeID, sticker: AppLogo) -> AppIconChoice? {
        let s = IconSticker.logo(sticker)
        return all.first { $0.background.kind == .classic && $0.background.id == theme.displayName && $0.sticker == s }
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
