import SwiftUI
import FormCore

/// Add water (the Add pill on the Water page): the amount over a row of capsules that grow in
/// height. Drag or tap the row to pick an amount (50 ml or 2 oz steps), then Add. A second button
/// logs the whole chosen bottle. Adding closes the sheet; the page plays the success haptic, and
/// the drink can be undone from Today's summary.
struct WaterAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    let bottle: WaterBottleStyle
    let add: @MainActor (Double) -> Void

    @State private var index = 4

    private var pickedMl: Double { unit.toMl(unit.sliderValues[min(index, unit.sliderValues.count - 1)]) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("Add water").textStyle(.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("sheet.close")
                }
                Numeral(value: unit.amount(pickedMl), unit: unit.symbol, style: .numeralLarge)
                    .accessibilityHidden(true)
                WaterAmountSlider(index: $index, unit: unit)
                // `add` plays the success haptic, so the buttons skip their own (one per tap).
                PrimaryButton(title: "Add", systemImage: "plus", haptic: false) { commit(pickedMl) }
                    .accessibilityLabel("Add \(unit.spoken(pickedMl))")
                    .accessibilityIdentifier("water.add.confirm")
                SecondaryButton(title: "Whole \(bottle.title.lowercased()), \(unit.volume(bottle.capacityMl))",
                                systemImage: "waterbottle", haptic: false) { commit(bottle.capacityMl) }
                    .accessibilityLabel("Add a whole \(bottle.title.lowercased()), \(unit.spoken(bottle.capacityMl))")
                    .accessibilityIdentifier("water.add.bottle")
            }
            .padding(Space.gutter)
        }
        .onAppear { index = unit.nearestIndex(toMl: unit.toMl(unit.defaultAmount)) }
        .accessibilityIdentifier("water.addSheet")
    }

    private func commit(_ ml: Double) {
        add(ml)
        dismiss()
    }
}

/// A row of capsules that grow from a dot to a tall bar. Everything up to the picked step is
/// filled in the panel accent. Drag or tap anywhere on the row; one selection haptic per step.
/// VoiceOver: one adjustable element (swipe up or down).
struct WaterAmountSlider: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var index: Int
    let unit: WaterUnit

    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 76

    private var values: [Double] { unit.sliderValues }
    /// Axis labels under the first, every fifth and the last capsule.
    private var labelled: [Int] { [0, 4, 9, 14, 19].filter { $0 < values.count } }

    var body: some View {
        VStack(spacing: Space.xs) {
            GeometryReader { geo in
                let n = values.count
                let gap: CGFloat = 4
                let w = max((geo.size.width - gap * CGFloat(n - 1)) / CGFloat(n), 4)
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(0..<n, id: \.self) { i in
                        Capsule()
                            .fill(i <= index ? Palette.panelAccent : Palette.inkTertiary.opacity(0.22))
                            .frame(width: w, height: max(w, geo.size.height * (0.16 + 0.84 * CGFloat(i) / CGFloat(max(n - 1, 1)))))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let i = Int((drag.location.x / max(geo.size.width, 1) * CGFloat(n)).rounded(.down))
                    let clamped = min(max(i, 0), n - 1)
                    if clamped != index {
                        Haptics.selection()
                        index = clamped
                    }
                })
            }
            .frame(height: height)
            .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: index)
            GeometryReader { geo in
                ForEach(labelled, id: \.self) { i in
                    let w = geo.size.width / CGFloat(values.count)
                    Text(Format.number(values[i]))
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize()
                        .position(x: w * (CGFloat(i) + 0.5), y: geo.size.height / 2)
                }
            }
            .frame(height: 18)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Amount")
        .accessibilityValue(unit.spoken(unit.toMl(values[min(index, values.count - 1)])))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: index = min(index + 1, values.count - 1)
            case .decrement: index = max(index - 1, 0)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("water.amount")
    }
}

// MARK: - Today's summary

