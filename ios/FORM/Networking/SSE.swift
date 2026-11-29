import Foundation

/// One dispatched Server-Sent Event (WHATWG HTML, "event stream interpretation").
struct SSEMessage: Sendable, Equatable {
    var event: String
    var data: String
    var id: String?
    var retry: Int?
}

/// Splits a byte stream into lines on LF, CR or CRLF, keeping empty lines.
///
/// `URLSession.AsyncBytes.lines` is not used because it drops empty lines, and the empty line
/// is what ends an SSE event.
struct SSELineSplitter: Sendable {
    private var buffer: [UInt8] = []
    private var lastWasCR = false
    /// Guards against a server that never sends a newline.
    var maxLineBytes = 1_000_000

    mutating func push(_ byte: UInt8) -> String? {
        switch byte {
        case 0x0A: // LF
            if lastWasCR { lastWasCR = false; return nil } // second half of CRLF
            return takeLine()
        case 0x0D: // CR
            lastWasCR = true
            return takeLine()
        default:
            lastWasCR = false
            if buffer.count < maxLineBytes { buffer.append(byte) }
            return nil
        }
    }

    /// The final unterminated line, if any, when the stream ends.
    mutating func finish() -> String? {
        buffer.isEmpty ? nil : takeLine()
    }

    private mutating func takeLine() -> String {
        defer { buffer.removeAll(keepingCapacity: true) }
        return String(decoding: buffer, as: UTF8.self)
    }
}

/// Turns lines into events. Pure and synchronous so it can be unit-tested without a network.
struct SSEParser: Sendable {
    private var event = ""
    private var dataLines: [String] = []
    private var lastID: String?
    private var retry: Int?

    /// Feed one line (without its terminator). Returns an event when a blank line completes one.
    mutating func feed(line: String) -> SSEMessage? {
        if line.isEmpty { return dispatch() }
        if line.hasPrefix(":") { return nil } // comment / keep-alive

        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(line)
            value = ""
        }

        switch field {
        case "event": event = String(value)
        case "data": dataLines.append(String(value))
        case "id": if !value.contains("\0") { lastID = String(value) }
        case "retry": retry = Int(value)
        default: break // unknown fields are ignored, per spec
        }
        return nil
    }

    /// Dispatches a pending event at end of stream (some servers omit the final blank line).
    mutating func finish() -> SSEMessage? { dispatch() }

    private mutating func dispatch() -> SSEMessage? {
        defer { event = ""; dataLines = []; retry = nil }
        guard !dataLines.isEmpty else { return nil }
        return SSEMessage(event: event.isEmpty ? "message" : event,
                          data: dataLines.joined(separator: "\n"),
                          id: lastID, retry: retry)
    }
}
