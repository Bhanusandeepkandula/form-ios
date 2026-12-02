import SwiftUI
import SwiftData
import Charts
import FormCore

extension EnvironmentValues {
    /// Closes the coach chat, so a button that opens a page can show it. Set by `CoachView`.
    @Entry var coachClose: (@MainActor () -> Void)? = nil
    /// Told when the person starts or stops scrolling the chat, so `CoachView` can move its
    /// bottom row aside. Set by `CoachView`.
    @Entry var coachScrolling: (@MainActor (Bool) -> Void)? = nil
}

/// Native renderers for the coach reply schema v1 (FormCore `CoachBlock`). Every card sits on
/// the chat's white sheet: numbers on pastel cards, ink text always. Unknown blocks never get
/// here (FormCore skips them). Proposal blocks render from `ChatMessage.proposalIDs`.
struct CoachBlocksView: View {
    let blocks: [CoachBlock]
    /// Quick replies only work on the newest reply; older ones stay as a record.
    let isLatest: Bool
    let onReply: @MainActor (String) -> Void
    let onReviewMeal: @MainActor (CoachBlock.Meal) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                if section.count == 2, case .metric(let first) = section[0].element, case .metric(let second) = section[1].element {
                    // Two numbers side by side: half the height of two full-width cards.
                    HStack(alignment: .top, spacing: Space.s) {
                        CoachMetricCard(metric: first, compact: true)
                        CoachMetricCard(metric: second, compact: true)
                    }
                } else if case .action = section[0].element {
                    // Buttons share a row as pills: one thumb tap from the reply to doing it.
                    FlowLayout(spacing: Space.xs) {
                        ForEach(section, id: \.offset) { item in
                            if case .action(let action) = item.element {
                                CoachActionButton(action: action, index: item.offset, compact: true, isLatest: isLatest)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(section, id: \.offset) { item in
                        row(item.element, index: item.offset)
                    }
                }
            }
        }
    }

    /// Blocks in order, with neighbouring metrics paired two to a row and neighbouring buttons
    /// in one row.
    private var sections: [[(offset: Int, element: CoachBlock)]] {
        var out: [[(offset: Int, element: CoachBlock)]] = []
        for item in blocks.enumerated() {
            if case .metric = item.element, let last = out.last, last.count == 1, case .metric = last[0].element {
                out[out.count - 1].append(item)
            } else if case .action = item.element, let last = out.last, case .action = last[0].element {
                out[out.count - 1].append(item)
            } else {
                out.append([item])
            }
        }
        return out
    }

    @ViewBuilder
    private func row(_ block: CoachBlock, index: Int) -> some View {
        switch block {
        case .text(let markdown): CoachReplyText(text: markdown)
        case .metric(let metric): CoachMetricCard(metric: metric)
        case .chart(let chart): CoachChartCard(chart: chart)
        case .meal(let meal): CoachMealCard(meal: meal, index: index, onReview: { onReviewMeal(meal) })
        case .plan(let plan): CoachPlanCard(plan: plan)
        case .choices(let choices):
            CoachQuickReplies(prompt: choices.prompt, options: choices.options.map { ($0.label, $0.reply) },
                              isEnabled: isLatest, identifier: "coach.choice", onPick: onReply)
        case .action(let action): CoachActionButton(action: action, index: index, isLatest: isLatest)
        case .warning(let warning): CoachWarningCard(warning: warning)
        case .followUps(let items):
            CoachQuickReplies(prompt: nil, options: items.map { ($0, $0) }, isEnabled: isLatest,
                              identifier: "coach.followUp", scrolls: true, onPick: onReply)
        case .recipe(let recipe): CoachRecipeCard(recipe: recipe, index: index)
        case .proposal: EmptyView()
        }
    }
}

// MARK: - Recipe

