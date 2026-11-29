import SwiftUI
import FormCore

/// Streaks, opened from the Overview's flame button: a month of dots (bigger the closer a day got
/// to the step goal, big warm dots on goal days, today ringed), month arrows back to the first
/// month with steps, then the current and longest streak and what's left today. Steps come from
/// Apple Health through the Overview's context; missing days are never counted as zero.
struct OverviewStreakPage: View {
    let context: OverviewContext

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monthOffset = 0

    init(context: OverviewContext) {
        self.context = context
    }

    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: context.now) }
    private var goal: Double { context.stepGoal }

    private var month: DateInterval {
        let base = calendar.date(byAdding: .month, value: monthOffset, to: today) ?? today
        return calendar.dateInterval(of: .month, for: base) ?? DateInterval(start: base, duration: 86_400)
    }

    private var firstMonthStart: Date {
        let earliest = context.steps.map(\.date).min() ?? today
        return calendar.dateInterval(of: .month, for: earliest)?.start ?? today
    }

    private var canGoBack: Bool { month.start > firstMonthStart }
    private var canGoForward: Bool { monthOffset < 0 }

    var body: some View {
        let byDay = OverviewDates.byDay(context.steps, calendar: calendar)
        let streak = OverviewStreak.make(context, calendar: calendar)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                if byDay.isEmpty {
                    empty
                } else {
                    VStack(alignment: .leading, spacing: Space.l) {
                        grid(byDay)
                        monthBar
                    }
                    counts(streak)
                    todayLine(streak)
                }
                if context.isSampleData {
                    Text("Sample data. Your own streak shows here once Apple Health has steps.")
                        .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .tone(.canvas)
        .background(Palette.canvas.ignoresSafeArea())
        .canvasNavigationBar()
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: monthOffset)
        .accessibilityIdentifier("overview.streakPage")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Streaks").textStyle(.largeTitle).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            Label("Daily step goal \(Format.number(goal))", systemImage: "flag.fill")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Image(systemName: "shoeprints.fill").font(.title2).foregroundStyle(Palette.onCanvasSecondary)
                .accessibilityHidden(true)
            Text("No steps yet").textStyle(.headline).foregroundStyle(Palette.onCanvas)
            Text("Allow Steps for FORM in Apple Health and your streak starts with your next walk.")
                .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Calendar

    private var cells: [Date?] {
        let start = month.start
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        return Array(repeating: nil, count: lead) + (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var weekdays: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }

    private func grid(_ byDay: [Date: Double]) -> some View {
        let cells = self.cells
        return Grid(horizontalSpacing: 0, verticalSpacing: Space.s) {
            GridRow {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<(cells.count + 6) / 7, id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { col in
                        let i = row * 7 + col
                        if i < cells.count, let day = cells[i] {
                            dot(day, steps: byDay[day])
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: 44).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .id(month.start)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(summary(byDay))
        .accessibilityIdentifier("overview.streakPage.calendar")
    }

    private func dot(_ day: Date, steps: Double?) -> some View {
        let isToday = day == today
        let future = day > today
        let met = goal > 0 && (steps ?? 0) >= goal
        let progress = goal > 0 ? min((steps ?? 0) / goal, 1) : 0
        let size: CGFloat = future ? 3 : (met ? 30 : (steps == nil ? 4 : 5 + 11 * CGFloat(progress)))
        let fill: Color = met ? Palette.glowWarm : (steps == nil || future ? Palette.canvasTrack : Palette.onCanvasSecondary)
        return ZStack {
            if isToday {
                Circle().strokeBorder(Palette.onCanvas, lineWidth: 2).frame(width: 38, height: 38)
            }
            Circle().fill(fill).frame(width: size, height: size)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityElement()
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(dayValue(steps: steps, met: met, future: future, isToday: isToday))
    }

    private func dayValue(steps: Double?, met: Bool, future: Bool, isToday: Bool) -> String {
        if future { return "Still to come" }
        let prefix = isToday ? "Today, " : ""
        guard let steps else { return prefix + "no data" }
        return prefix + "\(Format.number(steps)) steps" + (met ? ", goal met" : "")
    }

    private func summary(_ byDay: [Date: Double]) -> String {
        let days = byDay.filter { $0.key >= month.start && $0.key < month.end && $0.key <= today }
        let met = days.values.filter { goal > 0 && $0 >= goal }.count
        return "\(month.start.formatted(.dateTime.month(.wide).year())), \(met) of \(days.count) days with steps at your goal"
    }

    // MARK: Month bar

    private var monthTitle: String {
        let name = month.start.formatted(.dateTime.month(.abbreviated))
        let year = month.start.formatted(.dateTime.year(.twoDigits))
        return "\(name) \u{2019}\(year)"
    }

    private var monthBar: some View {
        HStack(spacing: Space.s) {
            Text(monthTitle)
                .textStyle(.title)
                .foregroundStyle(Palette.onCanvas)
                .contentTransition(.numericText())
                .accessibilityLabel(month.start.formatted(.dateTime.month(.wide).year()))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.xs)
            MonthArrow(systemImage: "chevron.left", label: "Previous month", enabled: canGoBack) { monthOffset -= 1 }
                .accessibilityIdentifier("overview.streakPage.previous")
            MonthArrow(systemImage: "chevron.right", label: "Next month", enabled: canGoForward) { monthOffset += 1 }
                .accessibilityIdentifier("overview.streakPage.next")
        }
    }

    // MARK: Counts

    private func counts(_ streak: OverviewStreak) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.l) { countViews(streak) }
            VStack(alignment: .leading, spacing: Space.l) { countViews(streak) }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GlowBackground(.streak)
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        )
        .accessibilityIdentifier("overview.streakPage.counts")
    }

    @ViewBuilder
    private func countViews(_ streak: OverviewStreak) -> some View {
        count(streak.current, "Current streak", symbol: "flame.fill")
        count(streak.longest, "Longest streak", symbol: "trophy.fill")
    }

    private func count(_ days: Int, _ label: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: "\(days)", unit: days == 1 ? "day" : "days", style: .numeralLarge)
            Label(label, systemImage: symbol)
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(days) \(days == 1 ? "day" : "days")")
    }

    private func todayLine(_ streak: OverviewStreak) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if streak.stepsLeftToday > 0 {
                Numeral(value: Format.number(streak.stepsLeftToday), unit: "steps", style: .numeralMedium)
                Text(streak.current > 0 ? "to keep your streak today" : "to start a streak today")
                    .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
            } else {
                Text("Goal reached today").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                Text("Your streak is safe until tomorrow.").textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("overview.streakPage.today")
    }
}

/// Round glass month arrow with a selection haptic. Dimmed and inert at the first month with
/// data and at this month.
private struct MonthArrow: View {
    let systemImage: String
    let label: String
    let enabled: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.onCanvas)
                .frame(width: 32, height: 32)
        }
        .glassButtonStyle()
        .buttonBorderShape(.circle)
        .tint(Palette.volt)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}
