import Foundation

/// The rules behind You > Settings > Your data: the backup file's header and version check,
/// how merge skips duplicates, file names, settings values, and the daily CSV.
public enum DataBackup {
    public static let format = "form.backup"
    /// Bump when a record's shape changes in a way older builds can't read.
    public static let schemaVersion = 1

    /// "FORM-backup-2026-12-01.json", "FORM-daily-2026-12-01.csv", in the person's calendar.
    public static func fileName(_ kind: FileKind, on date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let stamp = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        switch kind {
        case .backup: return "FORM-backup-\(stamp).json"
        case .dailyCSV: return "FORM-daily-\(stamp).csv"
        }
    }

    public enum FileKind: Sendable { case backup, dailyCSV }

    // MARK: Version

    public enum VersionCheck: Equatable, Sendable {
        case ok
        /// Not a FORM backup (another app's JSON, or damaged).
        case notBackup
        /// Made by a newer FORM. Update the app to read it.
        case newer(Int)
    }

    /// Reads only the header (top level or under "header"), so a file from a newer build is
    /// recognised before its records are.
    public static func check(_ data: Data) -> VersionCheck {
        guard let probe = try? JSONDecoder().decode(Probe.self, from: data) else { return .notBackup }
        let fields = probe.header ?? Fields(format: probe.format, schemaVersion: probe.schemaVersion)
        guard fields.format == format, let version = fields.schemaVersion, version >= 1 else { return .notBackup }
        return version > schemaVersion ? .newer(version) : .ok
    }

    private struct Fields: Decodable {
        var format: String?
        var schemaVersion: Int?
    }

    private struct Probe: Decodable {
        var format: String?
        var schemaVersion: Int?
        var header: Fields?
    }

    // MARK: Merge

    /// The incoming items to insert when merging: anything whose id is already stored, or whose
    /// natural key (a weigh-in's moment, a night) is already stored, is skipped, and so is a
    /// repeat inside the file itself. Order is kept.
    public static func newItems<T>(_ incoming: [T], existingIDs: Set<UUID>, existingKeys: Set<String> = [],
                                   id: (T) -> UUID, key: ((T) -> String?)? = nil) -> [T] {
        var ids = existingIDs
        var keys = existingKeys
        var result: [T] = []
        for item in incoming {
            guard ids.insert(id(item)).inserted else { continue }
            if let k = key?(item) {
                guard keys.insert(k).inserted else { continue }
            }
            result.append(item)
        }
        return result
    }

    /// A stable key for "the same moment": whole seconds since 1970.
    public static func momentKey(_ date: Date, _ extra: String = "") -> String {
        "\(Int(date.timeIntervalSince1970.rounded()))|\(extra)"
    }

    // MARK: Coding

    /// ISO 8601 with milliseconds, so imported entries keep their original moment.
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let seconds = try? c.decode(Double.self) { return Date(timeIntervalSince1970: seconds) }
            let raw = try c.decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(raw) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not an ISO 8601 date: \(raw)")
        }
        return d
    }
}

/// The first fields of every backup file.
public struct DataBackupHeader: Codable, Sendable, Equatable {
    public var format: String
    public var schemaVersion: Int
    public var exportedAt: Date
    public var appVersion: String
    public var includesPhotos: Bool

    public init(exportedAt: Date, appVersion: String, includesPhotos: Bool) {
        self.format = DataBackup.format
        self.schemaVersion = DataBackup.schemaVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.includesPhotos = includesPhotos
    }
}

/// One saved setting (a UserDefaults value), typed so it goes back exactly as it was.
public enum DataBackupSetting: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case strings([String])

    private enum CodingKeys: String, CodingKey { case string, number, bool, strings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try c.decodeIfPresent(String.self, forKey: .string) { self = .string(v) }
        else if let v = try c.decodeIfPresent(Double.self, forKey: .number) { self = .number(v) }
        else if let v = try c.decodeIfPresent(Bool.self, forKey: .bool) { self = .bool(v) }
        else if let v = try c.decodeIfPresent([String].self, forKey: .strings) { self = .strings(v) }
        else { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "Empty setting")) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let v): try c.encode(v, forKey: .string)
        case .number(let v): try c.encode(v, forKey: .number)
        case .bool(let v): try c.encode(v, forKey: .bool)
        case .strings(let v): try c.encode(v, forKey: .strings)
        }
    }
}

