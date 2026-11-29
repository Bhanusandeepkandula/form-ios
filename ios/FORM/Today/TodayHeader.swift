import SwiftUI
import FormCore

// The top of Today: the greeting with an inline symbol, then the slot row (date tile, the next
// slot's time pills and a mini hour timeline of today's meals and workout).

/// What the greeting's second line points at.
enum TodayLead: Equatable {
    case meal(MealSlot)
    case workout
    /// Every planned meal is eaten or skipped. `workoutNext` adds the session still to do.
    case allDone(workoutNext: Bool)
}

/// "Good morning, Sam" and "Your next 🌙 dinner is", with weights and tints mixed in one line.
struct TodayGreeting: View {
    let hour: Int
    let name: String?
    let lead: TodayLead

    private var cleanName: String? {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            title
                .textStyle(.sectionTitle)
                .foregroundStyle(Palette.onCanvas)
            line
                .textStyle(.sectionTitle)
                .foregroundStyle(Palette.onCanvas)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("today.greeting")
    }

    private var title: Text {
        let greeting = DayTimeline.greeting(hour: hour)
        guard let cleanName else { return Text(greeting) }
        let name = Text(cleanName).foregroundStyle(Palette.onCanvas.opacity(0.72))
        return Text("\(greeting), \(name)")
    }

    private var line: Text {
        let dim = Palette.onCanvas.opacity(0.8)
        switch lead {
        case .meal(let slot):
            return Text("\(Text("Your next").fontWeight(.regular).foregroundStyle(dim)) \(symbol(slot.symbol)) \(Text(slot.title.lowercased())) \(Text("is").fontWeight(.regular).foregroundStyle(dim))")
        case .workout:
            return Text("\(Text("Your next").fontWeight(.regular).foregroundStyle(dim)) \(symbol("figure.strengthtraining.traditional")) \(Text("workout")) \(Text("is").fontWeight(.regular).foregroundStyle(dim))")
        case .allDone(let workoutNext):
            if workoutNext {
                return Text("All meals done, \(Text("next").fontWeight(.regular).foregroundStyle(dim)) \(symbol("figure.strengthtraining.traditional")) \(Text("workout"))")
            }
            return Text("All meals done \(symbol("checkmark.circle.fill"))")
        }
    }

    private func symbol(_ name: String) -> Text {
        Text(Image(systemName: name)).foregroundStyle(Palette.volt)
    }
}

/// Date tile, the next slot as two time pills, and a mini hour timeline. The pills and timeline
/// are one button (`today.nextMeal`) that logs the next meal or opens the workout.
struct TodaySlotRow: View {
    let date: Date
    /// The slot the pills show: the next meal, or the workout once meals are done.
    let focus: DaySlot?
    let slots: [DaySlot]
    let nowMinutes: Int
    /// Shown in place of the pills when nothing is left today.
    let eatenKcal: Double
    let caption: String
    let captionSymbol: String
    /// VoiceOver label and hint for the slot button.
    let voiceLabel: String
    let voiceHint: String
    let openDay: @MainActor () -> Void
    let openNext: @MainActor () -> Void

    @ScaledMetric(relativeTo: .body) private var timelineHeight: CGFloat = 58

