import SwiftUI

/// Permission priming: what FORM reads and why, before the system sheet. Skipping is fine.
struct HealthStep: View {
    @Bindable var store: OnboardingStore
    let isDemo: Bool
    @State private var requesting = false

    private let reads: [(symbol: String, text: String)] = [
        ("figure.walk", "Steps, workouts and active energy"),
        ("bed.double", "Sleep, from your Watch or apps like ShutEye"),
        ("scalemass", "Height, weight and body fat"),
        ("heart", "Heart rate and HRV for recovery"),
    ]

    var body: some View {
        OnboardingScaffold(store: store, scene: "onboard-health", title: "Connect Apple Health",
                           subtitle: "FORM fills in your details and reads your day. It stays on this iPhone.",
                           cta: isDemo ? "Continue" : "Connect",
                           isBusy: requesting,
                           secondary: notNow,
                           onContinue: connect) {
            OnboardingCard {
                ForEach(reads, id: \.text) { item in
                    Label(item.text, systemImage: item.symbol)
                        .textStyle(.body)
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: Size.choiceRow, alignment: .leading)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var notNow: (title: LocalizedStringKey, action: @MainActor () -> Void)? {
        if isDemo { return nil }
        return (title: "Not now", action: { store.advance() })
    }

    private func connect() {
        guard !isDemo else { store.advance(); return }
        requesting = true
        Task {
            // Whatever the person picks, FORM continues: denial looks the same as "no data".
            await HealthConnect.authorize()
            store.apply(await HealthConnect.prefill())
            store.draft.healthKitRequested = true
            requesting = false
            store.advance()
        }
    }
}
