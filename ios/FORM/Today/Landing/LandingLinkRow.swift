import SwiftUI

/// A plain list row: symbol, title, a trailing number and a chevron.
struct LandingLinkRow: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let title: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, size: 32)
            Text(title).textStyle(.headline).foregroundStyle(tone.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            if let value {
                Text(value).textStyle(.callout).foregroundStyle(tone.ink2).monospacedDigit()
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
