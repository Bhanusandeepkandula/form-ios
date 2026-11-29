import SwiftUI
import UserNotifications

struct ConnectStep: View {
    @Bindable var store: OnboardingStore
    let isDemo: Bool
    @Environment(AppModel.self) private var model
    @State private var requesting = false

    private let reads: [(String, String)] = [
        ("scalemass", "Weight, height, body fat"),
        ("figure.walk", "Steps, distance, workouts"),
        ("bed.double", "Sleep, including ShutEye"),
        ("heart", "Heart rate and HRV"),
    ]

    private var secondaryAction: (title: LocalizedStringKey, action: @MainActor () -> Void)? {
        if isDemo { return nil }
        return (title: "Not Now", action: { store.advance() })
    }

    var body: some View {
        OnboardingScaffold(store: store, title: "Connect Apple Health",
                           subtitle: "Optional. Choose each type next.",
                           cta: isDemo ? "Continue" : "Connect",
                           secondary: secondaryAction,
                           onContinue: connect) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(reads.enumerated()), id: \.offset) { i, item in
                    if i > 0 { Divider().overlay(Palette.hairline) }
                    Label {
                        Text(item.1).textStyle(.body).foregroundStyle(Palette.ink)
                    } icon: {
                        Image(systemName: item.0).foregroundStyle(Palette.accent).frame(width: 28)
                    }
                    .frame(minHeight: 52, alignment: .leading)
                }
            }
            .padding(.horizontal, Space.m)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.surface))

            Notice(text: "Stays on this iPhone.",
                   systemImage: "lock")
            if requesting { ProgressView() }
        }
    }

    private func connect() {
        guard !isDemo else { store.advance(); return }
        requesting = true
        Task {
            // Whatever the user picks, FORM continues: denial looks the same as "no data".
            try? await model.health.requestAuthorization()
            store.draft.healthKitRequested = true
            requesting = false
            store.advance()
        }
    }
}

struct StartStep: View {
    @Bindable var store: OnboardingStore
    let onFinish: @MainActor () -> Void
    @State private var choice: Choice = .today
    @State private var remindError = false

    enum Choice { case today, planned }

    private var plannedDate: Date? {
        guard let d = store.draft.startDate, d > .now else { return nil }
        return d
    }

    var body: some View {
        OnboardingScaffold(store: store, title: "When do we start?",
                                                      cta: choice == .today ? "Start Today" : "Remind Me That Morning",
                           onContinue: finish) {
            VStack(spacing: Space.xs) {
                ChoiceRow(title: "Today", detail: nil,
                          isSelected: choice == .today) { choice = .today }
                    .accessibilityIdentifier("onboarding.start.today")
                if let plannedDate {
                    ChoiceRow(title: plannedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                              detail: "Reminder at 9:30 AM",
                              isSelected: choice == .planned) { choice = .planned }
                }
                if remindError {
                    Notice(text: "Notifications are off. Your plan is saved.")
                }
            }
        }
        .onAppear {
            if store.draft.startDate == nil {
                store.draft.startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30))
            }
        }
    }

    private func finish() {
        guard choice == .planned, let date = plannedDate else {
            store.draft.startDate = .now
            onFinish()
            return
        }
        Task {
            // Contextual permission: asked only because the user just chose a date.
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            if granted {
                var parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
                parts.hour = 9; parts.minute = 30
                let content = UNMutableNotificationContent()
                content.title = "Day one"
                content.body = "Your FORM plan starts today."
                let request = UNNotificationRequest(identifier: "form.start", content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                try? await center.add(request)
                onFinish()
            } else {
                remindError = true
                try? await Task.sleep(for: .seconds(1.5))
                onFinish()
            }
        }
    }
}
