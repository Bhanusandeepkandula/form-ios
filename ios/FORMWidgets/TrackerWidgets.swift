import SwiftUI
import WidgetKit
import AppIntents
import FormCore

// The Home Screen and Lock Screen collection, on GO-style tiles (GOStyle.swift). Kind ids are
// unchanged from earlier versions so placed widgets keep working; three new kinds join them:
// steps week (staircase), steps ruler (white tile) and water glasses (dot grid).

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
                .containerBackground(for: .widget) { GOBackground(glow: GOAccent.of(tracker)) }
                .widgetURL(tracker.link)
        }
        .configurationDisplayName(name)
        .description(summary)
        .supportedFamilies(families)
    }

    private var name: String {
        switch tracker {
        case .steps: "Steps"
        case .water: "Water bottle"
        case .food: "Food"
        case .exercise: "Exercise"
        case .sleep: "Sleep"
        }
    }

    private var summary: String {
        switch tracker {
        case .steps: "Today's steps, how they compare with your average, and your goal ring."
        case .water: "Your bottle filling up, with a button that adds a glass."
        case .food: "Energy left today, with protein on the medium size."
        case .exercise: "Today's exercise minutes and your active days this week."
        case .sleep: "Last night's sleep and the time left until bedtime."
        }
    }

    private var families: [WidgetFamily] {
        switch tracker {
        case .steps, .water: [.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        case .food: [.systemSmall, .systemMedium, .accessoryCircular]
        case .exercise: [.systemSmall]
        case .sleep: [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        }
    }
}

/// The tile on the Home Screen, clear on the Lock Screen.
struct GOBackground: View {
    @Environment(\.widgetFamily) private var family
    var glow: Color? = nil
    var light = false

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: Color.clear
        default: GOTile(glow: glow, light: light)
        }
    }
}

struct TrackerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let tracker: WidgetTracker
    let entry: SnapshotEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            TrackerCircularView(tracker: tracker, reading: entry.reading(tracker), isPrivate: entry.isPrivate)
        case .accessoryRectangular:
            if tracker == .water {
                WaterRectangularView(water: entry.waterToday, isPrivate: entry.isPrivate)
            } else {
                TrackerRectangularView(tracker: tracker, entry: entry)
            }
        case .accessoryInline:
            TrackerInlineView(tracker: tracker, entry: entry)
        case .systemMedium:
            Group {
                if tracker == .sleep { SleepMediumView(entry: entry) } else { FoodMediumView(entry: entry) }
            }
            .goSampleTag(entry.isDemo)
        default:
            Group {
                switch tracker {
                case .steps: StepsSmallView(entry: entry)
                case .water: WaterBottleView(entry: entry)
                case .food: FoodSmallView(entry: entry)
                case .exercise: ExerciseSmallView(entry: entry)
                case .sleep: SleepSmallView(entry: entry)
                }
            }
            .goSampleTag(entry.isDemo, alignment: tracker == .water ? .bottomLeading : .topTrailing)
        }
    }
}

// MARK: - Steps

