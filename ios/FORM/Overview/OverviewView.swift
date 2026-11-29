import SwiftUI
import SwiftData
import FormCore

/// The Overview: greeting, this week's plan progress, insight cards from the person's own data,
/// streaks and short research reads. Push it inside a `NavigationStack` (View plan pushes).
/// `onAskCoach` shows a prominent "Ask coach" pill that opens the chat.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.scenePhase) private var scenePhase
    @Query private var meals: [MealLog]
    @Query private var water: [WaterLog]
    @Query private var workouts: [WorkoutSessionRecord]
    @Query private var sleep: [SleepEntry]
    @Query(sort: \WeightLog.date) private var weighIns: [WeightLog]

    private let onAskCoach: (@MainActor () -> Void)?

    @State private var context: OverviewContext?
    @State private var showPlan = false
    @State private var tip: OverviewTip?
    @State private var summary: OverviewCard.StepCapsules?
    @State private var page: String?

    private var store: OverviewPlanStore { .shared }
    private var calendar: Calendar { .current }

    init(onAskCoach: (@MainActor () -> Void)? = nil) {
        self.onAskCoach = onAskCoach
        let since = Calendar.current.date(byAdding: .day, value: -36, to: .now) ?? .distantPast
        _meals = Query(filter: #Predicate<MealLog> { $0.day >= since })
        _water = Query(filter: #Predicate<WaterLog> { $0.date >= since })
        _workouts = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= since })
        _sleep = Query(filter: #Predicate<SleepEntry> { $0.night >= since })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                if let context { content(context) } else { ProgressView().frame(maxWidth: .infinity).padding(.top, Space.xxl) }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .funFactFooter(.general)
        .tone(.canvas)
        .background(Palette.canvas.ignoresSafeArea())
        .canvasNavigationBar()
        .navigationDestination(isPresented: $showPlan) { OverviewPlanView(context: context) }
        .sheet(item: $tip) { OverviewTipArticle(tip: $0).formSheetStyle() }
        .sheet(item: $summary) { card in
            NavigationStack { OverviewWeekSummary(card: card) }.formSheetStyle(detents: [.medium, .large])
        }
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.success, trigger: store.writtenCount)
        .task(id: model.isDemo) { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .accessibilityIdentifier("overview.page")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(greeting).textStyle(.title)
                    .accessibilityAddTraits(.isHeader)
                Text(subline).textStyle(.body).foregroundStyle(Palette.onCanvasSecondary)
            }
            if let onAskCoach {
                Button(action: onAskCoach) {
                    Label("Ask coach", systemImage: "sparkles")
                        .textStyle(.headline)
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: Size.pill)
                        .background(Capsule().fill(Palette.volt))
                        .foregroundStyle(Palette.onVolt)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("overview.askCoach")
            }
        }
    }

    private var greeting: String {
        let hour = calendar.component(.hour, from: .now)
        let part = switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Still up"
        }
        let name = model.profile?.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (name?.isEmpty == false ? "\(part), \(name!)" : part) + (part == "Still up" ? "?" : ".")
    }

    private var subline: String {
        guard let context else { return "Let's see how the week is going." }
        let today = OverviewDates.byDay(context.steps, calendar: calendar)[calendar.startOfDay(for: context.now)]
        guard let today, today > 0 else { return "Fresh day. First steps count the most." }
        return "\(Format.number(today)) steps so far today."
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ context: OverviewContext) -> some View {
        let plan = store.plan
        if let plan {
            planProgress(OverviewWeekProgress.make(plan.targets, context: context, calendar: calendar))
        }
        let cards = OverviewInsights.cards(context, sleepRange: plan?.targets.sleepHours ?? OverviewPlanner.sleepRange(ageYears: context.person.ageYears),
                                           calendar: calendar)
        if !cards.isEmpty { insightPager(cards) }
        OverviewStreakSection(streak: OverviewStreak.make(context, calendar: calendar))
        tips
        if context.isSampleData {
            Text("Sample data. Your own numbers show here once Apple Health and your logs have some.")
                .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
        }
    }

    private func planProgress(_ progress: OverviewWeekProgress) -> some View {
        let percent = Int((progress.fraction * 100).rounded(.down))
        let metric = model.profile?.prefersMetric ?? true
        let distance = progress.distanceMetersSoFar.map { Format.number(metric ? $0 / 1_000 : $0 / 1_609.344, decimals: 1) }
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text("\(percent)%").textStyle(.numeralLarge).contentTransition(.numericText())
                    Text("done").textStyle(.sectionTitle)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Weekly plan \(percent) percent done")
                Spacer(minLength: Space.s)
                Button { showPlan = true } label: {
                    Label("View plan", systemImage: "chevron.right")
                        .labelStyle(TrailingIconLabel())
                        .textStyle(.headline)
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: Size.pill)
                        .foregroundStyle(Palette.onCanvas)
                        .glassBackground(Capsule())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .light), trigger: showPlan)
                .accessibilityIdentifier("overview.viewPlan")
            }
            Text("Plan progress this week").textStyle(.headline).foregroundStyle(Palette.onCanvasSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.l) { progressStats(progress, distance: distance, metric: metric) }
                VStack(alignment: .leading, spacing: Space.xs) { progressStats(progress, distance: distance, metric: metric) }
            }
            OverviewTickTrack(fraction: progress.fraction)
                .padding(.top, Space.xs)
        }
    }

    @ViewBuilder
    private func progressStats(_ p: OverviewWeekProgress, distance: String?, metric: Bool) -> some View {
        stat("point.bottomleft.forward.to.point.topright.scurvepath", distance ?? Format.missing, metric ? "km" : "mi", "Distance")
        stat("flame.fill", p.activeKcalSoFar.map { Format.number($0) } ?? Format.missing, "kcal", "Active energy")
        stat("shoeprints.fill", p.stepsSoFar.map { Format.number($0) } ?? Format.missing, nil, "Steps")
    }

    private func stat(_ symbol: String, _ value: String, _ unit: String?, _ label: String) -> some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol).foregroundStyle(Palette.volt).accessibilityHidden(true)
            Text(value).textStyle(.headline).monospacedDigit()
            if let unit { Text(unit).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) this week, \(value == Format.missing ? "no data" : value) \(unit ?? "")")
    }

    // MARK: Cards

    private func insightPager(_ cards: [OverviewCard]) -> some View {
        VStack(spacing: Space.s) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.s) {
                    ForEach(cards) { card in
                        OverviewInsightCard(card: card) {
                            if case .stepCapsules(let c) = card { summary = c }
                        }
                        .containerRelativeFrame(.horizontal)
                        .frame(minHeight: 300)
                        .id(card.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            if cards.count > 1 {
                HStack(spacing: Space.xs) {
                    ForEach(cards) { card in
                        Capsule()
                            .fill((page ?? cards.first?.id) == card.id ? Palette.onCanvas : Palette.canvasTrack)
                            .frame(width: (page ?? cards.first?.id) == card.id ? 22 : 7, height: 7)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            }
        }
    }

    // MARK: Tips

    private var tips: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Worth knowing").textStyle(.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    ForEach(OverviewTips.all) { item in
                        Button { tip = item } label: { OverviewTipCard(tip: item) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("overview.tip.\(item.id)")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    // MARK: Data

    private func load() async {
        let built = await OverviewContextBuilder.make(model: model, meals: meals, water: water, workouts: workouts,
                                                      sleep: sleep, weighIns: weighIns)
        context = built
        await store.refresh(context: built, ai: ai)
    }
}

/// GO-style progress: a row of thin capsule ticks, filled with the accent up to the fraction.
struct OverviewTickTrack: View {
    let fraction: Double

    var body: some View {
        let accent = Palette.volt, track = Palette.canvasTrack
        Canvas { context, size in
            let tick: CGFloat = 3, gap: CGFloat = 5
            let count = max(1, Int((size.width + gap) / (tick + gap)))
            let filled = Int((Double(count) * min(max(fraction, 0), 1)).rounded())
            for i in 0..<count {
                let rect = CGRect(x: CGFloat(i) * (tick + gap), y: 0, width: tick, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: tick / 2), with: .color(i < filled ? accent : track))
            }
        }
        .frame(height: 56)
        .accessibilityElement()
        .accessibilityLabel("Plan progress")
        .accessibilityValue("\(Int((fraction * 100).rounded(.down))) percent")
    }
}
