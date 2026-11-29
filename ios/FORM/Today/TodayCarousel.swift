import SwiftUI
import SwiftData
import FormCore

// The paged hero under the slot row: energy, water and training. Each page sits straight on the
// canvas (no panel), leads with one big number, and the custom dots below show where you are.
// The meal timing lives in the slot row's mini timeline, so there is no separate day page.

enum TodayPage: String, CaseIterable, Identifiable, Hashable {
    case energy, water, training

    var id: String { rawValue }

    var title: String {
        switch self {
        case .energy: "Energy"
        case .water: "Water"
        case .training: "Training"
        }
    }
}

/// Full-width paged carousel with page dots (active page is a short capsule).
struct TodayCarousel<Page: View>: View {
    @Binding var selection: TodayPage
    @ViewBuilder let page: @MainActor (TodayPage) -> Page

    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 240
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Space.s) {
            TabView(selection: $selection) {
                ForEach(TodayPage.allCases) { item in
                    page(item)
                        .padding(.horizontal, Space.gutter)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: min(height, 440))
            // Pages run edge to edge so a swipe is not clipped by the screen gutter.
            .padding(.horizontal, -Space.gutter)
            PageDots(selection: $selection)
        }
        .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Dots for the carousel. VoiceOver swipes up or down on it to change page.
struct PageDots: View {
    @Binding var selection: TodayPage

    private var pages: [TodayPage] { TodayPage.allCases }
    private var index: Int { pages.firstIndex(of: selection) ?? 0 }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(pages) { item in
                Capsule()
                    .fill(Palette.onCanvas.opacity(item == selection ? 1 : 0.4))
                    .frame(width: item == selection ? 22 : 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 16)
        .accessibilityElement()
        .accessibilityLabel("\(selection.title) card")
        .accessibilityValue("\(index + 1) of \(pages.count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selection = pages[min(index + 1, pages.count - 1)]
            case .decrement: selection = pages[max(index - 1, 0)]
            @unknown default: break
            }
        }
        .accessibilityIdentifier("today.pages")
    }
}

// MARK: - Energy

/// "62% done", kcal / protein / steps, and the tick progress bar.
struct TodayEnergyPage: View {
    let ledger: DayLedger
    let calorieTarget: ValueRange?
    let stepsToday: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var progress: Double? {
        DayTimeline.energyProgress(eatenKcal: ledger.eatenKcal, plannedRemainingKcal: ledger.plannedRemainingKcal,
                                   target: calorieTarget)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            headline
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { stats }
                VStack(alignment: .leading, spacing: Space.xs) { stats }
            }
            TickProgressBar(progress: shown ? min(progress ?? 0, 1) : 0)
                .frame(height: 30)
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: shown)
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: progress)
            if ledger.estimatedKcal > 0 {
                ProvenanceTag(provenance: .estimated)
            }
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(summary)
        .accessibilityIdentifier("today.energy")
    }

    @ViewBuilder
    private var headline: some View {
        if let progress {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(verbatim: "\(Int((progress * 100).rounded()))")
                    .textStyle(.numeralDisplay)
                    .contentTransition(.numericText(value: progress))
                Text(verbatim: "%").textStyle(.numeralLarge).foregroundStyle(Palette.onCanvas.opacity(0.8))
                Text("done").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas.opacity(0.8))
            }
            .foregroundStyle(Palette.onCanvas)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } else {
            Text("Nothing logged").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
        }
    }

    @ViewBuilder
    private var stats: some View {
        TodayStat(symbol: "flame.fill", value: Format.number(ledger.eatenKcal), unit: "kcal", tint: Palette.seriesEnergy)
        TodayStat(symbol: "bolt.fill", value: Format.number(ledger.eatenProteinG), unit: "g protein", tint: Palette.seriesProtein)
        TodayStat(symbol: "figure.walk", value: stepsToday.map { Format.number($0) } ?? "—", unit: "steps", tint: Palette.seriesMove)
    }

    private var summary: String {
        var parts: [String] = []
        if let progress { parts.append("\(Int((progress * 100).rounded())) percent of energy target") }
        parts.append("\(Format.number(ledger.eatenKcal)) kcal eaten")
        if let calorieTarget { parts.append("target \(Format.number(calorieTarget.lower)) to \(Format.number(calorieTarget.upper))") }
        parts.append("\(Format.number(ledger.eatenProteinG)) grams protein")
        parts.append(stepsToday.map { "\(Format.number($0)) steps" } ?? "steps missing")
        if ledger.estimatedKcal > 0 { parts.append("includes estimates") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Water

/// Litres against the goal and the tick bar in the water colour. The number opens water;
/// +250 adds a glass without leaving Today.
struct TodayWaterPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var logs: [WaterLog]
    @Query private var latestWeight: [WeightLog]
    @Query private var sessions: [WorkoutSessionRecord]
    @AppStorage(WaterGoal.overrideKey) private var goalOverride: Double = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown = false
    @State private var addCount = 0

    private static let quickMl = 250.0

    let open: @MainActor () -> Void

    init(open: @escaping @MainActor () -> Void) {
        self.open = open
        let today = Calendar.current.startOfDay(for: .now)
        _logs = Query(filter: #Predicate<WaterLog> { $0.date >= today }, sort: \WaterLog.date)
        var weight = FetchDescriptor<WeightLog>(predicate: #Predicate { $0.supersededBy == nil },
                                                sortBy: [SortDescriptor(\.date, order: .reverse)])
        weight.fetchLimit = 1
        _latestWeight = Query(weight)
        _sessions = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= today })
    }

    var body: some View {
        let day = WaterDay(logs: logs, isDemo: model.isDemo, weightKg: latestWeight.first?.kg ?? model.profile?.weightKg,
                           sessions: sessions, overrideMl: goalOverride)
        VStack(alignment: .leading, spacing: Space.m) {
            // Number and +250 side by side; stacked at accessibility text sizes so neither truncates.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s))
            layout {
                Button(action: open) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                        Text(Hydration.litresValue(day.consumed))
                            .textStyle(.numeralDisplay)
                            .contentTransition(.numericText(value: day.consumed))
                        Text("/ \(Hydration.litres(day.goal))")
                            .textStyle(.sectionTitle)
                            .foregroundStyle(Palette.onCanvas.opacity(0.8))
                    }
                    .foregroundStyle(Palette.onCanvas)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Water, \(Hydration.volume(day.consumed)) of \(Hydration.litres(day.goal)), \(day.percent) percent")
                .accessibilityHint("Opens water")
                .accessibilityIdentifier("today.water")
                if !typeSize.isAccessibilitySize { Spacer(minLength: Space.xs) }
                Button(action: add) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("+\(Int(Self.quickMl))").textStyle(.headline).monospacedDigit()
                        Text("ml").textStyle(.caption)
                    }
                    .foregroundStyle(Palette.onVolt)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: Size.minTouch)
                    .background(Capsule().fill(Palette.volt))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Add \(Int(Self.quickMl)) millilitres")
                .accessibilityInputLabels([Text("Add \(Int(Self.quickMl))"), Text("Add water")])
                .accessibilityIdentifier("today.water.add")
            }
            TickProgressBar(progress: shown ? day.fraction : 0, fill: Palette.seriesMove)
                .frame(height: 30)
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: shown)
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: day.fraction)
        }
        .onAppear { shown = true }
        .sensoryFeedback(.increase, trigger: addCount)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.waterPage")
    }

    private func add() {
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) {
            _ = WaterActions.add(Self.quickMl, context: context, isDemo: model.isDemo)
        }
        addCount += 1
    }
}