/// Small: big number, the trend against the six-day average, and the goal ring.
struct StepsSmallView: View {
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(.steps)
        if !r.hasValue {
            GOEmpty(symbol: WidgetTracker.steps.symbol, label: "Steps", color: GOAccent.steps)
        } else {
            GOColorReader { c in
                ZStack(alignment: .bottomTrailing) {
                    GOPoster(symbol: WidgetTracker.steps.symbol, size: 120, colors: c).offset(x: 30, y: -40)
                    VStack(alignment: .leading, spacing: 0) {
                        GONumeral(text: r.value, size: 38, colors: c)
                        GOLabel(text: "Steps", colors: c)
                        Spacer(minLength: 6)
                        HStack(alignment: .bottom, spacing: 6) {
                            VStack(alignment: .leading, spacing: 6) {
                                trend(c)
                                average(c)
                            }
                            Spacer(minLength: 0)
                            GORing(fraction: r.fraction, color: GOAccent.steps, colors: c, width: 8)
                                .frame(width: 48, height: 48)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibility(r))
            }
        }
    }

    private func trend(_ c: GOColors) -> some View {
        let t = entry.stepsTrend
        let up = (t ?? 0) >= 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 10, weight: .heavy))
                Text(t.map { "\(Int(abs($0) * 100).formatted())%" } ?? WidgetFormat.dash)
                    .font(WidgetFont.numeral(14, relativeTo: .subheadline))
            }
            .foregroundStyle(c.tint(GOAccent.steps))
            .widgetAccentable()
            Text(t == nil ? "No average yet" : up ? "Above average" : "Below average")
                .font(WidgetFont.label(9, relativeTo: .caption2)).foregroundStyle(c.ink2)
        }
        .lineLimit(1)
    }

    private func average(_ c: GOColors) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.stepsAverage.map { WidgetFormat.number($0) } ?? WidgetFormat.dash)
                .font(WidgetFont.numeral(14, relativeTo: .subheadline)).foregroundStyle(c.ink)
            Text("Avg a day").font(WidgetFont.label(9, relativeTo: .caption2)).foregroundStyle(c.ink2)
        }
        .lineLimit(1)
    }

    private func accessibility(_ r: TrackerReading) -> String {
        var parts = [r.accessibility]
        if let t = entry.stepsTrend { parts.append("\(Int(abs(t) * 100)) percent \(t >= 0 ? "above" : "below") your average") }
        if let a = entry.stepsAverage { parts.append("average \(WidgetFormat.number(a)) a day") }
        return parts.joined(separator: ", ")
    }
}

/// Medium: number, goal and percent done, with the week as a staircase.
struct StepsWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.form.stepsWeek", provider: SnapshotProvider()) { entry in
            StepsWeekView(entry: entry)
                .goSampleTag(entry.isDemo, alignment: .bottomTrailing)
                .containerBackground(for: .widget) { GOTile(glow: GOAccent.stairs[2]) }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Steps week")
        .description("Today's steps against your goal, with the week climbing beside them.")
        .supportedFamilies([.systemMedium])
    }
}

struct StepsWeekView: View {
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(.steps)
        if !r.hasValue {
            GOEmpty(symbol: "chart.bar.fill", label: "Steps • Week", color: GOAccent.steps)
        } else {
            GOColorReader { c in
                let week = entry.weekSteps.isEmpty ? [Double?](repeating: nil, count: 7) : entry.weekSteps
                let best = week.compactMap { $0 }.max() ?? 0
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 12) {
                            GOStat(symbol: "flag.fill", value: WidgetFormat.number(entry.stepGoal), label: "Daily goal", color: GOAccent.steps, colors: c)
                            Rectangle().fill(c.track).frame(width: 1, height: 26)
                            GOStat(symbol: "checkmark.circle.fill", value: r.fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? WidgetFormat.dash,
                                   label: "Completed", color: GOAccent.steps, colors: c)
                        }
                        Spacer(minLength: 6)
                        GONumeral(text: r.value, size: 40, colors: c)
                        GOLabel(text: "Steps", colors: c)
                    }
                    .layoutPriority(1)
                    StaircaseBars(values: week, top: max(best, entry.stepGoal), colors: c)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibility(r, week: week))
            }
        }
    }

    private func accessibility(_ r: TrackerReading, week: [Double?]) -> String {
        let days = week.map { $0.map { WidgetFormat.number($0) } ?? "no data" }.joined(separator: ", ")
        return "\(r.accessibility). Last seven days: \(days)"
    }
}

/// Medium, white tile: a tick ruler from 0 to the goal, with distance, active minutes and goal.
struct StepsRulerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.form.stepsRuler", provider: SnapshotProvider()) { entry in
            StepsRulerView(entry: entry)
                .goSampleTag(entry.isDemo, light: true, alignment: .bottomTrailing)
                .containerBackground(for: .widget) { GOTile(light: true) }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Steps ruler")
        .description("A ruler that fills toward your step goal, with distance and active minutes.")
        .supportedFamilies([.systemMedium])
    }
}

