import SwiftUI
import SwiftData
import FormCore

/// The Today tab. Top to bottom: greeting, the next slot (date tile, time pills, hour timeline),
/// a paged hero (energy, day arc, water, training), today's goal, quick actions, weekly
/// progress, meals, water and up to two insights.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @Query private var recentSessions: [WorkoutSessionRecord]
    @State private var showAccount = false
    @State private var showScan = false
    @State private var showWeighIn = false
    @State private var showHistory = false
    @State private var showWater = false
    @State private var logRequest: LogRequest?
    @State private var actionMeal: MealLog?
    /// Today's own store: the log sheet only needs the catalog and recipe library from it, so
    /// it never loads the week plan. Planned meals come from `MealLog`.
    @State private var nutrition = NutritionStore()
    /// Today's own copy of the training plan, read only, for the training card and timeline.
    @State private var training = TrainingModel()
    @State private var page: TodayPage = .energy
    /// Ticks every minute while Today is on screen, so the timeline and greeting stay current.
    @State private var now = Date.now
    @State private var reminderTimes = ReminderTimes()

    /// What opened the log sheet: a slot, and the planned meal when one was tapped.
    struct LogRequest: Identifiable {
        let id = UUID()
        var slot: MealSlot? = nil
        var plannedID: UUID? = nil
    }

    /// Meal and workout times the person set in Reminders (enabled rules only).
    struct ReminderTimes: Equatable {
        var meals: [ReminderTime] = []
        var workout: ReminderTime?
    }

    /// Today's training plan, as far as Today needs it.
    private struct TrainingDay {
        let week: WeekPlan
        let completedIDs: Set<String>
        let today: TrainingWeekday
        let session: PlannedSession?
        let doneToday: Bool
        let next: PlannedSession?
    }

    /// Everything derived once per render.
    private struct Day {
        let meals: [MealLog]
        let ledger: DayLedger
        let slots: [DaySlot]
        let nextMeal: DaySlot?
        let nextWorkout: DaySlot?
        let training: TrainingDay?

        var focus: DaySlot? { nextMeal ?? nextWorkout }
    }

    private static let consumed: [MealEntry.Status] = [.eaten, .partial, .replaced]

    init() {
        // Workouts from the last 8 days cover this week from Monday.
        let since = Calendar.current.date(byAdding: .day, value: -8, to: Calendar.current.startOfDay(for: .now)) ?? .distantPast
        _recentSessions = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= since },
                                sort: \WorkoutSessionRecord.startedAt, order: .reverse)
    }

    private var calendar: Calendar { .current }

    private var nowMinutes: Int {
        calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
    }

    private var stepsToday: Double? {
        model.stepsWeek.last.flatMap { calendar.isDate($0.date, inSameDayAs: now) ? $0.value : nil }
    }

    // MARK: Derived data

    private func makeDay() -> Day {
        let meals = allMeals.filter { calendar.isDate($0.day, inSameDayAs: now) }
        let trainingDay = makeTrainingDay()
        let workout = trainingDay.flatMap { day -> DayWorkoutInput? in
            guard let session = day.session else { return nil }
            return DayWorkoutInput(title: session.title, minutes: session.minutes, isDone: day.doneToday,
                                   startMinutes: reminderTimes.workout?.minutesSinceMidnight)
        }
        let slots = DayTimeline.slots(meals: mealInputs(meals), workout: workout,
                                      wakeMinutes: model.profile?.wakeMinutes ?? 7 * 60,
                                      mealReminders: reminderTimes.meals, nowMinutes: nowMinutes)
        let minutes = nowMinutes
        return Day(meals: meals, ledger: DayLedger(entries: meals.map(\.entry)), slots: slots,
                   nextMeal: DayTimeline.next(in: slots.filter { $0.meal != nil }, nowMinutes: minutes),
                   nextWorkout: DayTimeline.next(in: slots.filter(\.isWorkout), nowMinutes: minutes),
                   training: trainingDay)
    }

    /// One input per meal slot: eaten wins, then planned, then skipped.
    private func mealInputs(_ meals: [MealLog]) -> [DayMealInput] {
        MealSlot.allCases.compactMap { slot -> DayMealInput? in
            let logs = meals.filter { $0.slot == slot.order }
            guard !logs.isEmpty else { return nil }
            if let eaten = logs.first(where: { Self.consumed.contains($0.status) }) {
                return DayMealInput(slot: slot, title: eaten.name, state: .done)
            }
            if let planned = logs.first(where: { $0.status == .planned }) {
                return DayMealInput(slot: slot, title: planned.name, state: .planned)
            }
            return DayMealInput(slot: slot, title: logs[0].name, state: .skipped)
        }
    }

    private func makeTrainingDay() -> TrainingDay? {
        guard training.isLoaded else { return nil }
        let weekStart = TrainingModel.monday(of: now, calendar: calendar)
        let completed = recentSessions.filter { $0.status == .completed && $0.startedAt >= weekStart }
        let ids = Set(completed.compactMap(\.plannedSessionID))
        let bodyWeight = weights.last(where: { $0.supersededBy == nil })?.kg
        let week = training.week(profile: model.profile, completedIDs: ids, bodyWeightKg: bodyWeight, now: now).week
        let today = TrainingWeekday(date: now, calendar: calendar)
        let session = week.session(on: today).flatMap { $0.isTrainingDay ? $0 : nil }
        let plannedDone = session.map { ids.contains($0.id) } ?? false
        let doneToday = plannedDone || completed.contains { calendar.isDate($0.startedAt, inSameDayAs: now) }
        let next = week.sessions.first { $0.weekday > today && $0.isTrainingDay && !ids.contains($0.id) }
        return TrainingDay(week: week, completedIDs: ids, today: today, session: session, doneToday: doneToday, next: next)
    }

    /// A past or current day's food log. Days without a consumed meal stay nil, never zero.
    private func intake(on day: Date) -> IntakeDay {
        let consumed = allMeals.filter { calendar.isDate($0.day, inSameDayAs: day) && Self.consumed.contains($0.status) }
        guard !consumed.isEmpty else { return IntakeDay(date: day, kcal: nil, proteinG: nil) }
        let ledger = DayLedger(entries: consumed.map(\.entry))
        return IntakeDay(date: day, kcal: ledger.eatenKcal, proteinG: ledger.eatenProteinG)
    }

    /// The previous 7 days of food logs, for insights.
    private var history: [IntakeDay] {
        let today = calendar.startOfDay(for: now)
        return (1...7).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today).map { intake(on: $0) }
        }
    }

    /// The last 7 days including today, oldest first, as goal completion.
    private var week: [WeekProgressDay] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).reversed().compactMap { offset -> WeekProgressDay? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let fraction = DayTimeline.dayCompletion(intake(on: day), calorieTarget: model.plan?.calories,
                                                     proteinTarget: model.plan?.protein)
            return WeekProgressDay(date: day, fraction: fraction, isToday: offset == 0)
        }
    }

    private func insights(_ ledger: DayLedger) -> [DailyInsight] {
        DailyInsights.today(TodayInsightInput(
            eatenKcal: ledger.eatenKcal, plannedRemainingKcal: ledger.plannedRemainingKcal, calorieTarget: model.plan?.calories,
            eatenProteinG: ledger.eatenProteinG, plannedRemainingProteinG: ledger.plannedRemainingProteinG,
            proteinTarget: model.plan?.protein, hour: calendar.component(.hour, from: now),
            history: history, steps: stepsToday == nil ? [] : model.stepsWeek))
    }

    private func goal(_ day: Day) -> DayGoal {
        DayTimeline.goal(eatenKcal: day.ledger.eatenKcal, eatenProteinG: day.ledger.eatenProteinG,
                         plannedRemainingProteinG: day.ledger.plannedRemainingProteinG,
                         calorieTarget: model.plan?.calories, proteinTarget: model.plan?.protein,
                         hasMeals: !day.meals.isEmpty)
    }

    private static func loadReminderTimes() -> ReminderTimes {
        guard let settings = ReminderSettingsStore.live.load() else { return ReminderTimes() }
        var times = ReminderTimes()
        for rule in settings.rules where rule.isEnabled {
            switch (rule.kind, rule.schedule) {
            case (.meal, .daily(let time)): times.meals.append(time)
            case (.workout, .daily(let time)), (.workout, .weekly(_, let time)): times.workout = time
            default: break
            }
        }
        return times
    }

    // MARK: Body

    var body: some View {
        let day = makeDay()
        NavigationStack {
            ScreenScroll {
                header(day)
            } content: {
                TodayGoalCard(goal: goal(day))
                if model.plan?.calories == nil {
                    Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
                }
                // Scan lives in the toolbar, so the row keeps Log, Water, Weigh and Workout.
                QuickActionRow(actions: [
                    QuickAction("Log", symbol: "fork.knife") { logRequest = LogRequest() },
                    QuickAction("Water", symbol: "drop.fill") { showWater = true },
                    QuickAction("Weigh", symbol: "scalemass") { showWeighIn = true },
                    QuickAction("Workout", symbol: "figure.strengthtraining.traditional") { PlatformRouter.shared.open(.training) },
                ])
                weeklySection
                mealsPanel(day.meals)
                WaterTodayCard()
                insightList(day.ledger)
            }
            .task {
                training.load(isDemo: model.isDemo)
                reminderTimes = Self.loadReminderTimes()
                while !Task.isCancelled {
                    now = .now
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .logToastHost()
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showAccount = true } label: { Image(systemName: "person") }
                        .accessibilityLabel("Account and settings")
                        .accessibilityIdentifier("today.account")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHistory = true } label: { Image(systemName: "chart.bar.fill") }
                        .accessibilityLabel("History")
                        .accessibilityIdentifier("today.history")
                }
                // The greeting is the title, so the bar only carries the sample-data tag.
                ToolbarItem(placement: .principal) { DemoBanner().tone(.canvas) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showScan = true } label: { Image(systemName: "camera") }
                        .accessibilityLabel("Scan a meal")
                        .accessibilityIdentifier("today.scan")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { logRequest = LogRequest() } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log a meal")
                        .accessibilityIdentifier("today.addMeal")
                }
            }
            .navigationDestination(isPresented: $showAccount) { AccountView() }
            .navigationDestination(isPresented: $showHistory) { HistoryView() }
            .sheet(item: $logRequest) { request in
                FoodLogSheet(initialSlot: request.slot, plannedMealID: request.plannedID)
                    .environment(nutrition)
                    .formSheet(detents: [.large])
            }
            .sheet(isPresented: $showScan) {
                ScanFlowView(host: .mealLog(model: model, context: context)).formSheet(detents: [.large])
            }
            .sheet(isPresented: $showWeighIn) {
                AddWeightSheet(lastKg: weights.last(where: { $0.supersededBy == nil })?.kg ?? model.profile?.weightKg, isDemo: model.isDemo)
                    .formSheet()
            }
            .sheet(item: $actionMeal) { meal in MealActionSheet(meal: meal).formSheet() }
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                if request == .notificationSettings {
                    _ = PlatformRouter.shared.consumeRequest()
                    showAccount = true
                } else if request == .water {
                    _ = PlatformRouter.shared.consumeRequest()
                    showWater = true
                }
            }
            .sheet(isPresented: $showWater) {
                NavigationStack { WaterView() }.formSheet(detents: [.large])
            }
        }
    }

    // MARK: Header

    private func header(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            TodayGreeting(hour: calendar.component(.hour, from: now), name: model.profile?.name, lead: lead(day))
            TodaySlotRow(date: now, focus: day.focus, slots: day.slots, nowMinutes: nowMinutes,
                         eatenKcal: day.ledger.eatenKcal, caption: caption(day), captionSymbol: captionSymbol(day),
                         voiceLabel: voiceLabel(day), voiceHint: voiceHint(day),
                         openDay: { showHistory = true }, openNext: { openNext(day) })
            DashedDivider()
            TodayCarousel(selection: $page) { item in
                carouselPage(item, day: day)
            }
        }
    }

    private func lead(_ day: Day) -> TodayLead {
        if let slot = day.nextMeal?.meal { return .meal(slot) }
        if day.meals.isEmpty, day.nextWorkout != nil { return .workout }
        return .allDone(workoutNext: day.nextWorkout != nil)
    }

    /// The planned meal behind the next meal slot, if there is one.
    private func plannedMeal(_ day: Day) -> MealLog? {
        guard let slot = day.nextMeal?.meal else { return nil }
        return day.meals.first { $0.slot == slot.order && $0.status == .planned }
    }

    private func caption(_ day: Day) -> String {
        if let meal = plannedMeal(day) { return "\(meal.name), \(Format.number(meal.kcal)) kcal" }
        if let slot = day.nextMeal?.meal { return "Log \(slot.title.lowercased())" }
        if let workout = day.nextWorkout {
            return "\(workout.title), \(workout.endMinutes - workout.startMinutes) min"
        }
        return "\(Format.number(day.ledger.eatenKcal)) kcal today"
    }

    private func captionSymbol(_ day: Day) -> String {
        if let slot = day.nextMeal?.meal { return slot.symbol }
        if day.nextWorkout != nil { return day.training?.session?.focus.symbol ?? "figure.strengthtraining.traditional" }
        return "checkmark.circle.fill"
    }

    private func voiceLabel(_ day: Day) -> String {
        guard let focus = day.focus else {
            return "All meals done, \(Format.number(day.ledger.eatenKcal)) kcal today"
        }
        let when = "\(ClockText.short(minutes: focus.startMinutes)) to \(ClockText.short(minutes: focus.endMinutes))"
        if let meal = plannedMeal(day), let slot = day.nextMeal?.meal {
            return "Next \(slot.title.lowercased()), \(meal.name), \(when), \(Format.number(meal.kcal)) kcal"
        }
        if let slot = focus.meal { return "Next \(slot.title.lowercased()), \(when), nothing planned" }
        return "Next workout, \(focus.title), \(when)"
    }

    private func voiceHint(_ day: Day) -> String {
        if day.nextMeal != nil { return "Log it as planned or something else" }
        if day.nextWorkout != nil { return "Opens training" }
        return "Log a meal"
    }

    private func openNext(_ day: Day) {
        if let meal = plannedMeal(day) {
            openLog(for: meal)
        } else if let slot = day.nextMeal?.meal {
            logRequest = LogRequest(slot: slot)
        } else if day.nextWorkout != nil {
            PlatformRouter.shared.open(.training)
        } else {
            logRequest = LogRequest()
        }
    }

    private func openLog(for meal: MealLog) {
        if meal.status == .planned {
            logRequest = LogRequest(slot: MealLogging.slot(order: meal.slot), plannedID: meal.id)
        } else {
            actionMeal = meal
        }
    }

    // MARK: Carousel

    @ViewBuilder
    private func carouselPage(_ item: TodayPage, day: Day) -> some View {
        switch item {
        case .energy:
            TodayEnergyPage(ledger: day.ledger, calorieTarget: model.plan?.calories, stepsToday: stepsToday) {
                PlatformRouter.shared.open(.nutrition)
            }
        case .day:
            dayArc(day)
        case .water:
            TodayWaterPage { showWater = true }
        case .training:
            TodayTrainingPage(summary: trainingSummary(day.training)) {
                if let id = day.training?.session?.id, day.training?.doneToday == false {
                    PlatformRouter.shared.open(.training, request: .startWorkout(id: id))
                } else {
                    PlatformRouter.shared.open(.training)
                }
            }
        }
    }

    private func dayArc(_ day: Day) -> some View {
        let span = DayTimeline.span(of: day.slots, wakeMinutes: model.profile?.wakeMinutes ?? 7 * 60,
                                    bedtimeMinutes: model.profile?.bedtimeMinutes ?? 23 * 60)
        let eaten = day.ledger.eatenKcal
        var value: String? = Format.number(eaten)
        var label = "kcal eaten"
        var attention = false
        if let target = model.plan?.calories {
            let left = max(0, target.lower - eaten)
            if left > 0 {
                value = Format.number(left)
                label = "kcal left"
            } else {
                value = nil
                label = eaten > target.upper ? "Above range" : "On track"
                attention = eaten > target.upper
            }
        }
        return TodayDayArcPage(startMinutes: span.start, endMinutes: span.end, startLabel: "First meal", endLabel: "Last meal",
                               nowMinutes: nowMinutes, slots: day.slots, centerValue: value, centerLabel: label,
                               centerIsAttention: attention)
    }

    private func trainingSummary(_ training: TrainingDay?) -> TodayTrainingSummary? {
        guard let training else { return nil }
        let days = training.week.sessions.map { session in
            TodayTrainingSummary.Day(weekday: session.weekday, isTraining: session.isTrainingDay,
                                     isDone: training.completedIDs.contains(session.id),
                                     isToday: session.weekday == training.today)
        }
        let next = training.next.map { "Next \($0.weekday.short), \($0.title.lowercased())" }
        if let session = training.session {
            return TodayTrainingSummary(state: training.doneToday ? .done : .planned, title: session.title,
                                        symbol: training.doneToday ? "checkmark.circle.fill" : session.focus.symbol,
                                        minutes: session.minutes, exercises: session.exercises.count, sets: session.totalSets,
                                        next: next, week: days, sessionID: session.id)
        }
        return TodayTrainingSummary(state: .rest, title: "Rest day", symbol: "moon.zzz.fill", minutes: nil, exercises: nil,
                                    sets: nil, next: next, week: days, sessionID: nil)
    }

    // MARK: Weekly progress

    private var weeklySection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center) {
                Text("Weekly progress")
                    .textStyle(.sectionTitle)
                    .foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showHistory = true } label: {
                    HStack(spacing: Space.xxs) {
                        Text("History")
                        Image(systemName: "arrow.right.circle.fill").symbolRenderingMode(.hierarchical)
                    }
                    .textStyle(.callout).fontWeight(.semibold)
                    .foregroundStyle(Palette.onCanvas.opacity(0.85))
                    .frame(minHeight: Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See history")
                .accessibilityIdentifier("today.seeHistory")
            }
            WeekProgressColumns(days: week)
        }
    }

    // MARK: Insights

    private func insightList(_ ledger: DayLedger) -> some View {
        let list = Array(insights(ledger).prefix(2))
        return VStack(spacing: Space.s) {
            if list.isEmpty {
                InsightCard(kind: .info, symbol: "chart.bar.xaxis", headline: "Log 3 days to see trends")
            } else {
                ForEach(list) { insight in
                    InsightCard(insight)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.insights")
    }

    // MARK: Meals

    private func mealsPanel(_ meals: [MealLog]) -> some View {
        Panel(title: "Meals") {
            ContentStateView(state: meals.isEmpty ? .empty : .loaded(meals), emptyTitle: "No meals yet") { meals in
                VStack(spacing: 0) {
                    ForEach(meals) { meal in
                        MealRow(meal: meal) { openLog(for: meal) }
                        if meal.id != meals.last?.id { Divider().overlay(Palette.hairline) }
                    }
                }
            }
        }
    }
}

/// A logged or planned meal. Tap a planned meal to log it; tap a logged one to change its status.
/// Long-press or the ellipsis for quick status.
struct MealRow: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var meal: MealLog
    /// Opens the meal's action sheet. When nil the row is not tappable.
    var open: (@MainActor () -> Void)? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            Button { open?() } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(meal.status == .planned ? tone.ink3 : tone.accent)
                        .frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.name).textStyle(.headline).foregroundStyle(tone.ink)
                            .strikethrough(meal.status == .skipped, color: tone.ink3)
                            .lineLimit(2)
                        HStack(spacing: Space.xs) {
                            Text("\(Format.number(meal.kcal)) kcal, \(Format.number(meal.proteinG)) g")
                                .textStyle(.footnote).foregroundStyle(tone.ink2)
                            if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(open == nil)
            .accessibilityHint(open == nil ? "" : (meal.status == .planned ? "Log it" : "Change status"))
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Change \(meal.name)")
        }
        .padding(.vertical, Space.xxs)
        .opacity(meal.status == .skipped ? 0.55 : 1)
        .contextMenu { actions }
        .sensoryFeedback(.success, trigger: meal.statusRaw) { _, new in new == MealEntry.Status.eaten.rawValue }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Ate it", systemImage: "checkmark") { set(.eaten) }
        Button("Skipped", systemImage: "forward") { set(.skipped) }
        Button("Back to planned", systemImage: "calendar") { set(.planned) }
    }

    private var symbol: String {
        switch meal.status {
        case .planned: "circle.dashed"
        case .eaten, .replaced, .partial: "checkmark.circle.fill"
        case .skipped: "forward.circle"
        }
    }

    private func set(_ status: MealEntry.Status) {
        withAnimation(Motion.fill) { meal.status = status }
    }
}
