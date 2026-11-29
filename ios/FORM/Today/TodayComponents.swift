import SwiftUI
import FormCore

// Today landing pieces shared by the header, carousel and sections: dashed dividers, the tick
// progress bar, page dots, the goal card, the weekly columns and the meal action sheet.

extension InsightCard {
    /// Draws a FormCore insight with the app's card.
    init(_ insight: DailyInsight, actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil) {
        let kind: InsightCard.Kind = switch insight.kind {
        case .good: .good
        case .watch: .watch
        case .info: .info
        }
        self.init(kind: kind, symbol: insight.symbol, headline: insight.headline, evidence: insight.evidence,
                  series: insight.series, actionTitle: actionTitle, action: action)
    }
}

/// SF Symbol for a meal slot (`MealLog.slot` follows `MealSlot` order).
enum MealSymbols {
    static func slot(_ index: Int) -> MealSlot? {
        MealLogging.slot(order: index)
    }

    static func symbol(slot index: Int) -> String {
        slot(index)?.symbol ?? "fork.knife"
    }
}

/// Status, numbers and actions for one meal, as a bottom sheet.
struct MealActionSheet: View {
    @Bindable var meal: MealLog
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(alignment: .top, spacing: Space.l) {
                        BigStat(label: "Energy", value: meal.kcal, unit: "kcal", provenance: meal.isEstimate ? .estimated : .measured)
                        BigStat(label: "Protein", value: meal.proteinG, unit: "g", provenance: meal.isEstimate ? .estimated : .measured)
                    }
                    VStack(spacing: Space.xs) {
                        status("Ate it", .eaten)
                        status("Skipped", .skipped)
                        status("Planned", .planned)
                    }
                }
                .padding(Space.gutter)
            }
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle(meal.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sensoryFeedback(.selection, trigger: meal.statusRaw)
    }

    private func status(_ title: String, _ value: MealEntry.Status) -> some View {
        let selected = meal.status == value || (value == .eaten && [.partial, .replaced].contains(meal.status))
        return ChoiceRow(title: title, isSelected: selected) {
            withAnimation(Motion.fill) { meal.status = value }
        }
        .accessibilityIdentifier("meal.status.\(value.rawValue)")
    }
}

// MARK: - Clock text

/// Clock strings for the slot pills and timeline. Follows the person's 12- or 24-hour setting.
enum ClockText {
    /// "01:00" and "PM" in a 12-hour locale, "13:00" and nil in a 24-hour one.
    static func parts(minutes: Int, locale: Locale = .current, calendar: Calendar = .current) -> (time: String, period: String?) {
        let m = ((minutes % 1440) + 1440) % 1440
        let hour = m / 60, minute = m % 60
        let twelveHour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? false
        guard twelveHour else { return (String(format: "%02d:%02d", hour, minute), nil) }
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return (String(format: "%02d:%02d", h12, minute), hour < 12 ? calendar.amSymbol : calendar.pmSymbol)
    }

    /// Minutes since midnight on `day` as a date. 1440 is the next midnight.
    static func date(minutes: Int, on day: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .minute, value: minutes, to: calendar.startOfDay(for: day)) ?? day
    }

    /// "1:00 PM" or "13:00".
    static func short(minutes: Int) -> String {
        date(minutes: minutes).formatted(date: .omitted, time: .shortened)
    }

    /// "1 PM" or "13".
    static func hour(_ hour: Int) -> String {
        date(minutes: hour * 60).formatted(.dateTime.hour())
    }
}

// MARK: - Lines and bars

/// A dashed hairline between canvas sections.
struct DashedDivider: View {
    var color: Color = Palette.canvasTrack

    var body: some View {
        HorizontalLine()
            .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 5]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

private struct HorizontalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// A thick capsule for the done part that carries on as fine vertical ticks for the rest.
/// Both parts are animatable shapes, so callers wrap progress changes in a Motion spring.
struct TickProgressBar: View {
    var progress: Double
    var fill: Color = Palette.volt
    var tick: Color = Palette.onCanvas

    var body: some View {
        ZStack {
            TickRun(progress: progress).stroke(tick.opacity(0.45), lineWidth: 1.5)
            DoneRun(progress: progress).fill(fill)
        }
        .accessibilityHidden(true)
    }
}

/// The capsule for the done part: from the leading edge to `progress`, at least a circle.
private struct DoneRun: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = min(max(progress, 0), 1)
        guard p > 0 else { return Path() }
        let width = max(rect.height, rect.width * p)
        return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height),
                    cornerRadius: rect.height / 2)
    }
}

