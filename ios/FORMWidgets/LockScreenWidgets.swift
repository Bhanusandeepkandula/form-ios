import SwiftUI
import WidgetKit
import FormCore

/// Lock Screen summary: steps, water and food as three short lines, and an inline line for the
/// date row. Numbers are redacted while locked unless the person allowed details. The per-tracker
/// circular gauges live in `TrackerWidget`.
struct LockScreenWidget: Widget {
    let kind = "app.form.lockScreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            LockScreenWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Today summary")
        .description("Steps, water and food left, on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private static let trackers: [WidgetTracker] = [.steps, .water, .food]

    var body: some View {
        switch family {
        case .accessoryInline:
            let steps = entry.reading(.steps), water = entry.reading(.water)
            Label {
                Text("\(steps.short) steps, \(water.short)").privacySensitive(entry.isPrivate)
            } icon: {
                Image(systemName: "shoeprints.fill")
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Self.trackers, id: \.self) { tracker in
                    let reading = entry.reading(tracker)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: tracker.symbol).font(.caption2.weight(.bold)).frame(width: 14).accessibilityHidden(true)
                        Text(reading.value)
                            .font(WidgetFont.numeral(15, relativeTo: .headline))
                            .privacySensitive(entry.isPrivate)
                        Text(reading.unit).font(.caption2)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .widgetAccentable(tracker == .steps)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.trackers.map { entry.reading($0).accessibility }.joined(separator: ", "))
        }
    }
}
