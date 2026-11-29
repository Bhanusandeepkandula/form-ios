import SwiftUI
import FormCore

/// A titled list on one white panel: the first `limit` rows, then "See all" opens the rest in place.
struct ShortList<Item: Identifiable, Row: View>: View {
    let title: String
    let items: [Item]
    var limit = 3
    var emptyTitle: String? = nil
    @ViewBuilder let row: (Item) -> Row

    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let preview = LandingTrim.preview(items, limit: limit, expanded: expanded)
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: title, action: items.count > limit ? (expanded ? "Less" : "See all") : nil) {
                withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { expanded.toggle() }
            }
            VStack(spacing: 0) {
                if preview.visible.isEmpty, let emptyTitle {
                    Text(emptyTitle).textStyle(.headline).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
                }
                ForEach(Array(preview.visible.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().overlay(Palette.hairline) }
                    row(item)
                }
            }
            .landingPanel()
        }
    }
}
