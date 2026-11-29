import Foundation

/// On-device check for emergency wording in a message. It never blocks the message and never
/// diagnoses; it shows the standard urgent-care line straight away, even offline.
enum SafetyCheck {
    static let urgentCareLine = "Stop and get urgent care if you have chest pain, fainting or severe breathlessness."
    static let crisisLine = "If you might hurt yourself, call or text 988 in the US, or your local emergency number, now."

    private static let physical = [
        "chest pain", "chest tightness", "pain in my chest", "fainted", "fainting", "passed out", "blacked out",
        "can't breathe", "cannot breathe", "cant breathe", "severe breathlessness", "trouble breathing",
        "numb on one side",
    ]
    private static let selfHarm = [
        "kill myself", "suicide", "suicidal", "hurt myself", "harm myself", "end my life", "self harm", "self-harm",
    ]

    static func notice(for text: String) -> String? {
        let lower = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if selfHarm.contains(where: { lower.contains($0) }) { return crisisLine }
        if physical.contains(where: { lower.contains($0) }) { return urgentCareLine }
        return nil
    }
}
