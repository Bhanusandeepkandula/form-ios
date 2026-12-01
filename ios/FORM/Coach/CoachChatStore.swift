import Foundation
import Observation

/// One stored coach chat as the chats list shows it. Its messages live in their own file.
struct CoachChat: Codable, Sendable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var createdAt: Date
    var updatedAt: Date
    /// One line from the newest message.
    var preview: String
    /// FORM's server conversation behind this chat (the server coach only).
    var conversationID: String?
    /// Renamed by the person: the first message no longer sets the title.
    var isRenamed = false
}

/// The coach's chats on this iPhone: a small index (titles, dates, previews, the open chat) plus
/// one file per chat, in Application Support with complete file protection and no backup.
/// Chats can mention health, so they never go to iCloud and nothing here is sent anywhere.
/// Files are written on one background queue, in order. FORM's server coach and the coach on
/// the person's own key keep separate lists (`Kind`).
@MainActor
@Observable
final class CoachChatStore {
    enum Kind: String, Sendable {
        case backend, direct

        /// The single conversation cache from before chats, moved into the list once.
        var legacyURL: URL { self == .backend ? CoachCache.defaultURL : CoachCache.directURL }
    }

    /// Newest first.
    private(set) var chats: [CoachChat] = []
    /// The chat on screen; nil for a new chat that has no message yet.
    private(set) var currentID: UUID?
    /// Proposal history (the server coach only), kept across chats.
    private(set) var records: [ProposalRecord] = []
    /// "Delete all my data" erased every chat: the session forgets what it holds in memory.
    @ObservationIgnored var onErase: (@MainActor () -> Void)?

    private let disk: Disk

    static let maxMessages = 200
    private static let indexName = "index.json"

    static var rootURL: URL {
        CoachCache.defaultURL.deletingLastPathComponent().appending(path: "CoachChats", directoryHint: .isDirectory)
    }

    init(kind: Kind) {
        disk = Disk(directory: Self.rootURL.appending(path: kind.rawValue, directoryHint: .isDirectory))
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetCoachSession") { disk.removeAll() }
        #endif
        if let index = disk.read(Index.self, Self.indexName) {
            chats = index.chats.sorted { $0.updatedAt > $1.updatedAt }
            currentID = index.currentID.flatMap { id in index.chats.contains { $0.id == id } ? id : nil }
            records = index.records
        } else {
            migrate(from: kind.legacyURL)
        }
        Self.live.removeAll { $0.store == nil }
        Self.live.append(WeakStore(store: self))
    }

    var current: CoachChat? { currentID.flatMap { id in chats.first { $0.id == id } } }

    // MARK: Reading

    /// A stored chat's messages. A reply cut off when the app quit shows as stopped.
    func messages(of id: UUID) -> [ChatMessage] {
        (disk.read([ChatMessage].self, Self.fileName(id)) ?? []).map { message in
            var m = message
            if m.status == .streaming {
                m.status = .cancelled
                m.toolStatus = nil
            }
            return m
        }
    }

    /// Every chat's text, for search in the chats list. Read in the background.
    func searchTexts() async -> [UUID: String] {
        let ids = chats.map(\.id), disk = disk
        return await withCheckedContinuation { continuation in
            Disk.queue.async {
                var texts: [UUID: String] = [:]
                for id in ids {
                    texts[id] = disk.load([ChatMessage].self, Self.fileName(id))?.map(\.text).joined(separator: "\n")
                }
                continuation.resume(returning: texts)
            }
        }
    }

    // MARK: Writing

    /// Stores the open chat. A new chat joins the list once it has a message. `records` is
    /// the server coach's proposal history.
    func save(_ messages: [ChatMessage], conversationID: String?, records: [ProposalRecord]? = nil) {
        if let records { self.records = Array(records.suffix(100)) }
        if let first = messages.first, let last = messages.last {
            var chat = current ?? CoachChat(title: "", createdAt: first.createdAt, updatedAt: last.createdAt, preview: "")
            if !chat.isRenamed { chat.title = Self.title(for: messages) }
            chat.preview = Self.preview(for: messages)
            chat.updatedAt = last.createdAt
            chat.conversationID = conversationID
            currentID = chat.id
            chats.removeAll { $0.id == chat.id }
            chats.append(chat)
            chats.sort { $0.updatedAt > $1.updatedAt }
            disk.write(Array(messages.suffix(Self.maxMessages)), Self.fileName(chat.id))
        }
        writeIndex()
    }

