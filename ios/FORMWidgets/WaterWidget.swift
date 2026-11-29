import SwiftUI
import WidgetKit
import AppIntents
import FormCore

struct WaterEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: WaterSnapshot?

    /// Today's water. A snapshot from an earlier day means nothing logged yet today, against
    /// the last known goal.
    var today: WaterSnapshot? {
        guard let snapshot else { return nil }
        if snapshot.isCurrent(at: date, calendar: .current) { return snapshot }
        var fresh = snapshot
        fresh.day = Calendar.current.startOfDay(for: date)
        fresh.consumedMl = 0
        fresh.lastAddedAt = nil
        return fresh
    }
}

/// Reads only `water.json` in the App Group.
struct WaterProvider: TimelineProvider {
    func placeholder(in context: Context) -> WaterEntry {
        WaterEntry(date: .now, snapshot: WaterSnapshot.sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (WaterEntry) -> Void) {
        let stored = WaterSnapshotStore.shared.read()
        completion(WaterEntry(date: .now, snapshot: (context.isPreview && stored == nil) ? WaterSnapshot.sample() : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WaterEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let snapshot = WaterSnapshotStore.shared.read()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        // A second entry at midnight starts the new day at zero.
        let entries = [WaterEntry(date: now, snapshot: snapshot), WaterEntry(date: tomorrow, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(tomorrow.addingTimeInterval(3600))))
    }
}

/// Home Screen small: bottle, percent and a +250 button. Lock Screen: circular gauge and a
/// rectangular line with a linear gauge.
struct WaterWidget: Widget {
    let kind = "app.form.water"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WaterProvider()) { entry in
            WaterWidgetView(entry: entry)
                .containerBackground(for: .widget) { WaterWidgetBackground() }
                .widgetURL(FormLink.water)
        }
        .configurationDisplayName("Water")
        .description("Today's water against your goal.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

/// Canvas blue on the Home Screen, clear on the Lock Screen.
private struct WaterWidgetBackground: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .systemSmall: WidgetPalette.canvas
        default: Color.clear
        }
    }
}

struct WaterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WaterEntry

    var body: some View {
        switch family {
        case .accessoryCircular: WaterCircularView(snapshot: entry.today)
        case .accessoryRectangular: WaterRectangularView(snapshot: entry.today)
        default:
            if let s = entry.today {
                WaterSmallView(snapshot: s)
            } else {
                WidgetMessage(symbol: "drop.fill", title: "Water", message: "Open FORM to set up")
            }
        }
    }
}

enum WaterWidgetColors {
    /// Palette.seriesMove, water on the blue canvas.
    static var water: Color { WidgetPalette.hex(0x7DE3FF) }
}

/// Static bottle at widget size. Full colour fills with water; other modes use the accent group.
struct WidgetBottle: View {
    @Environment(\.widgetRenderingMode) private var mode
    let fraction: Double

    var body: some View {
        let colors = WidgetColors(mode: mode)
        GeometryReader { geo in
            let capH = geo.size.height * 0.08
            VStack(spacing: 2) {
                Capsule().fill(colors.ink.opacity(0.9))
                    .frame(width: geo.size.width * 0.36, height: capH)
                ZStack(alignment: .bottom) {
                    BottleShape().fill(colors.track.opacity(colors.isFullColor ? 0.55 : 1))
                    Rectangle()
                        .fill(colors.isFullColor ? WaterWidgetColors.water : Color.primary)
                        .frame(height: (geo.size.height - capH - 2) * CGFloat(min(max(fraction, 0), 1)))
                        .widgetAccentable()
                }
                .clipShape(BottleShape())
                .overlay(BottleShape().stroke(colors.ink.opacity(0.85), lineWidth: 2))
            }
        }
        .aspectRatio(0.56, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct WaterSmallView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WaterSnapshot

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                WidgetBottle(fraction: snapshot.fraction)
                    .frame(height: 70)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(verbatim: "\(snapshot.percent)")
                            .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(value: Double(snapshot.percent)))
                        Text(verbatim: "%").font(.widgetUnit)
                    }
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    Text(Hydration.volume(snapshot.consumedMl))
                        .font(.widgetUnit)
                        .foregroundStyle(colors.ink)
                    Text("of \(Hydration.litres(snapshot.goalMl))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(colors.ink2)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water \(Hydration.volume(snapshot.consumedMl)) of \(Hydration.litres(snapshot.goalMl)), \(snapshot.percent) percent")
            Spacer(minLength: 0)
            HStack {
                if snapshot.isDemo { WidgetDemoTag() }
                Spacer(minLength: 0)
                Button(intent: AddWaterIntent(ml: 250)) {
                    HStack(spacing: 2) {
                        Image(systemName: "plus").font(.caption.weight(.bold))
                        Text(verbatim: "250")
                    }
                    .font(.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit())
                    .foregroundStyle(colors.isFullColor ? WidgetPalette.onVolt : Color.primary)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Capsule().fill(colors.isFullColor ? WidgetPalette.volt : Color.primary.opacity(0.2)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add 250 millilitres")
            }
        }
    }
}

struct WaterCircularView: View {
    let snapshot: WaterSnapshot?

    var body: some View {
        if let s = snapshot {
            Gauge(value: s.fraction) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text(Hydration.litresValue(s.consumedMl))
                    .privacySensitive(!s.showsDetailOnLockScreen)
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel("Water \(Hydration.volume(s.consumedMl)) of \(Hydration.litres(s.goalMl))")
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "drop.fill").font(.title3)
                    .accessibilityLabel("Open FORM to set up water")
            }
        }
    }
}

struct WaterRectangularView: View {
    let snapshot: WaterSnapshot?

    var body: some View {
        if let s = snapshot {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "drop.fill").font(.caption).accessibilityHidden(true)
                    Text(Hydration.litresValue(s.consumedMl))
                        .font(.system(.headline, design: .rounded).monospacedDigit())
                        .privacySensitive(!s.showsDetailOnLockScreen)
                    Text("of \(Hydration.litres(s.goalMl))").font(.caption)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Gauge(value: s.fraction) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .widgetAccentable()
                    .privacySensitive(!s.showsDetailOnLockScreen)
                if s.currentStreak > 0 {
                    Label("\(s.currentStreak) days", systemImage: "flame.fill")
                        .font(.caption2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water \(Hydration.volume(s.consumedMl)) of \(Hydration.litres(s.goalMl)), \(s.currentStreak) day streak")
        } else {
            Label("Open FORM", systemImage: "drop.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
