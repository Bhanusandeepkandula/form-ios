import SwiftUI
import SwiftData
import FormCore

// The paged hero under the slot row: energy, the day arc, water and training. Each page sits
// straight on the canvas (no panel) and the custom dots below show where you are.

enum TodayPage: String, CaseIterable, Identifiable, Hashable {
    case energy, day, water, training

    var id: String { rawValue }

    var title: String {
        switch self {
        case .energy: "Energy"
        case .day: "Day"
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

/// "62% completed", View plan, kcal / protein / steps, and the tick progress bar.
struct TodayEnergyPage: View {
    let ledger: DayLedger
    let calorieTarget: ValueRange?
    let stepsToday: Double?
    let viewPlan: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var progress: Double? {
        DayTimeline.energyProgress(eatenKcal: ledger.eatenKcal, plannedRemainingKcal: ledger.plannedRemainingKcal,
                                   target: calorieTarget)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.s) {
                headline
                Spacer(minLength: Space.xs)
                CapsuleLinkButton(title: "View plan", action: viewPlan)
                    .accessibilityIdentifier("today.viewPlan")
            }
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
                Text(verbatim: "\(Int((progress * 100).rounded()))%")
                    .textStyle(.numeralMedium)
                    .contentTransition(.numericText(value: progress))
                Text("completed").textStyle(.sectionTitle)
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

// MARK: - Day arc

/// A semicircle from the first meal to the last with ticks, meal dots and a now marker.
/// The centre says how much energy is left.
struct TodayDayArcPage: View {
    let startMinutes: Int
    let endMinutes: Int
    let startLabel: String
    let endLabel: String
    let nowMinutes: Int
    let slots: [DaySlot]
    /// Big centre value ("640"), or nil to show `centerLabel` large.
    let centerValue: String?
    let centerLabel: String
    var centerIsAttention = false

    @ScaledMetric(relativeTo: .body) private var arcHeight: CGFloat = 150
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var progress: Double {
        DayTimeline.progress(nowMinutes: nowMinutes, from: startMinutes, to: endMinutes)
    }

    private var markers: [DayArcGauge.Marker] {
        slots.compactMap { slot -> DayArcGauge.Marker? in
            guard slot.meal != nil else { return nil }
            return DayArcGauge.Marker(id: slot.id,
                                      position: DayTimeline.progress(nowMinutes: slot.startMinutes, from: startMinutes, to: endMinutes),
                                      isDone: slot.state == .done)
        }
    }

    var body: some View {
        VStack(spacing: Space.xs) {
            ZStack(alignment: .bottom) {
                DayArcGauge(progress: shown ? progress : 0, markers: markers)
                    .frame(height: min(arcHeight, 260))
                    .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: shown)
                    .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: progress)
                VStack(spacing: 0) {
                    if let centerValue {
                        Text(centerValue)
                            .textStyle(.numeralLarge)
                            .foregroundStyle(Palette.onCanvas)
                            .contentTransition(.numericText())
                        Text(centerLabel)
                            .textStyle(.callout)
                            .foregroundStyle(Palette.onCanvas.opacity(0.8))
                    } else {
                        Text(centerLabel)
                            .textStyle(.title)
                            .foregroundStyle(centerIsAttention ? Palette.attentionOnCanvas : Palette.onCanvas)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.bottom, Space.xxs)
            }
            HStack(alignment: .top) {
                end(time: startMinutes, label: startLabel, alignment: .leading)
                Spacer(minLength: Space.s)
                end(time: endMinutes, label: endLabel, alignment: .trailing)
            }
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day so far")
        .accessibilityValue(voiceValue)
        .accessibilityIdentifier("today.dayArc")
    }

    private func end(time: Int, label: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(ClockText.short(minutes: time))
                .textStyle(TextStyle(textStyle: .headline, weight: .semibold, design: .rounded, monospacedDigits: true))
                .foregroundStyle(Palette.onCanvas)
            Text(label)
                .textStyle(.caption)
                .foregroundStyle(Palette.onCanvas.opacity(0.72))
        }
        .lineLimit(1)
    }

    private var voiceValue: String {
        let centre = centerValue.map { "\($0) \(centerLabel)" } ?? centerLabel
        return "\(Int((progress * 100).rounded())) percent of the way from \(startLabel.lowercased()) at "
            + "\(ClockText.short(minutes: startMinutes)) to \(endLabel.lowercased()) at \(ClockText.short(minutes: endMinutes)), \(centre)"
    }
}

/// The semicircle: a track, the elapsed part in volt, fine ticks, meal dots and a now handle.
/// The elapsed part and handle are animatable shapes; ticks and dots are drawn once with Canvas.
struct DayArcGauge: View {
    struct Marker: Identifiable, Equatable {
        let id: String
        /// 0...1 along the arc.
        let position: Double
        let isDone: Bool
    }

    var progress: Double
    let markers: [Marker]
    var lineWidth: CGFloat = 14

    var body: some View {
        ZStack {
            ArcSegment(to: 1, lineWidth: lineWidth)
                .stroke(Palette.canvasTrack, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            ArcSegment(to: progress, lineWidth: lineWidth)
                .stroke(Palette.volt, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .opacity(progress > 0.001 ? 1 : 0)
            Canvas { context, size in
                let geometry = ArcGeometry(size: size, lineWidth: lineWidth)
                // Fine ticks inside the arc; every tenth is longer.
                let tickCount = 60
                let inner = geometry.radius - lineWidth / 2 - 6
                for i in 0...tickCount {
                    let f = Double(i) / Double(tickCount)
                    let major = i % 10 == 0
                    var tick = Path()
                    tick.move(to: geometry.point(f, radius: inner))
                    tick.addLine(to: geometry.point(f, radius: inner - (major ? 12 : 6)))
                    context.stroke(tick, with: .color(Palette.onCanvas.opacity(major ? 0.6 : 0.35)), lineWidth: major ? 1.5 : 1)
                }
                // Meal dots on the track: filled when eaten.
                for marker in markers {
                    let c = geometry.point(min(max(marker.position, 0), 1), radius: geometry.radius)
                    let dot = Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
                    context.fill(dot, with: .color(marker.isDone ? Palette.onCanvas : Palette.canvas))
                    context.stroke(dot, with: .color(Palette.onCanvas), lineWidth: 1.5)
                }
            }
            // Now: a white handle across the arc with a canvas-coloured edge.
            ArcHandle(progress: progress, lineWidth: lineWidth)
                .stroke(Palette.canvas, style: StrokeStyle(lineWidth: 9, lineCap: .round))
            ArcHandle(progress: progress, lineWidth: lineWidth)
                .stroke(Palette.onCanvas, style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Shared geometry: a semicircle whose ends sit on the bottom edge, 0 at the left, 1 at the right.
private struct ArcGeometry {
    let center: CGPoint
    let radius: CGFloat

    init(size: CGSize, lineWidth: CGFloat) {
        radius = max(min(size.width / 2 - lineWidth / 2 - 2, size.height - lineWidth), 10)
        center = CGPoint(x: size.width / 2, y: size.height - lineWidth / 2 - 1)
    }

    func point(_ fraction: Double, radius r: CGFloat) -> CGPoint {
        let angle = Double.pi + Double.pi * fraction
        return CGPoint(x: center.x + r * CGFloat(cos(angle)), y: center.y + r * CGFloat(sin(angle)))
    }
}

/// The arc from the left end to `to` (0...1).
private struct ArcSegment: Shape {
    var to: Double
    var lineWidth: CGFloat

    var animatableData: Double {
        get { to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let geometry = ArcGeometry(size: rect.size, lineWidth: lineWidth)
        let end = min(max(to, 0), 1)
        var path = Path()
        let steps = max(Int(end * 120), 2)
        for i in 0...steps {
            let pt = geometry.point(end * Double(i) / Double(steps), radius: geometry.radius)
            let placed = CGPoint(x: rect.minX + pt.x, y: rect.minY + pt.y)
            if i == 0 { path.move(to: placed) } else { path.addLine(to: placed) }
        }
        return path
    }
}

/// A short line across the arc at `progress`.
private struct ArcHandle: Shape {
    var progress: Double
    var lineWidth: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let geometry = ArcGeometry(size: rect.size, lineWidth: lineWidth)
        let p = min(max(progress, 0), 1)
        let from = geometry.point(p, radius: geometry.radius - lineWidth / 2 - 3)
        let to = geometry.point(p, radius: geometry.radius + lineWidth / 2 + 3)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + from.x, y: rect.minY + from.y))
        path.addLine(to: CGPoint(x: rect.minX + to.x, y: rect.minY + to.y))
        return path
    }
}

// MARK: - Water

/// Litres against the goal, drinks so far and the last one, with the tick bar in the water colour.
struct TodayWaterPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var logs: [WaterLog]
    @Query private var latestWeight: [WeightLog]
    @Query private var sessions: [WorkoutSessionRecord]
    @AppStorage(WaterGoal.overrideKey) private var goalOverride: Double = 0
    @State private var shown = false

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
            HStack(alignment: .center, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                    Text(Hydration.litresValue(day.consumed))
                        .textStyle(.numeralMedium)
                        .contentTransition(.numericText(value: day.consumed))
                    Text("of \(Hydration.litres(day.goal))").textStyle(.sectionTitle)
                }
                .foregroundStyle(Palette.onCanvas)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Spacer(minLength: Space.xs)
                CapsuleLinkButton(title: "Open", action: open)
                    .accessibilityLabel("Open water")
                    .accessibilityIdentifier("today.water")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { stats(day) }
                VStack(alignment: .leading, spacing: Space.xs) { stats(day) }
            }
            TickProgressBar(progress: shown ? day.fraction : 0, fill: Palette.seriesMove)
                .frame(height: 30)
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: shown)
                .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: day.fraction)
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Water, \(Hydration.volume(day.consumed)) of \(Hydration.litres(day.goal)), \(day.percent) percent")
        .accessibilityIdentifier("today.waterPage")
    }

    @ViewBuilder
    private func stats(_ day: WaterDay) -> some View {
        TodayStat(symbol: "drop.fill", value: "\(day.percent)%", unit: "of goal", tint: Palette.seriesMove)
        TodayStat(symbol: "waterbottle.fill", value: "\(day.today.count)", unit: day.today.count == 1 ? "drink" : "drinks",
                  tint: Palette.seriesMove)
        if let last = day.today.first {
            TodayStat(symbol: "clock.fill", value: last.date.formatted(date: .omitted, time: .shortened), unit: "last",
                      tint: Palette.seriesMove)
        }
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
        if let sets = summary.sets, sets > 0 {
            TodayStat(symbol: "square.stack.3d.up.fill", value: "\(sets)", unit: "sets")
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
