import SwiftUI
import FormCore

/// Pick the nudges first; iOS asks for notification permission only after a tap on Turn on.
struct RemindersStep: View {
    @Bindable var store: OnboardingStore
    let isDemo: Bool
    @State private var working = false

    private let options: [(kind: ReminderKind, title: String, detail: String)] = [
        (.meal, "Meals", "Three gentle check-ins a day"),
        (.hydration, "Water", "A sip every couple of hours"),
        (.weighIn, "Weigh-in", "Same time each morning"),
        (.sleep, "Wind down", "Half an hour before bed"),
    ]

    var body: some View {
        OnboardingScaffold(store: store, scene: "onboard-reminders", title: "Gentle nudges",
                           subtitle: "Change times later in You, Reminders. Quiet while you sleep.",
                           cta: store.reminders.isEmpty ? "Continue" : "Turn on",
                           isBusy: working,
                           secondary: skip,
                           onContinue: turnOn) {
            VStack(spacing: Space.xs) {
                ForEach(options, id: \.kind) { option in
                    ChoiceRow(title: option.title, detail: option.detail, isSelected: store.reminders.contains(option.kind)) {
                        if store.reminders.contains(option.kind) {
                            store.reminders.remove(option.kind)
                        } else {
                            store.reminders.insert(option.kind)
                        }
                    }
                    .accessibilityIdentifier("onboarding.reminder.\(option.kind.rawValue)")
                }
            }
        }
    }

    private var skip: (title: LocalizedStringKey, action: @MainActor () -> Void)? {
        if store.reminders.isEmpty { return nil }
        return (title: "Not now", action: { store.reminders = []; store.advance() })
    }

    private func turnOn() {
        guard !isDemo, !store.reminders.isEmpty else { store.advance(); return }
        working = true
        let kinds = store.reminders
        var settings = ReminderSettings.defaults(wakeMinutes: store.draft.wakeMinutes, bedtimeMinutes: store.draft.bedtimeMinutes)
        for i in settings.rules.indices { settings.rules[i].isEnabled = kinds.contains(settings.rules[i].kind) }
        let chosen = settings
        Task {
            if await NotificationScheduler.requestAuthorization() {
                try? ReminderSettingsStore.live.save(chosen)
                _ = await NotificationScheduler.reschedule(chosen)
            }
            working = false
            store.advance()
        }
    }
}
