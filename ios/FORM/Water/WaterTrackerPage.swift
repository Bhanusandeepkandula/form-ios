import SwiftUI
import SwiftData
import WidgetKit
import FormCore

/// The Water page at GO Club parity: the chosen glass bottle on the canvas with water that stays
/// level as the phone tilts (tap it or its name for My bottles) and the percent, then Daily goal
/// (tap to change), Consumed and Streak. The white sheet holds today's amount with Add (opens the
/// add sheet) and Goal, Last sip and Streak. Today's drinks with Undo, insights, Reminders and
/// Trends live in the summary sheet behind the round top-right button. Amounts follow the ml or
/// oz setting.
struct WaterTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?

    @Query private var logs: [WaterLog]
    @Query private var latestWeight: [WeightLog]
    @Query private var sessions: [WorkoutSessionRecord]
    @AppStorage(WaterGoal.overrideKey) private var goalOverride: Double = 0
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    @AppStorage(WaterBottleStyle.storageKey) private var bottle: WaterBottleStyle = .squareBottle

    @State private var amountIndex = 4
    @State private var showsGoal = false
    @State private var showsSummary = false
    @State private var showsBottles = false
    @State private var isOnScreen = false
    @State private var tilt = WaterTilt()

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

    /// Motion runs only while this page is the one in view, the app is active, nothing covers the
    /// hero and Reduce Motion is off (battery). The pager builds every page at once, so being on
    /// screen alone is not enough.
    private var wantsMotion: Bool {
        isOnScreen && scenePhase == .active && !reduceMotion
            && (selection.map { $0.settled == .water } ?? true)
            && !showsBottles && !showsSummary && !showsGoal
    }

    private var pickedMl: Double { unit.toMl(unit.sliderValues[min(amountIndex, unit.sliderValues.count - 1)]) }

    var body: some View {
        let day = WaterDay(logs: logs, isDemo: model.isDemo, weightKg: weightKg, sessions: sessions, overrideMl: goalOverride)
        let now = Date.now
        let streak = Hydration.streak(day.entries, goalMl: day.baseGoal, asOf: now, calendar: .current)
        TrackerPage(tracker: .water, onTrends: { showsSummary = true }) {
            WaterHero(day: day, unit: unit, bottle: bottle, tilt: tilt, pickBottle: { showsBottles = true })
            HeroChips([
                HeroChip(symbol: day.isTrainingDay ? "figure.strengthtraining.traditional" : "target",
                         value: unit.total(day.goal), label: "Daily goal", accessibilityID: "action.goal") { showsGoal = true },
                HeroChip(symbol: "drop.fill", value: unit.total(day.consumed), label: "Consumed"),
                HeroChip(symbol: "flame.fill", value: "\(streak.current) \(streak.current == 1 ? "day" : "days")", label: "Streak"),
            ])
        } sheet: {
            // GO Club design: the next drink's amount, Add logs it at once, the capsule slider sets it.
            TrackerHeadline(value: unit.amount(pickedMl), unit: unit.symbol, label: "Next drink",
                            action: TrackerAction(title: "Add", systemImage: "plus", accessibilityID: "water.add",
                                                  haptic: false) { add(pickedMl) })
            WaterAmountSlider(index: $amountIndex, unit: unit)
                .locksTrackerSwipe()
        } extras: {
            // Cards under the slider, so the page never ends in empty space: today's drinks (opens
            // the week and the list), then the pace tip and up to two more.
            drinksToday(day)
            insights(day, streak: streak, now: now)
            DemoBanner()
        }
        .goalCelebration(reached: day.goal > 0 && day.consumed >= day.goal, title: "Water goal reached. Nicely done.")
        .onAppear {
            isOnScreen = true
            amountIndex = unit.nearestIndex(toMl: unit.toMl(unit.defaultAmount))
        }
        .onChange(of: unit) { _, unit in amountIndex = unit.nearestIndex(toMl: unit.toMl(unit.defaultAmount)) }
        .onDisappear { isOnScreen = false }
        .onChange(of: wantsMotion, initial: true) { _, on in
            if on { tilt.start() } else { tilt.stop() }
        }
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
                              restore: { ml, date in add(ml, at: date) }) {
                insights(day, streak: streak, now: now)
            }
            .formSheetStyle()
        }
        .fullScreenCover(isPresented: $showsBottles) {
            WaterBottlesView(fraction: day.fraction).swipeDownToDismiss()
        }
        .fullScreenCover(isPresented: $showsGoal) {
            WaterGoalSetter(goalOverride: $goalOverride,
                            suggestedMl: WaterGoal.goal(weightKg: weightKg, isTrainingDay: false, overrideMl: 0),
                            basedOnWeight: weightKg != nil,
                            isTrainingDay: day.isTrainingDay)
                .swipeDownToDismiss()
        }
        .accessibilityIdentifier("water.screen")
    }

    /// Today's drinks in one line; opens the trends sheet with the whole list.
    private func drinksToday(_ day: WaterDay) -> some View {
        let count = day.today.count
        let last = day.today.map(\.date).max()
        return Button {
            Haptics.tap()
            showsSummary = true
        } label: {
            PastelCard(.sky) {
                HStack(spacing: Space.s) {
                    Label("Drinks today", systemImage: "drop.fill").textStyle(.headline)
                    Spacer(minLength: Space.xs)
                    Image(systemName: "chevron.right").textStyle(.footnote).accessibilityHidden(true)
                }
                Text(count == 0 ? "Nothing logged yet. Pick an amount and tap Add."
                     : "\(count) \(count == 1 ? "drink" : "drinks"), \(unit.total(day.consumed)) in all. Last at \(last?.formatted(date: .omitted, time: .shortened) ?? "").")
                    .textStyle(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens your drinks and the week")
        .accessibilityIdentifier("water.drinksToday")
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
        let paceColour: Pastel = pace.kind == .watch ? .peach : .mint
        PastelCard(paceColour) {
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
            PastelCard(Pastel.distinct(index, skipping: [paceColour])) {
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

    /// Writes at once, so success is the one haptic of the tap (the add sheet's buttons skip theirs).
    private func add(_ ml: Double, at date: Date = .now) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            _ = WaterActions.add(ml, context: context, model: model, at: date)
        }
        Haptics.success()
    }

    private func delete(_ log: WaterLog) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            WaterActions.delete(log, context: context, model: model)
        }
    }
}

// MARK: - Hero

/// The chosen bottle on the left, about 45% of the width; on the right its name with a chevron,
/// the percent and "Completed". The percent runs partly behind the bottle and is drawn first, so
/// the water and the glass tint the part behind them (GO Club). The bottle and its name open
/// My bottles.
struct WaterHero: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let day: WaterDay
    let unit: WaterUnit
    let bottle: WaterBottleStyle
    let tilt: WaterTilt?
    let pickBottle: @MainActor () -> Void

    @State private var size: CGSize = .zero

    /// The one hero numeral, sized up from `numeralHero` so it reaches behind the bottle like the
    /// reference; "%" is a size smaller (`numeralHero`), same weight and colour.
    private static var percentStyle: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 112, monospacedDigits: true)
    }

    var body: some View {
        // 45% of the width at 1:2, shorter when the hero is short.
        let bottleWidth = max(min(size.width * 0.45, size.height * WaterBottleStyle.canvasAspect), 0)
        ZStack(alignment: .bottomLeading) {
            column(front: false, bottleWidth: bottleWidth)
            bottleButton
                .frame(width: bottleWidth, height: bottleWidth / WaterBottleStyle.canvasAspect)
            column(front: true, bottleWidth: bottleWidth)
        }
        .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity, alignment: .bottomLeading)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .animation(Motion.number, value: day.consumed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("water.hero")
    }

    private var bottleButton: some View {
        Button {
            Haptics.tap()
            pickBottle()
        } label: {
            // A ZStack, so a new bottle cross-fades in place with a spring.
            ZStack {
                WaterBottle(style: bottle, fraction: day.fraction, tilt: tilt)
                    .id(bottle)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: bottle)
        .accessibilityLabel("Water bottle, \(day.percent) percent full")
        .accessibilityValue(bottle.title)
        .accessibilityHint("Opens My bottles")
        .accessibilityIdentifier("water.bottle")
    }

    /// Drawn twice with the same layout: behind the bottle with only the percent showing, and in
    /// front with only the name and "Completed", so the percent sits under the glass while the
    /// name stays tappable and the label stays crisp.
    private func column(front: Bool, bottleWidth: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: Space.xxs) {
            Button {
                Haptics.tap()
                pickBottle()
            } label: {
                HStack(spacing: Space.xxs) {
                    Text(bottle.title).lineLimit(1)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                }
                .textStyle(.headline)
                .foregroundStyle(tone.ink2)
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bottle, \(bottle.title)")
            .accessibilityHint("Opens My bottles")
            .accessibilityIdentifier("water.bottle.name")
            .heroLayer(visible: front)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(day.percent)")
                    .textStyle(Self.percentStyle)
                    .contentTransition(.numericText(value: Double(day.percent)))
                Text(verbatim: "%").textStyle(.numeralHero)
            }
            .foregroundStyle(tone.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water")
            .accessibilityValue("\(day.percent) percent, \(unit.spoken(day.consumed)) of \(unit.total(day.goal))")
            .heroLayer(visible: !front)
            Text("Completed").textStyle(.subheadline).foregroundStyle(tone.ink2)
                .heroLayer(visible: front)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        // The percent may run under the right half of the bottle, never further.
        .padding(.leading, bottleWidth * 0.5)
        .padding(.bottom, bottleWidth * 0.2)
    }
}

private extension View {
    /// Keeps the layout but hides the view, its touches and its VoiceOver element.
    func heroLayer(visible: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }
}
