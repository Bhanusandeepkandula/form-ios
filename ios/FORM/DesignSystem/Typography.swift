import SwiftUI

/// One text style = size + weight + design + tracking + case (DESIGN.md §3).
/// Call sites never set tracking or case themselves.
struct TextStyle {
    var size: CGFloat
    var weight: Font.Weight
    var relativeTo: Font.TextStyle
    var tracking: CGFloat = 0
    var textCase: Text.Case? = nil
    var monospacedDigits = false

    /// Same style without the case transform — for names and other user text.
    var original: TextStyle { var s = self; s.textCase = nil; return s }

    static var display: TextStyle { TextStyle(size: 44, weight: .heavy, relativeTo: .largeTitle, tracking: -1.6) }
    static var title: TextStyle { TextStyle(size: 28, weight: .bold, relativeTo: .title, tracking: -0.8) }
    static var headline: TextStyle { TextStyle(size: 17, weight: .semibold, relativeTo: .headline, tracking: -0.2) }
    static var body: TextStyle { TextStyle(size: 17, weight: .regular, relativeTo: .body) }
    static var callout: TextStyle { TextStyle(size: 15, weight: .medium, relativeTo: .callout) }
    static var caption: TextStyle { TextStyle(size: 13, weight: .medium, relativeTo: .caption) }
    static var label: TextStyle { TextStyle(size: 11, weight: .semibold, relativeTo: .caption2, tracking: 2.2, textCase: .uppercase) }

    static var numeralHero: TextStyle { TextStyle(size: 76, weight: .bold, relativeTo: .largeTitle, tracking: -3, monospacedDigits: true) }
    static var numeralLarge: TextStyle { TextStyle(size: 44, weight: .bold, relativeTo: .title, tracking: -1.6, monospacedDigits: true) }
    static var numeralMedium: TextStyle { TextStyle(size: 28, weight: .semibold, relativeTo: .title2, tracking: -0.8, monospacedDigits: true) }

    /// Unit beside a numeral: 42 % of its size, medium weight.
    func unit() -> TextStyle {
        TextStyle(size: (size * 0.42).rounded(), weight: .medium, relativeTo: relativeTo)
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: TextStyle
    @ScaledMetric private var size: CGFloat

    init(style: TextStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        var font = Font.system(size: size, weight: style.weight)
        if style.monospacedDigits { font = font.monospacedDigit() }
        return content
            .font(font)
            .tracking(style.tracking)
            .textCase(style.textCase)
    }
}

extension View {
    func textStyle(_ style: TextStyle) -> some View { modifier(TextStyleModifier(style: style)) }
}

/// Large numeral + small unit, baseline aligned, animated on change (DESIGN.md §5.6).
struct Numeral: View {
    var value: String
    var unit: String? = nil
    var style: TextStyle = .numeralLarge
    var color: Color = Palette.ink
    var unitColor: Color? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .textStyle(style)
                .foregroundStyle(color)
                .contentTransition(.numericText())
            if let unit {
                Text(unit)
                    .textStyle(style.unit())
                    .foregroundStyle(unitColor ?? color.opacity(0.8))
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
