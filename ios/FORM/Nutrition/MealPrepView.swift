import SwiftUI
import SwiftData
import FormCore

/// Sunday and Wednesday batch cooking: scaled batches, a parallel timeline with timers,
/// done checks and labelled containers.
struct MealPrepView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var runner = MealPrepRunner()
    @State private var sessions: [MealPrepSession] = []
    @State private var selectedID: String?
    /// Done keys are "session id|step id", so the same recipe step in two sessions stays separate.
    @State private var done: Set<String> = []
    @State private var isLoading = true
    @State private var keepAwake = false

    private var session: MealPrepSession? {
        sessions.first { $0.id == selectedID } ?? sessions.first
    }

    var body: some View {
        ScreenScroll(funFact: .food) {
            summary
        } content: {
            if isLoading || store.planState == .loading {
                Panel(title: "Prep") { ContentStateView<Int, EmptyView>(state: .loading) { _ in EmptyView() } }
            } else if let session {
                if !session.beforeYouStart.isEmpty { beforePanel(session) }
                timelinePanel(session)
                batchesPanel(session)
                containersPanel(session)
                if !session.freshMeals.isEmpty { freshPanel(session) }
                safetyPanel(session)
            } else {
                Panel(title: "Prep") {
                    ContentStateView<Int, EmptyView>(state: .empty,
                                                     emptyTitle: store.plan == nil ? "No plan yet" : "Nothing to batch",
                                                     emptyMessage: store.plan == nil ? "A weekly plan sets up prep days." : "This week's meals are all cooked fresh.") { _ in EmptyView() }
                }
            }
        }
        .navigationTitle("Meal prep")
        .canvasNavigationBar()
        .task(id: store.plan?.days.map(\.totals.kcal).reduce(0, +) ?? 0) { await load() }
        .onChange(of: keepAwake) { _, on in runner.setKeepAwake(on) }
        .onDisappear {
            keepAwake = false
            runner.leave()
        }
    }

    private func load() async {
        guard let plan = store.plan else {
            sessions = []
            isLoading = false
            return
        }
        let recipes = store.recipes
        let calendar = Calendar.current
        let made = await Task.detached(priority: .userInitiated) {
            MealPrepPlanner.sessions(for: plan, recipes: recipes, calendar: calendar)
        }.value
        sessions = made
        done = store.prepDone
        let today = Calendar.current.startOfDay(for: .now)
        if selectedID == nil || !made.contains(where: { $0.id == selectedID }) {
            selectedID = (made.first { $0.date >= today } ?? made.first)?.id
        }
        isLoading = false
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            if sessions.count > 1 {
                // The haptic plays for the person's pick only, not when loading selects a session.
                Picker("Session", selection: Binding(get: { selectedID }, set: { id in
                    Haptics.selection()
                    selectedID = id
                })) {
                    ForEach(sessions) { s in
                        // Short labels so three sessions fit one row: "Sun 29".
                        Text(s.date.formatted(.dateTime.weekday(.abbreviated).day()))
                            .tag(Optional(s.id))
                            .accessibilityLabel(s.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    }
                }
                .pickerStyle(.segmented)
                .readableSystemControls()
                .accessibilityIdentifier("prep.session")
            }
            if let session {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Numeral(value: "\(doneCount(session))", unit: "of \(session.steps.count) steps done", style: .numeralLarge)
                        .contentTransition(.numericText())
                        .animation(Motion.number, value: doneCount(session))
                    HStack(spacing: Space.xs) {
                        Text("\(session.totalMinutes) min in all, \(session.handsOnMinutes) hands-on")
                            .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                        ProvenanceTag(provenance: .planned)
                    }
                }
                // Leaving the screen turns it off without a haptic.
                Toggle("Keep screen awake", isOn: Binding(get: { keepAwake }, set: { on in
                    Haptics.selection()
                    keepAwake = on
                }))
                    .textStyle(.body)
                    .tint(Palette.volt)
                    .readableSystemControls()
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("prep.keepAwake")
            }
        }
    }

    private func key(_ step: MealPrepStep, _ session: MealPrepSession) -> String { "\(session.id)|\(step.id)" }

    /// Step IDs done in this session, as FormCore and the Live Activity expect them.
    private func doneSteps(_ session: MealPrepSession) -> Set<String> {
        Set(session.steps.filter { done.contains(key($0, session)) }.map(\.id))
    }

    private func doneCount(_ session: MealPrepSession) -> Int { doneSteps(session).count }

    // MARK: Panels

    private func beforePanel(_ session: MealPrepSession) -> some View {
        Panel(title: "The night before") {
            ForEach(session.beforeYouStart, id: \.self) { Text($0).textStyle(.body) }
        }
    }

    private func timelinePanel(_ session: MealPrepSession) -> some View {
        Panel(title: "Timeline", subtitle: "One cook, three burners") {
            VStack(spacing: 0) {
                ForEach(session.steps) { step in
                    PrepStepRow(step: step, isDone: done.contains(key(step, session)), runner: runner,
                                onToggleDone: { toggle(step, in: session) },
                                onTimer: { timer(step, in: session) })
                    if step.id != session.steps.last?.id { NutritionDivider() }
                }
            }
        }
    }

    private func batchesPanel(_ session: MealPrepSession) -> some View {
        Panel(title: "Batches", subtitle: "Raw weights, oil included") {
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(session.batches) { batch in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(batch.name).textStyle(.headline)
                        Text("\(NutritionText.servings(batch.servings)), \(batch.containers) \(batch.containers == 1 ? "container" : "containers"), about \(Format.number(batch.cookedYieldG)) g cooked")
                            .textStyle(.footnote).foregroundStyle(.secondary)
                        Text(batch.ingredients.map { "\(store.catalog.food($0.foodID)?.plainName ?? $0.foodID) \(Format.number($0.rawGrams)) g" }.joined(separator: ", "))
                            .textStyle(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func containersPanel(_ session: MealPrepSession) -> some View {
        Panel(title: "Containers", subtitle: "Label each one") {
            VStack(spacing: 0) {
                ForEach(session.containers) { c in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(c.label).textStyle(.headline)
                            Spacer(minLength: Space.s)
                            Text("\(Format.number(c.portionG)) g")
                                .textStyle(.headline)
                                .monospacedDigit()
                        }
                        Text(useByText(c)).textStyle(.footnote)
                            .foregroundStyle(c.storage == .freezer ? Palette.panelAccent : Palette.inkSecondary)
                    }
                    .padding(.vertical, Space.s)
                    .accessibilityElement(children: .combine)
                    if c.id != session.containers.last?.id { NutritionDivider() }
                }
            }
        }
    }

    private func freshPanel(_ session: MealPrepSession) -> some View {
        Panel(title: "Cook fresh", subtitle: "Best made on the day") {
            ForEach(session.freshMeals, id: \.self) { Text($0).textStyle(.body) }
        }
    }

    private func safetyPanel(_ session: MealPrepSession) -> some View {
        Panel(title: "Food safety") {
            ForEach(session.notes, id: \.self) { Text($0).textStyle(.subheadline) }
            Text(NutritionRules.foodSafetySource).textStyle(.footnote).foregroundStyle(.tertiary)
        }
    }

    private func useByText(_ c: MealPrepContainer) -> String {
        let date = c.useBy.formatted(.dateTime.weekday(.abbreviated).day().month())
        return c.storage == .fridge ? "Fridge, use by \(date)" : "Freezer, best by \(date). Thaw in the fridge."
    }

    // MARK: Actions

    private func toggle(_ step: MealPrepStep, in session: MealPrepSession) {
        // Checking a step off is a completion; unchecking is a plain tap.
        if done.contains(key(step, session)) { Haptics.tap() } else { Haptics.success() }
        withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) {
            let k = key(step, session)
            if done.contains(k) { done.remove(k) } else { done.insert(k) }
        }
        if runner.activeStepID == step.id { runner.stop(session, done: doneSteps(session)) }
        store.setPrepDone(done, context: context)
        if doneCount(session) == session.steps.count { runner.finish() } else { runner.publish(session, done: doneSteps(session)) }
    }

    private func timer(_ step: MealPrepStep, in session: MealPrepSession) {
        Haptics.press()
        if runner.activeStepID == step.id {
            runner.stop(session, done: doneSteps(session))
        } else {
            runner.start(step, in: session, done: doneSteps(session))
        }
    }
}

