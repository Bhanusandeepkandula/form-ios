import SwiftUI
import FormCore

/// Page 3: the next planned meal and one button to log it as eaten.
struct MealPage: View {
    let snapshot: WatchSnapshot

    @Environment(WatchModel.self) private var model
    @State private var eaten = 0

    var body: some View {
        Group {
            if let meal = snapshot.nextMeal {
                VStack(spacing: 6) {
                    VStack(spacing: 4) {
                        Image(systemName: "fork.knife")
                            .font(.title3)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(WatchPalette.volt)
                            .accessibilityHidden(true)
                        Text(meal.name)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                        if let kcal = meal.plannedKcal {
                            Text("\(WatchFormat.whole(kcal)) kcal")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(WatchPalette.secondaryText)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Next meal")
                    .accessibilityValue(mealValue(meal))

                    Button("Ate it", systemImage: "checkmark") {
                        eaten += 1
                        model.markEaten(meal)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WatchPalette.volt)
                    .foregroundStyle(WatchPalette.onVolt)
                    .accessibilityLabel("Ate \(meal.name)")
                    .accessibilityInputLabels([Text("Ate it"), Text("Ate \(meal.name)")])
                    .accessibilityIdentifier("watch.meal.eaten")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WatchEmptyState(symbol: "checkmark.circle.fill", title: "All meals logged")
            }
        }
        // On the Group so the haptic still plays when the last meal leaves the page.
        .sensoryFeedback(.success, trigger: eaten)
        .accessibilityIdentifier("watch.meal")
    }

    private func mealValue(_ meal: SnapshotMeal) -> String {
        guard let kcal = meal.plannedKcal else { return meal.name }
        return String(localized: "\(meal.name), \(WatchFormat.whole(kcal)) kilocalories")
    }
}
