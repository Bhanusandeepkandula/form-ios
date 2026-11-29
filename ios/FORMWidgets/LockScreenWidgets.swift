import SwiftUI
import WidgetKit
import FormCore

/// Lock Screen: a circular energy gauge and a rectangular energy line with the next meal.
/// Numbers are privacy-sensitive by default, so they are redacted while the iPhone is locked.
struct LockScreenWidget: Widget {
    let kind = "app.form.lockScreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            LockScreenWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Energy")
        .description("Today's energy against your range.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

struct LockScreenWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: RectangularEnergyView(snapshot: entry.today)
        default: CircularEnergyView(snapshot: entry.today)
        }
    }
}

struct CircularEnergyView: View {
    let snapshot: WidgetSnapshot?

    var body: some View {
        if let s = snapshot, let target = s.calorieTarget {
            Gauge(value: min(s.eatenKcal, target.upper), in: 0...max(target.upper, 1)) {
                Text("kcal")
            } currentValueLabel: {
                Text(WidgetFormat.compact(s.eatenKcal))
                    .privacySensitive(!s.showsDetailOnLockScreen)
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel("Energy \(WidgetFormat.number(s.eatenKcal)) of \(WidgetFormat.range(target)) kilocalories")
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "fork.knife").font(.title3)
                    .accessibilityLabel("Open FORM to start today")
            }
        }
    }
}

struct RectangularEnergyView: View {
    let snapshot: WidgetSnapshot?

    var body: some View {
        if let s = snapshot {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(WidgetFormat.number(s.eatenKcal))
                        .font(.system(.headline, design: .rounded).monospacedDigit())
                    if let t = s.calorieTarget {
                        Text("of \(WidgetFormat.range(t)) kcal").font(.caption)
                    }
                }
                .privacySensitive(!s.showsDetailOnLockScreen)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                if let t = s.calorieTarget {
                    Gauge(value: min(s.eatenKcal, t.upper), in: 0...max(t.upper, 1)) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .widgetAccentable()
                }
                Text(s.nextMeal.map { "Next: \($0.name)" } ?? "No meals left today")
                    .font(.caption)
                    .lineLimit(1)
                    .privacySensitive(!s.showsDetailOnLockScreen)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("FORM").font(.headline)
                Text("Open FORM to start today").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
