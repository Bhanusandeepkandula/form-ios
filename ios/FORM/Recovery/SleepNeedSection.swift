import SwiftUI
import FormCore

/// Sleep page: the last 14 nights against the goal, the sleep need from free nights, regularity,
/// usual bedtimes and when to be asleep tonight. Works from any sleep source, phone included;
/// each card shows only once it has enough nights, and missing nights are gaps, never zeros.
struct SleepNeedSection: View {
    let nights: [SleepNight]
    let lastNight: SleepNight?
    /// Stage cards show only when a watch or band records stages.
    let devices: DeviceCapabilities
    var goalSeconds: Double = Readiness.enoughSleepSeconds
    private var calendar: Calendar { .current }

    var body: some View {
        let now = Date.now
        let debt = SleepNeed.debt(nights, goalSeconds: goalSeconds, asOf: now, calendar: calendar)
        let need = SleepNeed.need(nights, asOf: now, calendar: calendar)
        let beds = SleepNeed.range(nights.compactMap(\.bedtime), asOf: now, calendar: calendar)
        let tonight = SleepNeed.tonightBedtime(wakeTimes: nights.compactMap(\.wakeTime), goalSeconds: goalSeconds,
                                               catchUpMinutes: debt?.catchUpMinutesPerNight, asOf: now, calendar: calendar)
        let regularity = SleepNeed.regularityIndex(asleepIntervals, calendar: calendar)
        if debt != nil || tonight != nil || regularity != nil {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Against your goal").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if let debt {
                    card(0, symbol: debt.isEven ? "equal.circle.fill" : "moon.zzz.fill",
                         title: debtTitle(debt), detail: debtDetail(debt))
                        .accessibilityIdentifier("sleep.debt")
                }
                if let tonight {
                    card(1, symbol: "bed.double.fill", title: "Aim to be asleep by \(ClockRange.clock(tonight))",
                         detail: "Your usual wake time, less your \(SleepTrackerPage.duration(goalSeconds)) goal"
                            + ((debt?.catchUpMinutesPerNight).map { " and \($0) min to catch up." } ?? "."))
                        .accessibilityIdentifier("sleep.tonight")
                }
                if devices.sleepStages, let lastNight {
                    let shares = SleepNeed.stageShares(lastNight: lastNight, history: nights)
                    if !shares.isEmpty { stages(shares).accessibilityIdentifier("sleep.stages") }
                }
                if let regularity {
                    card(2, symbol: "calendar", title: "Regularity \(Format.number(max(regularity, 0))) of 100 · \(SleepNeed.band(regularity.rounded()).title)",
                         detail: "How closely your sleep lines up from one day to the next."
                            + (beds.map { " Most nights you went to bed between \(ClockRange.clock($0.lower)) and \(ClockRange.clock($0.upper))." } ?? ""))
                        .accessibilityIdentifier("sleep.regularity")
                }
                card(3, symbol: "sparkles", title: need.map { "Your body seems to want about \(SleepTrackerPage.duration($0))" } ?? "Your sleep need",
                     detail: need == nil ? "Sleep in on a free day to set this. FORM reads it from your weekend mornings."
                        : "From your free nights in the last 4 weeks, when no alarm cut sleep short.")
                    .accessibilityIdentifier("sleep.need")
            }
        }
    }

    private func debtTitle(_ debt: SleepDebt) -> String {
        if debt.isEven { return "Even with your goal" }
        let amount = SleepTrackerPage.duration(abs(debt.netSeconds))
        return debt.netSeconds < 0 ? "\(amount) behind your goal" : "\(amount) ahead of your goal"
    }

    private func debtDetail(_ debt: SleepDebt) -> String {
        let span = debt.measuredNights < 14 ? "\(debt.measuredNights) nights so far" : "Last 14 nights"
        guard let minutes = debt.catchUpMinutesPerNight else { return span + "." }
        return span + ". Going to bed about \(minutes) min earlier each night this week would make it up."
    }

    /// Bedtime to wake per night, for regularity.
    private var asleepIntervals: [Date: [DateInterval]] {
        var out: [Date: [DateInterval]] = [:]
        for n in nights {
            guard let bed = n.bedtime, let wake = n.wakeTime, wake > bed else { continue }
            out[calendar.startOfDay(for: n.night), default: []].append(DateInterval(start: bed, end: wake))
        }
        return out
    }

    /// Deep, REM and core shares of last night against the usual middle half.
    private func stages(_ shares: [StageShare]) -> some View {
        PastelCard(Pastel.distinct(4)) {
            VStack(alignment: .leading, spacing: Space.s) {
                Label { Text("Last night's stages").textStyle(.headline) } icon: {
                    Image(systemName: "waveform.path.ecg").accessibilityHidden(true)
                }
                ForEach(shares, id: \.stage) { s in
                    HStack(alignment: .firstTextBaseline) {
                        Text(s.title).textStyle(.subheadline)
                        Spacer()
                        Text(Format.number(s.share * 100) + "%").textStyle(.headline).monospacedDigit()
                        Text(s.usual.map { "usual " + Format.range(($0.lowerBound * 100).rounded(), ($0.upperBound * 100).rounded()) + "%" } ?? "")
                            .textStyle(.footnote)
                            .frame(minWidth: 110, alignment: .trailing)
                    }
                }
                if shares.first?.usual == nil {
                    Text("Usual ranges appear after 5 nights with stages.").textStyle(.footnote)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func card(_ index: Int, symbol: String, title: String, detail: String) -> some View {
        PastelCard(Pastel.distinct(index)) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label { Text(title).textStyle(.headline) } icon: { Image(systemName: symbol).accessibilityHidden(true) }
                Text(detail).textStyle(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
