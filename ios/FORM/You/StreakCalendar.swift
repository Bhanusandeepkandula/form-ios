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
                                Color.clear.frame(height: 32)
                            }
                        }
                    }
                }
            }
            .animation(reduceMotion ? nil : Motion.step, value: monthOffset)

            HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                Text(month.start.formatted(.dateTime.month(.wide).year())).textStyle(.subheadline).foregroundStyle(tone.ink)
                Spacer()
                count(streak.current, "Current")
                count(streak.longest, "Longest")
            }
        }
        .padding(Space.l - Space.xxs)
        .background(GlowBackground(.streak).clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("you.streak")
    }

    private func count(_ days: Int, _ label: String) -> some View {
        VStack(alignment: .trailing, spacing: Space.xxs) {
            Text("\(days)d").textStyle(.numeralMedium).foregroundStyle(tone.ink).contentTransition(.numericText())
            Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) streak, \(days) \(days == 1 ? "day" : "days")")
    }

    private func dot(_ day: Date, value: Double?) -> some View {
        let met = (value ?? 0) >= goal
        let future = day > .now
        let size: CGFloat = met ? 28 : (value != nil ? 8 : 4)
        return Circle()
            .fill(met ? tone.accent : (value != nil ? tone.ink2 : tone.track))
            .frame(width: size, height: size)
            .opacity(future ? 0.5 : 1)
            .frame(maxWidth: .infinity, minHeight: 32)
            .accessibilityElement()
            .accessibilityLabel(label(day, value: value, met: met))
    }

    private func label(_ day: Date, value: Double?, met: Bool) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        guard let value else { return "\(date), no data" }
        return "\(date), \(Format.number(value)) steps\(met ? ", goal met" : "")"
    }
}
