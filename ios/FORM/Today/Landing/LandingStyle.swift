import SwiftUI

// Shared styling for tab landings after the declutter pass: a display numeral for heroes
// and the white panel that holds landing lists.

extension TextStyle {
    /// The biggest hero numeral (water percent, today's kcal, body weight). Scales with Dynamic Type.
    static var numeralDisplay: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .bold, design: .rounded, displaySize: 76, monospacedDigits: true)
    }
}

extension View {
    /// White rounded panel for landing content (no title).
    func landingPanel(padding: CGFloat = Space.m) -> some View {
        tone(.panel)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
    }
}
