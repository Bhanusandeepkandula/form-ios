import SwiftUI
import WidgetKit
import AppIntents
import FormCore

// Home Screen: one small widget per tracker, the medium Today (all five as tall capsules) and
// the large week chart. Lock Screen: circular gauges for steps, water and food (plus water's
// rectangular line). Theme canvas, Space Grotesk numerals; missing values show a dash.

// WidgetKit needs `init()` on every Widget, so each tracker gets a thin type over one shared configuration.
struct StepsWidget: Widget { var body: some WidgetConfiguration { TrackerWidget(tracker: .steps).body } }
struct WaterWidget: Widget { var body: some WidgetConfiguration { TrackerWidget(tracker: .water).body } }
struct FoodWidget: Widget { var body: some WidgetConfiguration { TrackerWidget(tracker: .food).body } }
struct ExerciseWidget: Widget { var body: some WidgetConfiguration { TrackerWidget(tracker: .exercise).body } }
struct SleepWidget: Widget { var body: some WidgetConfiguration { TrackerWidget(tracker: .sleep).body } }

@MainActor
struct TrackerWidget {
    let tracker: WidgetTracker

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.form.\(tracker.rawValue)", provider: SnapshotProvider()) { entry in
            TrackerWidgetView(tracker: tracker, entry: entry)
                .containerBackground(for: .widget) { TrackerBackground() }
                .widgetURL(tracker.link)
        }
        .configurationDisplayName(tracker.title)
        .description(summary)
        .supportedFamilies(families)
    }

    private var summary: String {
        switch tracker {
        case .steps: "Today's steps against your goal."
        case .water: "Today's water, with a one-tap glass."
        case .food: "Energy left in today's range."
        case .exercise: "Today's exercise minutes."
        case .sleep: "How long you slept last night."
        }
    }

    private var families: [WidgetFamily] {
        switch tracker {
        case .steps, .food: [.systemSmall, .accessoryCircular]
        case .water: [.systemSmall, .accessoryCircular, .accessoryRectangular]
        case .exercise, .sleep: [.systemSmall]
        }
    }
}

/// Theme canvas on the Home Screen, clear on the Lock Screen.
struct TrackerBackground: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: Color.clear
        default: WidgetPalette.canvas
        }
    }
}

struct TrackerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let tracker: WidgetTracker
    let entry: SnapshotEntry

    var body: some View {
        switch family {
        case .accessoryCircular: TrackerCircularView(tracker: tracker, reading: entry.reading(tracker), isPrivate: entry.isPrivate)
        case .accessoryRectangular: WaterRectangularView(water: entry.waterToday, isPrivate: entry.isPrivate)
        default:
            if entry.snapshot == nil, entry.water == nil {
                WidgetMessage(symbol: tracker.symbol, title: tracker.title, message: "Open FORM to set up")
            } else {
                TrackerSmallView(tracker: tracker, reading: entry.reading(tracker),
                                 isDemo: entry.snapshot?.isDemo ?? entry.water?.isDemo ?? false)
            }
        }
    }
}

/// Header, huge numeral, unit, capsule progress and caption. Water swaps the caption for +250.
struct TrackerSmallView: View {
    let tracker: WidgetTracker
    let reading: TrackerReading
    let isDemo: Bool

    var body: some View {
        WidgetColorReader { colors in
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeader(symbol: tracker.symbol, title: tracker.title, isDemo: isDemo, colors: colors)
                Spacer(minLength: 4)
                Text(reading.value)
                    .font(WidgetFont.numeral(44))
                    .kerning(-0.44)
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if !reading.unit.isEmpty {
                    Text(reading.unit).font(WidgetFont.label(13)).foregroundStyle(colors.ink2)
                }
                Spacer(minLength: 6)
                CapsuleProgress(fraction: reading.fraction, colors: colors)
                if tracker == .water {
                    HStack(alignment: .center) {
                        Text(reading.caption).font(WidgetFont.label(12)).foregroundStyle(colors.ink2)
                        Spacer(minLength: 4)
                        AddWaterButton(colors: colors)
                    }
                    .padding(.top, 6)
                } else {
                    Text(reading.caption)
                        .font(WidgetFont.label(12))
                        .foregroundStyle(colors.ink2)
                        .padding(.top, 6)
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(reading.accessibility)
        }
    }
}

/// "+250" pill. Runs `AddWaterIntent` in place, without opening the app.
struct AddWaterButton: View {
    let colors: WidgetColors

    var body: some View {
        Button(intent: AddWaterIntent(ml: 250)) {
            HStack(spacing: 2) {
                Image(systemName: "plus").font(.system(size: 11, weight: .heavy))
                Text(verbatim: "250").font(WidgetFont.label(14, weight: .bold, relativeTo: .subheadline)).monospacedDigit()
            }
            .foregroundStyle(colors.isFullColor ? colors.onAccent : Color.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(colors.isFullColor ? colors.accent : Color.primary.opacity(0.2)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add 250 millilitres")
        .accessibilityIdentifier("widget.water.add250")
    }
}

struct TrackerCircularView: View {
    let tracker: WidgetTracker
    let reading: TrackerReading
    let isPrivate: Bool

    var body: some View {
        if let fraction = reading.fraction {
            Gauge(value: min(max(fraction, 0), 1)) {
                Image(systemName: tracker.symbol)
            } currentValueLabel: {
                Text(reading.short).privacySensitive(isPrivate)
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel(reading.accessibility)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: tracker.symbol).font(.body)
                    Text(WidgetFormat.dash).font(.caption)
                }
            }
            .accessibilityLabel(reading.accessibility)
        }
    }
}

struct WaterRectangularView: View {
    let water: WaterSnapshot?
    let isPrivate: Bool

