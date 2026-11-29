import SwiftUI
import FormCore

/// Publishes Training's next session and this week's counts for widgets and the weekly review,
/// and answers "start workout" requests from Siri, notifications and widgets.
/// Kept in one file so it can be removed cleanly if the platform router changes.
struct TrainingPlatformBridge: ViewModifier {
    let next: PlannedSession?
    let planned: Int
    let completed: Int
    let startRequested: @MainActor (String?) -> Void

    private struct Key: Equatable {
        let nextID: String?
        let minutes: Int?
        let planned: Int
        let completed: Int
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: Key(nextID: next?.id, minutes: next?.minutes, planned: planned, completed: completed), initial: true) { _, _ in
                publish()
            }
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                guard case .startWorkout(let id)? = request else { return }
                _ = PlatformRouter.shared.consumeRequest()
                startRequested(id)
            }
    }

    private func publish() {
        let router = PlatformRouter.shared
        router.nextWorkout = next.map {
            SnapshotWorkout(id: $0.id, name: $0.title, date: TrainingModel.date(of: $0.weekday), durationMinutes: $0.minutes)
        }
        router.weekWorkouts = PlatformRouter.WeekWorkouts(planned: planned, completed: completed)
    }
}
