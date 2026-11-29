import SwiftUI
import FormCore

/// Daily water goal, full screen (the Water page "Daily goal" chip): 1 to 5 L in steps of 250 ml,
/// or 32 to 168 oz in steps of 8 oz, in the person's unit, with a selection tick per step and a
/// stronger one on each whole litre (32 oz). "Use my suggested goal" goes back to the goal from
/// body weight (35 ml per kg), which then follows weight changes. A glass card holds the water
/// Reminders switch (the hydration reminder in the saved reminder settings) and the unit.
/// Everything saves on Done or back.
struct WaterGoalSetter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml

    @Binding var goalOverride: Double
    /// The goal from body weight on a rest day, in ml (2.5 L when the weight is unknown).
    let suggestedMl: Double
    let basedOnWeight: Bool
    let isTrainingDay: Bool

    @State private var goalMl: Double
    @State private var isAutomatic: Bool
    @State private var reminders: ReminderSettings?
    @State private var remindersOn = false
    @State private var authorization: NotificationAuthorization = .allowed

    /// Starts from the saved goal here rather than on appear, so the first frame is right.
    init(goalOverride: Binding<Double>, suggestedMl: Double, basedOnWeight: Bool, isTrainingDay: Bool) {
        _goalOverride = goalOverride
        self.suggestedMl = suggestedMl
        self.basedOnWeight = basedOnWeight
        self.isTrainingDay = isTrainingDay
        let saved = goalOverride.wrappedValue
        _goalMl = State(initialValue: saved > 0 ? saved : suggestedMl)
        _isAutomatic = State(initialValue: saved <= 0)
    }

    var body: some View {
        let shown = WaterGoalSteps.display(goalMl, unit: unit)
        let value = unit.fromMl(goalMl)
        GoalSetterScreen(title: "Daily water",
                         image: "Objects/water-bottle",
                         value: shown.value,
                         unit: shown.unit,
                         spokenValue: unit.spoken(goalMl),
                         note: WaterGoalSteps.note(forMl: goalMl, unit: unit),
                         canDecrease: value > WaterGoalSteps.range(unit).lowerBound + 0.001,
                         canIncrease: value < WaterGoalSteps.range(unit).upperBound - 0.001,
                         idPrefix: "water.goal",
                         change: change,
                         commit: commit) {
            detail
        } extra: {
            card
        }
        .task {
            let wake = model.profile?.wakeMinutes ?? 9 * 60, bed = model.profile?.bedtimeMinutes ?? 2 * 60
            let settings = ReminderSettingsStore.live.load()?.addingMissingRules(wakeMinutes: wake, bedtimeMinutes: bed)
                ?? .defaults(wakeMinutes: wake, bedtimeMinutes: bed)
            reminders = settings
            remindersOn = settings.rules.contains { $0.kind == .hydration && $0.isEnabled }
            authorization = await NotificationScheduler.authorization()
        }
        .onChange(of: unit) { _, _ in Haptics.selection() }
        .accessibilityIdentifier("water.goal")
    }

    // MARK: Parts

    /// The training-day bonus, then the way back to the suggested goal (or a line saying it is in use).
    @ViewBuilder
    private var detail: some View {
        if isTrainingDay {
            Label("+\(unit.total(Hydration.trainingBonusMl)) today for training",
                  systemImage: "figure.strengthtraining.traditional")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
        }
        if isAutomatic {
            Text(basedOnWeight ? "Your suggested goal, from body weight" : "A suggested goal. Add your weight to tailor it.")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("water.goal.suggested.inUse")
        } else {
            Button {
                Haptics.tap()
                withAnimation(Motion.resolve(Motion.number, reduceMotion: reduceMotion)) {
                    goalMl = suggestedMl
                    isAutomatic = true
                }
            } label: {
                Text("Use my suggested goal")
                    .textStyle(.headline)
                    .foregroundStyle(Palette.onCanvas)
                    .underline()
                    .frame(minHeight: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(basedOnWeight ? "\(unit.total(suggestedMl)), from your body weight" : unit.total(suggestedMl))
            .accessibilityIdentifier("water.goal.suggested")
        }
    }

    /// Reminders and units in one glass card.
    private var card: some View {
        VStack(spacing: 0) {
            // A binding, not onChange, so loading the saved state plays no haptic and asks nothing.
            Toggle(isOn: Binding(get: { remindersOn }, set: { setReminders($0) })) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: "bell.fill")
                        .font(.headline)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Reminders").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                        Text(remindersSubtitle).textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                    }
                }
                .foregroundStyle(Palette.onCanvas)
            }
            .tint(Palette.volt)
            .readableSystemControls()
            .disabled(reminders == nil)
            .padding(Space.m)
            .accessibilityIdentifier("water.goal.reminders")
            Rectangle().fill(Palette.canvasTrack).frame(height: 1).accessibilityHidden(true)
            // Stacks at accessibility sizes so the segmented control never runs off the card.
            let units = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                : AnyLayout(HStackLayout(spacing: Space.s))
            units {
                Image(systemName: "ruler")
                    .font(.headline)
                    .foregroundStyle(Palette.onCanvas)
                    .accessibilityHidden(true)
                Text("Units").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                Picker("Units", selection: $unit) {
                    ForEach(WaterUnit.allCases) { Text($0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .readableSystemControls()
                .accessibilityIdentifier("water.unit")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
        }
        .glassBackground(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .padding(.top, Space.xs)
    }

    private var remindersSubtitle: String {
        authorization == .denied ? "Notifications are off for FORM in Settings." : "A nudge every couple of hours."
    }

    // MARK: Actions

    /// The switch: a selection tick, and the permission prompt the first time it turns on.
    private func setReminders(_ on: Bool) {
        Haptics.selection()
        withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { remindersOn = on }
        guard on, authorization == .notDetermined else { return }
        Task {
            _ = await NotificationScheduler.requestAuthorization()
            authorization = await NotificationScheduler.authorization()
        }
    }

    private func change(_ up: Bool) {
        let next = WaterGoalSteps.stepped(goalMl, up: up, unit: unit)
        guard abs(next - goalMl) > 0.5 else { return }
        if WaterGoalSteps.isRound(next, unit: unit) { Haptics.press() } else { Haptics.selection() }
        withAnimation(Motion.resolve(Motion.number, reduceMotion: reduceMotion)) {
            goalMl = next
            isAutomatic = false
        }
    }

    /// The goal (0 = from body weight) and, when it changed, the hydration reminder.
    private func commit() {
        goalOverride = isAutomatic ? 0 : goalMl
        guard var settings = reminders,
              settings.rules.contains(where: { $0.kind == .hydration && $0.isEnabled != remindersOn }) else { return }
        for index in settings.rules.indices where settings.rules[index].kind == .hydration {
            settings.rules[index].isEnabled = remindersOn
        }
        let saved = settings
        try? ReminderSettingsStore.live.save(saved)
        Task { _ = await NotificationScheduler.reschedule(saved) }
        PlatformRouter.shared.actionQueued()
    }
}

/// The water goal grid in the person's unit, and the note for a value.
enum WaterGoalSteps {
    /// 1 to 5 L. In ounces the nearest 8 oz lines, 32 to 168 oz (about 0.95 to 5 L).
    static func range(_ unit: WaterUnit) -> ClosedRange<Double> { unit == .ml ? 1_000...5_000 : 32...168 }
    static func step(_ unit: WaterUnit) -> Double { unit == .ml ? 250 : 8 }

    /// The next grid value up or down, in ml, kept inside the range. A value off the grid (the
    /// suggested goal, or one set before) moves to the nearest grid line in that direction.
    static func stepped(_ ml: Double, up: Bool, unit: WaterUnit) -> Double {
        let step = step(unit), range = range(unit)
        let q = unit.fromMl(ml) / step
        let next = up ? ((q + 1e-6).rounded(.down) + 1) * step : ((q - 1e-6).rounded(.up) - 1) * step
        return unit.toMl(min(max(next, range.lowerBound), range.upperBound))
    }

    /// Whole litres, or every 32 oz.
    static func isRound(_ ml: Double, unit: WaterUnit) -> Bool {
        let value = Int(unit.fromMl(ml).rounded())
        return unit == .ml ? value % 1_000 == 0 : value % 32 == 0
    }

    /// "2.25" L (up to two decimals, so 250 ml steps show) or "64" oz.
    static func display(_ ml: Double, unit: WaterUnit) -> (value: String, unit: String) {
        guard unit == .ml else { return (unit.amount(ml), unit.symbol) }
        return ((ml / 1_000).formatted(.number.precision(.fractionLength(0...2))), "L")
    }

    /// One short note for the value. Amounts follow the person's unit.
    // Sources:
    // - EFSA Panel on Dietetic Products, Nutrition and Allergies. Scientific Opinion on Dietary
    //   Reference Values for water. EFSA Journal 2010;8(3):1459. Adequate total water intake
    //   2.0 L a day for women and 2.5 L for men; food gives about 20%, so drinks about 1.6 L and
    //   2.0 L. Needs rise with heat and physical activity.
    // - Hew-Butler T et al. Statement of the 3rd International Exercise-Associated Hyponatremia
    //   Consensus Development Conference. Clin J Sport Med 2015;25(4):303-320. The kidneys clear
    //   at most about 0.8 to 1.0 L of water an hour.
    static func note(forMl ml: Double, unit: WaterUnit) -> String {
        let women = unit.total(1_600), men = unit.total(2_000)
        switch ml {
        case ..<1_550:
            return "Below EFSA's adequate intake from drinks, about \(women) a day for women and \(men) for men."
        case ..<1_950:
            return "Meets EFSA's adequate intake from drinks for women, about \(women) a day. For men it's about \(men)."
        case ..<2_750:
            return "Covers EFSA's adequate intake from drinks for most adults, \(women) to \(men) a day."
        case ..<3_750:
            return "Above EFSA's adequate intake. Handy on hot days or training days, as sweat adds to what you need."
        default:
            return "A big goal. Spread it through the day, as your kidneys clear only about \(unit.total(1_000)) an hour."
        }
    }
}
