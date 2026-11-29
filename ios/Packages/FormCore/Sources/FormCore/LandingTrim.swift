import Foundation

/// Rules that keep tab landings short: lists show a few rows until opened, headlines stay at
/// six words or fewer, and long notices get a short line (the full text lives behind an info button).
public enum LandingTrim {
    /// Most words a landing headline or line may use.
    public static let maxWords = 6
    /// Rows a landing list shows before "See all".
    public static let listLimit = 3

    /// The rows to show and how many stay hidden. Expanded shows everything.
    public static func preview<T>(_ items: [T], limit: Int = listLimit, expanded: Bool) -> (visible: [T], hidden: Int) {
        let limit = max(limit, 0)
        guard !expanded, items.count > limit else { return (items, 0) }
        return (Array(items.prefix(limit)), items.count - limit)
    }

    /// Words in a line, counting a number with its unit as two words.
    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// True when the line fits a landing page.
    public static func fits(_ text: String, maxWords: Int = maxWords) -> Bool {
        wordCount(text) <= maxWords
    }
}

extension TrainingNote {
    /// One short line for the landing page. The full `message` sits behind an info button.
    public var shortMessage: String {
        switch self {
        case .notCleared: "Gentle work until cleared"
        case .restricted: "Clinician limits apply"
        case .fewerDaysAvailable: "Fewer days this week"
        case .injuryAdjusted: "Sore areas swapped out"
        case .checkEquipmentRatings: "Check equipment weight ratings"
        case .startLight: "Start light"
        case .buildingTowardTarget: "Building to 150 min"
        case .targetReached: "150 min planned"
        }
    }

    /// Safety notes stay visible on the landing; the rest move to the detail sheet.
    public var isSafety: Bool {
        switch self {
        case .notCleared, .restricted: true
        default: false
        }
    }
}
