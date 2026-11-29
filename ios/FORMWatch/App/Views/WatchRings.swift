import SwiftUI

/// Concentric progress rings, outermost first. Decorative: the page that uses it supplies the
/// accessibility label and value.
struct WatchRings: View {
    struct Ring: Identifiable {
        let id: String
        let progress: Double
        let color: Color
    }

    var lineWidth: CGFloat = 8
    let rings: [Ring]
    var gap: CGFloat = 2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.element.id) { index, ring in
                let inset = lineWidth / 2 + CGFloat(index) * (lineWidth + gap)
                Circle()
                    .stroke(ring.color.opacity(0.25), lineWidth: lineWidth)
                    .padding(inset)
                Circle()
                    .trim(from: 0, to: min(max(ring.progress, 0), 1))
                    .stroke(ring.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(inset)
                    .animation(reduceMotion ? nil : .spring(duration: 0.6), value: ring.progress)
            }
        }
        .accessibilityHidden(true)
    }
}
