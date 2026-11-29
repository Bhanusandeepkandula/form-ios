import SwiftUI
import FormCore

/// Readiness as three ring segments: low fills one, normal two, good three. FORM has no
/// readiness score, so the ring shows the level, never a made-up number.
struct ReadinessRing: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let level: ReadinessLevel
    var size: CGFloat = 96
    var lineWidth: CGFloat = 10

    @State private var shown = false

    private var filled: Int {
        switch level {
        case .low: 1
        case .normal: 2
        case .good: 3
        }
    }

    private var color: Color { level == .low ? tone.attention : tone.accent }

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let gap = 0.025
                let start = Double(i) / 3 + gap / 2
                let end = Double(i + 1) / 3 - gap / 2
                Circle()
                    .trim(from: start, to: end)
                    .stroke(tone.track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                Circle()
                    .trim(from: start, to: shown && i < filled ? end : start)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .animation(Motion.resolve(Motion.fill.delay(Double(i) * 0.08), reduceMotion: reduceMotion), value: shown)
            }
            .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Image(systemName: Self.symbol(level))
                    .font(.system(size: size * 0.2, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(color)
                    .contentTransition(.symbolEffect(.replace))
                Text(level.title)
                    .textStyle(.headline)
                    .foregroundStyle(tone.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(lineWidth * 1.5)
        }
        .frame(width: size, height: size)
        .padding(lineWidth / 2)
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Readiness")
        .accessibilityValue(level.title)
    }

    static func symbol(_ level: ReadinessLevel) -> String {
        switch level {
        case .low: "battery.25percent"
        case .normal: "battery.75percent"
        case .good: "battery.100percent"
        }
    }
}
