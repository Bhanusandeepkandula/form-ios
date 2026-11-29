import SwiftUI
import SwiftData
import WidgetKit
import FormCore

/// The Water page at GO Club parity: the chosen bottle (tap for a whole bottle or My bottles)
/// and the percent on the canvas, then Daily goal (tap to change), Consumed and Streak. The white
/// sheet holds the next drink's amount, Add and the capsule slider. Today's drinks with Undo,
/// insights, Reminders and Trends live in the summary sheet behind the round top-right button.
/// Amounts follow the ml or oz setting.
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

    @State private var showsGoal = false
    @State private var showsSummary = false
    @State private var showsBottles = false
    /// The slider step for the next drink.
    @State private var amountIndex = 4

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

    private var pickedMl: Double { unit.toMl(unit.sliderValues[min(amountIndex, unit.sliderValues.count - 1)]) }

    var body: some View {
        let day = WaterDay(logs: logs, isDemo: model.isDemo, weightKg: weightKg, sessions: sessions, overrideMl: goalOverride)
        let now = Date.now
        let streak = Hydration.streak(day.entries, goalMl: day.baseGoal, asOf: now, calendar: .current)
        let picked = pickedMl
        TrackerPage(tracker: .water, onTrends: { showsSummary = true }) {
            WaterHero(day: day, unit: unit, bottle: bottle,
                      addBottle: { add(bottle.capacityMl) }, pickBottle: { showsBottles = true })
            HeroChips([
                HeroChip(symbol: day.isTrainingDay ? "figure.strengthtraining.traditional" : "target",
                         value: unit.total(day.goal), label: "Daily goal", accessibilityID: "action.goal") { showsGoal = true },
                HeroChip(symbol: "drop.fill", value: unit.total(day.consumed), label: "Consumed"),
                HeroChip(symbol: "flame.fill", value: "\(streak.current) \(streak.current == 1 ? "day" : "days")", label: "Streak"),
            ])
        } sheet: {
            TrackerHeadline(value: unit.amount(picked), unit: unit.symbol, label: "Next drink",
                            action: TrackerAction(title: "Add", systemImage: "plus", accessibilityID: "water.add",
                                                  haptic: false) { add(picked) })
            WaterAmountSlider(index: $amountIndex, unit: unit)
        } extras: {
            DemoBanner()
        }
        .goalCelebration(reached: day.goal > 0 && day.consumed >= day.goal, title: "Water goal reached. Nicely done.")
        .onAppear { amountIndex = unit.nearestIndex(toMl: unit.toMl(unit.defaultAmount)) }
        .onChange(of: unit) { _, unit in amountIndex = unit.nearestIndex(toMl: unit.toMl(unit.defaultAmount)) }
        .onChange(of: goalOverride) { _, _ in
            PlatformSync.writeWaterSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load(),
                                            latestWeightKg: latestWeight.first?.kg)
            WidgetCenter.shared.reloadAllTimelines()
        }
        .sheet(isPresented: $showsSummary) {
            WaterSummarySheet(drinks: day.today,
                              week: Hydration.dailyTotals(day.entries, days: 7, endingAt: now, calendar: .current),
                              goalMl: day.goal,
                              delete: delete,
                              restore: { ml, date in add(ml, at: date) },
                              undoLast: { undo(day) }) {
                insights(day, streak: streak, now: now)
            }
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

    /// Writes at once, so success is the one haptic of the tap (Add skips the pill's press).
    private func add(_ ml: Double, at date: Date = .now) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            _ = WaterActions.add(ml, context: context, model: model, at: date)
        }
        Haptics.success()
    }

    private func undo(_ day: WaterDay) {
        guard let last = day.today.first else { return }
        Haptics.warning()
        delete(last)
    }

    private func delete(_ log: WaterLog) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            WaterActions.delete(log, context: context, model: model)
        }
    }
}

// MARK: - Hero

/// The chosen bottle on the left, about 45% of the width (tap: add a whole bottle or change it),
/// and the percent with "Completed" on the right. One weight; "%" a size smaller.
struct WaterHero: View {
    @Environment(\.surfaceTone) private var tone
    let day: WaterDay
    let unit: WaterUnit
    let bottle: WaterBottleStyle
    let addBottle: @MainActor () -> Void
    let pickBottle: @MainActor () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.m) {
            Menu {
                Button("Add a whole \(bottle.title.lowercased()), \(unit.volume(bottle.capacityMl))", systemImage: "plus") {
                    addBottle()
                }
                .accessibilityIdentifier("water.add.bottle")
                Button("Change bottle", systemImage: "waterbottle") {
                    Haptics.tap()
                    pickBottle()
                }
                .accessibilityIdentifier("water.bottle.change")
            } label: {
                WaterBottle(style: bottle, fraction: day.fraction)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .readableSystemControls()
            .containerRelativeFrame(.horizontal) { width, _ in width * 0.45 }
            .accessibilityLabel("Bottle, \(bottle.title)")
            .accessibilityHint("Adds a whole bottle or changes it")
            .accessibilityIdentifier("water.bottle")
            VStack(alignment: .trailing, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(day.percent)")
                        .textStyle(.numeralHero)
                        .contentTransition(.numericText(value: Double(day.percent)))
                    Text(verbatim: "%").textStyle(.numeralLarge)
                }
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Water")
                .accessibilityValue("\(day.percent) percent, \(unit.spoken(day.consumed)) of \(unit.total(day.goal))")
                Text("Completed").textStyle(.body).foregroundStyle(tone.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
        .animation(Motion.number, value: day.consumed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("water.hero")
    }
}
