import Foundation
import SwiftData
import FormCore

/// One measuring session. Each site is optional: missing means not measured, never zero.
/// Lengths are stored in centimetres; `enteredUnitRaw` keeps the unit the user typed in.
@Model
final class BodyMeasurement {
    @Attribute(.unique) var id: UUID
    var date: Date
    var waistCm: Double?
    var chestCm: Double?
    var armCm: Double?
    var hipsCm: Double?
    /// Only when measured (scan, smart scale, calipers, clinician). Never estimated from BMI.
    var bodyFatPercent: Double?
    var bodyFatMethodRaw: String?
    var enteredUnitRaw: String
    var provenanceRaw: String
    var sourceRaw: String
    var note: String?
    var isDemo: Bool
    var createdAt: Date

    init(id: UUID = UUID(), date: Date, waistCm: Double? = nil, chestCm: Double? = nil, armCm: Double? = nil,
         hipsCm: Double? = nil, bodyFatPercent: Double? = nil, bodyFatMethod: BodyFatMethod? = nil,
         enteredUnit: BodyLengthUnit = .centimeters, provenance: Provenance = .measured, source: Source = .manual,
         note: String? = nil, isDemo: Bool = false) {
        self.id = id; self.date = date
        self.waistCm = waistCm; self.chestCm = chestCm; self.armCm = armCm; self.hipsCm = hipsCm
        self.bodyFatPercent = bodyFatPercent; self.bodyFatMethodRaw = bodyFatMethod?.rawValue
        self.enteredUnitRaw = enteredUnit.rawValue; self.provenanceRaw = provenance.rawValue
        self.sourceRaw = source.rawValue; self.note = note; self.isDemo = isDemo; self.createdAt = .now
    }

    enum Source: String { case manual, healthKit, demo }

    var provenance: Provenance { Provenance(rawValue: provenanceRaw) ?? .measured }
    var enteredUnit: BodyLengthUnit { BodyLengthUnit(rawValue: enteredUnitRaw) ?? .centimeters }
    var bodyFatMethod: BodyFatMethod? { bodyFatMethodRaw.flatMap(BodyFatMethod.init(rawValue:)) }

    func value(for site: BodySite) -> Double? {
        switch site {
        case .waist: waistCm
        case .chest: chestCm
        case .arm: armCm
        case .hips: hipsCm
        case .bodyFat: bodyFatPercent
        }
    }

    var hasAnyValue: Bool { BodySite.allCases.contains { value(for: $0) != nil } }
}

/// A progress photo. The image file is stored untouched (no filters, no retouching, no crop)
/// in Application Support with complete file protection; date and weight live here, outside it.
@Model
final class ProgressPhoto {
    @Attribute(.unique) var id: UUID
    var takenAt: Date
    var poseRaw: String
    /// File name inside the protected photo folder, never a full path (containers move).
    var fileName: String
    /// The 7-day average (or latest weigh-in) when the photo was taken, shown beside it.
    var weightKg: Double?
    var pixelWidth: Int
    var pixelHeight: Int
    var isDemo: Bool
    var createdAt: Date

    init(id: UUID = UUID(), takenAt: Date, pose: Pose, fileName: String, weightKg: Double?,
         pixelWidth: Int, pixelHeight: Int, isDemo: Bool = false) {
        self.id = id; self.takenAt = takenAt; self.poseRaw = pose.rawValue; self.fileName = fileName
        self.weightKg = weightKg; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight
        self.isDemo = isDemo; self.createdAt = .now
    }

    enum Pose: String, CaseIterable, Identifiable, Sendable {
        case front, side, back, skin
        var id: String { rawValue }
        var title: String {
            switch self {
            case .front: "Front"
            case .side: "Side"
            case .back: "Back"
            case .skin: "Skin"
            }
        }
    }

    var pose: Pose { Pose(rawValue: poseRaw) ?? .front }
}

