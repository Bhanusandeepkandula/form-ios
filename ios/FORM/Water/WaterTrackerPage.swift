import SwiftUI
import SwiftData
import WidgetKit
import FormCore

/// The Water page: the chosen bottle and a huge percent on the canvas; today's amount with Add,
/// goal, last sip and streak, up to three insight cards, today's drinks with Undo, and Reminders.
/// The trends button opens today's summary. Amounts follow the ml or oz setting.
struct WaterTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query private var logs: [WaterLog]
    @Query private var latestWeight: [WeightLog]
    @Query private var sessions: [WorkoutSessionRecord]
    @AppStorage(WaterGoal.overrideKey) private var goalOverride: Double = 0
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    @AppStorage(WaterBottleStyle.storageKey) private var bottle: WaterBottleStyle = .squareBottle

    @State private var showsAdd = false
    @State private var showsGoal = false
    @State private var showsReminders = false
    @State private var showsSummary = false
    @State private var showsTrends = false
    @State private var showsBottles = false
    @State private var addCount = 0
    @State private var undoCount = 0

    init() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let since = calendar.date(byAdding: .day, value: -60, to: today) ?? today
        _logs = Query(filter: #Predicate<WaterLog> { $0.date >= since }, sort: \WaterLog.date)
        var weight = FetchDescriptor<WeightLog>(predicate: #Predicate { $0.supersededBy == nil },
                                                sortBy: [SortDescriptor(\.date, order: .reverse)])
        weight.fetchLimit = 1
        _latestWeight = Query(weight)
        _sessions = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= today })
    }

    private var weightKg: Double? { latestWeight.first?.kg ?? model.profile?.weightKg }

    var body: some View {
        let day = WaterDay(logs: logs, isDemo: model.isDemo, weightKg: weightKg, sessions: sessions, overrideMl: goalOverride)
        let now = Date.now
        let streak = Hydration.streak(day.entries, goalMl: day.baseGoal, asOf: now, calendar: .current)
        let goal = unit.totalParts(day.goal)
        TrackerPage(tracker: .water, onTrends: { showsTrends = true }) {
            WaterHero(day: day, unit: unit, bottle: bottle, editGoal: { showsGoal = true }, pickBottle: { showsBottles = true })
        } sheet: {
            TrackerHeadline(value: unit.amount(day.consumed), unit: unit.symbol, label: "Water · Today",
                            action: TrackerAction(title: "Add", systemImage: "plus", accessibilityID: "water.add") { showsAdd = true })
            TrackerStats([
                TrackerStatItem(value: goal.value, unit: goal.unit, label: "Goal"),
                TrackerStatItem(value: day.today.first?.date.formatted(date: .omitted, time: .shortened) ?? "–", label: "Last sip"),
                TrackerStatItem(value: "\(streak.current)", unit: streak.current == 1 ? "day" : "days", label: "Streak"),
            ])
            insights(day, streak: streak, now: now)
            WaterDrinkList(drinks: day.today, unit: unit, undo: { undo(day) }, delete: delete, showAll: { showsSummary = true })
            Button { showsReminders = true } label: {
                SettingsRow(symbol: "bell", title: "Reminders") {
                    Image(systemName: "chevron.right").foregroundStyle(Palette.inkTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("water.reminders")
            DemoBanner()
        }
        .sensoryFeedback(.success, trigger: addCount)
        .sensoryFeedback(.impact(weight: .light), trigger: undoCount)
        .goalCelebration(reached: day.goal > 0 && day.consumed >= day.goal, title: "Water goal reached. Nicely done.")
        .onChange(of: goalOverride) { _, _ in
            PlatformSync.writeWaterSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load(),
                                            latestWeightKg: latestWeight.first?.kg)
            WidgetCenter.shared.reloadAllTimelines()
        }
        .sheet(isPresented: $showsAdd) {
            // A NavigationStack so the keyboard Done toolbar shows reliably on iOS 18.
            NavigationStack {
                WaterAddSheet(bottle: bottle) { add($0) }
                    .background(Palette.surface.ignoresSafeArea())
                    .toolbar(.hidden, for: .navigationBar)
            }
            .formSheetStyle(detents: [.medium, .large])
        }
        .sheet(isPresented: $showsSummary) {
            WaterSummarySheet(drinks: day.today,
                              week: Hydration.dailyTotals(day.entries, days: 7, endingAt: now, calendar: .current),
                              goalMl: day.goal,
                              delete: delete,
                              restore: { ml, date in add(ml, at: date) })
                .formSheetStyle()
        }
        .sheet(isPresented: $showsBottles) {
            WaterBottlePicker().formSheetStyle()
        }
        .sheet(isPresented: $showsGoal) {
            WaterGoalSheet(goalOverride: $goalOverride,
                           automaticMl: WaterGoal.goal(weightKg: weightKg, isTrainingDay: false, overrideMl: 0),
                           isTrainingDay: day.isTrainingDay)
                .formSheetStyle(detents: [.medium, .large])
        }
        .sheet(isPresented: $showsReminders) {
            NavigationStack { NotificationPreferencesView() }
                .formSheetStyle()
        }
        .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .water) }
        .accessibilityIdentifier("water.screen")
    }

    /// The pace insight first, then this week's average and the streak, at most three.
    @ViewBuilder
    private func insights(_ day: WaterDay, streak: Hydration.Streak, now: Date) -> some View {
        let profile = model.profile
        let pace = Hydration.insight(Hydration.InsightInput(
            consumedMl: day.consumed, goalMl: day.goal, now: now,
            wakeMinutes: profile?.wakeMinutes ?? 7 * 60, bedMinutes: profile?.bedtimeMinutes ?? 23 * 60,
            entries: day.entries, calendar: .current, locale: .current, unit: unit))
        let lines = WaterInsights.lines(day.entries, goalMl: day.baseGoal, streak: streak, now: now, calendar: .current, unit: unit)
            // The pace card already covers a weekly gap.
            .filter { !(pace.symbol == "chart.bar.fill" && $0.id == "week") }
        PastelCard(pace.kind == .watch ? .peach : .mint) {
            Label {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(pace.headline).textStyle(.headline)
                    if let evidence = pace.evidence {
                        Text(evidence).textStyle(.footnote).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: pace.symbol).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("water.insight")
        ForEach(Array(lines.prefix(2).enumerated()), id: \.element.id) { index, line in
            PastelCard(line.good ? .pistachio : [Pastel.sky, .lilac][index % 2]) {
                Label {
                    Text(line.text).textStyle(.headline)
                } icon: {
                    Image(systemName: line.symbol).accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("water.insight.\(line.id)")
        }
    }

    // MARK: Actions

    private func add(_ ml: Double, at date: Date = .now) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            _ = WaterActions.add(ml, context: context, model: model, at: date)
        }
        addCount += 1
    }

    private func undo(_ day: WaterDay) {
        guard let last = day.today.first else { return }
        delete(last)
        undoCount += 1
    }

    private func delete(_ log: WaterLog) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            WaterActions.delete(log, context: context, model: model)
        }
    }
}

