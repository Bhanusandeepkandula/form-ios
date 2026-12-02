import Foundation

/// Tidies a reply from the small on-device model into FORM's coach voice before it is shown:
/// no "Coach:" label or echoed tags, no "Sure!" or "Great question" opener, no "Let me know if…"
/// sign-off, no em dashes, and only the bullets and bold the chat draws. Safe to run on a reply
/// that is still streaming: it only ever removes or swaps characters.
public enum CoachTextPolish {
    public static func clean(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        for tag in ["<untrusted_data>", "</untrusted_data>"] { text = text.replacingOccurrences(of: tag, with: "") }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = dropLabel(text)
        text = dropOpener(text)
        text = dashes(text)
        text = text.components(separatedBy: "\n").map(line).joined(separator: "\n")
        text = dropSignOff(text)
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        for (from, to) in [(" ,", ","), (" .", "."), (" !", "!"), (" ?", "?"), ("  ", " "), (",,", ","), ("..", ".")] {
            while text.contains(from) { text = text.replacingOccurrences(of: from, with: to) }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Pieces

    /// "Coach: …", "Assistant: …", "Answer: …" at the very start.
    static func dropLabel(_ text: String) -> String {
        for label in ["coach:", "assistant:", "answer:", "form:", "response:"] where text.lowercased().hasPrefix(label) {
            return String(text.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    private static let openers = [
        "sure", "certainly", "of course", "absolutely", "great question", "good question", "that's a great question",
        "hi there", "hello", "hey", "okay", "ok", "alright", "got it", "no problem",
    ]

    /// A filler first clause ("Sure!", "Great question.", "Of course,") and "As an AI…" sentences.
    static func dropOpener(_ text: String) -> String {
        var t = text
        var changed = true
        while changed {
            changed = false
            let lower = t.lowercased()
            for opener in openers where lower.hasPrefix(opener) {
                let rest = t.dropFirst(opener.count)
                guard let first = rest.first, "!,.:".contains(first) else { continue }
                t = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
                t = capitalizedFirst(t)
                changed = true
                break
            }
        }
        if t.lowercased().hasPrefix("as an ai"), let end = t.firstIndex(where: { ".!".contains($0) }) {
            t = capitalizedFirst(String(t[t.index(after: end)...]).trimmingCharacters(in: .whitespaces))
        }
        return t
    }

    /// Em dashes and spaced dashes become commas; an en dash between numbers (a range) stays.
    static func dashes(_ text: String) -> String {
        text.replacingOccurrences(of: " — ", with: ", ")
            .replacingOccurrences(of: "—", with: ", ")
            .replacingOccurrences(of: " – ", with: ", ")
            .replacingOccurrences(of: " -- ", with: ", ")
    }

    /// Bullets in any style become "- "; numbered "1)" becomes "1."; headings become a bold line.
    static func line(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for bullet in ["• ", "· ", "▪ ", "– ", "* ", "+ "] where trimmed.hasPrefix(bullet) {
            return "- " + trimmed.dropFirst(bullet.count)
        }
        if let paren = trimmed.firstIndex(of: ")"), trimmed.distance(from: trimmed.startIndex, to: paren) <= 2,
           Int(trimmed[..<paren]) != nil {
            return trimmed[..<paren] + "." + trimmed[trimmed.index(after: paren)...]
        }
        if trimmed.hasPrefix("#") {
            let title = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            let plain = title.replacingOccurrences(of: "**", with: "")
            return plain.isEmpty ? "" : "**\(plain.hasSuffix(":") ? String(plain.dropLast()) : plain)**"
        }
        return line.replacingOccurrences(of: "\t", with: " ")
    }

    private static let signOffs = [
        "let me know if", "feel free to", "i hope this helps", "hope this helps", "if you have any other questions",
        "if you have any more questions", "is there anything else", "happy to help", "don't hesitate to",
    ]

    /// A closing line that only offers more help.
    static func dropSignOff(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        while let last = lines.last {
            let trimmed = last.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { lines.removeLast(); continue }
            // Within the last line, drop the trailing sentence when it is a sign-off.
            let sentences = splitSentences(trimmed)
            guard let final = sentences.last, signOffs.contains(where: { final.lowercased().hasPrefix($0) }) else { break }
            let kept = sentences.dropLast().joined(separator: " ")
            if kept.isEmpty { lines.removeLast() } else { lines[lines.count - 1] = kept; break }
        }
        return lines.joined(separator: "\n")
    }

    static func splitSentences(_ text: String) -> [String] {
        var out: [String] = [], current = ""
        for ch in text {
            current.append(ch)
            if ".!?".contains(ch) {
                out.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    private static func capitalizedFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }
}