/// Today's summary (the round top-right button on the Water page): this week as capsules, the
/// pace insights, today's total and every drink with Undo for the last one and a delete button
/// (long-press works too; an undone or deleted drink can be brought back for a few seconds),
/// then Reminders and Trends.
struct WaterSummarySheet<Insights: View>: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    let drinks: [WaterLog]
    /// Seven daily totals in ml, oldest first, ending today.
    let week: [DatedValue]
    let goalMl: Double
    let delete: @MainActor (WaterLog) -> Void
    let restore: @MainActor (_ ml: Double, _ date: Date) -> Void
    @ViewBuilder var insights: Insights

    private struct Removed: Equatable { let id = UUID(); let ml: Double; let date: Date }
    @State private var removed: Removed?
    @State private var showsReminders = false
    @State private var showsTrends = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Today's summary").textStyle(.title).accessibilityAddTraits(.isHeader)
                        Text(Date.now.formatted(date: .abbreviated, time: .omitted))
                            .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer()
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("sheet.close")
                }
                CapsuleBarChart(values: week.map { $0.value > 0 ? unit.fromMl($0.value) : nil },
                                labels: week.map { $0.date.formatted(.dateTime.weekday(.abbreviated)) },
                                highlightIndex: week.indices.last,
                                goal: goalMl > 0 ? unit.fromMl(goalMl) : nil,
                                unit: unit.symbol,
                                format: { Format.number($0.rounded()) })
                    .frame(height: 220)
                    .accessibilityIdentifier("water.summary.week")
                insights
                DashedHairline()
                if drinks.isEmpty {
                    VStack(spacing: Space.m) {
                        Image("Logging/water-empty")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 140, height: 140)
                            .accessibilityHidden(true)
                        Text("No drinks yet today. Your first sip lands here.")
                            .textStyle(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.l)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("water.summary.empty")
                } else {
                    let total = unit.totalParts(drinks.reduce(0) { $0 + $1.ml })
                    HStack(alignment: .center) {
                        Numeral(value: total.value, unit: total.unit, style: .numeralLarge)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Today, \(unit.total(drinks.reduce(0) { $0 + $1.ml }))")
                        Spacer()
                        // Same path as a row delete, so the last drink can be brought back too.
                        Button("Undo", systemImage: "arrow.uturn.backward") {
                            if let last = drinks.first { remove(last) }
                        }
                            .textStyle(.headline)
                            .frame(minHeight: Size.minTouch)
                            .accessibilityLabel("Undo last drink")
                            .accessibilityInputLabels([Text("Undo"), Text("Undo last drink")])
                            .accessibilityIdentifier("action.undo")
                    }
                    ForEach(drinks) { log in
                        if log.id != drinks.first?.id { DashedHairline() }
                        row(log)
                    }
                }
                DashedHairline()
                VStack(spacing: 0) {
                    link("Reminders", symbol: "bell", id: "water.reminders") { showsReminders = true }
                    link("Trends", symbol: "chart.bar", id: "water.trends") { showsTrends = true }
                }
            }
            .padding(Space.gutter)
        }
        .bottomBar {
            if let removed {
                HStack(spacing: Space.s) {
                    Text("Removed \(unit.volume(removed.ml))").textStyle(.subheadline).foregroundStyle(Palette.ink)
                    Spacer()
                    // `restore` logs the drink again and plays the success haptic.
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        restore(removed.ml, removed.date)
                        self.removed = nil
                    }
                    .textStyle(.headline)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("water.summary.undo")
                }
                .padding(.horizontal, Space.m)
                .background(Capsule().fill(Palette.elevated))
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: removed)
        .task(id: removed) {
            guard removed != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { removed = nil }
        }
        .sheet(isPresented: $showsReminders) {
            NavigationStack { NotificationPreferencesView() }
                .formSheetStyle()
        }
        .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .water) }
        .accessibilityIdentifier("water.summary")
    }

    private func link(_ title: String, symbol: String, id: String, open: @escaping @MainActor () -> Void) -> some View {
        Button {
            Haptics.tap()
            open()
        } label: {
            SettingsRow(symbol: symbol, title: title) {
                Image(systemName: "chevron.right").foregroundStyle(Palette.inkTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func row(_ log: WaterLog) -> some View {
        let time = log.date.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: Space.s) {
            Image(WaterVessel.nearest(log.ml).imageName)
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Numeral(value: unit.amount(log.ml), unit: unit.symbol, style: .numeralMedium)
                Text(time)
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(unit.spoken(log.ml)) at \(time)")
            Spacer(minLength: 0)
            Button { remove(log) } label: {
                Image(systemName: "trash")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(unit.spoken(log.ml)) at \(time)")
            .accessibilityIdentifier("water.summary.delete")
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) { remove(log) }
        }
        .accessibilityAction(named: "Delete") { remove(log) }
        .accessibilityIdentifier("water.summary.entry")
    }

    private func remove(_ log: WaterLog) {
        Haptics.warning()
        removed = Removed(ml: log.ml, date: log.date)
        delete(log)
    }
}

// MARK: - Goal and units

/// Automatic (35 ml per kg) or a goal set by hand, plus the unit the Water screens use.
/// Training days add 500 ml either way.
struct WaterGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    @Binding var goalOverride: Double
    let automaticMl: Double
    let isTrainingDay: Bool

    @State private var isAutomatic: Bool
    @State private var manual: Int

    /// Starts from the saved goal here rather than on appear, so the selection haptics below only
    /// play for the person's own changes.
    init(goalOverride: Binding<Double>, automaticMl: Double, isTrainingDay: Bool) {
        _goalOverride = goalOverride
        self.automaticMl = automaticMl
        self.isTrainingDay = isTrainingDay
        let saved = goalOverride.wrappedValue
        let start = saved > 0 ? saved : automaticMl
        _isAutomatic = State(initialValue: saved <= 0)
        _manual = State(initialValue: WaterGoal.manualChoices.min { abs(Double($0) - start) < abs(Double($1) - start) } ?? 2_500)
    }

    var body: some View {
        let goal = unit.totalParts(isAutomatic ? automaticMl : Double(manual))
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Text("Daily goal").textStyle(.title)
                    Spacer()
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("sheet.close")
                }
                Numeral(value: goal.value, unit: goal.unit, style: .numeralLarge)
                if isTrainingDay {
                    Label("+\(unit.total(Hydration.trainingBonusMl)) today for training", systemImage: "figure.strengthtraining.traditional")
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                }
                Toggle("From body weight", isOn: $isAutomatic)
                    .textStyle(.body)
                    .accessibilityIdentifier("water.goal.auto")
                if !isAutomatic {
                    Picker("Goal", selection: $manual) {
                        ForEach(WaterGoal.manualChoices, id: \.self) { value in
                            Text(unit.total(Double(value))).tag(value)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxHeight: 140)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Units").textStyle(.headline)
                    Picker("Units", selection: $unit) {
                        ForEach(WaterUnit.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("water.unit")
                }
                PrimaryButton(title: "Save") {
                    goalOverride = isAutomatic ? 0 : Double(manual)
                    dismiss()
                }
                .accessibilityIdentifier("water.goal.save")
            }
            .padding(Space.gutter)
        }
        .onChange(of: isAutomatic) { _, _ in Haptics.selection() }
        .onChange(of: unit) { _, _ in Haptics.selection() }
        .onChange(of: manual) { _, _ in Haptics.selection() }
    }
}
