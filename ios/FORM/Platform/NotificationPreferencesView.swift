import SwiftUI
import UIKit
import FormCore

/// Notification preferences: one row per reminder (symbol, name, time, switch), quiet hours, a
/// daily cap and lock-screen privacy. Times open in a bottom sheet. Every change saves and
/// reschedules. Push this inside a NavigationStack.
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
        Form {
            if let binding = Binding($settings) {
                permissionSection
                remindersSection(binding)
                quietSection(binding)
                privacySection(binding)
            } else {
                ProgressView()
            }
        }
        .tone(.panel)
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if settings == nil {
                settings = ReminderSettingsStore.live.load()
                    ?? .defaults(wakeMinutes: model.profile?.wakeMinutes ?? 9 * 60, bedtimeMinutes: model.profile?.bedtimeMinutes ?? 2 * 60)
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
            Section {
                Button { Task { await requestPermission() } } label: {
                    PreferenceLabel(symbol: "bell.badge.fill", title: "Allow notifications")
                }
                .accessibilityIdentifier("reminders.allow")
            } footer: {
                Text("Only the reminders you turn on.")
            }
        case .denied:
            Section {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: {
                    PreferenceLabel(symbol: "bell.slash.fill", title: "Open Settings", tint: Palette.attention)
                }
            } footer: {
                Text("Notifications are off for FORM.")
            }
        case .allowed:
            EmptyView()
        }
    }

    private func remindersSection(_ settings: Binding<ReminderSettings>) -> some View {
        Section("Reminders") {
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
        return Section {
            Toggle(isOn: settings.policy.quietHours.isEnabled) {
                PreferenceLabel(symbol: "moon.fill", title: "Quiet hours")
            }
            if quiet.isEnabled {
                TimeRow(symbol: "moon.zzz.fill", title: "From", time: quiet.start.asDate) { editing = .quietStart }
                TimeRow(symbol: "sunrise.fill", title: "Until", time: quiet.end.asDate) { editing = .quietEnd }
            }
            Stepper(value: settings.policy.dailyCap, in: 1...12) {
                PreferenceLabel(symbol: "bell.badge.fill", title: "Daily limit",
                                value: "\(settings.wrappedValue.policy.dailyCap)")
            }
        } footer: {
            Text("Meals and water in quiet hours are dropped. Others wait.")
        }
    }

    private func privacySection(_ settings: Binding<ReminderSettings>) -> some View {
        Section {
            Toggle(isOn: settings.policy.showsDetailOnLockScreen) {
                PreferenceLabel(symbol: "lock.fill", title: "Details when locked")
            }
            .accessibilityIdentifier("reminders.lockScreenDetail")
        } footer: {
            Text("Off hides meal names and numbers on the Lock Screen and in widgets.")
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

// MARK: - Rows

/// Symbol tile, title, optional trailing value. Used as a Toggle or Stepper label.
private struct PreferenceLabel: View {
    let symbol: String
    let title: String
    var value: String? = nil
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, tint: tint, size: 32)
            Text(title).textStyle(.body).foregroundStyle(Palette.ink)
            if let value {
                Spacer(minLength: Space.xs)
                Text(value).textStyle(.numeralMedium).foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
            }
        }
        .frame(minHeight: Size.minTouch)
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
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, tint: isOn ? nil : Palette.inkTertiary, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.body).foregroundStyle(Palette.ink)
                if isOn, let time, editTime == nil {
                    Text(time).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
            Spacer(minLength: Space.xs)
            if isOn, let time, let editTime {
                Button(action: editTime) {
                    Text(time)
                        .textStyle(TextStyle(textStyle: .subheadline, weight: .semibold, design: .rounded, monospacedDigits: true))
                        .foregroundStyle(Palette.panelAccent)
                        .padding(.horizontal, Space.s)
                        .frame(minHeight: Size.minTouch)
                        .background(Capsule().fill(Palette.elevated))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) time, \(time)")
                .accessibilityHint("Change the time")
            }
            Toggle(title, isOn: $isOn.animation(Motion.tap))
                .labelsHidden()
                .tint(Palette.panelAccent)
                .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: Size.minTouch)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

private struct TimeRow: View {
    let symbol: String
    let title: String
    let time: Date
    let edit: @MainActor () -> Void

    var body: some View {
        Button(action: edit) {
            HStack(spacing: Space.s) {
                SymbolTile(symbol: symbol, size: 32)
                Text(title).textStyle(.body).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.xs)
                Text(time.formatted(date: .omitted, time: .shortened))
                    .textStyle(TextStyle(textStyle: .subheadline, weight: .semibold, design: .rounded, monospacedDigits: true))
                    .foregroundStyle(Palette.panelAccent)
            }
            .frame(minHeight: Size.minTouch)
            .contentShape(Rectangle())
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
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("reminders.timeDone")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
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
