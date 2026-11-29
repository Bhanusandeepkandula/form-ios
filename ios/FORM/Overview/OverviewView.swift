import SwiftUI
import SwiftData
import FormCore

/// The Overview, top to bottom: greeting with the streaks button, a pager of today's progress
/// (plan, steps, water), the best time to walk, the insight carousel, streaks, invite, rating
/// and short research reads. Push it inside a `NavigationStack` (plan and streaks push).
/// `onAskCoach` adds a quiet round coach button next to the streaks button.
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
    @State private var showStreak = false
    @State private var tip: OverviewTip?
    @State private var summary: OverviewCard.StepCapsules?
    @State private var headerPage: OverviewMainProgressPage.Kind?

    private var store: OverviewPlanStore { model.isDemo ? .sample : .shared }
    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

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
        .navigationDestination(isPresented: $showStreak) {
            if let context { OverviewStreakPage(context: context) }
        }
        .sheet(item: $tip) { OverviewTipArticle(tip: $0).formSheetStyle() }
        .sheet(item: $summary) { card in
            NavigationStack { OverviewWeekSummary(card: card) }.formSheetStyle(detents: [.medium, .large])
        }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .accessibilityIdentifier("overview.page")
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                // Greeting on one line, the name on the next and never split across two.
                VStack(alignment: .leading, spacing: 0) {
                    Text(greetingPart).textStyle(.largeTitle)
                    if let name = greetingName {
                        Text(name + ".").textStyle(.largeTitle)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Label(subline, systemImage: "figure.walk")
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.onCanvasSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.xs) {
                if let onAskCoach {
                    GlassIconButton(systemImage: "sparkles", accessibilityLabel: "Ask coach", action: onAskCoach)
                        .accessibilityIdentifier("overview.askCoach")
                }
                GlassIconButton(systemImage: "flame.fill", accessibilityLabel: "Streaks") { showStreak = true }
                    .disabled(context == nil)
                    .accessibilityIdentifier("overview.streakButton")
            }
        }
    }

    private var greetingName: String? {
        guard let name = model.profile?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name
    }

    /// "Good afternoon," when a name follows on the next line, else "Good afternoon."
    private var greetingPart: String {
        let hour = calendar.component(.hour, from: .now)
        let part = switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Still up"
        }
        if greetingName != nil { return part + "," }
        return part + (part == "Still up" ? "?" : ".")
    }

    private var subline: String {
        guard let context else { return "Let's see how the week is going." }
        let today = OverviewDates.byDay(context.steps, calendar: calendar)[calendar.startOfDay(for: context.now)]
        guard let today, today > 0 else { return "Ready to start strong?" }
        return "\(Format.number(today)) steps so far today."
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ context: OverviewContext) -> some View {
        let plan = store.plan
        let progress = plan.map { OverviewWeekProgress.make($0.targets, context: context, calendar: calendar) }
        let pages = OverviewMainProgressPage.pages(context: context, progress: progress, metric: metric, calendar: calendar)
        if !pages.isEmpty { progressPager(pages) }
        WalkTimeCard(metric: metric)
        let cards = OverviewInsights.cards(context, sleepRange: plan?.targets.sleepHours ?? OverviewPlanner.sleepRange(ageYears: context.person.ageYears),
                                           calendar: calendar)
        let items = OverviewMainCarouselItem.items(plan: progress, cards: cards)
        if !items.isEmpty { insightCarousel(items) }
        OverviewStreakSection(streak: OverviewStreak.make(context, calendar: calendar)) { showStreak = true }
        OverviewMainInviteCard()
        OverviewMainReviewSection()
        tips
        if context.isSampleData {
            Text("Sample data. Your own numbers show here once Apple Health and your logs have some.")
                .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
        }
    }

    // MARK: Progress pager

    private func progressPager(_ pages: [OverviewMainProgressPage]) -> some View {
        let current = headerPage ?? pages.first?.kind
        return VStack(spacing: Space.m) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(pages) { page in
                        OverviewMainProgressView(page: page) { open(page.kind) }
                            .containerRelativeFrame(.horizontal)
                            .id(page.kind)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $headerPage)
            .scrollIndicators(.hidden)
            .onChange(of: headerPage) { old, new in
                if old != nil, new != nil, old != new { Haptics.selection() }
            }
            if pages.count > 1 {
                HStack(spacing: Space.xs) {
                    ForEach(pages) { page in
                        Capsule()
                            .fill(current == page.kind ? Palette.onCanvas : Palette.canvasTrack)
                            .frame(width: current == page.kind ? 22 : 7, height: 7)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel("Page \((pages.firstIndex { $0.kind == current } ?? 0) + 1) of \(pages.count)")
                .accessibilityAdjustableAction { direction in
                    let i = pages.firstIndex { $0.kind == current } ?? 0
                    let next = direction == .increment ? min(i + 1, pages.count - 1) : max(i - 1, 0)
                    withAnimation(Motion.step) { headerPage = pages[next].kind }
                }
            }
        }
        .accessibilityIdentifier("overview.progressPager")
    }

    private func open(_ kind: OverviewMainProgressPage.Kind) {
        switch kind {
        case .plan: showPlan = true
        case .steps: PlatformRouter.shared.open(.today)
        case .water: PlatformRouter.shared.open(.today, request: .water)
        }
    }

    // MARK: Insight carousel

    private func insightCarousel(_ items: [OverviewMainCarouselItem]) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Space.s) {
                ForEach(items) { item in
                    carouselCard(item)
                        .frame(minHeight: 340, maxHeight: .infinity)
                        .containerRelativeFrame(.horizontal)
                        .id(item.id)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .accessibilityIdentifier("overview.carousel")
    }

    @ViewBuilder
    private func carouselCard(_ item: OverviewMainCarouselItem) -> some View {
        switch item {
        case .plan(let fraction):
            Button {
                Haptics.tap()
                showPlan = true
            } label: { OverviewMainPlanCard(fraction: fraction) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("overview.card.plan")
        case .insight(let card):
            if case .water = card {
                Button {
                    Haptics.tap()
                    PlatformRouter.shared.open(.today, request: .water)
                } label: { OverviewInsightCard(card: card) {} }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Water")
            } else {
                OverviewInsightCard(card: card) {
                    if case .stepCapsules(let c) = card { summary = c }
                }
            }
        }
    }

    // MARK: Tips

    private var tips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s) {
                ForEach(OverviewTips.all) { item in
                    Button {
                        Haptics.tap()
                        tip = item
                    } label: { OverviewTipCard(tip: item) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("overview.tip.\(item.id)")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .accessibilityLabel("Short reads")
    }

    // MARK: Data

    private func load() async {
        let built = await OverviewContextBuilder.make(model: model, meals: meals, water: water, workouts: workouts,
                                                      sleep: sleep, weighIns: weighIns)
        context = built
        await store.refresh(context: built, ai: ai)
    }
}

/// GO-style progress: a row of thin capsule ticks, filled with the accent up to the fraction,
/// with a rounded knob at the head when `showsKnob` is on.
struct OverviewTickTrack: View {
    let fraction: Double
    var showsKnob = false
    var label = "Plan progress"

    var body: some View {
        let accent = Palette.volt, track = Palette.canvasTrack
        let f = min(max(fraction, 0), 1)
        Canvas { context, size in
            let tick: CGFloat = 3, gap: CGFloat = 5
            let count = max(1, Int((size.width + gap) / (tick + gap)))
            let filled = Int((Double(count) * f).rounded())
            for i in 0..<count {
                let rect = CGRect(x: CGFloat(i) * (tick + gap), y: 0, width: tick, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: tick / 2), with: .color(i < filled ? accent : track))
            }
            if showsKnob {
                let knob: CGFloat = 14
                let x = min(max(CGFloat(f) * size.width - knob / 2, 0), size.width - knob)
                let rect = CGRect(x: x, y: 0, width: knob, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: knob / 2), with: .color(accent))
            }
        }
        .frame(height: 56)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((f * 100).rounded(.down))) percent")
    }
}
