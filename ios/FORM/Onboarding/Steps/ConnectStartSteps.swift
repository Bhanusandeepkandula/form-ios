import SwiftUI
import UserNotifications

struct ConnectStep: View {
    @Bindable var store: OnboardingStore
    let isDemo: Bool
    @Environment(AppModel.self) private var model
    @State private var requesting = false

    private let reads: [(String, String)] = [
        ("scalemass", "weight, height, body fat"),
        ("figure.walk", "steps, distance, workouts"),
        ("bed.double", "sleep — including from ShutEye if it shares to Health"),
        ("heart", "heart rate, resting HR, HRV"),
    ]

    private var secondaryAction: (title: String, action: @MainActor () -> Void)? {
        if isDemo { return nil }
        return (title: "not now", action: { store.advance() })
    }

    var body: some View {
        OnboardingScaffold(store: store, title: "connect apple health.",
                           subtitle: "optional. you choose each type on the next screen, and can change it any time in Settings.",
                           cta: isDemo ? "continue" : "connect",
                           secondary: secondaryAction,
                           onContinue: connect) {
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(reads, id: \.0) { symbol, text in
                    Label {
                        Text(text).textStyle(.headline)
                    } icon: {
                        Image(systemName: symbol).font(.title3).frame(width: 32)
                    }
                    .foregroundStyle(Palette.onHero)
                }
                Text("health data stays on this iPhone. nothing is shared with the AI coach unless you turn that on separately.")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.onHeroSecondary)
                    .padding(.top, Space.xs)
                if requesting { ProgressView().tint(Palette.onHero) }
            }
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
        OnboardingScaffold(store: store, title: "when do we start?",
                           subtitle: "starting is the habit. the rest is adjustments.",
                           cta: choice == .today ? "start today" : "remind me that morning",
                           onContinue: finish) {
            VStack(spacing: Space.xs) {
                ChoiceRow(title: "today", detail: "log what you've eaten so far, or start fresh tomorrow morning",
                          isSelected: choice == .today) { choice = .today }
                    .accessibilityIdentifier("onboarding.start.today")
                if let plannedDate {
                    ChoiceRow(title: plannedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                              detail: "your planned start — we'll remind you at 9:30 am",
                              isSelected: choice == .planned) { choice = .planned }
                }
                if remindError {
                    Text("notifications are off, so no reminder — your plan is still saved.")
                        .textStyle(.callout)
                        .foregroundStyle(Palette.onHeroSecondary)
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
                content.title = "day one."
                content.body = "your FORM plan starts today."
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
