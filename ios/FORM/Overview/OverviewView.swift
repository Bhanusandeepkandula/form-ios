import SwiftUI
import SwiftData
import FormCore

/// The Overview, top to bottom: the streaks button, a bold greeting, today's four tiles (steps,
/// food, water, sleep) with the plan one tap away, the best time to walk, the last 7 days, recovery
/// and weight, the insight carousel, movement, streaks, invite, rating and short research reads. Push it inside a `NavigationStack` (plan and streaks push).
/// Coach has its own button beside the tab bar, so there is none here.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Query private var meals: [MealLog]
    @Query private var water: [WaterLog]
    @Query private var workouts: [WorkoutSessionRecord]
    @Query private var sleep: [SleepEntry]
    @Query(sort: \WeightLog.date) private var weighIns: [WeightLog]
    @Query private var checkIns: [RecoveryCheckIn]
    @AppStorage("recovery.preferredSleepSource") private var preferredSleepSource = ""
    @AppStorage(WaterUnit.storageKey) private var waterUnit: WaterUnit = .ml

    @State private var context: OverviewContext?
    @State private var showPlan = false
    @State private var showStreak = false
    @State private var tip: OverviewTip?
    @State private var showWeekSummary = false
    @State private var recovery = RecoveryModel()
    @State private var showRecovery = false

    private var store: OverviewPlanStore { model.isDemo ? .sample : .shared }
    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    init() {
        let since = Calendar.current.date(byAdding: .day, value: -36, to: .now) ?? .distantPast
        _meals = Query(filter: #Predicate<MealLog> { $0.day >= since })
        _water = Query(filter: #Predicate<WaterLog> { $0.date >= since })
        _workouts = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= since })
        _sleep = Query(filter: #Predicate<SleepEntry> { $0.night >= since })
        _checkIns = Query(filter: #Predicate<RecoveryCheckIn> { $0.date >= since })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                if let context { content(context) } else { ProgressView().frame(maxWidth: .infinity).padding(.top, Space.xxl) }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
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
        .navigationDestination(isPresented: $showRecovery) { RecoveryView().environment(recovery) }
        .sheet(item: $tip) { OverviewTipArticle(tip: $0).formSheetStyle() }
        .fullScreenCover(isPresented: $showWeekSummary) {
            if let context { WeeklySummaryView(context: context).swipeDownToDismiss() }
        }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") {
            await load()
            await recovery.refresh(context: modelContext, isDemo: model.isDemo)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .accessibilityIdentifier("overview.page")
    }

    // MARK: Header

    /// The greeting big and bold (Large Title, the name on its own line), then one cheer line in
    /// Headline with its symbol in the accent; the round streaks button sits level with the top.
    private var header: some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(greeting)
                    .textStyle(.largeTitle)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Label {
                    Text(cheer.text)
                } icon: {
                    Image(systemName: cheer.symbol).foregroundStyle(Palette.volt).accessibilityHidden(true)
                }
                .textStyle(.headline)
            }
            .foregroundStyle(Palette.onCanvas)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            GlassIconButton(systemImage: "flame.fill", accessibilityLabel: "Streaks") { showStreak = true }
                .disabled(context == nil)
                .accessibilityIdentifier("overview.streakButton")
        }
    }

    /// First name only, on its own line under the greeting.
    private var firstName: String? {
        guard let name = model.profile?.name?.trimmingCharacters(in: .whitespacesAndNewlines),
              let first = name.split(separator: " ").first else { return nil }
        return String(first)
    }

    /// "Good afternoon," and "Sandeep." on the next line, or "Good afternoon." without a name.
    private var greeting: String {
        let hour = calendar.component(.hour, from: .now)
        let part = switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Still up"
        }
        let mark = part == "Still up" ? "?" : "."
        return firstName.map { "\(part),\n\($0)\(mark)" } ?? part + mark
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
        let r = recoverySnapshot
        let sleepRange = plan?.targets.sleepHours ?? OverviewPlanner.sleepRange(ageYears: context.person.ageYears)
        let tiles = OverviewTodayTiles.tiles(context: context, todayFood: todayFood(context),
                                             sleepHours: (r.lastNight?.asleepSeconds).map { $0 / 3600 },
                                             sleepTarget: sleepRange, calendar: calendar)
        let cards = OverviewInsights.cards(context, sleepRange: sleepRange, calendar: calendar)
        let items = OverviewMainCarouselItem.items(plan: progress, cards: cards)
        let week = OverviewWeekGlance(context: context, kcalByDay: eatenKcalByDay(), sleepHours: r.week.series,
                                      waterUnit: waterUnit, calendar: calendar)
        let showsRecovery = r.lastNight != nil || r.todayCheckIn != nil || !recovery.restingHeartRate.isEmpty || !recovery.hrv.isEmpty
        // Weight is left off the Overview for people with a history of disordered eating.
        let weights = context.person.hasEatingDisorderHistory ? []
            : weighIns.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) }
        VStack(alignment: .leading, spacing: 0) {
            // On the colour: today's progress, the best time to walk and streaks.
            VStack(alignment: .leading, spacing: Space.l) {
                todayTiles(tiles, hasPlan: plan != nil)
                WalkTimeCard(metric: metric)
                OverviewStreakSection(streak: OverviewStreak.make(context, calendar: calendar)) { showStreak = true }
            }
            .padding(.bottom, Space.xxl)
            // Then a white sheet rises with the rest, like the tracker pages.
            VStack(alignment: .leading, spacing: Space.xxl) {
                if !week.rows.isEmpty || showsRecovery || !weights.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s) {
                        OverviewSectionHeader(title: "At a glance").padding(.bottom, Space.xxs)
                        if !week.rows.isEmpty { OverviewWeekGlanceCard(glance: week) }
                        if showsRecovery {
                            OverviewRecoveryCard(snapshot: r, restingHeartRate: recovery.restingHeartRate, hrv: recovery.hrv) {
                                showRecovery = true
                            }
                        }
                        if !weights.isEmpty {
                            OverviewWeightCard(weighIns: weights, milestoneKg: context.person.milestoneKg, metric: metric, now: context.now)
                        }
                    }
                }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: Space.m) {
                        OverviewSectionHeader(title: "Insights")
                        insightCarousel(items)
                    }
                }
                OverviewMovementSection(metric: metric)
                VStack(alignment: .leading, spacing: Space.m) {
                    OverviewSectionHeader(title: "Short reads")
                    tips
                }
                OverviewMainInviteCard()
                OverviewMainReviewSection()
                if context.isSampleData { OverviewSampleNote() }
            }
            .tone(.panel)
            // Cards on the sheet run concentric with its corners.
            .environment(\.cardRadius, Radius.sheet - Space.gutter)
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xl)
            .padding(.bottom, 160)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .top) {
                // Runs on past the end, so a bounce at the bottom shows white, not the canvas.
                UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
                    .fill(Palette.surface)
                    .padding(.bottom, -1_200)
            }
            .padding(.horizontal, -Space.gutter)
        }
    }

    // MARK: Progress pager

    /// Today's four tiles; "View plan" only once there is a plan.
    private func todayTiles(_ tiles: [OverviewTodayTiles.Tile], hasPlan: Bool) -> some View {
        OverviewTodayTiles(tiles: tiles, onOpen: { kind in open(kind) }, onPlan: hasPlan ? { showPlan = true } : nil)
    }

    private func open(_ kind: OverviewTodayTiles.Kind) {
        switch kind {
        case .steps: PlatformRouter.shared.open(.today)
        case .water: PlatformRouter.shared.open(.water)
        case .sleep: PlatformRouter.shared.open(.sleep)
        case .food: PlatformRouter.shared.open(.nutrition)
        }
    }

    private var recoverySnapshot: RecoverySnapshot.Result {
        RecoverySnapshot.make(sleep: sleep.filter { $0.isDemo == model.isDemo },
                              checkIns: checkIns.filter { $0.isDemo == model.isDemo },
                              sessions: workouts.filter { $0.isDemo == model.isDemo },
                              restingHeartRate: recovery.restingHeartRate, hrv: recovery.hrv,
                              preferredSourceID: preferredSleepSource.isEmpty ? nil : preferredSleepSource)
    }

    /// This week's workouts, FORM's own and Apple Health's, as the Exercise page counts them; nil
    /// before the first workout.
    /// Eaten kcal per day (planned meals never count), days with nothing eaten left out.
    private func eatenKcalByDay() -> [Date: Double] {
        Dictionary(grouping: meals.filter { $0.isDemo == model.isDemo }) { calendar.startOfDay(for: $0.day) }
            .mapValues { DayLedger(entries: $0.map(\.entry)).eatenKcal }
            .filter { $0.value > 0 }
    }

    /// Today's meals for the Food page; nil for people with no eaten day in the window.
    private func todayFood(_ context: OverviewContext) -> DayLedger? {
        guard !context.proteinG.isEmpty else { return nil }
        let today = meals.filter { $0.isDemo == model.isDemo && calendar.isDate($0.day, inSameDayAs: context.now) }
        return DayLedger(entries: today.map(\.entry))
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
                    PlatformRouter.shared.open(.water)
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

/// A section title that follows the surface (white on the canvas, ink on white).
struct OverviewSectionHeader: View {
    @Environment(\.surfaceTone) private var tone
    let title: String

    var body: some View {
        Text(title)
            .textStyle(.sectionTitle)
            .foregroundStyle(tone.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The sample data line, in the surface's secondary ink.
struct OverviewSampleNote: View {
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        Text("Sample data. Your own numbers show here once Apple Health and your logs have some.")
            .textStyle(.footnote).foregroundStyle(tone.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }
}
