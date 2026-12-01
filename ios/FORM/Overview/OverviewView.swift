import SwiftUI
import SwiftData
import FormCore

/// The Overview, top to bottom: the streaks button, a calm greeting, a pager of today's progress
/// (plan, steps, water), the best time to walk, the insight carousel, streaks, invite, rating
/// and short research reads. Push it inside a `NavigationStack` (plan and streaks push).
/// Coach has its own button beside the tab bar, so there is none here.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.scenePhase) private var scenePhase
    @Query private var meals: [MealLog]
    @Query private var water: [WaterLog]
    @Query private var workouts: [WorkoutSessionRecord]
    @Query private var sleep: [SleepEntry]
    @Query(sort: \WeightLog.date) private var weighIns: [WeightLog]

    @State private var context: OverviewContext?
    @State private var showPlan = false
    @State private var showStreak = false
    @State private var tip: OverviewTip?
    @State private var showWeekSummary = false
    @State private var headerPage: OverviewMainProgressPage.Kind?

    private var store: OverviewPlanStore { model.isDemo ? .sample : .shared }
    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    init() {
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
        .background { ThemeCanvasBackground() }
        .canvasNavigationBar()
        .navigationDestination(isPresented: $showPlan) { OverviewPlanView(context: context) }
        .navigationDestination(isPresented: $showStreak) {
            if let context { OverviewStreakPage(context: context) }
        }
        .sheet(item: $tip) { OverviewTipArticle(tip: $0).formSheetStyle() }
        .fullScreenCover(isPresented: $showWeekSummary) {
            if let context { WeeklySummaryView(context: context).swipeDownToDismiss() }
        }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .accessibilityIdentifier("overview.page")
    }

    // MARK: Header

    /// GO-style: one round streaks button on its own row, then the greeting and one cheer line,
    /// both Title 1 in Regular so the page stays calm.
    private var header: some View {
        // Greeting and the flame button on one row, centred to each other; a calmer size.
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(greeting)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Image(systemName: cheer.symbol).accessibilityHidden(true)
                    Text(cheer.text)
                }
            }
            .textStyle(TextStyle.sectionTitle.regular())
            .foregroundStyle(Palette.onCanvas)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            GlassIconButton(systemImage: "flame.fill", accessibilityLabel: "Streaks") { showStreak = true }
                .disabled(context == nil)
                .accessibilityIdentifier("overview.streakButton")
        }
    }

    /// First name only, so the greeting stays on one line when it can.
    private var firstName: String? {
        guard let name = model.profile?.name?.trimmingCharacters(in: .whitespacesAndNewlines),
              let first = name.split(separator: " ").first else { return nil }
        return String(first)
    }

    /// "Good afternoon, Sandeep." or "Good afternoon." without a name.
    private var greeting: String {
        let hour = calendar.component(.hour, from: .now)
        let part = switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Still up"
        }
        let mark = part == "Still up" ? "?" : "."
        return firstName.map { "\(part), \($0)\(mark)" } ?? part + mark
    }

    /// The one line under the greeting: today's steps against the goal first, else the time of day.
    private var cheer: (text: String, symbol: String) {
        if let context, context.stepGoal > 0,
           let today = OverviewDates.byDay(context.steps, calendar: calendar)[calendar.startOfDay(for: context.now)] {
            if today >= context.stepGoal { return ("Goal done. Nicely walked.", "checkmark.seal.fill") }
            if today >= context.stepGoal / 2 { return ("Past halfway, keep going.", "figure.walk") }
        }
        return switch calendar.component(.hour, from: .now) {
        case 5..<12: ("A fresh day to move.", "sunrise.fill")
        case 12..<17: ("Let's keep moving.", "figure.walk")
        case 17..<22: ("An easy evening stroll?", "sunset.fill")
        default: ("Rest counts too.", "moon.fill")
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ context: OverviewContext) -> some View {
        let plan = store.plan
        let progress = plan.map { OverviewWeekProgress.make($0.targets, context: context, calendar: calendar) }
        let pages = OverviewMainProgressPage.pages(context: context, plan: plan, progress: progress, metric: metric, calendar: calendar)
        if !pages.isEmpty { progressPager(pages) }
        WalkTimeCard(metric: metric)
        let cards = OverviewInsights.cards(context, sleepRange: plan?.targets.sleepHours ?? OverviewPlanner.sleepRange(ageYears: context.person.ageYears),
                                           calendar: calendar)
        let items = OverviewMainCarouselItem.items(plan: progress, cards: cards)
        if !items.isEmpty { insightCarousel(items) }
        OverviewMovementSection(metric: metric)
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
                // Tiny, faint dots like GO's; the current one a little brighter.
                HStack(spacing: Space.xs) {
                    ForEach(pages) { page in
                        Circle()
                            .fill(Palette.onCanvasSecondary.opacity(current == page.kind ? 0.9 : 0.35))
                            .frame(width: 5, height: 5)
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
            HStack(alignment: .top, spacing: Space.m) {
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
                    if case .stepCapsules = card { showWeekSummary = true }
                }
            }
        }
    }

    // MARK: Tips

    private var tips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.m) {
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

/// GO-style progress: a row of thin capsule ticks filled with the accent up to the fraction, or,
/// with `solidDone`, a thick solid accent capsule for the done part and thin ticks for the rest.
struct OverviewTickTrack: View {
    let fraction: Double
    var solidDone = false
    var label = "Plan progress"

    var body: some View {
        let accent = Palette.volt, track = Palette.canvasTrack
        let f = min(max(fraction, 0), 1)
        Canvas { context, size in
            if solidDone {
                let tick: CGFloat = 2, gap: CGFloat = 5
                let done = f > 0 ? max(size.height, CGFloat(f) * size.width) : 0
                if done > 0 {
                    let rect = CGRect(x: 0, y: 0, width: done, height: size.height)
                    context.fill(Path(roundedRect: rect, cornerRadius: size.height / 2), with: .color(accent))
                }
                var x = done > 0 ? done + gap : 0
                while x + tick <= size.width {
                    let rect = CGRect(x: x, y: 0, width: tick, height: size.height)
                    context.fill(Path(roundedRect: rect, cornerRadius: tick / 2), with: .color(track))
                    x += tick + gap
                }
                return
            }
            let tick: CGFloat = 3, gap: CGFloat = 5
            let count = max(1, Int((size.width + gap) / (tick + gap)))
            let filled = Int((Double(count) * f).rounded())
            for i in 0..<count {
                let rect = CGRect(x: CGFloat(i) * (tick + gap), y: 0, width: tick, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: tick / 2), with: .color(i < filled ? accent : track))
            }
        }
        .frame(height: solidDone ? 40 : 56)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((f * 100).rounded(.down))) percent")
    }
}