/// A recipe the coach suggested. "Save to recipes" asks first, then adds it to the Recipes tab
/// (no photo; the recipe page offers one).
private struct CoachRecipeCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var own: [UserRecipe]
    let recipe: RecipeDraft
    let index: Int
    @State private var confirming = false

    private var isSaved: Bool { own.contains { $0.isDemo == model.isDemo && $0.name == recipe.name } }

    /// Checked against every hard rule in Recipe preferences, so a card that breaks one says so.
    private var conflict: String? {
        RecipeGuard.check(recipe, rules: model.recipePreferences.hardRules)
    }

    var body: some View {
        RecipeDraftCard(draft: recipe, pastel: .pistachio, conflict: conflict, actionTitle: "Save to recipes", isDone: isSaved,
                        identifier: "coach.recipe.\(index)") { confirming = true }
            .alert("Save \(recipe.name) to your recipes?", isPresented: $confirming) {
                Button("Save to recipes") {
                    RecipeBook.save(recipe, source: .coach, isDemo: model.isDemo, context: context)
                    Haptics.success()
                }
                .accessibilityIdentifier("coach.recipe.confirm")
                Button("Not now", role: .cancel) { Haptics.tap() }
            } message: {
                Text("It goes in Recipes under My recipes. The numbers are the coach's estimate.")
            }
    }
}

// MARK: - Text

/// Coach Markdown in ink on the white sheet. Its own view so a finished reply isn't re-parsed
/// while a newer one streams; new text fades in as it arrives.
struct CoachReplyText: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    /// A caret after the last word while the reply is still arriving.
    var showsCursor = false

    private var rendered: AttributedString {
        var attributed = CoachText.render(text)
        if showsCursor {
            var cursor = AttributedString(" \u{258D}")
            cursor.foregroundColor = Palette.panelAccent
            attributed += cursor
        }
        return attributed
    }

    var body: some View {
        Text(rendered)
            .textStyle(.body)
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: text)
            .textSelection(.enabled)
            // VoiceOver reads the words, never the caret.
            .accessibilityLabel(Text(CoachText.render(text)))
    }
}

// MARK: - Metric

private struct CoachMetricCard: View {
    let metric: CoachBlock.Metric
    /// Half width, beside another metric: a smaller title and the goal as a percent.
    var compact = false

    private var pastel: Pastel { metric.pastel.flatMap(Pastel.init(rawValue:)) ?? .lemon }
    private var value: String { metric.value.map { Format.number($0, decimals: $0.rounded() == $0 ? 0 : 1) } ?? "–" }

