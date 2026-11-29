import Foundation
import SwiftData
import FormCore

/// Sample nights from two sources so the one-per-night choice is visible, plus a check-in and
/// heart series. All flagged as sample data; source ids are not real app identifiers.
enum RecoveryDemo {
    static let shutEye = SleepSource(id: "demo.shuteye", name: "ShutEye (sample)")
    static let watch = SleepSource(id: "demo.applewatch", name: "Apple Watch (sample)")

    @MainActor
    static func seed(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // Hours asleep, bedtime minutes after midnight (negative = before midnight), oldest first.
        let pattern: [(Double, Int)] = [(6.6, 125), (7.1, 110), (5.9, 160), (6.8, 120), (7.4, 95), (6.2, 140), (5.4, 185),
                                        (6.9, 115), (7.2, 105), (6.4, 150), (7.0, 120), (6.7, 130), (7.3, 100), (6.6, 125)]
        for (i, entry) in pattern.enumerated() {
            guard let night = calendar.date(byAdding: .day, value: i - pattern.count + 1, to: today) else { continue }
            let bed = night.addingTimeInterval(Double(entry.1) * 60)
            let asleep = entry.0 * 3600
            let inBed = asleep + 25 * 60
            context.insert(SleepEntry(night: SleepNight(night: night, source: shutEye, asleepSeconds: asleep, inBedSeconds: inBed,
                                                        bedtime: bed, wakeTime: bed.addingTimeInterval(inBed), interruptions: 1),
                                      origin: .demo, isDemo: true))
            // The watch covers the last week too, a little differently, with stages.
            if i >= pattern.count - 7 {
                let watchAsleep = asleep - 12 * 60
                context.insert(SleepEntry(night: SleepNight(night: night, source: watch, asleepSeconds: watchAsleep,
                                                            inBedSeconds: inBed, awakeSeconds: 20 * 60,
                                                            coreSeconds: watchAsleep * 0.55, deepSeconds: watchAsleep * 0.2,
                                                            remSeconds: watchAsleep * 0.25,
                                                            bedtime: bed.addingTimeInterval(10 * 60),
                                                            wakeTime: bed.addingTimeInterval(inBed), interruptions: 2),
                                          origin: .demo, isDemo: true))
            }
        }
        context.insert(RecoveryCheckIn(date: now, fatigue: 3, soreness: 2, mood: 4, isDemo: true))
    }

    static func restingHeartRate(now: Date = .now) -> [DatedValue] {
        series([74, 75, 73, 74, 76, 74, 73, 75, 74, 72, 74, 75, 73, 74], now: now)
    }

    static func hrv(now: Date = .now) -> [DatedValue] {
        series([36, 38, 35, 37, 39, 36, 34, 37, 38, 35, 36, 39, 37, 36], now: now)
    }

    private static func series(_ values: [Double], now: Date) -> [DatedValue] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return values.enumerated().compactMap { i, v in
            calendar.date(byAdding: .day, value: i - values.count + 1, to: today).map { DatedValue(date: $0, value: v) }
        }
    }
}