/// What a backup holds, for the preview sheet: counts per type and the dates it spans.
public struct DataBackupPreview: Sendable, Equatable {
    public struct Line: Sendable, Equatable, Identifiable {
        public var id: String { title }
        public var title: String
        public var count: Int
        public init(title: String, count: Int) { self.title = title; self.count = count }
    }

    public var lines: [Line]
    public var first: Date?
    public var last: Date?

    /// Empty types are left out.
    public init(counts: [(String, Int)], dates: [Date]) {
        lines = counts.filter { $0.1 > 0 }.map { Line(title: $0.0, count: $0.1) }
        first = dates.min()
        last = dates.max()
    }

    public var total: Int { lines.reduce(0) { $0 + $1.count } }
}

/// One day for the spreadsheet export. Missing values stay empty cells, never zero.
public struct DataBackupDailyRow: Sendable, Equatable {
    public var day: Date
    public var steps: Double?
    public var distanceKm: Double?
    public var activeKcal: Double?
    public var waterMl: Double?
    public var kcalEaten: Double?
    public var proteinG: Double?
    public var weightKg: Double?
    public var sleepMinutes: Double?

    public init(day: Date, steps: Double? = nil, distanceKm: Double? = nil, activeKcal: Double? = nil, waterMl: Double? = nil,
                kcalEaten: Double? = nil, proteinG: Double? = nil, weightKg: Double? = nil, sleepMinutes: Double? = nil) {
        self.day = day; self.steps = steps; self.distanceKm = distanceKm; self.activeKcal = activeKcal; self.waterMl = waterMl
        self.kcalEaten = kcalEaten; self.proteinG = proteinG; self.weightKg = weightKg; self.sleepMinutes = sleepMinutes
    }

    var isEmpty: Bool {
        [steps, distanceKm, activeKcal, waterMl, kcalEaten, proteinG, weightKg, sleepMinutes].allSatisfy { $0 == nil }
    }
}

public enum DataBackupCSV {
    public static let header = "date,steps,distance_km,active_kcal,water_ml,kcal_eaten,protein_g,weight_kg,sleep_minutes"

    /// Values keyed by day, merged into one row per day (oldest first). Days with nothing are left out.
    public static func rows(steps: [DatedValue] = [], distanceMeters: [DatedValue] = [], activeKcal: [DatedValue] = [],
                            waterMl: [DatedValue] = [], kcalEaten: [DatedValue] = [], proteinG: [DatedValue] = [],
                            weightKg: [DatedValue] = [], sleepMinutes: [DatedValue] = [],
                            calendar: Calendar = .current) -> [DataBackupDailyRow] {
        var byDay: [Date: DataBackupDailyRow] = [:]
        func put(_ values: [DatedValue], _ apply: (inout DataBackupDailyRow, Double) -> Void) {
            for v in values {
                let day = calendar.startOfDay(for: v.date)
                var row = byDay[day] ?? DataBackupDailyRow(day: day)
                apply(&row, v.value)
                byDay[day] = row
            }
        }
        put(steps) { $0.steps = $1 }
        put(distanceMeters) { $0.distanceKm = $1 / 1_000 }
        put(activeKcal) { $0.activeKcal = $1 }
        put(waterMl) { $0.waterMl = $1 }
        put(kcalEaten) { $0.kcalEaten = $1 }
        put(proteinG) { $0.proteinG = $1 }
        put(weightKg) { $0.weightKg = $1 }
        put(sleepMinutes) { $0.sleepMinutes = $1 }
        return byDay.values.filter { !$0.isEmpty }.sorted { $0.day < $1.day }
    }

    public static func make(_ rows: [DataBackupDailyRow], calendar: Calendar = .current) -> String {
        var lines = [header]
        for r in rows {
            let c = calendar.dateComponents([.year, .month, .day], from: r.day)
            let date = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            let cells = [cell(r.steps, 0), cell(r.distanceKm, 2), cell(r.activeKcal, 0), cell(r.waterMl, 0),
                         cell(r.kcalEaten, 0), cell(r.proteinG, 1), cell(r.weightKg, 1), cell(r.sleepMinutes, 0)]
            lines.append(([date] + cells).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Plain numbers with a dot, no grouping, so every spreadsheet reads them.
    static func cell(_ value: Double?, _ decimals: Int) -> String {
        guard let value, value.isFinite else { return "" }
        let s = String(format: "%.\(decimals)f", value)
        guard decimals > 0, s.contains(".") else { return s }
        var t = s
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }
}
