import SwiftUI
import FormCore

/// A month of dots on the canvas: big accent dots on days that met the step goal, small dots
/// for other days with steps, faint pinpoints for days with no data or still to come.
struct StreakCalendar: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let steps: [DatedValue]
    let goal: Double
    @State private var monthOffset = 0

    private var calendar: Calendar { .current }

    private var byDay: [Date: Double] {
        Dictionary(steps.map { (calendar.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: +)
    }

    private var month: DateInterval {
        let base = calendar.date(byAdding: .month, value: monthOffset, to: .now) ?? .now
        return calendar.dateInterval(of: .month, for: base) ?? DateInterval(start: base, duration: 86_400)
    }

    /// Leading blanks then every day of the month.
    private var cells: [Date?] {
        let start = month.start
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        return Array(repeating: nil, count: lead) + (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }

    private var earliest: Date? { steps.map(\.date).min() }

    var body: some View {
        let byDay = self.byDay
        let streak = HistoryStats.dayStreak(steps, now: .now, calendar: calendar) { $0 >= goal }
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .center, spacing: Space.xs) {
                Image("Objects/flame").resizable().scaledToFit().frame(width: 28, height: 28).accessibilityHidden(true)
                Text("Streak").textStyle(.sectionTitle).foregroundStyle(tone.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                GlassIconButton(systemImage: "chevron.left", accessibilityLabel: "Previous month") { monthOffset -= 1 }
                    .disabled(earliest.map { $0 >= month.start } ?? true)
                    .accessibilityIdentifier("you.streak.previous")
                GlassIconButton(systemImage: "chevron.right", accessibilityLabel: "Next month") { monthOffset += 1 }
                    .disabled(monthOffset >= 0)
                    .accessibilityIdentifier("you.streak.next")
            }

            Text(month.start.formatted(.dateTime.month(.wide).year()))
                .textStyle(.subheadline).foregroundStyle(tone.ink2)

            Grid(horizontalSpacing: 0, verticalSpacing: Space.xs) {
                GridRow {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                        Text(day).textStyle(.caption).foregroundStyle(tone.ink2).frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                ForEach(0..<(cells.count + 6) / 7, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { col in
                            let i = row * 7 + col
                            if i < cells.count, let day = cells[i] {
                                dot(day, value: byDay[day])
                            } else {
                                Color.clear.frame(height: 40)
                            }
                        }
                    }
                }
            }
            .animation(reduceMotion ? nil : Motion.step, value: monthOffset)

            HStack(spacing: Space.s) {
                count(streak.current, "Current")
                count(streak.longest, "Longest")
            }
        }
        .padding(Space.l - Space.xxs)
        .background(GlowBackground(.streak).clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)))
        .glassRim()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("you.streak")
    }

    private func count(_ days: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("\(days)d").textStyle(.numeralMedium).foregroundStyle(tone.ink).contentTransition(.numericText())
            Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s)
        .background(RoundedRectangle(cornerRadius: Radius.card - 8, style: .continuous).fill(tone.ink.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) streak, \(days) \(days == 1 ? "day" : "days")")
    }

    /// A numbered day: a filled accent disc when the goal was met, a progress ring toward the
    /// goal on other days with steps, an outline on today, faint numbers for days to come.
    private func dot(_ day: Date, value: Double?) -> some View {
        let met = (value ?? 0) >= goal
        let future = day > .now
        let today = calendar.isDateInToday(day)
        let progress = goal > 0 ? min((value ?? 0) / goal, 1) : 0
        return ZStack {
            if met {
                Circle().fill(tone.accent)
            } else {
                Circle().stroke(tone.ink.opacity(0.1), lineWidth: 3)
                if progress > 0 {
                    Circle().trim(from: 0, to: progress)
                        .stroke(tone.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            if today && !met {
                Circle().strokeBorder(tone.ink, lineWidth: 1.5).padding(-4)
            }
            Text("\(calendar.component(.day, from: day))")
                .font(.footnote.weight(met || today ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(met ? tone.onAccent : tone.ink)
        }
        .frame(width: 34, height: 34)
        .opacity(future ? 0.35 : 1)
        .frame(maxWidth: .infinity, minHeight: 40)
        .accessibilityElement()
        .accessibilityLabel(label(day, value: value, met: met))
    }

    private func label(_ day: Date, value: Double?, met: Bool) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        guard let value else { return "\(date), no data" }
        return "\(date), \(Format.number(value)) steps\(met ? ", goal met" : "")"
    }
}
