import SwiftUI
import WidgetKit
import AppIntents
import FormCore

/// Small: energy and protein rings with today's kcal. Medium: rings, both numbers and the next
/// meal with a skip button.
struct TodayWidget: Widget {
    let kind = "app.form.today"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetPalette.canvas }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Today")
        .description("Energy and protein rings, and your next meal.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.today {
            switch family {
            case .systemMedium: TodayMediumView(snapshot: snapshot)
            default: EnergySmallView(snapshot: snapshot)
            }
        } else if entry.snapshot == nil {
            WidgetMessage(symbol: "flame.fill", title: "Today", message: "Open FORM to set up")
        } else {
            WidgetMessage(symbol: "sunrise.fill", title: "New day", message: "Open FORM to start")
        }
    }
}

/// Rings with the kcal number in the middle.
struct TodayRings: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot
    var lineWidth: CGFloat = 11

    var body: some View {
        let colors = WidgetColors(mode: mode)
        ZStack {
            WidgetRings(energy: WidgetProgress.toward(snapshot.eatenKcal, snapshot.calorieTarget),
                        protein: WidgetProgress.toward(snapshot.eatenProteinG, snapshot.proteinTarget),
                        energyOver: snapshot.calorieTarget.map { snapshot.eatenKcal > $0.upper } ?? false,
                        lineWidth: lineWidth)
            VStack(spacing: 0) {
                Text(WidgetFormat.compact(snapshot.eatenKcal))
                    .font(.widgetNumeral)
                    .foregroundStyle(colors.ink)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                Text("kcal").font(.caption2.weight(.medium)).foregroundStyle(colors.ink2)
            }
            .lineLimit(1)
            .padding(.horizontal, lineWidth * 2 + 6)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TodayAccessibility.text(snapshot))
    }
}

enum TodayAccessibility {
    static func text(_ s: WidgetSnapshot) -> String {
        var parts = ["\(WidgetFormat.number(s.eatenKcal)) kilocalories eaten"]
        if let t = s.calorieTarget { parts.append("range \(WidgetFormat.number(t.lower)) to \(WidgetFormat.number(t.upper))") }
        parts.append("\(WidgetFormat.number(s.eatenProteinG)) grams of protein")
        if let t = s.proteinTarget { parts.append("range \(WidgetFormat.number(t.lower)) to \(WidgetFormat.number(t.upper))") }
        return parts.joined(separator: ", ")
    }
}

struct EnergySmallView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill").foregroundStyle(colors.energy).accessibilityHidden(true)
                Text("Today").font(.headline).foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                if snapshot.isDemo { WidgetDemoTag() }
            }
            .font(.subheadline)
            TodayRings(snapshot: snapshot, lineWidth: 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One legend line: colour dot, number, "/ target unit".
struct TodayLegendRow: View {
    @Environment(\.widgetRenderingMode) private var mode
    let color: Color
    let value: Double
    let target: ValueRange?
    let unit: String

    var body: some View {
        let colors = WidgetColors(mode: mode)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8).widgetAccentable()
            Text(WidgetFormat.number(value))
                .font(.widgetNumeral)
                .foregroundStyle(colors.ink)
                .contentTransition(.numericText())
            Text(target.map { "/ \(WidgetFormat.compact(($0.lower + $0.upper) / 2)) \(unit)" } ?? unit)
                .font(.caption2.weight(.medium))
                .foregroundStyle(colors.ink2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

struct TodayMediumView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot

    var body: some View {
        let colors = WidgetColors(mode: mode)
        HStack(alignment: .center, spacing: 14) {
            TodayRings(snapshot: snapshot)
                .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    TodayLegendRow(color: colors.energy, value: snapshot.eatenKcal, target: snapshot.calorieTarget, unit: "kcal")
                    if snapshot.isDemo { Spacer(minLength: 0); WidgetDemoTag() }
                }
                TodayLegendRow(color: colors.protein, value: snapshot.eatenProteinG, target: snapshot.proteinTarget, unit: "g")
                Spacer(minLength: 0)
                nextMeal(colors)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func nextMeal(_ colors: WidgetColors) -> some View {
        if let meal = snapshot.nextMeal {
            HStack(spacing: 8) {
                Image(systemName: "fork.knife")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(colors.progress)
                    .accessibilityHidden(true)
                Text(meal.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(colors.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button(intent: LogMealSkippedIntent(mealID: meal.id)) {
                    Image(systemName: "forward.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(colors.track))
                        .foregroundStyle(colors.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip \(meal.name)")
            }
        } else {
            Label("Meals done", systemImage: "checkmark.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(colors.ink)
        }
    }
}
