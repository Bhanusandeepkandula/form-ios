import SwiftUI

/// Type roles (DESIGN.md §3): Space Grotesk everywhere, scaled with Dynamic Type through
/// `Font.custom(_:size:relativeTo:)`. Call sites never set tracking, case or point sizes;
/// numerals 44pt and up get the -1 % tracking automatically.
struct TextStyle {
    /// The Dynamic Type style the size scales with.
    var textStyle: Font.TextStyle
    var weight: Font.Weight? = nil
    /// Accepted for v3 call sites and ignored: every role is Space Grotesk.
    var design: Font.Design = .default
    /// Point size at the default Dynamic Type size. nil uses the text style's default size.
    var displaySize: CGFloat? = nil
    var monospacedDigits = false

    static var numeralHero: TextStyle { TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 88, monospacedDigits: true) }
    static var display: TextStyle { TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 48) }
    static var numeralLarge: TextStyle { TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 44, monospacedDigits: true) }
    static var largeTitle: TextStyle { TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 34) }
    static var title: TextStyle { TextStyle(textStyle: .title, weight: .bold, displaySize: 28) }
    static var numeralMedium: TextStyle { TextStyle(textStyle: .title2, weight: .semibold, displaySize: 28, monospacedDigits: true) }
    static var sectionTitle: TextStyle { TextStyle(textStyle: .title3, weight: .semibold, displaySize: 22) }
    static var headline: TextStyle { TextStyle(textStyle: .headline, weight: .semibold, displaySize: 17) }
    static var body: TextStyle { TextStyle(textStyle: .body, weight: .regular, displaySize: 17) }
    static var callout: TextStyle { TextStyle(textStyle: .subheadline, weight: .regular, displaySize: 15) }
    static var footnote: TextStyle { TextStyle(textStyle: .footnote, weight: .regular, displaySize: 13) }
    static var caption: TextStyle { TextStyle(textStyle: .caption, weight: .medium, displaySize: 12) }

    var size: CGFloat { displaySize ?? Self.defaultSize(textStyle) }

    var resolvedWeight: Font.Weight { weight ?? (textStyle == .headline ? .semibold : .regular) }

    /// -1 % on big numerals only (Space Grotesk is wide at display sizes).
    var tracking: CGFloat { size >= 44 ? -size * 0.01 : 0 }

    var font: Font {
        let font = FormFont.font(resolvedWeight, size: size, relativeTo: textStyle)
        return monospacedDigits ? font.monospacedDigit() : font
    }

    /// Unit beside a numeral ("kg", "kcal"): one step down, Medium.
    func unit() -> TextStyle {
        let unitSize: CGFloat = switch size {
        case 80...: 34
        case 44...: 28
        case 28...: 20
        case 20...: 15
        default: 13
        }
        return TextStyle(textStyle: textStyle, weight: .medium, displaySize: unitSize)
    }

    private static func defaultSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}

extension View {
    func textStyle(_ style: TextStyle) -> some View {
        font(style.font).tracking(style.tracking)
    }
}

/// Number + quieter unit on one baseline; digits roll when the value changes.
struct Numeral: View {
    @Environment(\.surfaceTone) private var tone
    var value: String
    var unit: String? = nil
    var style: TextStyle = .numeralLarge
    var color: Color? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value)
                .textStyle(style)
                .foregroundStyle(color ?? tone.ink)
                .contentTransition(.numericText())
                .accessibilityLabel(value == Format.missing ? "No data" : value)
            if let unit {
                Text(unit)
                    .textStyle(style.unit())
                    .foregroundStyle(color ?? tone.ink)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(style.size >= 80 ? 0.5 : 0.6)
        .accessibilityElement(children: .combine)
    }
}

enum Format {
    /// Placeholder for a missing value: an en dash (copy rule: no em dashes). VoiceOver reads "No data".
    static let missing = "–"

    static func number(_ value: Double, decimals: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.automatic))
    }

    static func compact(_ value: Double) -> String {
        value >= 1000 ? (value / 1000).formatted(.number.precision(.fractionLength(value >= 10_000 ? 0 : 1))) + "k" : number(value)
    }

    static func range(_ lower: Double, _ upper: Double, decimals: Int = 0) -> String {
        lower == upper ? number(lower, decimals: decimals) : "\(number(lower, decimals: decimals))–\(number(upper, decimals: decimals))"
    }
}