    var body: some View {
        if let s = water {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "drop.fill").font(.caption).accessibilityHidden(true)
                    Text(Hydration.litresValue(s.consumedMl))
                        .font(WidgetFont.numeral(17, relativeTo: .headline))
                        .privacySensitive(isPrivate)
                    Text("of \(Hydration.litres(s.goalMl))").font(.caption)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Gauge(value: s.fraction) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .widgetAccentable()
                    .privacySensitive(isPrivate)
                if s.currentStreak > 0 {
                    Label("\(s.currentStreak) days", systemImage: "flame.fill").font(.caption2)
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

// MARK: - Medium: Today

struct TodayWidget: Widget {
    let kind = "app.form.today"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetPalette.canvas }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Today")
        .description("Steps, water, food, exercise and sleep at a glance.")
        .supportedFamilies([.systemMedium])
    }
}

/// Five tall capsules, one per tracker: value on top, symbol below.
struct TodayWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        if entry.snapshot == nil, entry.water == nil {
            WidgetMessage(symbol: "sun.max.fill", title: "Today", message: "Open FORM to set up")
        } else {
            WidgetColorReader { colors in
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(symbol: "sun.max.fill", title: "Today", isDemo: entry.snapshot?.isDemo ?? false, colors: colors)
                    HStack(spacing: 10) {
                        ForEach(WidgetTracker.allCases, id: \.self) { tracker in
                            TodayColumn(tracker: tracker, reading: entry.reading(tracker), colors: colors)
                        }
                    }
                }
            }
        }
    }
}

private struct TodayColumn: View {
    let tracker: WidgetTracker
    let reading: TrackerReading
    let colors: WidgetColors

    var body: some View {
        VStack(spacing: 4) {
            Text(reading.short)
                .font(WidgetFont.numeral(15, relativeTo: .subheadline))
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            TallCapsule(fraction: reading.fraction, fill: (reading.fraction ?? 0) >= 1 ? colors.accent : colors.ink, colors: colors)
            Image(systemName: tracker.symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(colors.ink2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.accessibility)
    }
}

// MARK: - Large: week

struct WeekWidget: Widget {
    let kind = "app.form.week"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            WeekWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetPalette.canvas }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Your week")
        .description("Seven days of steps, with water, food, exercise and sleep averages.")
        .supportedFamilies([.systemLarge])
    }
}

struct WeekWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        if let s = entry.today, let week = s.trackers?.week, week.count == 7 {
            WidgetColorReader { colors in content(s, week: week, colors: colors) }
        } else {
            WidgetMessage(symbol: "chart.bar.fill", title: "Your week", message: "Open FORM to fill it in")
        }
    }

    private func content(_ s: WidgetSnapshot, week: [SnapshotDay], colors: WidgetColors) -> some View {
        let steps = week.map(\.steps)
        let known = steps.compactMap { $0 }
        let goal = s.trackers?.stepGoal ?? DailyInsights.defaultStepGoal
        let top = max(known.max() ?? 0, goal, 1)
        let average = known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
        return VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(symbol: "shoeprints.fill", title: "Your week", isDemo: s.isDemo, colors: colors)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(average.map { WidgetFormat.number($0) } ?? WidgetFormat.dash)
                    .font(WidgetFont.numeral(52))
                    .kerning(-0.52)
                    .foregroundStyle(colors.ink)
                    .minimumScaleFactor(0.5)
                Text("steps a day").font(WidgetFont.label(15)).foregroundStyle(colors.ink2)
            }
            .lineLimit(1)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(week.enumerated()), id: \.offset) { i, day in
                    VStack(spacing: 6) {
                        TallCapsule(fraction: day.steps.map { $0 / top }, fill: i == 6 ? colors.accent : colors.muted, colors: colors)
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(WidgetFont.label(12, weight: i == 6 ? .bold : .medium))
                            .foregroundStyle(i == 6 ? colors.ink : colors.ink2)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))), \(day.steps.map { "\(WidgetFormat.number($0)) steps" } ?? "no steps")")
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                WeekStat(symbol: "drop.fill", value: Self.average(week.map(\.waterMl)).map { Hydration.litresValue($0) + " L" }, label: "water", colors: colors)
                WeekStat(symbol: "fork.knife", value: Self.average(week.map(\.kcal)).map { WidgetFormat.compact($0) }, label: "kcal", colors: colors)
                WeekStat(symbol: "flame.fill", value: Self.average(week.map(\.exerciseMinutes)).map { WidgetFormat.number($0) + " min" }, label: "exercise", colors: colors)
                WeekStat(symbol: "moon.zzz.fill", value: Self.average(week.map(\.sleepMinutes)).map { WidgetFormat.duration(minutes: $0) }, label: "sleep", colors: colors)
            }
        }
    }

    /// Average of the days that have a value. nil when none do.
    static func average(_ values: [Double?]) -> Double? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }
}

private struct WeekStat: View {
    let symbol: String
    let value: String?
    let label: String
    let colors: WidgetColors

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(colors.accent).widgetAccentable()
            Text(value ?? WidgetFormat.dash)
                .font(WidgetFont.numeral(15, relativeTo: .subheadline))
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(WidgetFont.label(11)).foregroundStyle(colors.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Average \(label) \(value ?? "unknown")")
    }
}