struct StepsRulerView: View {
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(.steps)
        if !r.hasValue {
            GOEmpty(symbol: "ruler.fill", label: "Steps • Today", color: GOAccent.steps, light: true)
        } else {
            GOColorReader(light: true) { c in
                let t = entry.today?.trackers
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            GONumeral(text: r.value, size: 38, colors: c)
                            GOLabel(text: "Steps • Today", colors: c)
                        }
                        .layoutPriority(1)
                        Spacer(minLength: 0)
                        HStack(alignment: .top, spacing: 10) {
                            GOStat(symbol: "point.topleft.down.to.point.bottomright.curvepath.fill",
                                   value: t?.distanceMeters.map { WidgetFormat.distance(meters: $0) } ?? WidgetFormat.dash,
                                   label: "Distance", color: GOAccent.distance, colors: c)
                            GOStat(symbol: "bolt.fill", value: t?.exerciseMinutes.map { WidgetFormat.number($0) } ?? WidgetFormat.dash,
                                   unit: t?.exerciseMinutes == nil ? "" : "min", label: "Active", color: GOAccent.active, colors: c)
                            GOStat(symbol: "flag.fill", value: r.fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? WidgetFormat.dash,
                                   label: "Of goal", color: GOAccent.energy, colors: c)
                        }
                    }
                    TickRuler(fraction: r.fraction, goal: entry.stepGoal, color: c.ink, colors: c)
                        .frame(maxHeight: .infinity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(r.accessibility)
            }
        }
    }
}

// MARK: - Water

/// Small: the real bottle filling up, the millilitres and a + button that logs a glass in place.
struct WaterBottleView: View {
    let entry: SnapshotEntry

