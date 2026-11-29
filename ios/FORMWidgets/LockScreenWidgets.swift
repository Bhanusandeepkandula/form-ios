import SwiftUI
import WidgetKit
import FormCore

/// Lock Screen: a circular energy gauge, a rectangular energy and protein view, and an inline
/// kcal line. Numbers are privacy-sensitive by default, so they are redacted while locked.
struct LockScreenWidget: Widget {
    let kind = "app.form.lockScreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            LockScreenWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Energy")
        .description("Today's energy and protein against your range.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: RectangularEnergyView(snapshot: entry.today)
        case .accessoryInline: InlineEnergyView(snapshot: entry.today)
        default: CircularEnergyView(snapshot: entry.today)
        }
    }
}

struct CircularEnergyView: View {
    let snapshot: WidgetSnapshot?

    var body: some View {
        if let s = snapshot, let target = s.calorieTarget {
            Gauge(value: min(s.eatenKcal, target.upper), in: 0...max(target.upper, 1)) {
                Image(systemName: "flame.fill")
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
                Image(systemName: "flame.fill").font(.title3)
                    .accessibilityLabel("Open FORM to start today")
            }
        }
    }
}

struct RectangularEnergyView: View {
    let snapshot: WidgetSnapshot?

    var body: some View {
        if let s = snapshot {
            VStack(alignment: .leading, spacing: 3) {
                GaugeLine(symbol: "flame.fill", value: s.eatenKcal, target: s.calorieTarget, unit: "kcal",
                          isPrivate: !s.showsDetailOnLockScreen)
                GaugeLine(symbol: "p.circle.fill", value: s.eatenProteinG, target: s.proteinTarget, unit: "g",
                          isPrivate: !s.showsDetailOnLockScreen)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TodayAccessibility.text(s))
        } else {
            Label("Open FORM", systemImage: "flame.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Symbol, number and a thin linear gauge to the top of the range.
private struct GaugeLine: View {
    let symbol: String
    let value: Double
    let target: ValueRange?
    let unit: String
    let isPrivate: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: symbol).font(.caption).accessibilityHidden(true)
                Text(WidgetFormat.number(value))
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .privacySensitive(isPrivate)
                Text(unit).font(.caption)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if let target {
                Gauge(value: min(value, target.upper), in: 0...max(target.upper, 1)) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .widgetAccentable()
                    .privacySensitive(isPrivate)
            }
        }
    }
}

struct InlineEnergyView: View {
    let snapshot: WidgetSnapshot?

    var body: some View {
        if let s = snapshot {
            Label {
                Text("\(WidgetFormat.number(s.eatenKcal)) kcal").privacySensitive(!s.showsDetailOnLockScreen)
            } icon: {
                Image(systemName: "flame.fill")
            }
        } else {
            Label("Open FORM", systemImage: "flame.fill")
        }
    }
}