// MARK: - Hero

/// The chosen bottle on the left; its name (tap for My bottles), a huge percent, "Completed" and
/// the goal (tap to change) on the right.
struct WaterHero: View {
    @Environment(\.surfaceTone) private var tone
    let day: WaterDay
    let unit: WaterUnit
    let bottle: WaterBottleStyle
    let editGoal: @MainActor () -> Void
    let pickBottle: @MainActor () -> Void

    private static var percentStyle: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 96, monospacedDigits: true)
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.l) {
            WaterBottle(style: bottle, fraction: day.fraction)
                .frame(maxWidth: 170, maxHeight: 280)
            VStack(alignment: .leading, spacing: Space.xs) {
                Button(action: pickBottle) {
                    HStack(spacing: Space.xxs) {
                        Text(bottle.title).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .textStyle(.callout).fontWeight(.semibold)
                    .foregroundStyle(tone.ink2)
                    .frame(minHeight: Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bottle, \(bottle.title)")
                .accessibilityHint("Opens My bottles")
                .accessibilityIdentifier("water.bottle")
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(day.percent)")
                        .textStyle(Self.percentStyle)
                        .contentTransition(.numericText(value: Double(day.percent)))
                    Text(verbatim: "%").textStyle(.numeralLarge).foregroundStyle(tone.ink2)
                }
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Water")
                .accessibilityValue("\(day.percent) percent, \(unit.spoken(day.consumed)) of \(unit.total(day.goal))")
                Text("Completed").textStyle(.headline).foregroundStyle(tone.ink)
                Button(action: editGoal) {
                    Label("of \(unit.total(day.goal))",
                          systemImage: day.isTrainingDay ? "figure.strengthtraining.traditional" : "target")
                        .textStyle(.callout).fontWeight(.semibold)
                        .foregroundStyle(tone.ink)
                        .padding(.horizontal, Space.s)
                        .frame(minHeight: Size.minTouch)
                        .background(Capsule().fill(tone.unselected))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Goal \(unit.total(day.goal))")
                .accessibilityHint("Changes the daily goal")
                .accessibilityInputLabels([Text("Goal"), Text("Change goal")])
                .accessibilityIdentifier("action.goal")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.gutter)
        .frame(maxWidth: .infinity)
        .animation(Motion.number, value: day.consumed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("water.hero")
    }
}

// MARK: - Drinks

/// Today's drinks, newest first, with Undo for the last one; long-press any drink to delete it.
/// "Summary" opens today's summary sheet.
struct WaterDrinkList: View {
    let drinks: [WaterLog]
    let unit: WaterUnit
    let undo: @MainActor () -> Void
    let delete: @MainActor (WaterLog) -> Void
    let showAll: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("Today").textStyle(.sectionTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                if !drinks.isEmpty {
                    Button("Summary", action: showAll)
                        .textStyle(.callout).fontWeight(.semibold)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityIdentifier("water.summary.open")
                    Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                        .textStyle(.callout).fontWeight(.semibold)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityLabel("Undo last drink")
                        .accessibilityInputLabels([Text("Undo"), Text("Undo last drink")])
                        .accessibilityIdentifier("action.undo")
                }
            }
            if drinks.isEmpty {
                HStack(spacing: Space.m) {
                    Image("Logging/water-empty")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .accessibilityHidden(true)
                    Text("No water yet. Tap Add for your first glass.")
                        .textStyle(.callout)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("water.empty")
            } else {
                ForEach(drinks) { log in
                    if log.id != drinks.first?.id { DashedHairline() }
                    row(log)
                }
            }
        }
    }

    private func row(_ log: WaterLog) -> some View {
        let time = log.date.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: Space.s) {
            Image(WaterVessel.nearest(log.ml).imageName)
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            Text(time).textStyle(.callout).foregroundStyle(Palette.inkSecondary).monospacedDigit()
            Spacer(minLength: 0)
            Numeral(value: unit.amount(log.ml), unit: unit.symbol, style: .numeralMedium)
        }
        .frame(minHeight: Size.minTouch)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) { delete(log) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(unit.spoken(log.ml)) at \(time)")
        .accessibilityAction(named: "Delete") { delete(log) }
        .accessibilityIdentifier("water.entry")
    }
}
