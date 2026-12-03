import Foundation
import Observation
import FormCore

/// Where widgets, notifications, Siri and deep links want the app to go. The shell observes
/// `destination` and `request`, acts on them, then calls `consume…()`.
@MainActor
@Observable
final class PlatformRouter {
    static let shared = PlatformRouter()

    /// Raw values are the names `MainTabView.route` maps onto tabs and Today's pages.
    enum Destination: String, Sendable {
        case today, nutrition, training, journey, coach, sleep, recipes, overview, water
    }

    enum Request: Equatable, Sendable {
        case startWorkout(id: String?)
        case mealPrep
        case weighIn
        case weeklyReview
        case notificationSettings
        case water
        /// Today's Sleep page.
        case sleep
        /// Today's Steps page, starting a walk (move nudge, Control Center).
        case startWalk
        /// Today's Food page with Log food open (Siri, Shortcuts).
        case logFood
    }

    private(set) var destination: Destination?
    private(set) var request: Request?
    /// Bumped whenever an action is queued while the app runs, so `PlatformHost` drains it.
    private(set) var queuedActionCount = 0
    /// Set by Training when a session is planned, read by the widget snapshot writer.
    var nextWorkout: SnapshotWorkout?
    /// Set by Training: this week's planned and completed sessions, read by the weekly review.
    /// nil until Training reports it, so the review shows no workout numbers rather than zero.
    var weekWorkouts: WeekWorkouts?

    struct WeekWorkouts: Equatable, Sendable {
        var planned: Int
        var completed: Int
    }

    init() {}

    func open(_ destination: Destination, request: Request? = nil) {
        self.destination = destination
        self.request = request
    }

    func consumeDestination() -> Destination? {
        defer { destination = nil }
        return destination
    }

    func consumeRequest() -> Request? {
        defer { request = nil }
        return request
    }

    func actionQueued() { queuedActionCount += 1 }

    /// Handles `formcoach://…` links. Returns false for anything else.
    @discardableResult
    func handle(url: URL) -> Bool {
        guard url.scheme == FormLink.scheme, let host = url.host() else { return false }
        let path = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "today":
            switch path.first {
            case "water": open(.today, request: .water)
            case "sleep": open(.today, request: .sleep)
            case "walk": open(.today, request: .startWalk)
            case "log-food": open(.today, request: .logFood)
            default: open(.today)
            }
        case "nutrition": open(.nutrition, request: path.first == "prep" ? .mealPrep : nil)
        case "training": open(.training)
        case "journey":
            switch path.first {
            case "weigh-in": open(.journey, request: .weighIn)
            case "review": open(.journey, request: .weeklyReview)
            default: open(.journey)
            }
        case "coach": open(.coach)
        case "recipes": open(.recipes)
        case "overview": open(.overview)
        default: return false
        }
        return true
    }
}
