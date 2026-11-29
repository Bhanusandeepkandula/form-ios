import SwiftUI
import UIKit
import FormCore

/// Notification preferences: which reminders, when, quiet hours, a daily cap and lock-screen
/// privacy. Every change saves and reschedules. Push this inside a NavigationStack.
struct NotificationPreferencesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var settings: ReminderSettings?
    @State private var authorization: NotificationAuthorization = .notDetermined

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
    }

    // MARK: Sections

    @ViewBuilder private var permissionSection: some View {
        switch authorization {
        case .notDetermined:
            Section {
                Button("Allow notifications") { Task { await requestPermission() } }
                    .accessibilityIdentifier("reminders.allow")
            } footer: {
                Text("FORM only sends the reminders you turn on below.")
            }
        case .denied:
            Section {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            } footer: {
                Text("Notifications are off for FORM. Turn them on in Settings to get reminders.")
            }
        case .allowed:
            EmptyView()
        }
    }

    private func remindersSection(_ settings: Binding<ReminderSettings>) -> some View {
        Section("Reminders") {
            ForEach(settings.rules) { $rule in
                Toggle(title(for: rule), isOn: $rule.isEnabled)
                    .accessibilityIdentifier("reminders.\(rule.id)")
                    .onChange(of: rule.isEnabled) { _, on in
                        if on, authorization == .notDetermined { Task { await requestPermission() } }
                    }
                if rule.isEnabled {
                    if rule.fixedTime != nil {
                        DatePicker("Time", selection: $rule.fixedTimeDate, displayedComponents: .hourAndMinute)
                    } else if case .interval(let every, _, _) = rule.schedule {
                        LabeledContent("Repeats", value: every % 60 == 0 ? "Every \(every / 60) h" : "Every \(every) min")
                    }
                }
            }
        }
    }

    private func quietSection(_ settings: Binding<ReminderSettings>) -> some View {
        Section {
            Toggle("Quiet hours", isOn: settings.policy.quietHours.isEnabled)
            if settings.wrappedValue.policy.quietHours.isEnabled {
                DatePicker("From", selection: settings.policy.quietHours.start.asDate, displayedComponents: .hourAndMinute)
                DatePicker("Until", selection: settings.policy.quietHours.end.asDate, displayedComponents: .hourAndMinute)
            }
            Stepper("At most \(settings.wrappedValue.policy.dailyCap) a day", value: settings.policy.dailyCap, in: 1...12)
        } header: {
            Text("Quiet hours and frequency")
        } footer: {
            Text("Meal and water reminders that land in quiet hours are dropped. Others wait until quiet hours end.")
        }
    }

    private func privacySection(_ settings: Binding<ReminderSettings>) -> some View {
        Section {
            Toggle("Show details on the Lock Screen", isOn: settings.policy.showsDetailOnLockScreen)
                .accessibilityIdentifier("reminders.lockScreenDetail")
        } header: {
            Text("Privacy")
        } footer: {
            Text("Off keeps meal names, weights and numbers out of notifications, and hides widget numbers while your iPhone is locked.")
        }
    }

    // MARK: Helpers

    private func title(for rule: ReminderRule) -> String {
        switch rule.id {
        case "meal.first": "First meal"
        case "meal.second": "Second meal"
        case "meal.third": "Third meal"
        default: rule.detail.map { "\(rule.kind.title), \($0)" } ?? rule.kind.title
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
