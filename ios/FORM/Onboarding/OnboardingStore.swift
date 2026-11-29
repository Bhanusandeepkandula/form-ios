import Foundation
import Observation
import FormCore

/// Seven screens, one decision each (onboarding-generator skill).
enum OnboardingPhase: Int, CaseIterable, Comparable {
    case welcome, health, body, goal, reminders, theme, reveal

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// Steps that show the capsule progress header.
    static let questionSteps: [OnboardingPhase] = [.health, .body, .goal, .reminders, .theme]
}

/// Business state for onboarding. Plain object, no navigation or view types inside.
@MainActor
@Observable
final class OnboardingStore {
    var phase: OnboardingPhase = .welcome
    /// +1 forward, −1 back, drives the push direction of the step transition.
    private(set) var direction = 1
    var draft = Profile()
    var heightFeet = 6
    var heightInches = 0.0
    var weightText = ""
    var ageText = ""
    /// Reminder kinds to switch on. Asked for permission only when the person taps Continue.
    var reminders: Set<ReminderKind> = [.meal, .hydration]
    /// Applied when onboarding finishes, so the root view's theme `.id` cannot reset this flow.
    var theme: ThemeID = .current
    private(set) var startedAt: Date?
    private(set) var valueMomentAt: Date?

    var plan: EnergyPlan { EnergyPlanner.make(draft.planInput) }

    var stepIndex: Int? { OnboardingPhase.questionSteps.firstIndex(of: phase) }

    /// Whether the primary button is enabled. Optional questions never block.
    var canContinue: Bool {
        switch phase {
        case .body: draft.ageYears != nil && draft.heightCm != nil && draft.weightKg != nil && draft.activity != nil
        default: true
        }
    }

    func begin() {
        if startedAt == nil { startedAt = .now }
        advance()
    }

    func advance() {
        guard let next = OnboardingPhase(rawValue: phase.rawValue + 1) else { return }
        direction = 1
        phase = next
        if next == .reveal, valueMomentAt == nil { valueMomentAt = .now }
    }

    func back() {
        guard phase > .welcome, let previous = OnboardingPhase(rawValue: phase.rawValue - 1) else { return }
        direction = -1
        phase = previous
    }

    // MARK: - Field parsing (unknown stays nil, never 0)

    func commitAge() {
        guard let age = Int(ageText.filter(\.isNumber)), (13...110).contains(age) else { draft.ageYears = nil; return }
        draft.ageYears = age
    }

    func commitWeight() {
        let normalized = weightText.replacingOccurrences(of: ",", with: ".")
        guard let v = Double(normalized), v > 0 else { draft.weightKg = nil; return }
        let kg = draft.prefersMetric ? v : Units.kilograms(pounds: v)
        draft.weightKg = (20...400).contains(kg) ? kg : nil
    }

    func commitHeight(cm: Double? = nil) {
        let value = cm ?? Units.centimeters(feet: heightFeet, inches: heightInches)
        draft.heightCm = (100...250).contains(value) ? value : nil
    }

    /// Fills only what the person has not typed yet.
    func apply(_ health: HealthConnect.Prefill) {
        if draft.ageYears == nil, let age = health.ageYears {
            ageText = "\(age)"
            commitAge()
        }
        if draft.weightKg == nil, let kg = health.weightKg {
            weightText = Format.number(draft.prefersMetric ? kg : Units.pounds(kilograms: kg), decimals: 1)
            commitWeight()
        }
        if let cm = health.heightCm, (100...250).contains(cm) {
            let inches = Int((cm / Units.cmPerInch).rounded())
            heightFeet = inches / 12
            heightInches = Double(inches % 12)
            commitHeight(cm: cm)
        }
        if draft.sex == .unspecified, let sex = health.sex { draft.sex = sex }
    }

    func toggle(_ value: String, in keyPath: WritableKeyPath<Profile, [String]>) {
        if let i = draft[keyPath: keyPath].firstIndex(of: value) {
            draft[keyPath: keyPath].remove(at: i)
        } else {
            draft[keyPath: keyPath].append(value)
        }
    }

    /// Fills the brief's development fixture, for "look around with sample data".
    func loadDemo() {
        draft = .demo
        ageText = "\(draft.ageYears ?? 26)"
        weightText = draft.prefersMetric ? "150" : Format.number(Units.pounds(kilograms: draft.weightKg ?? 150))
        heightFeet = 6; heightInches = 0
    }
}
