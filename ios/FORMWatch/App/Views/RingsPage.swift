import SwiftUI
import FormCore

/// Page 1: energy, protein and steps as rings, energy eaten in the middle.
struct RingsPage: View {
    let snapshot: WatchSnapshot

    private let lineWidth: CGFloat = 8

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                WatchRings(lineWidth: lineWidth, rings: [
                    WatchRings.Ring(id: "energy", progress: snapshot.energyFraction, color: WatchPalette.volt),
                    WatchRings.Ring(id: "protein", progress: snapshot.proteinFraction, color: WatchPalette.protein),
                    WatchRings.Ring(id: "steps", progress: snapshot.stepsFraction, color: WatchPalette.move),
                ])
                VStack(spacing: 0) {
                    Text(WatchFormat.whole(snapshot.eatenKcal))
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .contentTransition(.numericText(value: snapshot.eatenKcal))
                    Text("kcal")
                        .font(.caption2)
                        .foregroundStyle(WatchPalette.secondaryText)
                }
                // Keeps the number inside the innermost ring.
                .padding(lineWidth * 3 + 6)
            }
            .aspectRatio(1, contentMode: .fit)
            .containerRelativeFrame(.vertical) { height, _ in height * 0.68 }

            HStack(spacing: 16) {
                WatchStat(symbol: "p.circle.fill", value: "\(WatchFormat.whole(snapshot.eatenProteinG)) g", tint: WatchPalette.protein)
                WatchStat(symbol: "figure.walk", value: snapshot.steps.map(WatchFormat.whole) ?? "–", tint: WatchPalette.move)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today")
        .accessibilityValue(accessibilitySummary)
        .accessibilityIdentifier("watch.rings")
    }

    private var accessibilitySummary: String {
        var parts: [String] = []
        if let target = snapshot.kcalTarget {
            parts.append(String(localized: "\(WatchFormat.whole(snapshot.eatenKcal)) of \(WatchFormat.whole(target)) kilocalories"))
        } else {
            parts.append(String(localized: "\(WatchFormat.whole(snapshot.eatenKcal)) kilocalories"))
        }
        if let target = snapshot.proteinTargetG {
            parts.append(String(localized: "\(WatchFormat.whole(snapshot.eatenProteinG)) of \(WatchFormat.whole(target)) grams protein"))
        } else {
            parts.append(String(localized: "\(WatchFormat.whole(snapshot.eatenProteinG)) grams protein"))
        }
        if let steps = snapshot.steps {
            parts.append(String(localized: "\(WatchFormat.whole(steps)) of \(WatchFormat.whole(snapshot.stepGoal)) steps"))
        }
        return parts.joined(separator: ", ")
    }
}
