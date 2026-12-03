import Foundation
import FormCore

// Compiled into both the app and the FORMWidgets extension.
// The App Group holds only the display-ready `WidgetSnapshot` and the small queue of actions
// taken outside the app. Health records stay in the app's own SwiftData store.

enum AppGroup {
    /// The group the project declares.
    static let declared = "group.app.form.coach"

    /// The group this install was actually signed with. A free Apple ID sideload (Sideloadly,
    /// AltStore) can't register `group.app.form.coach` for its own team, so it re-signs the app
    /// and the widget with a renamed group (for example with the team ID added). The declared
    /// name then opens no container and widgets show their empty state. The renamed group is
    /// read from the provisioning profile embedded in this bundle (the app's or the widget's own),
    /// so both sides find the same shared folder.
    static let identifier: String = {
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: declared) != nil { return declared }
        let groups = provisionedGroups()
        let pick = groups.first { $0.contains("app.form") } ?? groups.first { !$0.contains("*") }
        if let pick, FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: pick) != nil { return pick }
        return declared
    }()

    /// App groups listed in `embedded.mobileprovision`, a signed plist: the XML sits in plain
    /// text between the CMS header and signature.
    static func provisionedGroups(bundle: Bundle = .main) -> [String] {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return [] }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }
}

enum SharedFiles {
    /// The App Group container, or the app's own Application Support folder when the group is
    /// unavailable (entitlement missing in a dev build). In that case the app keeps working and
    /// widgets show their setup state, since they can't see the fallback folder.
    static var directory: URL {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) {
            return ensure(group.appending(path: "Shared", directoryHint: .isDirectory))
        }
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        return ensure(support.appending(path: "SharedFallback", directoryHint: .isDirectory))
    }

    static var isGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) != nil
    }

    private static func ensure(_ url: URL) -> URL {
        if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = url
            try? mutable.setResourceValues(values)
        }
        return url
    }

    /// Readable after first unlock so widgets render on the Lock Screen; derived data, so it's
    /// excluded from backup (the app rebuilds it from SwiftData).
    static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}

/// Reads and writes `snapshot.json`.
struct SnapshotStore: Sendable {
    let url: URL

    static var shared: SnapshotStore { SnapshotStore(url: SharedFiles.directory.appending(path: "snapshot.json")) }

    func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder.snapshot.decode(WidgetSnapshot.self, from: data),
              snapshot.schemaVersion <= WidgetSnapshot.currentSchema else { return nil }
        return snapshot
    }

    func write(_ snapshot: WidgetSnapshot) throws {
        try SharedFiles.write(JSONEncoder.snapshot.encode(snapshot), to: url)
    }

    /// Removes the snapshot, e.g. when leaving demo mode or deleting all data.
    func delete() { try? FileManager.default.removeItem(at: url) }
}

/// The queue of actions taken in a widget, Siri or a notification. Read-modify-write runs under
/// `NSFileCoordinator`, because the app and the extension can touch it at the same moment.
struct PendingActionStore: Sendable {
    let url: URL

    static var shared: PendingActionStore { PendingActionStore(url: SharedFiles.directory.appending(path: "pending-actions.json")) }

    func enqueue(_ action: SnapshotPendingAction) {
        update { $0.enqueue(action) }
    }

    func peek() -> SnapshotActionQueue { load() }

    /// Coordinated read, mutate, write.
    func update(_ change: (inout SnapshotActionQueue) -> Void) {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { target in
            var queue = Self.decode(at: target)
            change(&queue)
            if let data = try? JSONEncoder.snapshot.encode(queue) {
                try? SharedFiles.write(data, to: target)
            }
        }
    }

    private func load() -> SnapshotActionQueue { Self.decode(at: url) }

    private static func decode(at url: URL) -> SnapshotActionQueue {
        guard let data = try? Data(contentsOf: url),
              let queue = try? JSONDecoder.snapshot.decode(SnapshotActionQueue.self, from: data) else { return SnapshotActionQueue() }
        return queue
    }
}

extension JSONEncoder {
    static var snapshot: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }
}

extension JSONDecoder {
    static var snapshot: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }
}

/// Deep links used by widgets, Live Activities and notifications. Requires the `formcoach`
/// URL scheme in the app's Info.plist.
enum FormLink {
    static let scheme = "formcoach"

    static var today: URL { URL(string: "formcoach://today")! }
    static var journey: URL { URL(string: "formcoach://journey")! }
    static var training: URL { URL(string: "formcoach://training")! }
    static var mealPrep: URL { URL(string: "formcoach://nutrition/prep")! }
    static var weighIn: URL { URL(string: "formcoach://journey/weigh-in")! }
    static var weeklyReview: URL { URL(string: "formcoach://journey/review")! }
    /// Today tab, water sheet. `PlatformRouter` treats unknown paths as plain Today.
    static var water: URL { URL(string: "formcoach://today/water")! }
    static var nutrition: URL { URL(string: "formcoach://nutrition")! }
    /// Today tab, Sleep page.
    static var sleep: URL { URL(string: "formcoach://today/sleep")! }
    /// Today tab, Steps page, starting a walk.
    static var walk: URL { URL(string: "formcoach://today/walk")! }
    /// Today tab, Food page, Log food open.
    static var logFood: URL { URL(string: "formcoach://today/log-food")! }
}