struct PrepStepRow: View {
    @Environment(\.surfaceTone) private var tone
    let step: MealPrepStep
    let isDone: Bool
    let runner: MealPrepRunner
    let onToggleDone: @MainActor () -> Void
    let onTimer: @MainActor () -> Void

    private var isActive: Bool { runner.activeStepID == step.id }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Button(action: onToggleDone) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isDone ? tone.accent : tone.ink3)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Size.minTouch, height: Size.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDone ? "Done" : "Mark done")
            .accessibilityValue(step.text)

            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(clock(step.startMinute)), \(step.recipeName)\(step.burner.map { ", burner \($0)" } ?? "")")
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
                Text(step.text).textStyle(.body).foregroundStyle(isDone ? tone.ink2 : tone.ink)
                    .strikethrough(isDone, color: tone.ink3)
                if isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = runner.remaining(for: step, now: context.date) ?? 0
                        Text(left > 0 ? countdown(left) : "Time's up")
                            .textStyle(.numeralMedium)
                            .foregroundStyle(left > 0 ? tone.accent : tone.attention)
                            .contentTransition(.numericText())
                            .accessibilityLabel(left > 0 ? "\(Int(left / 60)) minutes \(Int(left) % 60) seconds left" : "Time's up")
                    }
                } else {
                    Text(kind).textStyle(.footnote).foregroundStyle(tone.ink2)
                }
            }
            Spacer(minLength: Space.xs)
            Button(action: onTimer) {
                Image(systemName: isActive ? "stop.fill" : "timer")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(isActive ? tone.attention : tone.accent)
            }
            .buttonStyle(.plain)
            .disabled(isDone)
            .accessibilityLabel(isActive ? "Stop timer" : "Start a \(step.minutes) minute timer")
            .accessibilityIdentifier("prep.timer.\(step.id)")
        }
        .padding(.vertical, Space.xxs)
    }

    private var kind: String {
        let hands: String
        switch step.kind {
        case .prep: hands = "hands-on"
        case .cook: hands = "at the stove"
        case .passive: hands = "hands-off"
        case .rest: hands = "resting"
        }
        return "\(step.minutes) min, \(hands)"
    }

    private func clock(_ minute: Int) -> String {
        "\(minute / 60):\(String(format: "%02d", minute % 60))"
    }

    private func countdown(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }
}
