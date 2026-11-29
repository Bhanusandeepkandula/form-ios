import SwiftUI
import FormCore

/// Page 2: water as a big percentage and one add button. Turn the Digital Crown over the
/// numbers to change the amount the button adds.
struct WaterPage: View {
    let snapshot: WatchSnapshot

    @Environment(WatchModel.self) private var model
    @Environment(\.calendar) private var calendar
    @State private var crown = Double(WatchWaterPicker.defaultIndex)
    @State private var adds = 0
    @ScaledMetric(relativeTo: .largeTitle) private var percentSize: CGFloat = 44

    private var amount: Double { WatchWaterPicker.amount(for: crown) }
    private var amountText: String { WatchFormat.whole(amount) }

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(snapshot.waterPercent, format: .number)
                        .font(.system(size: percentSize, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(snapshot.waterPercent)))
                    Text("%")
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(WatchPalette.volt)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

                Text("\(WatchFormat.whole(snapshot.waterMl)) of \(WatchFormat.whole(snapshot.waterGoalMl)) ml")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(WatchPalette.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water")
            .accessibilityValue("\(snapshot.waterPercent) percent, \(WatchFormat.whole(snapshot.waterMl)) of \(WatchFormat.whole(snapshot.waterGoalMl)) millilitres")
            // Crown picks the amount while this area has focus (tap it). Touch still adds the
            // default amount, and VoiceOver users adjust it on the button.
            .focusable()
            .digitalCrownRotation($crown, from: 0, through: Double(WatchWaterPicker.amounts.count - 1), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)

            Button(action: add) {
                Label {
                    Text("+\(amountText)")
                        .monospacedDigit()
                        .contentTransition(.numericText(value: amount))
                } icon: {
                    Image(systemName: "drop.fill")
                        .symbolEffect(.bounce, value: adds)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchPalette.volt)
            .foregroundStyle(WatchPalette.onVolt)
            .sensoryFeedback(.success, trigger: adds)
            .accessibilityLabel("Add \(amountText) millilitres")
            .accessibilityInputLabels([Text("Add water"), Text("Add \(amountText)")])
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: crown = min(crown + 1, Double(WatchWaterPicker.amounts.count - 1))
                case .decrement: crown = max(crown - 1, 0)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("watch.water.add")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func add() {
        adds += 1
        model.addWater(amount, calendar: calendar)
    }
}