    var body: some View {
        PastelCard(pastel) {
            if compact {
                Text(metric.title).textStyle(.subheadline).lineLimit(1)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(metric.title).textStyle(.headline)
                    Spacer(minLength: Space.xs)
                    if let provenance = metric.provenance { ProvenanceTag(provenance: provenance) }
                }
            }
            Numeral(value: value, unit: metric.unit, style: .numeralMedium)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let goal = metric.goal, let current = metric.value, goal > 0 {
                ProgressView(value: min(current, goal), total: goal)
                    .tint(Palette.ink)
                    .accessibilityHidden(true)
                Text(verbatim: compact ? "\(Int((current / goal * 100).rounded()))% of goal"
                     : "\(Int((current / goal * 100).rounded()))% of \(Format.number(goal)) \(metric.unit ?? "")")
                    .textStyle(.footnote).foregroundStyle(.secondary)
            }
            if let caption = metric.caption {
                Text(caption).textStyle(.footnote).foregroundStyle(.secondary).lineLimit(compact ? 2 : nil)
            }
            if compact, let provenance = metric.provenance { ProvenanceTag(provenance: provenance) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([metric.title, metric.value == nil ? "no data" : "\(value) \(metric.unit ?? "")",
                             metric.goal.map { "goal \(Format.number($0))" }, metric.caption].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("coach.metric")
    }
}

// MARK: - Chart

private struct CoachChartCard: View {
    let chart: CoachBlock.Chart

    private var lastIndex: Int? { chart.points.lastIndex { $0.value != nil } }
    private var unit: String { chart.unit ?? "" }

    var body: some View {
        PastelCard(.sky) {
            HStack(alignment: .firstTextBaseline) {
                Text(chart.title).textStyle(.headline)
                Spacer(minLength: Space.xs)
                if let provenance = chart.provenance { ProvenanceTag(provenance: provenance) }
            }
            if chart.kind == .line {
                line
            } else {
                CapsuleBarChart(values: chart.points.map(\.value), labels: chart.points.map(\.label), highlightIndex: lastIndex,
                                goal: chart.goal, unit: unit, format: { Format.compact($0) })
                    .frame(height: 140)
            }
            if let caption = chart.caption { Text(caption).textStyle(.footnote).foregroundStyle(.secondary) }
        }
        .accessibilityIdentifier("coach.chart")
    }

    /// Weight-style values that never start at zero. Missing days leave a gap.
    private var line: some View {
        let points = Array(chart.points.enumerated())
        return Chart {
            ForEach(points, id: \.offset) { index, point in
                if let value = point.value {
                    LineMark(x: .value("Day", index), y: .value(unit, value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Palette.ink)
                    PointMark(x: .value("Day", index), y: .value(unit, value))
                        .foregroundStyle(Palette.ink)
                        .accessibilityLabel(point.label)
                        .accessibilityValue("\(Format.number(value, decimals: 1)) \(unit)")
                }
            }
            if let goal = chart.goal {
                RuleMark(y: .value("Goal", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 130)
        .chartXAxis {
            AxisMarks(values: points.map(\.offset).filter { $0 == 0 || $0 == points.count - 1 }) { mark in
                AxisValueLabel {
                    if let i = mark.as(Int.self), chart.points.indices.contains(i) { Text(chart.points[i].label) }
                }
            }
        }
    }
}

// MARK: - Meal

/// A meal estimate to review before anything is logged: the dish's illustration, the energy
/// range, macros, confidence, the foods and what to check.
private struct CoachMealCard: View {
    let meal: CoachBlock.Meal
    let index: Int
    let onReview: @MainActor () -> Void

    private var macros: String? {
        let parts = [meal.proteinG.map { "\(Format.number($0)) g protein" }, meal.carbsG.map { "\(Format.number($0)) g carbs" },
                     meal.fatG.map { "\(Format.number($0)) g fat" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var confidence: String? {
        guard let c = meal.confidence else { return nil }
        return c >= 0.75 ? "High confidence" : (c >= 0.45 ? "Medium confidence" : "Low confidence")
    }

    var body: some View {
        PastelCard(.peach) {
            HStack(alignment: .top, spacing: Space.s) {
                art
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(meal.title).textStyle(.headline)
                    Numeral(value: Format.range(meal.kcalLow, meal.kcalHigh), unit: "kcal", style: .numeralMedium)
                    if let macros { Text(macros).textStyle(.footnote).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.xs) {
                ProvenanceTag(provenance: .estimated)
                if let confidence { Text(confidence).textStyle(.footnote).foregroundStyle(.secondary) }
            }
            if !meal.items.isEmpty {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    ForEach(Array(meal.items.enumerated()), id: \.offset) { _, item in
                        HStack {
                            Text(item.name).textStyle(.callout)
                            Spacer(minLength: Space.xs)
                            Text("\(Format.range(item.gramsLow, item.gramsHigh)) g").textStyle(.callout).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, Space.xxs)
            }
            ForEach(Array((meal.questions ?? []).enumerated()), id: \.offset) { _, question in
                Label(question, systemImage: "questionmark.bubble")
                    .textStyle(.footnote)
                    .foregroundStyle(.secondary)
            }
            PrimaryButton(title: "Review and log", action: onReview)
                .padding(.top, Space.xs)
                .accessibilityHint("Opens the meal to check and edit before it's saved")
                .accessibilityIdentifier("coach.meal.review.\(index)")
        }
        .accessibilityIdentifier("coach.meal")
    }

    @ViewBuilder
    private var art: some View {
        Group {
            if let key = meal.artKey {
                Image("Food/\(key)").resizable().scaledToFit()
            } else {
                Image(systemName: "fork.knife").font(.title2.weight(.semibold)).foregroundStyle(Palette.ink)
            }
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
    }
}

// MARK: - Plan

private struct CoachPlanCard: View {
    let plan: CoachBlock.Plan

    var body: some View {
        GroupedPanel(plan.title) {
            ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("\(index + 1)")
                        .textStyle(.headline)
                        .monospacedDigit()
                        .foregroundStyle(Palette.onPanelAccent)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.panelAccent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).textStyle(.body)
                        if let detail = step.detail { Text(detail).textStyle(.footnote).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.s)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Step \(index + 1), \(step.title)\(step.detail.map { ", \($0)" } ?? "")")
            }
        }
        .accessibilityIdentifier("coach.plan")
    }
}

// MARK: - Quick replies

/// Tappable answers to the coach's one question (or next questions). Tapping sends the reply
/// as the person's message, so a debate keeps moving with one thumb.
private struct CoachQuickReplies: View {
    let prompt: String?
    let options: [(label: String, reply: String)]
    let isEnabled: Bool
    let identifier: String
    /// One row that scrolls sideways (next questions), instead of wrapping onto more lines.
    var scrolls = false
    let onPick: @MainActor (String) -> Void

    var body: some View {
        if isEnabled || prompt != nil {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let prompt { Text(prompt).textStyle(.headline).foregroundStyle(Palette.ink) }
                if isEnabled {
                    if scrolls {
                        ScrollView(.horizontal) {
                            HStack(spacing: Space.xs) { chips }
                        }
                        .scrollIndicators(.hidden)
                        .scrollClipDisabled()
                    } else {
                        FlowLayout(spacing: Space.xs) { chips }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var chips: some View {
        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
            ChoiceChip(title: option.label, isSelected: false) { onPick(option.reply) }
                .accessibilityHint("Sends \(option.reply)")
                .accessibilityIdentifier("\(identifier).\(index)")
        }
    }
}

// MARK: - Warning

private struct CoachWarningCard: View {
    let warning: CoachBlock.Warning

    var body: some View {
        let urgent = warning.urgent == true
        Label {
            Text(warning.text).textStyle(urgent ? .headline : .callout)
        } icon: {
            Image(systemName: urgent ? "cross.case.fill" : "exclamationmark.triangle.fill")
        }
        .foregroundStyle(urgent ? Palette.attention : Palette.ink)
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
            .fill(urgent ? Palette.attention.opacity(0.1) : Pastel.blush.color))
        .overlay(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
            .strokeBorder(urgent ? Palette.attention : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(urgent ? "Urgent. \(warning.text)" : "Note. \(warning.text)")
        .accessibilityIdentifier(urgent ? "coach.warning.urgent" : "coach.warning")
    }
}

// MARK: - Actions

/// A suggestion the app can carry out. Always a tap, then a confirmation that says exactly
/// what will happen; nothing runs from the model on its own.
private struct CoachActionButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.coachClose) private var closeCoach
    let action: CoachBlock.Action
    let index: Int
    /// A pill that sits in a row with other buttons, instead of a full-width button.
    var compact = false
    /// On the newest reply. A walk in progress shows its live timer there.
    var isLatest = false

    @State private var confirming = false
    @State private var showsFoodLog = false
    /// This button started the walk it shows.
    @State private var startedWalk = false
    @State private var done: String?
    @State private var undo: (@MainActor () -> Void)?

    private var walk: WalkSession { .shared }
    private var isWalk: Bool { action.kind == .startWalk }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if isWalk, walk.isRunning, startedWalk || isLatest, let startedAt = walk.startedAt {
                // The button turns into the walk itself: time, steps and a red End.
                CoachWalkLive(startedAt: startedAt, steps: walk.steps, meters: walk.meters,
                              metric: model.profile?.prefersMetric ?? true) {
                    Haptics.success()
                    walk.end()
                }
            } else {
                pill
                if isWalk, startedWalk, let summary = walk.summary {
                    Label(CoachWalkLive.summaryText(summary, metric: model.profile?.prefersMetric ?? true),
                          systemImage: "checkmark.circle.fill")
                        .textStyle(.footnote).foregroundStyle(Palette.success)
                        .accessibilityIdentifier("coach.walk.summary")
                }
            }
            if let done {
                HStack(spacing: Space.s) {
                    Label(done, systemImage: "checkmark.circle.fill").textStyle(.footnote).foregroundStyle(Palette.success)
                    if let undo {
                        Button("Undo") {
                            Haptics.warning()
                            undo()
                            self.undo = nil
                            self.done = nil
                        }
                        .textStyle(.footnote)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityIdentifier("coach.action.undo.\(index)")
                    }
                }
            }
        }
        .alert(CoachActionRunner.question(action), isPresented: $confirming) {
            Button(CoachActionRunner.confirmTitle(action)) {
                let outcome = CoachActionRunner.perform(action, model: model, context: context)
                Haptics.success()
                if isWalk {
                    // The live walk control shows it; no note.
                    startedWalk = true
                } else {
                    done = outcome.note
                    undo = outcome.undo
                }
            }
            .accessibilityIdentifier("coach.action.confirm")
            Button("Not now", role: .cancel) { Haptics.tap() }
        }
        // Logging a meal opens the food log right here, as a sheet over the chat.
        .sheet(isPresented: $showsFoodLog) { FoodLogSheet().formSheetStyle() }
    }

    /// Another walk is running that this button didn't start.
    private var blockedByWalk: Bool { isWalk && walk.isRunning }

    @ViewBuilder
    private var pill: some View {
        Group {
            if compact {
                Button(action: tap) {
                    Label(blockedByWalk ? "Walk in progress" : action.title, systemImage: CoachActionRunner.symbol(action))
                        .textStyle(.headline)
                        .foregroundStyle(Palette.onPanelAccent)
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: Size.minTouch)
                        .background(Capsule().fill(Palette.panelAccent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .opacity(done != nil || blockedByWalk ? 0.45 : 1)
            } else {
                SecondaryButton(title: LocalizedStringKey(blockedByWalk ? "Walk in progress" : action.title),
                                systemImage: CoachActionRunner.symbol(action), action: tap)
            }
        }
        .disabled(done != nil || blockedByWalk)
        .accessibilityIdentifier("coach.action.\(index)")
    }

    /// Changing something (water, a walk, a goal) asks first. Opening a page or the food log
    /// changes nothing, so it just opens.
    private func tap() {
        Haptics.tap()
        if CoachActionRunner.needsConfirmation(action) {
            confirming = true
        } else if action.kind == .logMeal {
            showsFoodLog = true
        } else {
            // A tracker page: show it by closing the chat.
            _ = CoachActionRunner.perform(action, model: model, context: context)
            closeCoach?()
        }
    }
}

/// A walk in progress, inside the chat: the elapsed time, this walk's steps and distance, and a
/// red End.
private struct CoachWalkLive: View {
    let startedAt: Date
    let steps: Int
    let meters: Double
    let metric: Bool
    let onEnd: @MainActor () -> Void

    private static let stopRed = Color(hex: 0xE8301F)

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "figure.walk")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.panelAccent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
                    .textStyle(.numeralMedium)
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .accessibilityLabel("Walking for")
                    .accessibilityIdentifier("coach.walk.elapsed")
                Text("\(Format.number(Double(steps))) steps, \(Self.distance(meters, metric: metric))")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary).monospacedDigit()
            }
            Spacer(minLength: Space.xs)
            Button(action: onEnd) {
                Label("End", systemImage: "stop.fill")
                    .textStyle(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: Size.minTouch)
                    .background(Capsule().fill(Self.stopRed))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End walk")
            .accessibilityIdentifier("coach.walk.end")
        }
        .padding(.leading, Space.m)
        .padding(.trailing, Space.xxs)
        .padding(.vertical, Space.xxs)
        .background(Capsule().fill(Palette.elevated))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.walk.live")
    }

    static func distance(_ meters: Double, metric: Bool) -> String {
        let value = metric ? meters / 1_000 : meters / 1_609.344
        return "\(Format.number(value, decimals: 2)) \(metric ? "km" : "mi")"
    }

    static func summaryText(_ summary: WalkSummary, metric: Bool) -> String {
        let minutes = max(Int((summary.duration / 60).rounded()), 1)
        return "Walk ended. \(minutes) min, \(Format.number(Double(summary.steps))) steps, \(distance(summary.meters, metric: metric))"
    }
}

/// What each action does. Logging and goals go through the trackers' own code paths.
@MainActor
enum CoachActionRunner {
    struct Outcome {
        var note: String?
        var undo: (@MainActor () -> Void)?
    }

    static let waterRange = 50.0...1_500.0

    static func symbol(_ action: CoachBlock.Action) -> String {
        switch action.kind {
        case .logWater: "drop.fill"
        case .logMeal: "fork.knife"
        case .startWalk: "figure.walk"
        case .openTracker: tracker(action)?.symbol ?? "arrow.up.right"
        case .setGoal: "flag.fill"
        }
    }

    static func tracker(_ action: CoachBlock.Action) -> Tracker? { action.tracker.flatMap(Tracker.init(rawValue:)) }

    private static func ml(_ action: CoachBlock.Action) -> Double {
        min(max((action.amount ?? 250).rounded(), waterRange.lowerBound), waterRange.upperBound)
    }

    /// Water goals use the Water page's manual choices (1,500–5,000 ml in 100 ml steps).
    private static func waterGoal(_ action: CoachBlock.Action) -> Double? {
        guard let amount = action.amount, let low = WaterGoal.manualChoices.first, let high = WaterGoal.manualChoices.last else { return nil }
        return min(max((amount / 100).rounded() * 100, Double(low)), Double(high))
    }

    /// Actions that change something ask first; ones that only open a page don't.
    static func needsConfirmation(_ action: CoachBlock.Action) -> Bool {
        switch action.kind {
        case .logWater, .startWalk: true
        case .setGoal: tracker(action) == .water && waterGoal(action) != nil
        case .logMeal, .openTracker: false
        }
    }

    static func question(_ action: CoachBlock.Action) -> String {
        switch action.kind {
        case .logWater: "Log \(Format.number(ml(action))) ml of water now?"
        case .logMeal: "Open Food to log a meal?"
        case .startWalk: "Start a walk now?"
        case .openTracker: "Open \(tracker(action)?.title ?? "Today")?"
        case .setGoal:
            if tracker(action) == .water, let goal = waterGoal(action) {
                "Set your water goal to \(Format.number(goal)) ml a day?"
            } else {
                "Open \(tracker(action)?.title ?? "Today") to change the goal?"
            }
        }
    }

    static func confirmTitle(_ action: CoachBlock.Action) -> String {
        switch action.kind {
        case .logWater: "Log water"
        case .startWalk: "Start walk"
        case .setGoal where tracker(action) == .water && waterGoal(action) != nil: "Set goal"
        default: "Open"
        }
    }

    static func perform(_ action: CoachBlock.Action, model: AppModel, context: ModelContext) -> Outcome {
        switch action.kind {
        case .logWater:
            let log = WaterActions.add(ml(action), context: context, model: model)
            return Outcome(note: "Logged \(Format.number(log.ml)) ml") {
                WaterActions.delete(log, context: context, model: model)
            }
        case .logMeal:
            open(.food)
            return Outcome(note: nil)
        case .startWalk:
            let today = model.stepsWeek.first { Calendar.current.isDateInToday($0.date) }?.value ?? 0
            let goal = Int(action.amount ?? StepGoal.current)
            // The chat shows the walk live (CoachWalkLive); no page change.
            WalkSession.shared.start(todaySteps: Int(today), goal: max(500, min(goal, 50_000)))
            return Outcome(note: "Walk started")
        case .openTracker:
            open(tracker(action) ?? .steps)
            return Outcome(note: nil)
        case .setGoal:
            if tracker(action) == .water, let goal = waterGoal(action) {
                let previous = WaterGoal.storedOverride()
                UserDefaults.standard.set(goal, forKey: WaterGoal.overrideKey)
                return Outcome(note: "Water goal set to \(Format.number(goal)) ml") {
                    UserDefaults.standard.set(previous, forKey: WaterGoal.overrideKey)
                }
            }
            open(tracker(action) ?? .steps)
            return Outcome(note: nil)
        }
    }

    /// Deep links through `PlatformRouter` (MainTabView maps them onto Today's pages).
    static func open(_ tracker: Tracker) {
        switch tracker {
        case .steps: PlatformRouter.shared.open(.today)
        case .water: PlatformRouter.shared.open(.today, request: .water)
        case .food: PlatformRouter.shared.open(.nutrition)
        case .exercise: PlatformRouter.shared.open(.training)
        case .sleep: PlatformRouter.shared.open(.sleep)
        }
    }
}
