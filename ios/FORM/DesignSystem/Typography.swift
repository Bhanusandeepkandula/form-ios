import SwiftUI

/// Type roles built on Apple's text styles so Dynamic Type, optical sizes and tracking come
/// from the system (DESIGN.md §3). SF Pro for words, SF Pro Rounded for numbers.
/// Call sites never set tracking, case or point sizes.
struct TextStyle {
    var textStyle: Font.TextStyle
    var weight: Font.Weight? = nil
    var design: Font.Design = .default
    /// Display numerals only: a size larger than Large Title that still scales with `textStyle`.
    var displaySize: CGFloat? = nil
    var monospacedDigits = false

    static var largeTitle: TextStyle { TextStyle(textStyle: .largeTitle, weight: .bold) }
    static var title: TextStyle { TextStyle(textStyle: .title2, weight: .bold) }
    static var sectionTitle: TextStyle { TextStyle(textStyle: .title3, weight: .semibold) }
    static var headline: TextStyle { TextStyle(textStyle: .headline) }
    static var body: TextStyle { TextStyle(textStyle: .body) }
    static var callout: TextStyle { TextStyle(textStyle: .subheadline) }
    static var footnote: TextStyle { TextStyle(textStyle: .footnote) }
    static var caption: TextStyle { TextStyle(textStyle: .caption, weight: .medium) }

    static var numeralHero: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .semibold, design: .rounded, displaySize: 60, monospacedDigits: true)
    }
    static var numeralLarge: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .semibold, design: .rounded, monospacedDigits: true)
    }
    static var numeralMedium: TextStyle {
        TextStyle(textStyle: .title2, weight: .semibold, design: .rounded, monospacedDigits: true)
    }

    /// Unit beside a numeral ("kg", "kcal"): quieter, same rounded design.
    func unit() -> TextStyle {
        switch textStyle {
        case .largeTitle where displaySize != nil: TextStyle(textStyle: .title2, weight: .medium, design: .rounded)
        case .largeTitle: TextStyle(textStyle: .title3, weight: .medium, design: .rounded)
        default: TextStyle(textStyle: .subheadline, weight: .medium, design: .rounded)
        }
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: TextStyle
    @ScaledMetric private var displaySize: CGFloat

    init(style: TextStyle) {
        self.style = style
        _displaySize = ScaledMetric(wrappedValue: style.displaySize ?? 17, relativeTo: style.textStyle)
    }

    func body(content: Content) -> some View {
        var font: Font = style.displaySize != nil
            ? .system(size: displaySize, weight: style.weight ?? .regular, design: style.design)
            : .system(style.textStyle, design: style.design, weight: style.weight)
        if style.monospacedDigits { font = font.monospacedDigit() }
        return content.font(font)
    }
}

extension View {
    func textStyle(_ style: TextStyle) -> some View { modifier(TextStyleModifier(style: style)) }
}

/// Number + quieter unit on one baseline; digits roll when the value changes.
struct Numeral: View {
    @Environment(\.surfaceTone) private var tone
    var value: String
    var unit: String? = nil
    var style: TextStyle = .numeralLarge
    var color: Color? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .textStyle(style)
                .foregroundStyle(color ?? tone.ink)
                .contentTransition(.numericText())
            if let unit {
                Text(unit)
                    .textStyle(style.unit())
                    .foregroundStyle(tone.ink2)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }
}

enum Format {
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