/// Fine vertical ticks for what is left after the capsule.
private struct TickRun: Shape {
    var progress: Double
    var spacing: CGFloat = 5

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = min(max(progress, 0), 1)
        let barEnd = p > 0 ? rect.minX + max(rect.height, rect.width * p) + spacing : rect.minX + 1
        var path = Path()
        var x = barEnd
        while x <= rect.maxX - 1 {
            path.move(to: CGPoint(x: x, y: rect.minY + rect.height * 0.1))
            path.addLine(to: CGPoint(x: x, y: rect.maxY - rect.height * 0.1))
            x += spacing
        }
        return path
    }
}

/// "View plan"-style link on the canvas: a track-coloured capsule with a chevron.
struct CapsuleLinkButton: View {
    let title: String
    var symbol: String = "chevron.right"
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xxs) {
                Text(title)
                Image(systemName: symbol).font(.footnote.weight(.bold))
            }
            .textStyle(.callout).fontWeight(.semibold)
            .foregroundStyle(Palette.onCanvas)
            .lineLimit(1)
            .padding(.horizontal, Space.m)
            .frame(minHeight: 36)
            .background(Capsule().fill(Palette.canvasTrack))
            .frame(minHeight: Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// Symbol, rounded number and a quiet unit, for the stats rows under a carousel headline.
struct TodayStat: View {
    let symbol: String
    let value: String
    let unit: String
    var tint: Color = Palette.onCanvas

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
            Text(value)
                .textStyle(TextStyle(textStyle: .headline, weight: .semibold, design: .rounded, monospacedDigits: true))
                .foregroundStyle(Palette.onCanvas)
                .contentTransition(.numericText())
            Text(unit)
                .textStyle(.footnote)
                .foregroundStyle(Palette.onCanvas.opacity(0.72))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Goal card

/// Today's one goal: symbol | divider | caption, headline and detail, with a check when done.
struct TodayGoalCard: View {
    let goal: DayGoal

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.well + 8, style: .continuous)
    }

    var body: some View {
        HStack(spacing: Space.m) {
            SymbolTile(symbol: goal.symbol, tint: Palette.volt, size: 44)
            Rectangle()
                .fill(Palette.onCanvas.opacity(0.2))
                .frame(width: 1)
                .frame(maxHeight: .infinity)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Today's goal")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.onCanvas.opacity(0.8))
                Text(goal.headline)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.onCanvas)
                    .fixedSize(horizontal: false, vertical: true)
                Text(goal.detail)
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.onCanvas.opacity(0.8))
            }
            Spacer(minLength: 0)
            if goal.isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Palette.volt)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("Done")
            }
        }
        .padding(Space.m)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Palette.onCanvas.opacity(0.1)))
        .overlay(shape.strokeBorder(Palette.onCanvas.opacity(0.2), lineWidth: 1))
        .animation(Motion.tap, value: goal.isDone)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.goal")
    }
}

// MARK: - Weekly progress

/// One day in the weekly columns. `fraction` is goal completion 0...1; nil means nothing logged.
struct WeekProgressDay: Identifiable, Equatable {
    let date: Date
    let fraction: Double?
    let isToday: Bool
    var id: Date { date }
}

/// Seven capsule columns filled with volt from the bottom, weekday letters below, today outlined.
struct WeekProgressColumns: View {
    let days: [WeekProgressDay]
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 112
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: Space.s) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    column(day, index: index)
                }
            }
            .frame(height: min(height, 180))
            HStack(spacing: Space.s) {
                ForEach(days) { day in
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .textStyle(.caption)
                        .fontWeight(day.isToday ? .bold : .medium)
                        .foregroundStyle(day.isToday ? Palette.onCanvas : Palette.onCanvas.opacity(0.72))
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .onAppear { appeared = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.week")
    }

    private func column(_ day: WeekProgressDay, index: Int) -> some View {
        GeometryReader { geo in
            let fraction = min(max(day.fraction ?? 0, 0), 1)
            let full = max(geo.size.width, geo.size.height * fraction)
            ZStack(alignment: .bottom) {
                Capsule().fill(Palette.canvasTrack)
                if day.fraction != nil {
                    Capsule()
                        .fill(Palette.volt)
                        .frame(height: appeared ? full : geo.size.width)
                        .animation(reduceMotion ? nil : Motion.fill.delay(Double(index) * 0.04), value: appeared)
                        .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: fraction)
                }
            }
            .overlay {
                if day.isToday {
                    Capsule().strokeBorder(Palette.onCanvas.opacity(0.7), lineWidth: 1.5)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(day.isToday ? "Today" : day.date.formatted(.dateTime.weekday(.wide)))
        .accessibilityValue(day.fraction.map { "\(Int(($0 * 100).rounded())) percent of goals" } ?? "Nothing logged")
    }
}