    /// Switches to a stored chat (nil: a new, empty one) and returns its messages.
    func open(_ id: UUID?) -> [ChatMessage] {
        currentID = id.flatMap { id in chats.contains { $0.id == id } ? id : nil }
        writeIndex()
        return currentID.map(messages(of:)) ?? []
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !trimmed.isEmpty, let index = chats.firstIndex(where: { $0.id == id }) else { return }
        chats[index].title = String(trimmed.prefix(80))
        chats[index].isRenamed = true
        writeIndex()
    }

    /// Removes one chat. When it is the open one, the next message starts a new chat.
    func delete(_ id: UUID) {
        chats.removeAll { $0.id == id }
        if currentID == id { currentID = nil }
        disk.remove(Self.fileName(id))
        writeIndex()
    }

    /// Adds a chat from a backup file. A chat already in the list is left alone.
    /// Returns false when it was skipped.
    @discardableResult
    func restore(_ chat: CoachChat, messages: [ChatMessage]) -> Bool {
        guard !chats.contains(where: { $0.id == chat.id }), !messages.isEmpty else { return false }
        chats.append(chat)
        chats.sort { $0.updatedAt > $1.updatedAt }
        disk.write(Array(messages.suffix(Self.maxMessages)), Self.fileName(chat.id))
        writeIndex()
        return true
    }

    /// Sign out, account deletion: every chat of this coach and its proposal history.
    func deleteAll() {
        chats = []
        currentID = nil
        records = []
        disk.removeAll()
    }

    /// "Delete all my data": every chat of both coaches, in memory and on disk, and the caches
    /// from before chats.
    static func eraseAll() {
        for box in live {
            guard let store = box.store else { continue }
            store.onErase?()
            store.deleteAll()
        }
        let root = rootURL, legacy = [CoachCache.defaultURL, CoachCache.directURL]
        Disk.queue.async {
            for url in legacy + [root] { try? FileManager.default.removeItem(at: url) }
        }
    }

    // MARK: Private

    private struct Index: Codable, Sendable {
        var chats: [CoachChat]
        var currentID: UUID?
        var records: [ProposalRecord]
    }

    private struct WeakStore { weak var store: CoachChatStore? }
    private static var live: [WeakStore] = []

    nonisolated private static func fileName(_ id: UUID) -> String { "\(id.uuidString).json" }

    private func writeIndex() {
        disk.write(Index(chats: chats, currentID: currentID, records: records), Self.indexName)
    }

    /// The one conversation kept before chats becomes the first chat; the old file goes once
    /// the new ones are written.
    private func migrate(from legacy: URL) {
        let cache = CoachCache(url: legacy)
        guard let saved = cache.load() else { return }
        save(saved.messages, conversationID: saved.conversationID, records: saved.records)
        disk.removeFile(at: legacy)
    }

    /// The first thing the person asked, on one line, about 40 characters.
    static func title(for messages: [ChatMessage]) -> String {
        guard let first = messages.first(where: { $0.role == .user }) else { return "New chat" }
        let line = first.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? "New chat" : shorten(line, to: 40)
    }

    static func preview(for messages: [ChatMessage]) -> String {
        let text = messages.last(where: { !$0.text.isEmpty })?.text ?? ""
        return shorten(text.split(whereSeparator: \.isWhitespace).joined(separator: " "), to: 120)
    }

    /// Cuts at the last space before `limit` (unless that drops more than half) and adds an ellipsis.
    static func shorten(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        var kept = cut
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            kept = cut[..<space]
        }
        return kept.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }
}

/// Reads and writes on one serial queue, so a write always lands before a later read or delete.
private struct Disk: Sendable {
    static let queue = DispatchQueue(label: "app.form.coach.chats", qos: .utility)
    let directory: URL

    /// Waits for earlier writes. Chat files are small.
    func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        Disk.queue.sync { load(type, name) }
    }

    /// Only on `queue`.
    func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: directory.appending(path: name)) else { return nil }
        return try? JSONCoding.decoder().decode(T.self, from: data)
    }

    func write<T: Encodable & Sendable>(_ value: T, _ name: String) {
        let directory = directory, url = directory.appending(path: name)
        Disk.queue.async {
            guard let data = try? JSONCoding.encoder().encode(value) else { return }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var mutable = url
                try mutable.setResourceValues(values)
            } catch {}
        }
    }

    func remove(_ name: String) { removeFile(at: directory.appending(path: name)) }

    func removeAll() { removeFile(at: directory) }

    func removeFile(at url: URL) {
        Disk.queue.async { try? FileManager.default.removeItem(at: url) }
    }
}
