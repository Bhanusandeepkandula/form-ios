import Foundation
import Observation

/// What the user allows FORM to send to its AI provider (OpenAI) through the FORM server.
/// Everything is off by default. Nothing is sent until `coachSharing` is on, and each data
/// category needs its own switch (App Review 5.1.2(i): explicit permission before sharing
/// personal data with third-party AI).
struct AIConsent: Codable, Equatable, Sendable {
    /// Bump when the wording or the recipients change, so people are asked again.
    static let currentVersion = 1

    /// Messages you type and photos you scan are sent to OpenAI to write replies and estimates.
    var coachSharing = false
    var profile = false
    var nutrition = false
    var health = false
    var version = AIConsent.currentVersion
    var updatedAt: Date?

    var isCurrent: Bool { version == Self.currentVersion }
    /// The coach and scanning can run.
    var allowsAI: Bool { coachSharing && isCurrent }

    enum Category: String, CaseIterable, Identifiable, Sendable {
        case profile, nutrition, health
        var id: String { rawValue }

        var title: String {
            switch self {
            case .profile: "Profile"
            case .nutrition: "Nutrition logs"
            case .health: "Health summaries"
            }
        }

        /// One plain line per category, shown next to its switch.
        var explanation: String {
            switch self {
            case .profile: "Age, height, weight, activity, food preferences, allergies and safety notes."
            case .nutrition: "Daily calories and protein you log."
            case .health: "Daily steps and weight, never raw Apple Health records."
            }
        }
    }

    /// The server's three consents (`PUT /v1/consents/{kind}`), derived from the switches here.
    /// `ai_processing` covers messages, photos and profile preferences; `ai_health_sharing` lets the
    /// coach read health summaries; `health_sync` lets the server store them. Withdrawing
    /// `health_sync` makes the server delete stored summaries.
    var serverConsents: [(kind: String, granted: Bool)] {
        let summaries = allowsAI && (nutrition || health)
        return [("ai_processing", allowsAI), ("ai_health_sharing", summaries), ("health_sync", summaries)]
    }

    func allows(_ category: Category) -> Bool {
        guard allowsAI else { return false }
        switch category {
        case .profile: return profile
        case .nutrition: return nutrition
        case .health: return health
        }
    }

    enum CodingKeys: String, CodingKey {
        case coachSharing = "coach_sharing", profile, nutrition, health, version, updatedAt = "updated_at"
    }
}

/// Stores consent on this iPhone (UserDefaults, reason CA92.1) and mirrors it to the server so
/// the backend can refuse to forward anything that isn't allowed. Revoking takes effect
/// immediately on the device, before the server hears about it.
@MainActor
@Observable
final class ConsentManager {
    static let storageKey = "form.aiConsent.v1"

    private(set) var consent: AIConsent
    private let defaults: UserDefaults
    @ObservationIgnored var onChange: (@MainActor (AIConsent) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetAIConsent") { defaults.removeObject(forKey: Self.storageKey) }
        #endif
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONCoding.decoder().decode(AIConsent.self, from: data) {
            consent = saved
        } else {
            consent = AIConsent()
        }
    }

    var allowsAI: Bool { consent.allowsAI }
    /// Asked before but the wording changed since.
    var needsRenewal: Bool { consent.coachSharing && !consent.isCurrent }

    func setCoachSharing(_ on: Bool) {
        update {
            $0.coachSharing = on
            if on { $0.version = AIConsent.currentVersion }
        }
    }

    func set(_ category: AIConsent.Category, _ on: Bool) {
        update {
            switch category {
            case .profile: $0.profile = on
            case .nutrition: $0.nutrition = on
            case .health: $0.health = on
            }
        }
    }

    func isOn(_ category: AIConsent.Category) -> Bool {
        switch category {
        case .profile: consent.profile
        case .nutrition: consent.nutrition
        case .health: consent.health
        }
    }

    /// Turns everything off.
    func revokeAll() {
        update { $0 = AIConsent(); $0.version = AIConsent.currentVersion }
    }

    /// Account deletion: forget consent entirely.
    func reset() {
        defaults.removeObject(forKey: Self.storageKey)
        consent = AIConsent()
    }

    private func update(_ change: (inout AIConsent) -> Void) {
        var next = consent
        change(&next)
        var before = consent
        before.updatedAt = nil
        var after = next
        after.updatedAt = nil
        guard before != after else { return }
        next.updatedAt = .now
        consent = next
        if let data = try? JSONCoding.encoder().encode(next) { defaults.set(data, forKey: Self.storageKey) }
        onChange?(next)
    }
}
