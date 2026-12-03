import AppIntents
import Foundation
import FormCore

// App-only intents and the App Shortcuts Siri offers without setup.

enum WeightUnitOption: String, AppEnum {
    case kilograms, pounds

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Unit" }
    static var caseDisplayRepresentations: [WeightUnitOption: DisplayRepresentation] {
        [.kilograms: "kg", .pounds: "lb"]
    }
}

struct LogWeightIntent: AppIntent {
    static var title: LocalizedStringResource { "Log weight" }
    static var description: IntentDescription {
        IntentDescription("Adds a weigh-in. Your plan follows the 7-day average, not one day.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Weight")
    var value: Double

    @Parameter(title: "Unit", default: .kilograms)
    var unit: WeightUnitOption

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$value) \(\.$unit)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let kg = unit == .kilograms ? value : Units.kilograms(pounds: value)
        guard (30...350).contains(kg) else {
            return .result(dialog: "That doesn't look like a weigh-in, so nothing was logged.")
        }
        let rounded = (kg * 10).rounded() / 10
        PendingActionStore.shared.enqueue(SnapshotPendingAction(kind: .logWeight(kg: rounded, date: .now), createdAt: .now, origin: "siri"))
        PlatformActionBridge.notify()
        let shown = unit == .kilograms ? rounded : (Units.pounds(kilograms: rounded) * 10).rounded() / 10
        let text = shown.formatted(.number.precision(.fractionLength(1)))
        return .result(dialog: "Logged \(text) \(unit == .kilograms ? "kg" : "lb").")
    }
}

struct StartWorkoutIntent: AppIntent {
    static var title: LocalizedStringResource { "Start workout" }
    static var description: IntentDescription { IntentDescription("Opens FORM and starts today's session.") }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        PlatformRouter.shared.open(.training, request: .startWorkout(id: nil))
        return .result()
    }
}

struct ShowTodayIntent: AppIntent {
    static var title: LocalizedStringResource { "Show today" }
    static var description: IntentDescription { IntentDescription("Opens FORM on today's plan.") }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        PlatformRouter.shared.open(.today)
        return .result()
    }
}

struct FORMShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogFoodIntent(),
                    phrases: ["Log food in \(.applicationName)", "Log a meal in \(.applicationName)"],
                    shortTitle: "Log food", systemImageName: "fork.knife")
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["Log my weight in \(.applicationName)", "Add a weigh-in to \(.applicationName)"],
                    shortTitle: "Log weight", systemImageName: "scalemass")
        AppShortcut(intent: LogMealSkippedIntent(),
                    phrases: ["Skip my next meal in \(.applicationName)", "I'm skipping a meal in \(.applicationName)"],
                    shortTitle: "Skip next meal", systemImageName: "forward")
        AppShortcut(intent: StartWorkoutIntent(),
                    phrases: ["Start my workout in \(.applicationName)", "Start a \(.applicationName) workout"],
                    shortTitle: "Start workout", systemImageName: "figure.strengthtraining.traditional")
        AppShortcut(intent: AddWaterIntent(),
                    phrases: ["Add water in \(.applicationName)", "Log a glass of water in \(.applicationName)"],
                    shortTitle: "Add water", systemImageName: "drop.fill")
        AppShortcut(intent: StartWalkIntent(),
                    phrases: ["Start a walk in \(.applicationName)", "Go for a walk with \(.applicationName)"],
                    shortTitle: "Start walk", systemImageName: "figure.walk")
        AppShortcut(intent: ShowTodayIntent(),
                    phrases: ["Show today in \(.applicationName)", "What's my plan in \(.applicationName)"],
                    shortTitle: "Today", systemImageName: "sun.max")
    }
}
