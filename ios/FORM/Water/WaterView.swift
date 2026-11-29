import SwiftUI
import SwiftData
import Charts
import WidgetKit
import FormCore

/// Full water screen: bottle, percent and streaks, quick adds, one insight, a week or month of
/// capsule bars, and up to three of today's drinks (See all shows the rest; swipe to delete).
/// Custom and Undo sit in the toolbar; the goal opens from the hero. Built on a plain List so
/// rows swipe natively; it looks like the blue canvas. Does not add its own NavigationStack.
struct WaterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query private var logs: [WaterLog]
    @Query private var latestWeight: [WeightLog]
    @Query private var sessions: [WorkoutSessionRecord]
    @AppStorage(WaterGoal.overrideKey) private var goalOverride: Double = 0

    @State private var period: Hydration.Period = .week
    @State private var showsCustom = false
    @State private var showsGoal = false
    @State private var addCount = 0
    @State private var undoCount = 0
    @State private var showsAllEntries = false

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

    private var day: WaterDay {
        WaterDay(logs: logs, isDemo: model.isDemo, weightKg: latestWeight.first?.kg ?? model.profile?.weightKg,
                 sessions: sessions, overrideMl: goalOverride)
    }

    var body: some View {
        let day = self.day
        let now = Date.now
        let streak = Hydration.streak(day.entries, goalMl: day.baseGoal, asOf: now, calendar: .current)

        List {
            WaterHero(day: day, streak: streak) { showsGoal = true }
                .waterRow(top: Space.xs)
            QuickAddRow { add($0) }
                .waterRow(bottom: Space.l)
            insight(day, now: now)
                .waterRow(bottom: Space.l)
            Panel(title: "History") {
                Picker("Range", selection: $period) {
                    Text("Week").tag(Hydration.Period.week)
                    Text("Month").tag(Hydration.Period.month)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("water.period")
                WaterChart(series: Hydration.series(day.entries, period: period, endingAt: now, calendar: .current),
                           goal: day.goal, period: period)
            }
            .waterRow(bottom: Space.l)

            SectionHeader(title: "Today",
                          action: day.today.count > LandingTrim.listLimit ? (showsAllEntries ? "Less" : "See all") : nil) {
                withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { showsAllEntries.toggle() }
            }
            .accessibilityIdentifier("water.entries.all")
            .waterRow(top: Space.s, bottom: Space.xxs)
            if day.today.isEmpty {
                Text("No water yet")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.onCanvas.opacity(0.8))
                    .waterRow()
            } else {
                ForEach(LandingTrim.preview(day.today, expanded: showsAllEntries).visible) { log in
                    WaterEntryRow(log: log)
                        .waterRow(top: Space.xxs, bottom: Space.xxs)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(log) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
            DemoBanner()
                .waterRow(bottom: Space.xxl)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .tone(.canvas)
        .background(Palette.canvas)
        .sensoryFeedback(.increase, trigger: addCount)
        .sensoryFeedback(.decrease, trigger: undoCount)
        .sensoryFeedback(.success, trigger: day.consumed >= day.goal) { old, new in !old && new }
        .onChange(of: goalOverride) { _, _ in
            PlatformSync.writeWaterSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load(),
                                            latestWeightKg: latestWeight.first?.kg)
            WidgetCenter.shared.reloadAllTimelines()
        }
        .sheet(isPresented: $showsCustom) {
            CustomWaterSheet { add($0) }
                .formSheet()
        }
        .sheet(isPresented: $showsGoal) {
            WaterGoalSheet(goalOverride: $goalOverride,
                           automaticMl: WaterGoal.goal(weightKg: latestWeight.first?.kg ?? model.profile?.weightKg,
                                                       isTrainingDay: false, overrideMl: 0),
                           isTrainingDay: day.isTrainingDay)
                .formSheet()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { undo(day) } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(day.today.isEmpty)
                    .accessibilityLabel("Undo last drink")
                    .accessibilityInputLabels([Text("Undo"), Text("Undo last drink")])
                    .accessibilityIdentifier("action.undo")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsCustom = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Custom amount")
                    .accessibilityInputLabels([Text("Custom"), Text("Custom amount")])
                    .accessibilityIdentifier("action.custom")
            }
        }
        .accessibilityIdentifier("water.screen")
    }

    @ViewBuilder
    private func insight(_ day: WaterDay, now: Date) -> some View {
        let profile = model.profile
        let i = Hydration.insight(Hydration.InsightInput(
            consumedMl: day.consumed, goalMl: day.goal, now: now,
            wakeMinutes: profile?.wakeMinutes ?? 7 * 60, bedMinutes: profile?.bedtimeMinutes ?? 23 * 60,
            entries: day.entries, calendar: .current, locale: .current))
        InsightCard(kind: i.kind.card, symbol: i.symbol, headline: i.headline, evidence: i.evidence, series: i.series)
            .accessibilityIdentifier("water.insight")
    }

    // MARK: Actions

    private func add(_ ml: Double) {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            _ = WaterActions.add(ml, context: context, isDemo: model.isDemo)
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
            WaterActions.delete(log, context: context)
        }
    }
}

