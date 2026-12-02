import SwiftUI
import FormCore

/// Streaks, opened from the Overview's flame button: the current streak as the hero with the
/// best beside it, today's steps against the goal, the next streak milestone, then the month as a
/// calendar (weeks from Monday): goal days filled in the accent and joined into runs, other days a
/// ring filled as far as they got, today outlined. Tap a day for its steps. Steps come from Apple
/// Health through the Overview's context; missing days are never counted as zero.
struct OverviewStreakPage: View {
    let context: OverviewContext

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monthOffset = 0
    @State private var selectedDay: Date?

    init(context: OverviewContext) {
        self.context = context
    }

    /// Weeks start on Monday, as on the rest of the app's week views.
    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }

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
        // One still screen when it fits; it scrolls only on a small phone or at large text sizes.
        ViewThatFits(in: .vertical) {
            page(byDay: byDay, streak: streak)
            ScrollView { page(byDay: byDay, streak: streak) }
                .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(SoftTopEdge())
        .tone(.canvas)
        .background { ThemeCanvasBackground() }
        .canvasNavigationBar()
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: monthOffset)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: selectedDay)
        .accessibilityIdentifier("overview.streakPage")
    }

    private func page(byDay: [Date: Double], streak: OverviewStreak) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            header
            if byDay.isEmpty {
                empty
            } else {
                hero(streak)
                todayBlock(streak)
                if streak.current > 0, let next = Self.nextMilestone(after: streak.current) {
                    milestone(next, current: streak.current)
                }
                calendarCard(byDay)
            }
            if context.isSampleData {
                Text("Sample data. Your own streak shows here once Apple Health has steps.")
                    .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.m)
        .readableWidth()
    }

    // MARK: Header

    /// The daily goal is in the Today line ("4,068 of 6,000 steps"), so the title stands alone.
    private var header: some View {
        Text("Streaks").textStyle(.largeTitle).foregroundStyle(Palette.onCanvas)
            .accessibilityAddTraits(.isHeader)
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

    // MARK: Hero

    private func hero(_ streak: OverviewStreak) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: Space.m) {
                current(streak)
                Spacer(minLength: Space.s)
                best(streak, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: Space.m) {
                current(streak)
                best(streak, alignment: .leading)
            }
        }
        .padding(.vertical, Space.xs)
        .background {
            GlowBackground(.streak)
                .padding(.horizontal, -Space.gutter)
                .padding(.vertical, -Space.xl)
        }
        .accessibilityIdentifier("overview.streakPage.counts")
    }

    private func current(_ streak: OverviewStreak) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Image(systemName: "flame.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Palette.glowWarm)
                    .accessibilityHidden(true)
                Numeral(value: "\(streak.current)", unit: streak.current == 1 ? "day" : "days", style: .numeralHero)
                    .foregroundStyle(Palette.onCanvas)
            }
            Text("Current streak").textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current streak")
        .accessibilityValue(Self.days(streak.current))
    }

    private func best(_ streak: OverviewStreak, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Space.xxs) {
            Numeral(value: "\(streak.longest)", unit: streak.longest == 1 ? "day" : "days", style: .numeralMedium)
                .foregroundStyle(Palette.onCanvas)
            Label("Best", systemImage: "trophy.fill").textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Longest streak")
        .accessibilityValue(Self.days(streak.longest))
    }

    // MARK: Today

    private func todayBlock(_ streak: OverviewStreak) -> some View {
        let fraction = goal > 0 ? min((streak.todaySteps ?? 0) / goal, 1) : 0
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text("Today").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                Spacer(minLength: Space.xs)
                Text("\(streak.todaySteps.map { Format.number($0) } ?? Format.missing) of \(Format.number(goal)) steps")
                    .textStyle(.subheadline).monospacedDigit()
                    .foregroundStyle(Palette.onCanvasSecondary)
            }
            .accessibilityElement(children: .combine)
            OverviewTickTrack(fraction: fraction, solidDone: true, label: "Today's step goal")
            Text(nudge(streak)).textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("overview.streakPage.today")
    }

    private func nudge(_ streak: OverviewStreak) -> String {
        if streak.stepsLeftToday <= 0 { return "Goal reached today. Your streak is safe until tomorrow." }
        let left = Format.number(streak.stepsLeftToday)
        return streak.current > 0
            ? "\(left) more steps keep your \(streak.current)-day streak going."
            : "\(left) more steps start a new streak."
    }

    // MARK: Milestone

    /// Streak lengths worth a small celebration.
    private static let milestones = [3, 7, 10, 14, 21, 30, 50, 75, 100, 150, 200, 365]

    static func nextMilestone(after current: Int) -> Int? {
        milestones.first { $0 > current }
    }

    private func milestone(_ next: Int, current: Int) -> some View {
        let previous = Self.milestones.last { $0 <= current } ?? 0
        let fraction = Double(current - previous) / Double(max(next - previous, 1))
        let left = next - current
        return HStack(spacing: Space.s) {
            Image(systemName: "trophy.fill")
                .font(.headline)
                .foregroundStyle(Palette.onVolt)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.volt))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(left == 1 ? "1 more day to a \(next)-day streak" : "\(left) more days to a \(next)-day streak")
                    .textStyle(.headline).foregroundStyle(Palette.onCanvas)
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.canvasTrack)
                        Capsule().fill(Palette.volt).frame(width: max(geo.size.height, geo.size.width * fraction))
                    }
                }
                .frame(height: 8)
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.canvasWell))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("overview.streakPage.milestone")
    }

    // MARK: Calendar

    private func calendarCard(_ byDay: [Date: Double]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            monthBar(byDay)
            grid(byDay)
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.canvasWell))
    }

    private func monthBar(_ byDay: [Date: Double]) -> some View {
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(month.start.formatted(.dateTime.month(.wide).year()))
                    .textStyle(.sectionTitle)
                    .foregroundStyle(Palette.onCanvas)
                    .contentTransition(.numericText())
                    .accessibilityAddTraits(.isHeader)
                // The tapped day's steps take this line, so tapping never changes the page's height.
                Text(monthLine(byDay)).textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .contentTransition(.opacity)
                    .accessibilityIdentifier("overview.streakPage.day")
            }
            Spacer(minLength: Space.xs)
            MonthArrow(systemImage: "chevron.left", label: "Previous month", enabled: canGoBack) {
                monthOffset -= 1
                selectedDay = nil
            }
            .accessibilityIdentifier("overview.streakPage.previous")
            MonthArrow(systemImage: "chevron.right", label: "Next month", enabled: canGoForward) {
                monthOffset += 1
                selectedDay = nil
            }
            .accessibilityIdentifier("overview.streakPage.next")
        }
    }

    /// "18 of 30 days at your goal", counting only days with steps, or the tapped day's steps.
    private func monthLine(_ byDay: [Date: Double]) -> String {
        if let day = selectedDay {
            let steps = byDay[day]
            let date = day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            guard let steps else { return "\(date) · no steps recorded" }
            return "\(date) · \(Format.number(steps)) steps · \(detailLine(steps))"
        }
        let days = byDay.filter { $0.key >= month.start && $0.key < month.end && $0.key <= today }
        let met = days.values.filter { goal > 0 && $0 >= goal }.count
        return "\(met) of \(days.count) \(days.count == 1 ? "day" : "days") at your goal"
    }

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

    private func met(_ day: Date?, _ byDay: [Date: Double]) -> Bool {
        guard let day, day <= today, goal > 0 else { return false }
        return (byDay[day] ?? 0) >= goal
    }

    private func grid(_ byDay: [Date: Double]) -> some View {
        let cells = self.cells
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<(cells.count + 6) / 7, id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { col in
                        let i = row * 7 + col
                        if i < cells.count, let day = cells[i] {
                            dayCell(day, steps: byDay[day], byDay: byDay,
                                    joinsBefore: col > 0 && met(cells[i - 1], byDay),
                                    joinsAfter: col < 6 && i + 1 < cells.count && met(cells[i + 1], byDay))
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
        .accessibilityIdentifier("overview.streakPage.calendar")
    }

    private func dayCell(_ day: Date, steps: Double?, byDay: [Date: Double], joinsBefore: Bool, joinsAfter: Bool) -> some View {
        let isToday = day == today
        let future = day > today
        let isMet = met(day, byDay)
        let progress = goal > 0 ? min((steps ?? 0) / goal, 1) : 0
        let selected = selectedDay == day
        let size: CGFloat = 34
        return Button {
            Haptics.selection()
            selectedDay = selected ? nil : day
        } label: {
            ZStack {
                if isMet {
                    // Goal days next to each other join into one band: the run is the streak.
                    HStack(spacing: 0) {
                        Rectangle().fill(joinsBefore ? Palette.volt : .clear)
                        Rectangle().fill(joinsAfter ? Palette.volt : .clear)
                    }
                    .frame(height: size)
                    Circle().fill(Palette.volt).frame(width: size, height: size)
                } else if !future, steps != nil {
                    Circle().stroke(Palette.canvasTrack, lineWidth: 3).frame(width: size - 3, height: size - 3)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Palette.volt, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: size - 3, height: size - 3)
                }
                Text(day.formatted(.dateTime.day()))
                    .textStyle(.subheadline).monospacedDigit()
                    .foregroundStyle(isMet ? Palette.onVolt
                                     : future ? Palette.onCanvasSecondary.opacity(0.5)
                                     : steps == nil ? Palette.onCanvasSecondary : Palette.onCanvas)
                if isToday || selected {
                    Circle().strokeBorder(Palette.onCanvas.opacity(selected && !isToday ? 0.6 : 1), lineWidth: 2)
                        .frame(width: size + 8, height: size + 8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(dayValue(steps: steps, met: isMet, future: future, isToday: isToday))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dayValue(steps: Double?, met: Bool, future: Bool, isToday: Bool) -> String {
        if future { return "Still to come" }
        let prefix = isToday ? "Today, " : ""
        guard let steps else { return prefix + "no data" }
        return prefix + "\(Format.number(steps)) steps" + (met ? ", goal met" : "")
    }

    /// The tapped day's steps under the calendar, or a hint.
    @ViewBuilder
    private func detailLine(_ steps: Double) -> String {
        if goal > 0, steps >= goal { return "goal met" }
        return "\(Format.number(max(goal - steps, 0))) short"
    }

    private static func days(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }
}

/// A soft blur under the status bar on iOS 26, so scrolled text never sits on the clock.
private struct SoftTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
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
