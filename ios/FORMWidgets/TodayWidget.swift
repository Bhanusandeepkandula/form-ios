import SwiftUI
import WidgetKit
import AppIntents
import FormCore

/// Small: energy gauge. Medium: energy, protein and the next meal with a skip button.
struct TodayWidget: Widget {
    let kind = "app.form.today"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetPalette.canvas }
                .widgetURL(FormLink.today)
        }
        .configurationDisplayName("Today")
        .description("Energy and protein against your range, and your next meal.")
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
            WidgetMessage(title: "Today", message: "Open FORM to set up your plan.")
        } else {
            WidgetMessage(title: "New day", message: "Open FORM to start today.")
        }
    }
}

struct EnergySmallView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Energy").font(.headline).foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                if snapshot.isDemo { WidgetDemoTag() }
            }
            Spacer(minLength: 0)
            EnergyBlock(snapshot: snapshot, numeralFont: .widgetNumeralLarge)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Eaten numeral, "of range" and the ruler.
struct EnergyBlock: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot
    var numeralFont: Font = .widgetNumeral

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(WidgetFormat.number(snapshot.eatenKcal))
                    .font(numeralFont)
                    .foregroundStyle(colors.ink)
                    .contentTransition(.numericText())
                Text("kcal").font(.widgetUnit).foregroundStyle(colors.ink2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let target = snapshot.calorieTarget {
                Text("of \(WidgetFormat.range(target))").font(.caption).foregroundStyle(colors.ink2)
                WidgetRuler(value: snapshot.eatenKcal, estimated: snapshot.estimatedKcal,
                            planned: snapshot.plannedRemainingKcal, target: target)
            } else {
                Text("No range yet").font(.caption).foregroundStyle(colors.ink2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let eaten = "\(WidgetFormat.number(snapshot.eatenKcal)) kilocalories eaten"
        guard let t = snapshot.calorieTarget else { return eaten }
        return "\(eaten), range \(WidgetFormat.number(t.lower)) to \(WidgetFormat.number(t.upper))"
    }
}

struct ProteinBlock: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(WidgetFormat.number(snapshot.eatenProteinG))
                    .font(.widgetNumeral)
                    .foregroundStyle(colors.ink)
                    .contentTransition(.numericText())
                Text("g protein").font(.widgetUnit).foregroundStyle(colors.ink2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let target = snapshot.proteinTarget {
                WidgetRuler(value: snapshot.eatenProteinG, target: target, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(WidgetFormat.number(snapshot.eatenProteinG)) grams of protein")
    }
}

struct TodayMediumView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot

    var body: some View {
        let colors = WidgetColors(mode: mode)
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Energy").font(.headline).foregroundStyle(colors.ink)
                    if snapshot.isDemo { WidgetDemoTag() }
                }
                EnergyBlock(snapshot: snapshot)
                ProteinBlock(snapshot: snapshot)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                Text("Next meal").font(.caption).foregroundStyle(colors.ink2)
                if let meal = snapshot.nextMeal {
                    Text(meal.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(colors.ink)
                        .lineLimit(3)
                    if let kcal = meal.plannedKcal {
                        Text("\(WidgetFormat.number(kcal)) kcal planned").font(.caption).foregroundStyle(colors.ink2)
                    }
                    Spacer(minLength: 0)
                    Button(intent: LogMealSkippedIntent(mealID: meal.id)) {
                        Label("Skip", systemImage: "forward")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(colors.track))
                            .foregroundStyle(colors.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Skip \(meal.name)")
                } else {
                    Text("No meals left today").font(.subheadline).foregroundStyle(colors.ink)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
