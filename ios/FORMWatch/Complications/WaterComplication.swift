import SwiftUI
import WidgetKit
import FormCore

/// Water against today's goal: a curved gauge in a corner, or a circular gauge.
struct WaterComplication: Widget {
    let kind = "FORMWaterComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ComplicationProvider()) { entry in
            WaterComplicationView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Water")
        .description("Water against today's goal.")
        .supportedFamilies([.accessoryCorner, .accessoryCircular])
    }
}

struct WaterComplicationView: View {
    let snapshot: WatchSnapshot?

    @Environment(\.widgetFamily) private var family

    private var fraction: Double { snapshot?.waterFraction ?? 0 }
    private var percentText: String { snapshot.map { "\($0.waterPercent)%" } ?? "–" }

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water")
            .accessibilityValue(value)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCorner:
            Image(systemName: "drop.fill")
                .font(.title3)
                .foregroundStyle(WatchPalette.volt)
                .widgetAccentable()
                .widgetLabel {
                    Gauge(value: fraction) {
                        Text("Water")
                    } currentValueLabel: {
                        Text(percentText)
                    }
                    .tint(WatchPalette.volt)
                }
        default:
            Gauge(value: fraction) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text(percentText)
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(WatchPalette.volt)
            .widgetAccentable()
        }
    }

    private var value: String {
        guard let snapshot else { return String(localized: "Open FORM on iPhone") }
        return String(localized: "\(snapshot.waterPercent) percent, \(WatchFormat.whole(snapshot.waterMl)) of \(WatchFormat.whole(snapshot.waterGoalMl)) millilitres")
    }
}