/// A health journal entry: a lab value copied from the user's report, a home reading, or a
/// symptom or observation. FORM stores and charts it; it never interprets or diagnoses.
@Model
final class JournalEntry {
    @Attribute(.unique) var id: UUID
    var date: Date
    var kindRaw: String
    /// Lab entries.
    var labRaw: String?
    var customName: String?
    var value: Double?
    /// Diastolic for blood pressure.
    var secondValue: Double?
    var unit: String?
    /// Reference range exactly as printed on the user's report.
    var referenceLow: Double?
    var referenceHigh: Double?
    var source: String?
    /// Symptom entries.
    var symptomRaw: String?
    /// 1 (mild) to 5 (severe). nil for observations.
    var severity: Int?
    var note: String?
    var isDemo: Bool
    var createdAt: Date

    enum Kind: String, CaseIterable, Identifiable {
        case lab, symptom
        var id: String { rawValue }
        var title: String { self == .lab ? "Lab or reading" : "Symptom or observation" }
    }

    init(id: UUID = UUID(), date: Date, kind: Kind, lab: BodyLabKind? = nil, customName: String? = nil,
         value: Double? = nil, secondValue: Double? = nil, unit: String? = nil, referenceLow: Double? = nil,
         referenceHigh: Double? = nil, source: String? = nil, symptom: BodySymptomKind? = nil, severity: Int? = nil,
         note: String? = nil, isDemo: Bool = false) {
        self.id = id; self.date = date; self.kindRaw = kind.rawValue; self.labRaw = lab?.rawValue
        self.customName = customName; self.value = value; self.secondValue = secondValue; self.unit = unit
        self.referenceLow = referenceLow; self.referenceHigh = referenceHigh; self.source = source
        self.symptomRaw = symptom?.rawValue; self.severity = severity; self.note = note
        self.isDemo = isDemo; self.createdAt = .now
    }

    var kind: Kind { Kind(rawValue: kindRaw) ?? .lab }
    var lab: BodyLabKind? { labRaw.flatMap(BodyLabKind.init(rawValue:)) }
    var symptom: BodySymptomKind? { symptomRaw.flatMap(BodySymptomKind.init(rawValue:)) }

    var title: String {
        switch kind {
        case .lab:
            if lab == .other { return customName?.isEmpty == false ? customName! : "Other" }
            return lab?.title ?? "Lab"
        case .symptom:
            return symptom?.title ?? "Symptom"
        }
    }

    var referencePosition: BodyReferencePosition {
        guard let value else { return .noRange }
        return BodyReferencePosition.of(value, low: referenceLow, high: referenceHigh)
    }
}

enum BodyStore {
    /// Register these in `Store.models`.
    static var models: [any PersistentModel.Type] { [BodyMeasurement.self, ProgressPhoto.self, JournalEntry.self] }

    /// Sample tape measurements for demo mode, labelled as demo. No sample photos or labs:
    /// FORM never fabricates images or lab values, even as samples.
    @MainActor
    static func seedDemo(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        let waists: [Double] = [142.0, 141.2, 140.5, 139.6, 139.0, 138.1]
        for (i, waist) in waists.enumerated() {
            guard let date = calendar.date(byAdding: .day, value: (i - waists.count + 1) * 7, to: now) else { continue }
            context.insert(BodyMeasurement(date: date, waistCm: waist, chestCm: i == 0 ? 136 : (i == waists.count - 1 ? 134.5 : nil),
                                           hipsCm: i == 0 ? 138 : (i == waists.count - 1 ? 136.8 : nil),
                                           source: .demo, isDemo: true))
        }
        try? context.save()
    }

    @MainActor
    static func clearDemo(in context: ModelContext) {
        try? context.delete(model: BodyMeasurement.self, where: #Predicate { $0.isDemo == true })
        try? context.delete(model: JournalEntry.self, where: #Predicate { $0.isDemo == true })
        let photos = (try? context.fetch(FetchDescriptor<ProgressPhoto>(predicate: #Predicate { $0.isDemo == true }))) ?? []
        for photo in photos {
            ProgressPhotoFiles.delete(fileName: photo.fileName)
            context.delete(photo)
        }
        try? context.save()
    }

    /// For "Delete all my data": removes every body record and every photo file.
    @MainActor
    static func deleteAll(in context: ModelContext) {
        try? context.delete(model: BodyMeasurement.self)
        try? context.delete(model: JournalEntry.self)
        try? context.delete(model: ProgressPhoto.self)
        try? context.save()
        ProgressPhotoFiles.deleteAll()
    }
}