extension Hydration.Insight.Kind {
    var card: InsightCard.Kind {
        switch self {
        case .good: .good
        case .watch: .watch
        case .info: .info
        }
    }
}

private extension View {
    /// A list row that looks like part of the blue canvas.
    func waterRow(top: CGFloat = Space.s, bottom: CGFloat = Space.s) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: Space.gutter, bottom: bottom, trailing: Space.gutter))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

// MARK: - Hero

/// Bottle on the left; a huge percent, consumed of goal (tap to change the goal) and the
/// current and longest streaks on the right.
struct WaterHero: View {
    let day: WaterDay
    let streak: Hydration.Streak
    let editGoal: @MainActor () -> Void

    private static var percentStyle: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .bold, design: .rounded, displaySize: 96, monospacedDigits: true)
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.l) {
            WaterBottle(fraction: day.fraction)
                .frame(width: 118)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(day.percent)")
                        .textStyle(Self.percentStyle)
                        .contentTransition(.numericText(value: Double(day.percent)))
                    Text(verbatim: "%").textStyle(.numeralLarge).foregroundStyle(Palette.onCanvas.opacity(0.8))
                }
                .foregroundStyle(Palette.onCanvas)
                .lineLimit(1)
                .minimumScaleFactor(0.5)

                Numeral(value: day.consumed < 1_000 ? Format.number(day.consumed) : Hydration.litresValue(day.consumed),
                        unit: day.consumed < 1_000 ? "ml" : "L", style: .numeralMedium)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Water")
                    .accessibilityValue("\(day.percent) percent, \(Hydration.volume(day.consumed)) of \(Hydration.litres(day.goal))")
                Button(action: editGoal) {
                    HStack(spacing: Space.xxs) {
                        Image(systemName: day.isTrainingDay ? "figure.strengthtraining.traditional" : "target")
                            .accessibilityHidden(true)
                        Text("of \(Hydration.litres(day.goal))")
                    }
                    .textStyle(.callout).fontWeight(.semibold)
                    .foregroundStyle(Palette.onCanvas)
                    .padding(.horizontal, Space.s)
                    .frame(minHeight: Size.minTouch)
                    .background(Capsule().fill(Palette.onCanvas.opacity(0.14)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Goal \(Hydration.litres(day.goal))")
                .accessibilityHint("Changes the daily goal")
                .accessibilityInputLabels([Text("Goal"), Text("Change goal")])
                .accessibilityIdentifier("action.goal")
                HStack(spacing: Space.m) {
                    streakStat("flame.fill", streak.current, label: "Current streak")
                    streakStat("trophy.fill", streak.longest, label: "Longest streak")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .animation(Motion.number, value: day.consumed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("water.hero")
    }

    private func streakStat(_ symbol: String, _ days: Int, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Palette.volt)
            Text("\(days)")
                .textStyle(TextStyle(textStyle: .headline, weight: .semibold, design: .rounded, monospacedDigits: true))
                .contentTransition(.numericText())
            Text("d").textStyle(.footnote).foregroundStyle(Palette.onCanvas.opacity(0.8))
        }
        .foregroundStyle(Palette.onCanvas)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(days == 1 ? "1 day" : "\(days) days")
    }
}

// MARK: - Quick add

/// 150, 250, 350 and 500 ml. 250 is the volt primary; the rest are quiet capsules.
struct QuickAddRow: View {
    let add: @MainActor (Double) -> Void

    private static var amountStyle: TextStyle {
        TextStyle(textStyle: .headline, weight: .semibold, design: .rounded, monospacedDigits: true)
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(Hydration.quickAddsMl, id: \.self) { ml in
                let primary = ml == 250
                Button { add(ml) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("+\(Int(ml))").textStyle(Self.amountStyle)
                        Text("ml").textStyle(.caption)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(primary ? Palette.onVolt : Palette.onCanvas)
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                    .background(Capsule().fill(primary ? Palette.volt : Palette.onCanvas.opacity(0.14)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(Int(ml)) millilitres")
                .accessibilityIdentifier("water.add.\(Int(ml))")
            }
        }
    }
}

// MARK: - Chart

/// Capsule bars on goal-height tracks, today in the accent, goal as a dashed rule.
struct WaterChart: View {
    @Environment(\.surfaceTone) private var tone
    let series: [DatedValue]
    let goal: Double
    let period: Hydration.Period

    private var top: Double { max(series.map(\.value).max() ?? 0, goal) * 1.1 }
    private var width: MarkDimension { period == .week ? .ratio(0.55) : .ratio(0.6) }

    var body: some View {
        let calendar = Calendar.current
        let logged = series.filter { $0.value > 0 }
        let met = logged.filter { $0.value >= goal }.count
        let label: String = period == .week ? "Water, last 7 days" : "Water, last 30 days"
        let summary: String = logged.isEmpty
            ? "No water logged"
            : "Goal met \(met) of \(logged.count) logged days, average \(Hydration.litres(logged.map(\.value).reduce(0, +) / Double(logged.count)))"
        Chart {
            ForEach(series) { point in
                BarMark(x: .value("Day", point.date, unit: .day),
                        yStart: .value("Track", 0.0), yEnd: .value("Track", goal), width: width)
                    .foregroundStyle(tone.track)
                    .clipShape(Capsule())
                if point.value > 0 {
                    BarMark(x: .value("Day", point.date, unit: .day),
                            yStart: .value("Water", 0.0), yEnd: .value("Water", max(point.value, top * 0.05)), width: width)
                        .foregroundStyle(calendar.isDateInToday(point.date) ? tone.accent : tone.muted)
                        .clipShape(Capsule())
                }
            }
            RuleMark(y: .value("Goal", goal))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .foregroundStyle(tone.ink3)
        }
        .chartYScale(domain: 0...max(top, 1))
        .chartYAxis {
            AxisMarks(position: .trailing, values: [goal]) { _ in
                AxisValueLabel {
                    Text(Hydration.litres(goal)).textStyle(.caption).foregroundStyle(tone.ink2)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: period == .week ? 1 : 7)) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) {
                        Text(period == .week ? date.formatted(.dateTime.weekday(.narrow)) : date.formatted(.dateTime.day()))
                            .textStyle(.caption)
                            .foregroundStyle(tone.ink2)
                    }
                }
            }
        }
        .frame(minHeight: 180, maxHeight: 260)
        .animation(Motion.fill, value: period)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(summary)
        .accessibilityIdentifier("water.chart")
    }
}

// MARK: - Entries

struct WaterEntryRow: View {
    let log: WaterLog

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: log.symbol, tint: Palette.panelAccent, size: 34)
            Text(log.date.formatted(date: .omitted, time: .shortened))
                .textStyle(.callout)
                .foregroundStyle(Palette.inkSecondary)
                .monospacedDigit()
            Spacer(minLength: 0)
            Numeral(value: Format.number(log.ml), unit: "ml", style: .numeralMedium)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Format.number(log.ml)) millilitres at \(log.date.formatted(date: .omitted, time: .shortened))")
        .accessibilityIdentifier("water.entry")
    }
}