    var body: some View {
        if let w = entry.waterToday {
            GOColorReader { c in
                ZStack(alignment: .bottomTrailing) {
                    HStack {
                        BottleFill(fraction: w.fraction, colors: c)
                            .padding(.vertical, -4)
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .trailing, spacing: 0) {
                        AddWaterButton(ml: 250, showsAmount: false, colors: c)
                        Spacer(minLength: 0)
                        GONumeral(text: WidgetFormat.number(w.consumedMl), size: 40, colors: c)
                        Text("ml").font(WidgetFont.label(14, weight: .semibold)).foregroundStyle(c.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(entry.reading(.water).accessibility)
            }
        } else {
            GOEmpty(symbol: WidgetTracker.water.symbol, label: "Water", color: GOAccent.water)
        }
    }
}

/// The square bottle from the app's catalogue (copied into the widget's assets), water drawn
/// inside its mask up to `fraction`, glass on top.
struct BottleFill: View {
    let fraction: Double
    let colors: GOColors
    /// The square bottle's water span on its canvas (design/bottles/README.md).
    private let top: CGFloat = 0.1606
    private let bottom: CGFloat = 0.9417

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack {
                Rectangle()
                    .fill(colors.isFullColor
                          ? AnyShapeStyle(LinearGradient(colors: [GOAccent.water.opacity(0.85), Color(red: 0.16, green: 0.24, blue: 0.85)],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Color.primary.opacity(0.6)))
                    .frame(height: h * (bottom - top) * CGFloat(min(max(fraction, 0), 1)))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, h * (1 - bottom))
                    .mask { Image("Bottles/squareBottle-mask").resizable() }
                    .widgetAccentable()
                Image("Bottles/squareBottle-glass")
                    .resizable()
                    .widgetAccentedRenderingMode(.desaturated)
            }
        }
        .aspectRatio(0.5, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A + pill (glass and plus, optionally the amount). Runs `AddWaterIntent` in place, without opening the app.
struct AddWaterButton: View {
    let ml: Int
    var showsAmount = true
    let colors: GOColors

    var body: some View {
        Button(intent: AddWaterIntent(ml: ml)) {
            HStack(spacing: 3) {
                Image(systemName: showsAmount ? "plus" : "drop.fill").font(.system(size: 12, weight: .heavy))
                if showsAmount {
                    Text(verbatim: "\(ml)").font(WidgetFont.label(14, weight: .bold, relativeTo: .subheadline)).monospacedDigit()
                } else {
                    Image(systemName: "plus").font(.system(size: 12, weight: .heavy))
                }
            }
            .foregroundStyle(colors.isFullColor ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(colors.isFullColor ? Color.white.opacity(0.16) : Color.primary.opacity(0.2)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(colors.isFullColor ? 0.2 : 0), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(ml) millilitres")
        .accessibilityIdentifier("widget.water.add\(ml)")
    }
}

/// Medium: percent, a dot per glass toward the goal, and two add buttons.
struct WaterGlassesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.form.waterGlasses", provider: SnapshotProvider()) { entry in
            WaterGlassesView(entry: entry)
                .goSampleTag(entry.isDemo, alignment: .bottomTrailing)
                .containerBackground(for: .widget) { GOTile(glow: GOAccent.water) }
                .widgetURL(FormLink.water)
        }
        .configurationDisplayName("Water glasses")
        .description("A dot for every glass toward your goal, with buttons to add water.")
        .supportedFamilies([.systemMedium])
    }
}

struct WaterGlassesView: View {
    let entry: SnapshotEntry

    var body: some View {
        if let w = entry.waterToday, let glasses = entry.waterGlasses {
            GOColorReader { c in
                let few = glasses.total <= 8
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        GOLabel(text: "Water • Today", colors: c)
                        Spacer(minLength: 4)
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            GONumeral(text: "\(w.percent)", size: 46, colors: c)
                            Text("%").font(WidgetFont.numeral(20, relativeTo: .title3)).foregroundStyle(c.ink2)
                        }
                        Text("\(Hydration.volume(w.consumedMl)) of \(Hydration.litres(w.goalMl))")
                            .font(WidgetFont.label(12)).foregroundStyle(c.ink2).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 6)
                        HStack(spacing: 6) {
                            AddWaterButton(ml: 250, colors: c)
                            AddWaterButton(ml: 500, colors: c)
                        }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    DotGrid(filled: glasses.filled, total: glasses.total, columns: few ? 4 : 6, color: GOAccent.water,
                            colors: c, dot: few ? 20 : 13, spacing: few ? 8 : 6)
                        .accessibilityElement()
                        .accessibilityLabel("\(glasses.filled) of \(glasses.total) glasses")
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(entry.reading(.water).accessibility)
            }
        } else {
            GOEmpty(symbol: "circle.grid.3x3.fill", label: "Water • Today", color: GOAccent.water)
        }
    }
}

// MARK: - Sleep

/// "7h 22m" with chunky numerals and small units.
struct SleepDuration: View {
    let minutes: Double?
    let size: CGFloat
    let colors: GOColors

    var body: some View {
        if let minutes {
            let total = Int(minutes.rounded())
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                GONumeral(text: "\(total / 60)", size: size, colors: colors)
                unit("h")
                GONumeral(text: String(format: "%02d", total % 60), size: size, colors: colors)
                unit("m")
            }
        } else {
            GONumeral(text: WidgetFormat.dash, size: size, colors: colors)
        }
    }

    private func unit(_ text: String) -> some View {
        Text(text).font(WidgetFont.label(size * 0.4, weight: .semibold, relativeTo: .title3)).foregroundStyle(colors.ink2)
    }
}

/// "02 hrs 10 mins" to bedtime. `stacked` puts hours and minutes on two lines.
struct WidgetBedtimeCountdown: View {
    let entry: SnapshotEntry
    let size: CGFloat
    var stacked = false
    let colors: GOColors

