import Foundation
import FormCore

/// Tracked nights and their clips, on this iPhone only: JSON per night plus AAC clips in
/// Application Support/Night, excluded from iCloud backup. Clips are deleted after 30 days;
/// the nights themselves stay for history until you delete them.
enum NightStore {
    static let clipDays = 30

    /// Sample mode keeps its nights in a folder of its own (Night-Sample), so sample nights never
    /// mix with real ones and go when sample data is turned off. Set by `AppModel` on the main
    /// actor before anything reads the store.
    nonisolated(unsafe) static var usesSampleFolder = false

    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: usesSampleFolder ? "Night-Sample" : "Night", directoryHint: .isDirectory)
    }

    static func nightsFolder(in root: URL = root) -> URL { prepared(root.appending(path: "nights", directoryHint: .isDirectory), root: root) }
    static func clipsFolder(in root: URL = root) -> URL { prepared(root.appending(path: "clips", directoryHint: .isDirectory), root: root) }

    static func clipURL(_ name: String, in root: URL = root) -> URL { clipsFolder(in: root).appending(path: name) }

    /// Writable while the phone is locked overnight (after the first unlock since restart).
    static func save(_ session: NightSession, in root: URL = root) {
        let url = nightsFolder(in: root).appending(path: "\(session.id.uuidString).json")
        guard let data = try? encoder.encode(session) else { return }
        #if os(iOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: .atomic)
        #endif
    }

    /// Every night, newest first.
    static func all(in root: URL = root) -> [NightSession] {
        let folder = nightsFolder(in: root)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(NightSession.self, from: Data(contentsOf: $0)) }
            .sorted { $0.start > $1.start }
    }

    static func load(_ id: UUID, in root: URL = root) -> NightSession? {
        let url = nightsFolder(in: root).appending(path: "\(id.uuidString).json")
        return (try? Data(contentsOf: url)).flatMap { try? decoder.decode(NightSession.self, from: $0) }
    }

    static func delete(_ session: NightSession, in root: URL = root) {
        for name in session.events.compactMap(\.clipFile) { try? FileManager.default.removeItem(at: clipURL(name, in: root)) }
        try? FileManager.default.removeItem(at: nightsFolder(in: root).appending(path: "\(session.id.uuidString).json"))
    }

    /// Deletes one clip and forgets it in its night. Returns the updated night.
    @discardableResult
    static func deleteClip(_ eventID: UUID, in session: NightSession, root: URL = root) -> NightSession {
        var session = session
        guard let i = session.events.firstIndex(where: { $0.id == eventID }) else { return session }
        if let name = session.events[i].clipFile { try? FileManager.default.removeItem(at: clipURL(name, in: root)) }
        session.events[i].clipFile = nil
        save(session, in: root)
        return session
    }

    /// Deletes clips older than 30 days, and any clip file no night refers to that is that old.
    static func prune(now: Date = .now, in root: URL = root) {
        let cutoff = now.addingTimeInterval(-Double(clipDays) * 86_400)
        var kept: Set<String> = []
        for var session in all(in: root) {
            var changed = false
            for i in session.events.indices {
                guard let name = session.events[i].clipFile else { continue }
                if session.events[i].start < cutoff {
                    try? FileManager.default.removeItem(at: clipURL(name, in: root))
                    session.events[i].clipFile = nil
                    changed = true
                } else {
                    kept.insert(name)
                }
            }
            if changed { save(session, in: root) }
        }
        let clips = clipsFolder(in: root)
        let files = (try? FileManager.default.contentsOfDirectory(at: clips, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for file in files where !kept.contains(file.lastPathComponent) {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if created < cutoff { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Everything, for account deletion and "delete my data".
    static func deleteAll(in root: URL = root) {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Private

    private static func prepared(_ folder: URL, root: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.path) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var rootURL = root
            try? rootURL.setResourceValues(values)
        }
        return folder
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }
}
