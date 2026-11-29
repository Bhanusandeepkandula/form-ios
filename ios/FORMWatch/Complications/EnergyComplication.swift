import SwiftUI
import WidgetKit
import FormCore

/// Circular gauge: energy eaten against the plan.
struct EnergyComplication: Widget {
    let kind = "FORMEnergyComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ComplicationProvider()) { entry in
            EnergyComplicationView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Energy")
        .description("Energy eaten today.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct EnergyComplicationView: View {
    let snapshot: WatchSnapshot?

    var body: some View {
        Gauge(value: snapshot?.energyFraction ?? 0) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text(snapshot.map { WatchFormat.compact($0.eatenKcal) } ?? "–")
                .monospacedDigit()
        }
        .gaugeStyle(.accessoryCircular)
        .tint(WatchPalette.volt)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energy")
        .accessibilityValue(value)
    }

    private var value: String {
        guard let snapshot else { return String(localized: "Open FORM on iPhone") }
        guard let target = snapshot.kcalTarget else {
            return String(localized: "\(WatchFormat.whole(snapshot.eatenKcal)) kilocalories")
        }
        return String(localized: "\(WatchFormat.whole(snapshot.eatenKcal)) of \(WatchFormat.whole(target)) kilocalories")
    }
}