    private var window: ClosedRange<Int> {
        DayTimeline.hourWindow(around: focus?.startMinutes ?? nowMinutes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .top, spacing: Space.s) {
                DateTile(date: date, action: openDay)
                Button(action: openNext) {
                    VStack(alignment: .leading, spacing: Space.s) {
                        pills
                        MiniTimeline(slots: slots, window: window, nowMinutes: nowMinutes, focusID: focus?.id)
                            .frame(height: min(timelineHeight, 96))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(voiceLabel)
                .accessibilityHint(voiceHint)
                .accessibilityIdentifier("today.nextMeal")
            }
            Button(action: openNext) {
                HStack(spacing: Space.xs) {
                    Image(systemName: captionSymbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Palette.volt)
                    Text(caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                }
                .textStyle(.callout)
                .foregroundStyle(Palette.onCanvas.opacity(0.85))
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Same action and words as the slot button above, so VoiceOver hears it once.
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var pills: some View {
        if let focus {
            ViewThatFits(in: .horizontal) {
                pillPair(focus, style: .numeralLarge)
                pillPair(focus, style: .numeralMedium)
                VStack(alignment: .leading, spacing: Space.xs) {
                    TimePill(minutes: focus.startMinutes, style: .numeralMedium)
                    TimePill(minutes: focus.endMinutes, style: .numeralMedium)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Format.number(eatenKcal))
                    .textStyle(.numeralLarge)
                    .contentTransition(.numericText(value: eatenKcal))
                Text("kcal").textStyle(TextStyle.numeralLarge.unit())
            }
            .foregroundStyle(Palette.onCanvas)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTouch)
            .background(Capsule().fill(Palette.canvasTrack))
        }
    }

    private func pillPair(_ slot: DaySlot, style: TextStyle) -> some View {
        HStack(spacing: Space.xs) {
            TimePill(minutes: slot.startMinutes, style: style)
            TimePill(minutes: slot.endMinutes, style: style)
        }
    }
}

/// Big day number with the month below, on a lighter blue rounded square. Opens history.
struct DateTile: View {
    let date: Date
    let action: @MainActor () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var side: CGFloat = 96

    var body: some View {
        Button(action: action) {
            VStack(spacing: -Space.xxs) {
                Text(date, format: .dateTime.day())
                    .textStyle(.numeralHero)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(date, format: .dateTime.month(.abbreviated))
                    .textStyle(.headline)
                    .lineLimit(1)
            }
            .foregroundStyle(Palette.onCanvas)
            .padding(Space.xs)
            .frame(width: min(side, 132), height: min(side, 132))
            .background(RoundedRectangle(cornerRadius: Radius.well + 8, style: .continuous).fill(Palette.canvasTrack))
            .contentShape(RoundedRectangle(cornerRadius: Radius.well + 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
        .accessibilityHint("Opens history")
        .accessibilityIdentifier("today.date")
    }
}

/// "01:00 PM" in a capsule: rounded numerals with a quieter period.
struct TimePill: View {
    let minutes: Int
    var style: TextStyle = .numeralLarge

    var body: some View {
        let parts = ClockText.parts(minutes: minutes)
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(parts.time)
                .textStyle(style)
                .contentTransition(.numericText())
            if let period = parts.period {
                Text(period).textStyle(style.unit())
            }
        }
        .foregroundStyle(Palette.onCanvas)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, Space.s)
        .padding(.vertical, Space.xxs)
        .frame(minHeight: Size.minTouch)
        .background(Capsule().fill(Palette.canvasTrack))
    }
}

/// Three hours of today around the next slot: hour lines with labels, half-hour ticks, a capsule
/// per slot (eaten white, upcoming track blue, the next one ringed in volt) and a volt now line.
struct MiniTimeline: View {
    let slots: [DaySlot]
    /// Whole hours, lower...upper.
    let window: ClosedRange<Int>
    let nowMinutes: Int
    let focusID: String?

    var body: some View {
        Canvas { context, size in
            let startMinute = window.lowerBound * 60
            let endMinute = window.upperBound * 60
            let total = CGFloat(max(endMinute - startMinute, 1))
            let width = size.width
            let height = size.height
            func x(_ minutes: Int) -> CGFloat { CGFloat(minutes - startMinute) / total * width }

            let grid = Palette.onCanvas.opacity(0.3)
            for hour in window {
                let px = min(max(x(hour * 60), 0.5), width - 0.5)
                var line = Path()
                line.move(to: CGPoint(x: px, y: 0))
                line.addLine(to: CGPoint(x: px, y: height))
                context.stroke(line, with: .color(grid), lineWidth: 1)
                guard hour < window.upperBound else { continue }
                let label = Text(ClockText.hour(hour))
                    .font(.caption2)
                    .foregroundStyle(Palette.onCanvas.opacity(0.72))
                context.draw(label, at: CGPoint(x: px + 4, y: 0), anchor: .topLeading)
                let half = x(hour * 60 + 30)
                var tick = Path()
                tick.move(to: CGPoint(x: half, y: height - 8))
                tick.addLine(to: CGPoint(x: half, y: height))
                context.stroke(tick, with: .color(grid), lineWidth: 1)
            }

            let barHeight = min(24, max(height * 0.38, 12))
            let barY = height - barHeight - 10
            for slot in slots {
                let from = max(x(slot.startMinutes), 0)
                let to = min(x(slot.endMinutes), width)
                guard to - from > 4 else { continue }
                let rect = CGRect(x: from + 2, y: barY, width: max(to - from - 4, barHeight), height: barHeight)
                let shape = Path(roundedRect: rect, cornerRadius: barHeight / 2)
                context.fill(shape, with: .color(color(for: slot)))
                if slot.id == focusID {
                    context.stroke(shape, with: .color(Palette.volt), lineWidth: 2)
                }
            }

            if nowMinutes >= startMinute, nowMinutes <= endMinute {
                let nx = min(max(x(nowMinutes), 1), width - 1)
                var now = Path()
                now.move(to: CGPoint(x: nx, y: 14))
                now.addLine(to: CGPoint(x: nx, y: height))
                context.stroke(now, with: .color(Palette.volt), lineWidth: 2)
                context.fill(Path(ellipseIn: CGRect(x: nx - 3.5, y: 10, width: 7, height: 7)), with: .color(Palette.volt))
            }
        }
        .accessibilityHidden(true)
    }

    private func color(for slot: DaySlot) -> Color {
        switch slot.state {
        case .done: Palette.onCanvas
        case .planned, .open: slot.isWorkout ? Palette.seriesMove.opacity(0.75) : Palette.canvasTrack
        case .skipped: Palette.canvasTrack.opacity(0.45)
        }
    }
}