// MARK: - Training

/// What Today shows about training: today's session (or rest) and the week as seven capsules.
struct TodayTrainingSummary: Equatable {
    enum State: Equatable { case planned, done, rest }

    struct Day: Identifiable, Equatable {
        let weekday: TrainingWeekday
        let isTraining: Bool
        let isDone: Bool
        let isToday: Bool
        var id: Int { weekday.rawValue }
    }

    var state: State
    var title: String
    var symbol: String
    var minutes: Int?
    var exercises: Int?
    var sets: Int?
    /// "Next Wed, upper body" on rest or done days.
    var next: String?
    var week: [Day]
    var sessionID: String?
}

struct TodayTrainingPage: View {
    let summary: TodayTrainingSummary?
    let open: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let summary {
                HStack(alignment: .center, spacing: Space.s) {
                    SymbolTile(symbol: summary.symbol, tint: Palette.volt, size: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(summary.title).textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                        Text(status(summary)).textStyle(.footnote).foregroundStyle(Palette.onCanvas.opacity(0.8))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Spacer(minLength: Space.xs)
                    CapsuleLinkButton(title: summary.state == .planned ? "Start" : "Open", action: open)
                        .accessibilityLabel(summary.state == .planned ? "Start workout" : "Open training")
                        .accessibilityIdentifier("today.training")
                }
                if summary.state != .rest {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.m) { stats(summary) }
                        VStack(alignment: .leading, spacing: Space.xs) { stats(summary) }
                    }
                }
                weekStrip(summary.week)
            } else {
                HStack(spacing: Space.s) {
                    SymbolTile(symbol: "figure.strengthtraining.traditional", tint: Palette.volt, size: 44)
                    Text("Training").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                    Spacer(minLength: Space.xs)
                    CapsuleLinkButton(title: "Open", action: open)
                        .accessibilityLabel("Open training")
                        .accessibilityIdentifier("today.training")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.trainingPage")
    }

    private func status(_ summary: TodayTrainingSummary) -> String {
        switch summary.state {
        case .planned: "Today"
        case .done: "Done for today"
        case .rest: summary.next ?? "Rest day"
        }
    }

    @ViewBuilder
    private func stats(_ summary: TodayTrainingSummary) -> some View {
        if let minutes = summary.minutes {
            TodayStat(symbol: "clock.fill", value: "\(minutes)", unit: "min")
        }
        if let exercises = summary.exercises, exercises > 0 {
            TodayStat(symbol: "list.bullet", value: "\(exercises)", unit: exercises == 1 ? "exercise" : "exercises")
        }
    }

    private func weekStrip(_ days: [TodayTrainingSummary.Day]) -> some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            ForEach(days) { day in
                VStack(spacing: Space.xxs) {
                    Capsule()
                        .fill(day.isDone ? Palette.volt : Palette.canvasTrack.opacity(day.isTraining ? 1 : 0.45))
                        .frame(height: day.isTraining ? 28 : 10)
                        .overlay {
                            if day.isToday {
                                Capsule().strokeBorder(Palette.onCanvas.opacity(0.7), lineWidth: 1.5)
                            }
                        }
                    Text(String(day.weekday.short.prefix(1)))
                        .textStyle(.caption)
                        .fontWeight(day.isToday ? .bold : .medium)
                        .foregroundStyle(day.isToday ? Palette.onCanvas : Palette.onCanvas.opacity(0.72))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(day.weekday.short)
                .accessibilityValue(day.isDone ? "Done" : day.isTraining ? "Training" : "Rest")
            }
        }
        .frame(height: 50, alignment: .bottom)
    }
}
