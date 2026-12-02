import Foundation
import SwiftData
import FormCore

/// Two months of sample nights from two sources so the one-per-night choice is visible, ten
/// nights tracked by FORM (stages, snoring, a cough, sleep talk, scores) for the morning report
/// and its 7-night comparison, check-ins and heart series. All flagged as sample data; source ids
/// are not real app identifiers.
enum RecoveryDemo {
    static let shutEye = SleepSource(id: "demo.shuteye", name: "ShutEye (sample)")
    static let watch = SleepSource(id: "demo.applewatch", name: "Apple Watch (sample)")

    static let nights = 60
    /// Nights with nothing recorded.
    private static let missing: Set<Int> = [16, 41]
    /// Nights FORM tracked, counted back from last night (0).
    private static let tracked = [0, 1, 2, 3, 4, 5, 7, 8, 9, 10]

    /// Hours asleep and bedtime in minutes after midnight (negative = before midnight) for the
    /// night `d` nights ago: mostly 6 to 7.5 hours, with short, long and irregular nights.
    static func shape(_ d: Int) -> (hours: Double, bedMinutes: Int) {
        switch d {
        case 3: (4.6, 110) // short: up late
        case 6: (9.5, -30) // long weekend lie-in
        case 11: (5.2, 185) // irregular: asleep after 3 am
        case 20: (9.1, -45)
        case 27: (4.9, 95)
        case 34, 35: (10.1, -90) // the sick days
        case 48: (5.6, 170)
        default:
            ([6.6, 7.1, 5.9, 6.8, 7.4, 6.2, 6.9, 7.2, 6.4, 7.0, 6.7, 7.3, 6.5][d % 13],
             [-50, -30, 10, -40, -65, 0, 40, -45, -55, 15, -35, -20, -60][d % 13])
        }
    }

    @MainActor
    static func seed(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        for d in 0..<nights where !missing.contains(d) {
            guard let night = calendar.date(byAdding: .day, value: -d, to: today) else { continue }
            let (hours, bedMinutes) = shape(d)
            let bed = night.addingTimeInterval(Double(bedMinutes) * 60)
            let asleep = hours * 3600
            let inBed = asleep + 25 * 60
            context.insert(SleepEntry(night: SleepNight(night: night, source: shutEye, asleepSeconds: asleep, inBedSeconds: inBed,
                                                        bedtime: bed, wakeTime: bed.addingTimeInterval(inBed), interruptions: d % 3),
                                      origin: .demo, isDemo: true))
            // The watch covers the last two weeks too, a little differently, with stages.
            if d < 14 {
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
        seedTrackedNights(in: context, today: today, calendar: calendar)
        // Today's check-in, and one every few days before it.
        context.insert(RecoveryCheckIn(date: now, fatigue: 3, soreness: 2, mood: 4, isDemo: true))
        for d in stride(from: 3, to: nights, by: 3) {
            guard let day = calendar.date(byAdding: .day, value: -d, to: today) else { continue }
            let sick = (33...36).contains(d)
            context.insert(RecoveryCheckIn(date: day.addingTimeInterval(8 * 3600), fatigue: sick ? 5 : 2 + d % 3,
                                           soreness: d % 4 == 0 ? 3 : 2, mood: sick ? 2 : 3 + d % 2, isDemo: true))
        }
    }

    /// Nights tracked by FORM: the night files go to sample mode's own night folder (never the
    /// person's), each with its estimated entry in the sleep log. Once only.
    @MainActor
    private static func seedTrackedNights(in context: ModelContext, today: Date, calendar: Calendar) {
        guard NightStore.usesSampleFolder, NightStore.all().isEmpty else { return }
        for d in tracked {
            guard let night = calendar.date(byAdding: .day, value: -d, to: today) else { continue }
            let (hours, bedMinutes) = shape(d)
            let session = SampleNight.make(bedtime: night.addingTimeInterval(Double(bedMinutes) * 60), asleepHours: hours,
                                           latencyMinutes: d == 3 ? 42 : 12 + (d * 7) % 20, wakeUps: d % 3 == 0 ? 1 : 0,
                                           snoringMinutes: [0: 24, 4: 41, 8: 12][d] ?? 0, coughs: d == 0 ? 1 : 0,
                                           talks: d == 2 ? 1 : 0, seed: d, wakeWindowMinutes: d == 1 ? nil : 30)
            NightStore.save(session)
            if let entry = NightEstimator.sleepNight(session, calendar: calendar) {
                context.insert(SleepEntry(night: entry, origin: .tracked, isDemo: true))
            }
        }
    }

    /// Resting heart rate for the last 60 days, up a little around the sick days.
    static func restingHeartRate(now: Date = .now) -> [DatedValue] {
        series([73, 74, 75, 74, 73, 75, 74, 74, 75, 73, 74, 75, 73, 74, 76, 74, 73, 75, 74, 72, 74, 75, 73], sick: 81, now: now)
    }

    static func breathingRate(now: Date = .now) -> [DatedValue] {
        series([14.2, 14.5, 14.1, 14.4, 14.3, 14.6, 14.2, 14.4, 14.5, 14.3, 14.1, 14.4, 14.2, 14.5, 14.3, 14.4, 14.2, 14.6, 14.3, 14.4], sick: 16.1, now: now)
    }

    static func hrv(now: Date = .now) -> [DatedValue] {
        series([37, 36, 38, 35, 36, 37, 38, 36, 37, 35, 36, 38, 35, 37, 39, 36, 34, 37, 38, 35, 36, 39, 37], sick: 27, now: now)
    }

    private static func series(_ values: [Double], sick: Double, now: Date) -> [DatedValue] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return (0..<nights).reversed().compactMap { d in
            calendar.date(byAdding: .day, value: -d, to: today)
                .map { DatedValue(date: $0, value: (33...35).contains(d) ? sick : values[d % values.count]) }
        }
    }
}
