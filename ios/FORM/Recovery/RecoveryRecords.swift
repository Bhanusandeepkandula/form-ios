import Foundation
import SwiftData
import FormCore

/// One source's record of one night: logged by hand, tracked overnight by FORM, or summarised from
/// Apple Health samples.
/// HealthKit nights keep the source app's bundle id so ShutEye and Apple Watch stay distinct.
@Model
final class SleepEntry {
    @Attribute(.unique) var id: UUID
    /// "hk|<bundle id>|<night timestamp>" for Apple Health nights, nil for manual ones.
    var externalKey: String?
    /// Start of the day the night ended on.
    var night: Date
    var bedtime: Date?
    var wakeTime: Date?
    var asleepMinutes: Double?
    var inBedMinutes: Double?
    var awakeMinutes: Double?
    var coreMinutes: Double?
    var deepMinutes: Double?
    var remMinutes: Double?
    var interruptions: Int?
    var originRaw: String
    var sourceID: String
    var sourceName: String
    var provenanceRaw: String
    var isDemo: Bool
    var updatedAt: Date

    /// `tracked`: a night FORM tracked overnight with the iPhone (Sleep page, Start night).
    enum Origin: String { case manual, healthKit, demo, tracked }

    init(id: UUID = UUID(), night: SleepNight, origin: Origin, isDemo: Bool = false) {
        self.id = id
        self.externalKey = origin == .healthKit ? SleepEntry.key(for: night) : nil
        self.night = night.night
        self.bedtime = nil; self.wakeTime = nil
        self.asleepMinutes = nil; self.inBedMinutes = nil; self.awakeMinutes = nil
        self.coreMinutes = nil; self.deepMinutes = nil; self.remMinutes = nil; self.interruptions = nil
        self.originRaw = origin.rawValue
        self.sourceID = night.source.id
        self.sourceName = night.source.name
        // Device or user-entered values are measurements. A night FORM tracked with the iPhone is
        // an estimate from movement and sound.
        self.provenanceRaw = (origin == .tracked ? Provenance.estimated : Provenance.measured).rawValue
        self.isDemo = isDemo
        self.updatedAt = .now
        apply(night)
    }

    static func key(for night: SleepNight) -> String {
        "hk|\(night.source.id)|\(Int(night.night.timeIntervalSince1970))"
    }

    func apply(_ n: SleepNight) {
        night = n.night
        bedtime = n.bedtime
        wakeTime = n.wakeTime
        asleepMinutes = n.asleepSeconds.map { $0 / 60 }
        inBedMinutes = n.inBedSeconds.map { $0 / 60 }
        awakeMinutes = n.awakeSeconds.map { $0 / 60 }
        coreMinutes = n.coreSeconds.map { $0 / 60 }
        deepMinutes = n.deepSeconds.map { $0 / 60 }
        remMinutes = n.remSeconds.map { $0 / 60 }
        interruptions = n.interruptions
        sourceName = n.source.name
        updatedAt = .now
    }

    var origin: Origin { Origin(rawValue: originRaw) ?? .manual }
    var provenance: Provenance { Provenance(rawValue: provenanceRaw) ?? .measured }

    /// Manual entries carry FormCore's manual source id so they win the one-per-night choice.
    var sleepNight: SleepNight {
        SleepNight(night: night,
                   source: origin == .manual ? .manual : SleepSource(id: sourceID, name: sourceName),
                   asleepSeconds: asleepMinutes.map { $0 * 60 }, inBedSeconds: inBedMinutes.map { $0 * 60 },
                   awakeSeconds: awakeMinutes.map { $0 * 60 }, coreSeconds: coreMinutes.map { $0 * 60 },
                   deepSeconds: deepMinutes.map { $0 * 60 }, remSeconds: remMinutes.map { $0 * 60 },
                   bedtime: bedtime, wakeTime: wakeTime, interruptions: interruptions)
    }
}

/// How you feel today. 1–5 scales, all optional to fill in.
@Model
final class RecoveryCheckIn {
    @Attribute(.unique) var id: UUID
    var date: Date
    /// 1 fresh … 5 exhausted.
    var fatigue: Int
    /// 1 none … 5 very sore.
    var soreness: Int
    /// 1 low … 5 great.
    var mood: Int
    var note: String
    var isDemo: Bool
    var createdAt: Date

    init(id: UUID = UUID(), date: Date = .now, fatigue: Int, soreness: Int, mood: Int, note: String = "", isDemo: Bool = false) {
        self.id = id; self.date = date; self.fatigue = fatigue; self.soreness = soreness; self.mood = mood
        self.note = note; self.isDemo = isDemo; self.createdAt = .now
    }
}
