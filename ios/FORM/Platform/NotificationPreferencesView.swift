import SwiftUI
import UIKit
import FormCore

/// Notification preferences in grouped panels: one row per reminder (symbol, name, time chip,
/// switch), quiet hours, a daily cap and lock-screen privacy. Times open in a bottom sheet.
/// Every change saves and reschedules. White surface, panel accent on every control (never the
/// canvas accent). Push this inside a NavigationStack.
struct NotificationPreferencesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var settings: ReminderSettings?
    @State private var authorization: NotificationAuthorization = .notDetermined
    @State private var editing: TimeTarget?

    /// Which time the picker sheet edits.
    enum TimeTarget: Identifiable, Hashable {
        case rule(String), quietStart, quietEnd
        var id: String {
            switch self {
            case .rule(let id): "rule.\(id)"
            case .quietStart: "quiet.start"
            case .quietEnd: "quiet.end"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                if let binding = Binding($settings) {
                    permissionSection
                    SmartNudgesSection()
                    remindersSection(binding)
                    quietSection(binding)
                    privacySection(binding)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
            .readableWidth()
        }
        .funFactFooter(.general)
        .background(Palette.surface.ignoresSafeArea())
        .tone(.panel)
        .tint(Palette.panelAccent)
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if settings == nil {
                let wake = model.profile?.wakeMinutes ?? 9 * 60, bed = model.profile?.bedtimeMinutes ?? 2 * 60
                settings = ReminderSettingsStore.live.load()?.addingMissingRules(wakeMinutes: wake, bedtimeMinutes: bed)
                    ?? .defaults(wakeMinutes: wake, bedtimeMinutes: bed)
            }
            authorization = await NotificationScheduler.authorization()
        }
        .onChange(of: settings) { old, new in
            guard let new, old != nil else { return }
            save(new)
        }
        .sheet(item: $editing) { target in
            if let binding = Binding($settings) {
                TimePickerSheet(title: title(for: target, in: binding.wrappedValue), symbol: symbol(for: target, in: binding.wrappedValue),
                                selection: timeBinding(target, binding))
                    .formSheet(detents: [.medium])
            }
        }
    }

    // MARK: Sections

    @ViewBuilder private var permissionSection: some View {
        switch authorization {
        case .notDetermined:
            PanelSection(footer: "Only the reminders you turn on.") {
                Button {
                    Haptics.tap()
                    Task { await requestPermission() }
                } label: {
                    SettingsRow(symbol: "bell.badge.fill", title: "Allow notifications") { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("reminders.allow")
            }
        case .denied:
            PanelSection(footer: "Notifications are off for FORM.") {
                Button {
                    Haptics.tap()
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: {
                    SettingsRow(symbol: "bell.slash.fill", title: "Open Settings") { Image(systemName: "arrow.up.forward") }
                }
                .buttonStyle(.plain)
            }
        case .allowed:
            EmptyView()
        }
    }

    private func remindersSection(_ settings: Binding<ReminderSettings>) -> some View {
        PanelSection(footer: "Water actions log a glass right from the notification.") {
            ForEach(settings.rules) { rule in
                reminderRow(rule)
            }
        }
    }

    private func reminderRow(_ rule: Binding<ReminderRule>) -> some View {
        let value = rule.wrappedValue
        let ruleID = value.id
        var edit: (@MainActor () -> Void)? = nil
        if value.fixedTime != nil {
            edit = { editing = .rule(ruleID) }
        }
        return ReminderRow(identifier: "reminders.\(ruleID)",
                           symbol: Self.symbol(for: value.kind),
                           title: title(for: value),
                           time: timeText(value),
                           isOn: rule.isEnabled,
                           editTime: edit)
            .onChange(of: value.isEnabled) { _, on in
                guard on, authorization == .notDetermined else { return }
                Task { await requestPermission() }
            }
    }

    private func quietSection(_ settings: Binding<ReminderSettings>) -> some View {
        let quiet = settings.wrappedValue.policy.quietHours
        return PanelSection(title: "Quiet time", footer: "Meal and water nudges in quiet hours are skipped. Others wait until it ends.") {
            SettingsRow(symbol: "moon.fill", title: "Quiet hours") {
                Toggle("Quiet hours", isOn: settings.policy.quietHours.isEnabled).labelsHidden()
                    .onChange(of: quiet.isEnabled) { Haptics.selection() }
            }
            if quiet.isEnabled {
                TimeRow(symbol: "moon.zzz.fill", title: "From", time: quiet.start.asDate) { editing = .quietStart }
                TimeRow(symbol: "sunrise.fill", title: "Until", time: quiet.end.asDate) { editing = .quietEnd }
            }
            SettingsRow(symbol: "bell.badge.fill", title: "Most per day") {
                HStack(spacing: Space.xs) {
                    Text("\(settings.wrappedValue.policy.dailyCap)")
                        .textStyle(.headline)
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Stepper("Most reminders per day", value: settings.policy.dailyCap, in: 1...12).labelsHidden()
                        .stepperFeedback(settings.policy.dailyCap.wrappedValue)
                }
            }
        }
    }

    private func privacySection(_ settings: Binding<ReminderSettings>) -> some View {
        PanelSection(title: "Privacy", footer: "Off hides meal names and numbers on the Lock Screen and in widgets.") {
            SettingsRow(symbol: "lock.fill", title: "Details when locked") {
                Toggle("Details when locked", isOn: settings.policy.showsDetailOnLockScreen)
                    .labelsHidden()
                    .accessibilityIdentifier("reminders.lockScreenDetail")
                    .onChange(of: settings.wrappedValue.policy.showsDetailOnLockScreen) { Haptics.selection() }
            }
        }
    }

    // MARK: Helpers

    static func symbol(for kind: ReminderKind) -> String {
        switch kind {
        case .meal: "fork.knife"
        case .prep: "frying.pan.fill"
        case .hydration: "drop.fill"
        case .workout: "figure.strengthtraining.traditional"
        case .grocery: "cart.fill"
        case .weighIn: "scalemass.fill"
        case .sleep: "moon.zzz.fill"
        case .expiry: "calendar.badge.exclamationmark"
        case .weeklyReport: "chart.bar.fill"
        case .appointment: "calendar"
        case .move: "figure.walk"
        case .streak: "flame.fill"
        }
    }

    private func title(for rule: ReminderRule) -> String {
        switch rule.id {
        case "meal.first": "First meal"
        case "meal.second": "Second meal"
        case "meal.third": "Third meal"
        default: rule.detail.map { "\(rule.kind.title), \($0)" } ?? rule.kind.title
        }
    }

    private func timeText(_ rule: ReminderRule) -> String? {
        if let t = rule.fixedTime { return t.asDate.formatted(date: .omitted, time: .shortened) }
        if case .interval(let every, _, _) = rule.schedule {
            return every % 60 == 0 ? "Every \(every / 60) h" : "Every \(every) min"
        }
        return nil
    }

    private func title(for target: TimeTarget, in settings: ReminderSettings) -> String {
        switch target {
        case .rule(let id): settings.rules.first { $0.id == id }.map(title(for:)) ?? "Time"
        case .quietStart: "Quiet from"
        case .quietEnd: "Quiet until"
        }
    }

    private func symbol(for target: TimeTarget, in settings: ReminderSettings) -> String {
        switch target {
        case .rule(let id): settings.rules.first { $0.id == id }.map { Self.symbol(for: $0.kind) } ?? "clock"
        case .quietStart: "moon.zzz.fill"
        case .quietEnd: "sunrise.fill"
        }
    }

    private func timeBinding(_ target: TimeTarget, _ settings: Binding<ReminderSettings>) -> Binding<Date> {
        switch target {
        case .quietStart: return settings.policy.quietHours.start.asDate
        case .quietEnd: return settings.policy.quietHours.end.asDate
        case .rule(let id):
            guard let index = settings.wrappedValue.rules.firstIndex(where: { $0.id == id }) else { return .constant(.now) }
            return settings.rules[index].fixedTimeDate
        }
    }

    private func requestPermission() async {
        _ = await NotificationScheduler.requestAuthorization()
        authorization = await NotificationScheduler.authorization()
        if let settings { save(settings) }
    }

    private func save(_ settings: ReminderSettings) {
        try? ReminderSettingsStore.live.save(settings)
        Task { await NotificationScheduler.reschedule(settings) }
        // Lock-screen privacy also changes what widgets show.
        PlatformRouter.shared.actionQueued()
    }
}

// MARK: - Smart nudges

/// The master switch and one switch per smart nudge. Changes plan the nudges again at once.
private struct SmartNudgesSection: View {
    @AppStorage(SmartNudgeScheduler.enabledKey) private var isOn = true
    @State private var kinds = SmartNudgeScheduler.enabledKinds

    var body: some View {
        PanelSection(title: "Smart nudges",
                     footer: "Worked out from your own day and your usual one. Goal nudges repeat every 90 minutes or so until the goal is met. The rest are at most 4 a day. Never in quiet hours, never while FORM is open, and only while they still apply.") {
            ReminderRow(identifier: "smart.toggle", symbol: "sparkles", title: "Smart nudges", time: nil,
                        isOn: $isOn.animation(Motion.tap), editTime: nil)
            if isOn {
                ForEach(SmartNudgeKind.allCases, id: \.self) { kind in
                    VStack(alignment: .leading, spacing: 0) {
                        ReminderRow(identifier: "smart.\(kind.rawValue)", symbol: Self.symbol(kind), title: kind.title,
                                    time: Self.when(kind), isOn: binding(kind), editTime: nil)
                        Text(kind.summary)
                            .textStyle(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.bottom, Space.s)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .onChange(of: isOn) { SmartNudgeScheduler.replanSoon() }
    }

    private func binding(_ kind: SmartNudgeKind) -> Binding<Bool> {
        Binding(get: { kinds.contains(kind) }, set: { on in
            SmartNudgeScheduler.setKind(kind, on: on)
            kinds = SmartNudgeScheduler.enabledKinds
            SmartNudgeScheduler.replanSoon()
        })
    }

    static func symbol(_ kind: SmartNudgeKind) -> String {
        switch kind {
        case .sleepRecap: "sunrise.fill"
        case .bedtime: "moon.stars.fill"
        case .waterPace: "drop.fill"
        case .stepsPace: "figure.walk"
        case .protein: "fork.knife"
        case .usualPace: "chart.line.uptrend.xyaxis"
        case .streakRisk: "flame.fill"
        case .afterActivity: "drop.circle.fill"
        case .celebration: "star.fill"
        case .weeklyRecap: "calendar"
        case .mealGap: "clock.badge.questionmark"
        case .weightMilestone: "scalemass.fill"
        }
    }

    static func when(_ kind: SmartNudgeKind) -> String {
        switch kind {
        case .sleepRecap: "After waking"
        case .bedtime: "Before bed"
        case .waterPace: "Until met"
        case .stepsPace: "From 6 PM"
        case .protein: "From 7 PM"
        case .usualPace: "Daytime"
        case .streakRisk: "From 6 PM"
        case .afterActivity: "After a workout"
        case .celebration: "When it happens"
        case .weeklyRecap: "Sunday 7 PM"
        case .mealGap: "After usual meal"
        case .weightMilestone: "Morning"
        }
    }
}

// MARK: - Rows

/// A grouped panel with an optional footnote under it.
private struct PanelSection<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            GroupedPanel(title) { content }
            if let footer {
                Text(footer).textStyle(.footnote).foregroundStyle(Palette.inkSecondary).padding(.horizontal, Space.s)
            }
        }
    }
}

/// A reminder: symbol, name, its time as a tappable chip, and the switch.
private struct ReminderRow: View {
    let identifier: String
    let symbol: String
    let title: String
    let time: String?
    @Binding var isOn: Bool
    let editTime: (@MainActor () -> Void)?

    var body: some View {
        SettingsRow(symbol: symbol, title: title) {
            HStack(spacing: Space.xs) {
                if isOn, let time {
                    if let editTime {
                        Button {
                            Haptics.tap()
                            editTime()
                        } label: {
                            Text(time)
                                .textStyle(.headline)
                                .monospacedDigit()
                                .foregroundStyle(Palette.panelAccent)
                                .padding(.horizontal, Space.s)
                                .frame(minHeight: Size.minTouch)
                                .background(Capsule().fill(Palette.elevated))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(title) time, \(time)")
                        .accessibilityHint("Change the time")
                    } else {
                        Text(time).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
                Toggle(title, isOn: $isOn.animation(Motion.tap))
                    .labelsHidden()
                    .accessibilityIdentifier(identifier)
            }
        }
        .onChange(of: isOn) { Haptics.selection() }
    }
}

private struct TimeRow: View {
    let symbol: String
    let title: String
    let time: Date
    let edit: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            edit()
        } label: {
            SettingsRow(symbol: symbol, title: title) {
                Text(time.formatted(date: .omitted, time: .shortened))
                    .textStyle(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Palette.panelAccent)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change the time")
    }
}

/// Bottom sheet with a wheel time picker.
private struct TimePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let symbol: String
    @Binding var selection: Date

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.m) {
                SymbolTile(symbol: symbol, size: 48)
                DatePicker(title, selection: $selection, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .accessibilityIdentifier("reminders.timePicker")
            }
            .padding(Space.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.press()
                        dismiss()
                    }
                        .accessibilityIdentifier("reminders.timeDone")
                }
            }
        }
        // No extra selection haptic: the wheel already ticks on every step.
    }
}

// Key-path bindings for pickers (no capturing closures).
extension ReminderTime {
    /// Today at this wall-clock time, for `DatePicker`.
    var asDate: Date {
        get { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
        set {
            let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            self = ReminderTime(hour: c.hour ?? 0, minute: c.minute ?? 0)
        }
    }
}

extension ReminderRule {
    /// The time of a daily or weekly rule; nil for interval and one-off rules.
    var fixedTime: ReminderTime? {
        switch schedule {
        case .daily(let t), .weekly(_, let t): t
        case .interval, .once: nil
        }
    }

    var fixedTimeDate: Date {
        get { fixedTime?.asDate ?? .now }
        set {
            var t = fixedTime ?? ReminderTime(hour: 9)
            t.asDate = newValue
            switch schedule {
            case .daily: schedule = .daily(t)
            case .weekly(let days, _): schedule = .weekly(weekdays: days, time: t)
            case .interval, .once: break
            }
        }
    }
}