    var body: some View {
        if let bed = entry.nextBedtime, let parts = WidgetCountdown.parts(from: entry.date, to: bed) {
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
            layout {
                row(String(format: "%02d", parts.hours), parts.hours == 1 ? "hr" : "hrs")
                row(String(format: "%02d", parts.minutes), parts.minutes == 1 ? "min" : "mins")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bedtime in \(parts.hours) hours \(parts.minutes) minutes")
        } else {
            Text(entry.nextBedtime == nil ? "Set a bedtime in FORM" : "Time for bed")
                .font(WidgetFont.label(13, weight: .semibold))
                .foregroundStyle(colors.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }

    private func row(_ number: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            GONumeral(text: number, size: size, colors: colors)
            Text(unit).font(WidgetFont.label(size * 0.42, weight: .medium, relativeTo: .body)).foregroundStyle(colors.ink2)
        }
    }
}

struct SleepSmallView: View {
    let entry: SnapshotEntry

    var body: some View {
        let minutes = entry.today?.trackers?.sleepMinutesLastNight
        if minutes == nil, entry.bedtime == nil {
            GOEmpty(symbol: WidgetTracker.sleep.symbol, label: "Sleep", color: GOAccent.sleep)
        } else {
            GOColorReader { c in
                ZStack(alignment: .topTrailing) {
                    GOPoster(symbol: "moon.fill", size: 110, colors: c).offset(x: 28, y: -24)
                    VStack(alignment: .leading, spacing: 0) {
                        SleepLabel(text: "Last night", colors: c)
                        SleepDuration(minutes: minutes, size: 36, colors: c)
                        Spacer(minLength: 6)
                        GOLabel(text: "Bedtime in", colors: c)
                        WidgetBedtimeCountdown(entry: entry, size: 22, colors: c)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct SleepMediumView: View {
    let entry: SnapshotEntry

    var body: some View {
        let minutes = entry.today?.trackers?.sleepMinutesLastNight
        if minutes == nil, entry.bedtime == nil {
            GOEmpty(symbol: WidgetTracker.sleep.symbol, label: "Sleep", color: GOAccent.sleep)
        } else {
            GOColorReader { c in
                let goal = entry.today?.trackers?.sleepGoalMinutes ?? 480
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        SleepLabel(text: "Last night", colors: c)
                        Spacer(minLength: 4)
                        SleepDuration(minutes: minutes, size: 40, colors: c)
                        Text("Goal \(WidgetFormat.duration(minutes: goal))").font(WidgetFont.label(12)).foregroundStyle(c.ink2)
                        Spacer(minLength: 6)
                        GOBar(fraction: minutes.map { $0 / max(goal, 1) }, color: GOAccent.sleep, colors: c)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Rectangle().fill(c.track).frame(width: 1)
                    VStack(alignment: .leading, spacing: 0) {
                        GOLabel(text: "Bedtime in", colors: c)
                        Spacer(minLength: 4)
                        WidgetBedtimeCountdown(entry: entry, size: 32, stacked: true, colors: c)
                        Spacer(minLength: 0)
                        if let bed = entry.nextBedtime {
                            Text(bed, style: .time).font(WidgetFont.label(12)).foregroundStyle(c.ink2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(alignment: .bottomTrailing) {
                    GOPoster(symbol: "moon.fill", size: 140, colors: c).offset(x: 30, y: 40)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct SleepLabel: View {
    let text: String
    let colors: GOColors

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(colors.tint(GOAccent.sleep))
                .widgetAccentable()
                .accessibilityHidden(true)
            GOLabel(text: "Sleep • \(text)", colors: colors)
        }
    }
}

// MARK: - Food

struct FoodSmallView: View {
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(.food)
        if !r.hasValue {
            GOEmpty(symbol: WidgetTracker.food.symbol, label: "Food", color: GOAccent.food)
        } else {
            GOColorReader { c in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        GOLabel(text: "Food", colors: c)
                        Spacer(minLength: 4)
                        GONumeral(text: r.value, size: 36, colors: c)
                        GOLabel(text: r.unit, colors: c)
                        Spacer(minLength: 4)
                        Text(r.caption).font(WidgetFont.label(11)).foregroundStyle(c.ink2).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    GOCapsuleGauge(fraction: r.fraction, color: GOAccent.food, colors: c).frame(width: 20)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(r.accessibility)
            }
        }
    }
}

/// Medium: energy left big, the protein bar, and a tall gauge of what's eaten.
struct FoodMediumView: View {
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(.food)
        if !r.hasValue {
            GOEmpty(symbol: WidgetTracker.food.symbol, label: "Food • Today", color: GOAccent.food)
        } else {
            GOColorReader { c in
                let s = entry.today
                let protein = s?.proteinTarget?.lower
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        GOLabel(text: "Food • Today", colors: c)
                        Spacer(minLength: 4)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            GONumeral(text: r.value, size: 46, colors: c)
                            GOLabel(text: r.unit, colors: c)
                        }
                        Text(r.caption + " kcal eaten").font(WidgetFont.label(12)).foregroundStyle(c.ink2).lineLimit(1)
                        Spacer(minLength: 6)
                        HStack(alignment: .firstTextBaseline) {
                            Text("Protein").font(WidgetFont.label(12, weight: .semibold)).foregroundStyle(c.ink)
                            Spacer(minLength: 4)
                            Text(protein.map { "\(WidgetFormat.number(s?.eatenProteinG ?? 0)) of \(WidgetFormat.number($0)) g" } ?? WidgetFormat.dash)
                                .font(WidgetFont.label(12)).foregroundStyle(c.ink2)
                        }
                        .lineLimit(1)
                        GOBar(fraction: protein.map { (s?.eatenProteinG ?? 0) / max($0, 1) }, color: GOAccent.food, colors: c, height: 8)
                            .padding(.top, 4)
                    }
                    GOCapsuleGauge(fraction: r.fraction, color: GOAccent.food, colors: c).frame(width: 30)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(r.accessibility + (protein.map { ", protein \(WidgetFormat.number(s?.eatenProteinG ?? 0)) of \(WidgetFormat.number($0)) grams" } ?? ""))
            }
        }
    }
}

// MARK: - Exercise

struct ExerciseSmallView: View {
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(.exercise)
        if !r.hasValue {
            GOEmpty(symbol: WidgetTracker.exercise.symbol, label: "Exercise", color: GOAccent.exercise)
        } else {
            GOColorReader { c in
                let active = entry.today?.trackers?.week.filter { ($0.exerciseMinutes ?? 0) > 0 }.count ?? 0
                VStack(alignment: .leading, spacing: 0) {
                    GOLabel(text: "Exercise • Today", colors: c)
                    Spacer(minLength: 4)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        GONumeral(text: r.value, size: 44, colors: c)
                        Text("min").font(WidgetFont.label(14, weight: .semibold)).foregroundStyle(c.ink2)
                    }
                    Spacer(minLength: 6)
                    DotGrid(filled: active, total: 7, columns: 7, color: GOAccent.exercise, colors: c, dot: 11, spacing: 5)
                    Text("\(active) of 7 days active").font(WidgetFont.label(11)).foregroundStyle(c.ink2).padding(.top, 5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(alignment: .topTrailing) {
                    GOPoster(text: "\(active)", size: 130, colors: c).offset(x: 16, y: -30)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(r.accessibility), active \(active) of the last 7 days")
            }
        }
    }
}

// MARK: - Lock Screen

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

/// Steps and sleep on the Lock Screen: value, linear gauge and one line of context.
struct TrackerRectangularView: View {
    let tracker: WidgetTracker
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(tracker)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: tracker.symbol).font(.caption.weight(.bold)).widgetAccentable().accessibilityHidden(true)
                Text(r.value).font(WidgetFont.numeral(17, relativeTo: .headline)).privacySensitive(entry.isPrivate)
                Text(r.unit.isEmpty ? r.caption : r.unit).font(.caption)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if let f = r.fraction {
                Gauge(value: min(max(f, 0), 1)) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .widgetAccentable()
                    .privacySensitive(entry.isPrivate)
            } else {
                Text("Open FORM").font(.caption)
            }
            Text(context).font(.caption2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(r.accessibility), \(context)")
    }

    private var context: String {
        if tracker == .sleep {
            guard let bed = entry.nextBedtime else { return "No bedtime set" }
            guard let p = WidgetCountdown.parts(from: entry.date, to: bed) else { return "Time for bed" }
            return "Bed in \(p.hours)h \(p.minutes)m"
        }
        return entry.reading(tracker).caption
    }
}

struct TrackerInlineView: View {
    let tracker: WidgetTracker
    let entry: SnapshotEntry

    var body: some View {
        let r = entry.reading(tracker)
        Label {
            switch tracker {
            case .steps: Text("\(r.short) steps").privacySensitive(entry.isPrivate)
            case .water: Text("\(r.short) water").privacySensitive(entry.isPrivate)
            default: Text("\(r.value) slept").privacySensitive(entry.isPrivate)
            }
        } icon: {
            Image(systemName: tracker.symbol)
        }
        .accessibilityLabel(r.accessibility)
    }
}

struct WaterRectangularView: View {
    let water: WaterSnapshot?
    let isPrivate: Bool

    var body: some View {
        if let s = water {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "drop.fill").font(.caption).widgetAccentable().accessibilityHidden(true)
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

// MARK: - Today

struct TodayWidget: Widget {
    let kind = "app.form.today"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .goSampleTag(entry.isDemo, alignment: .top)
                .containerBackground(for: .widget) { GOTile(glow: GOAccent.steps) }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Today")
        .description("Steps, water, food, exercise and sleep at a glance.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if entry.snapshot == nil, entry.water == nil {
            GOEmpty(symbol: "sun.max.fill", label: "Today", color: GOAccent.steps)
        } else {
            GOColorReader { c in
                if family == .systemLarge { large(c) } else { medium(c) }
            }
        }
    }

    /// Five tall gauges, one per tracker, each in its own colour.
    private func medium(_ c: GOColors) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GOLabel(text: "Today", colors: c)
            HStack(spacing: 12) {
                ForEach(WidgetTracker.allCases, id: \.self) { tracker in
                    let r = entry.reading(tracker)
                    VStack(spacing: 4) {
                        Text(r.short)
                            .font(WidgetFont.numeral(15, relativeTo: .subheadline))
                            .foregroundStyle(c.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        GOCapsuleGauge(fraction: r.fraction, color: GOAccent.of(tracker), colors: c)
                        Image(systemName: tracker.symbol)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(c.tint(GOAccent.of(tracker)))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(r.accessibility)
                }
            }
        }
    }

    /// Steps as the hero with the week staircase, then four tracker cards.
    private func large(_ c: GOColors) -> some View {
        let steps = entry.reading(.steps)
        let week = entry.weekSteps.isEmpty ? [Double?](repeating: nil, count: 7) : entry.weekSteps
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                GOLabel(text: "Today", colors: c)
                Spacer()
                Text(entry.date, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    .font(WidgetFont.label(11, weight: .semibold)).foregroundStyle(c.ink2)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    GONumeral(text: steps.value, size: 52, colors: c)
                    GOLabel(text: steps.fraction.map { "Steps • \(Int(($0 * 100).rounded()))% of goal" } ?? "Steps", colors: c)
                }
                .layoutPriority(1)
                StaircaseBars(values: week, top: max(week.compactMap { $0 }.max() ?? 0, entry.stepGoal), colors: c, spacing: 4)
                    .frame(height: 64)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(steps.accessibility)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    TodayCard(tracker: .water, reading: entry.reading(.water), colors: c)
                    TodayCard(tracker: .food, reading: entry.reading(.food), colors: c)
                }
                GridRow {
                    TodayCard(tracker: .exercise, reading: entry.reading(.exercise), colors: c)
                    TodayCard(tracker: .sleep, reading: entry.reading(.sleep), colors: c)
                }
            }
        }
    }
}

private struct TodayCard: View {
    let tracker: WidgetTracker
    let reading: TrackerReading
    let colors: GOColors

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: tracker.symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(colors.tint(GOAccent.of(tracker)))
                    .widgetAccentable()
                GOLabel(text: tracker.title, colors: colors, size: 9)
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                GONumeral(text: reading.value, size: 24, colors: colors)
                if !reading.unit.isEmpty {
                    Text(reading.unit).font(WidgetFont.label(10)).foregroundStyle(colors.ink2).lineLimit(1)
                }
            }
            GOBar(fraction: reading.fraction, color: GOAccent.of(tracker), colors: colors, height: 5)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(colors.poster))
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
                .goSampleTag(entry.isDemo)
                .containerBackground(for: .widget) { GOTile(glow: GOAccent.stairs[1]) }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Your week")
        .description("Seven days of steps as a staircase, with water, food, exercise and sleep averages.")
        .supportedFamilies([.systemLarge])
    }
}

struct WeekWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        if let s = entry.today, let week = s.trackers?.week, week.count == 7 {
            GOColorReader { c in content(week: week, colors: c) }
        } else {
            GOEmpty(symbol: "chart.bar.fill", label: "Your week", color: GOAccent.steps)
        }
    }

    private func content(week: [SnapshotDay], colors c: GOColors) -> some View {
        let steps = week.map(\.steps)
        let average = Self.average(steps)
        return VStack(alignment: .leading, spacing: 10) {
            GOLabel(text: "Steps • Week", colors: c)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                GONumeral(text: average.map { WidgetFormat.number($0) } ?? WidgetFormat.dash, size: 52, colors: c)
                Text("a day").font(WidgetFont.label(15)).foregroundStyle(c.ink2)
            }
            .background(alignment: .trailing) {
                GOPoster(text: "7", size: 180, colors: c).offset(x: 150)
            }
            VStack(spacing: 6) {
                StaircaseBars(values: steps, top: max(steps.compactMap { $0 }.max() ?? 0, entry.stepGoal), colors: c, spacing: 8)
                HStack(spacing: 8) {
                    ForEach(Array(week.enumerated()), id: \.offset) { i, day in
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(WidgetFont.label(11, weight: i == 6 ? .bold : .medium))
                            .foregroundStyle(i == 6 ? c.ink : c.ink2)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(week.map { "\($0.date.formatted(.dateTime.weekday(.wide))), \($0.steps.map { "\(WidgetFormat.number($0)) steps" } ?? "no steps")" }.joined(separator: ", "))
            HStack(spacing: 8) {
                GOStat(symbol: "drop.fill", value: Self.average(week.map(\.waterMl)).map { Hydration.litresValue($0) } ?? WidgetFormat.dash,
                       unit: "L", label: "Water", color: GOAccent.water, colors: c)
                GOStat(symbol: "fork.knife", value: Self.average(week.map(\.kcal)).map { WidgetFormat.compact($0) } ?? WidgetFormat.dash,
                       unit: "kcal", label: "Food", color: GOAccent.food, colors: c)
                GOStat(symbol: "flame.fill", value: Self.average(week.map(\.exerciseMinutes)).map { WidgetFormat.number($0) } ?? WidgetFormat.dash,
                       unit: "min", label: "Exercise", color: GOAccent.exercise, colors: c)
                GOStat(symbol: "moon.zzz.fill", value: Self.average(week.map(\.sleepMinutes)).map { WidgetFormat.duration(minutes: $0) } ?? WidgetFormat.dash,
                       label: "Sleep", color: GOAccent.sleep, colors: c)
            }
        }
    }

    /// Average of the days that have a value. nil when none do.
    static func average(_ values: [Double?]) -> Double? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }
}
