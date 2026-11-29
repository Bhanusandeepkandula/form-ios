import SwiftUI
import SwiftData
import Charts
import FormCore

/// Sleep history, readiness with its reasons, how you feel today, and heart data when Apple
/// Health has it. Needs a `RecoveryModel` in the environment (TrainingHomeView provides one).
struct RecoveryView: View {
    @Environment(AppModel.self) private var model
    @Environment(RecoveryModel.self) private var recovery
    @Environment(\.modelContext) private var context
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @Query(sort: \RecoveryCheckIn.date) private var checkIns: [RecoveryCheckIn]
    @Query(sort: \WorkoutSessionRecord.startedAt) private var sessions: [WorkoutSessionRecord]
    @AppStorage("recovery.preferredSleepSource") private var preferredSource = ""
    @State private var showLogSleep = false

    private var snapshot: RecoverySnapshot.Result {
        RecoverySnapshot.make(sleep: sleep, checkIns: checkIns, sessions: sessions,
                              restingHeartRate: recovery.restingHeartRate, hrv: recovery.hrv,
                              preferredSourceID: preferredSource.isEmpty ? nil : preferredSource)
    }

    var body: some View {
        let r = snapshot
        ScreenScroll {
            summary(r)
        } content: {
            readinessPanel(r)
            sleepPanel(r)
            CheckInPanel(today: r.todayCheckIn, isDemo: model.isDemo)
            heartPanel
            nightsPanel(r)
        }
        .navigationTitle("Recovery")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .formNavigationSubtitle(r.assessment.level.sentence)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLogSleep = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log a night")
                    .accessibilityIdentifier("recovery.logSleep")
            }
        }
        .refreshable { await recovery.refresh(context: context, isDemo: model.isDemo, force: true) }
        .task { await recovery.refresh(context: context, isDemo: model.isDemo) }
        .sheet(isPresented: $showLogSleep) {
            ManualSleepSheet(profile: model.profile, isDemo: model.isDemo)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Summary

    private func summary(_ r: RecoverySnapshot.Result) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            HStack(alignment: .top) {
                BigStat(label: "Last night", value: r.lastNight?.asleepHours, decimals: 1, unit: "h", provenance: .measured)
                BigStat(label: "7-day average", value: r.week.averageAsleepSeconds.map { $0 / 3600 }, decimals: 1, unit: "h", provenance: .measured)
                BigStat(label: "Bedtime spread", value: r.week.bedtimeSpreadMinutes, unit: "min", provenance: .measured)
            }
            Text(r.assessment.proposal.title).textStyle(.headline)
            if r.assessment.level == .low {
                Text(r.assessment.foodNote).textStyle(.callout).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Readiness

    private func readinessPanel(_ r: RecoverySnapshot.Result) -> some View {
        Panel(title: "Readiness", subtitle: "\(r.assessment.level.title). From sleep, how you feel and heart data you have.") {
            ForEach(Array(r.assessment.reasons.enumerated()), id: \.offset) { _, reason in
                ReasonRow(reason: reason)
            }
            Text("No score. Just the reasons, so you can judge them.")
                .textStyle(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("recovery.readiness")
    }

    // MARK: Sleep

    private func sleepPanel(_ r: RecoverySnapshot.Result) -> some View {
        let recent = Array(r.nights.suffix(14))
        let sources = RecoverySnapshot.sources(in: sleep)
        let state: ContentState<[SleepNight]>
        if !recent.isEmpty { state = .loaded(recent) } else if recovery.syncState == .syncing { state = .loading } else { state = .empty }
        return Panel(title: "Sleep", subtitle: recent.isEmpty ? nil : "Last 14 nights") {
            ContentStateView(state: state,
                             emptyTitle: "No sleep data yet",
                             emptyMessage: "Log a night, or let ShutEye or your watch save sleep to Apple Health.") { nights in
                SleepChart(nights: nights, average: r.week.averageAsleepSeconds.map { $0 / 3600 })
                    .accessibilityIdentifier("recovery.sleepChart")
                if let c = r.week.consistency, let spread = r.week.bedtimeSpreadMinutes {
                    Text("\(c.title), about \(Format.number(spread)) min either way").textStyle(.callout).foregroundStyle(.secondary)
                }
                if let change = r.week.changeVsPriorWeekSeconds, abs(change) >= 600 {
                    Text("\(SleepAnalysis.durationText(abs(change))) \(change > 0 ? "more" : "less") a night than the week before")
                        .textStyle(.callout).foregroundStyle(.secondary)
                }
            }
            if let last = r.lastNight {
                Text("Last night from \(last.source.name)").textStyle(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("recovery.source")
            }
            if sources.count > 1 {
                Picker("Preferred source", selection: $preferredSource) {
                    Text("Automatic").tag("")
                    ForEach(sources, id: \.id) { Text($0.name).tag($0.id) }
                }
                .accessibilityIdentifier("recovery.sourcePicker")
                Text("When two apps record the same night, FORM uses one so nothing counts twice.")
                    .textStyle(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: Space.s) {
                SecondaryButton(title: "Log a night") { showLogSleep = true }
                if !model.isDemo, recovery.healthAvailable {
                    SecondaryButton(title: "Connect Health") {
                        Task { await recovery.connectHealth(context: context, isDemo: model.isDemo) }
                    }
                    .accessibilityIdentifier("recovery.connectHealth")
                }
            }
            if let synced = recovery.lastSync {
                Text("Checked Apple Health \(synced.formatted(.relative(presentation: .named)))")
                    .textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Heart

    private var heartPanel: some View {
        Panel(title: "Heart") {
            let hr = recovery.restingHeartRate
            let hrv = recovery.hrv
            ContentStateView(state: hr.isEmpty && hrv.isEmpty ? .empty : .loaded((hr, hrv)),
                             emptyTitle: "No heart data in Apple Health",
                             emptyMessage: "An Apple Watch adds resting heart rate and heart rate variability.") { values in
                HStack(alignment: .top) {
                    HeartStat(label: "Resting heart rate", series: values.0, unit: "bpm")
                    HeartStat(label: "Heart rate variability", series: values.1, unit: "ms")
                }
                Text("Compared with your own last 4 weeks, not a population norm.")
                    .textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Nights

    private func nightsPanel(_ r: RecoverySnapshot.Result) -> some View {
        let manual = sleep.filter { $0.origin == .manual }.suffix(7).reversed()
        return Group {
            if !manual.isEmpty {
                Panel(title: "Nights you logged") {
                    VStack(spacing: 0) {
                        ForEach(Array(manual.enumerated()), id: \.element.id) { i, entry in
                            if i > 0 { RowDivider() }
                            ManualNightRow(entry: entry) {
                                context.delete(entry)
                                try? context.save()
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Chart

private struct SleepChart: View {
    @Environment(\.surfaceTone) private var tone
    let nights: [SleepNight]
    let average: Double?
    @State private var selection: Date?

    private var selected: SleepNight? {
        guard let selection else { return nil }
        return nights.min { abs($0.night.timeIntervalSince(selection)) < abs($1.night.timeIntervalSince(selection)) }
    }

    var body: some View {
        Chart {
            ForEach(nights) { n in
                if let hours = n.asleepHours {
                    BarMark(x: .value("Night", n.night, unit: .day), y: .value("Hours asleep", hours), width: .ratio(0.55))
                        .foregroundStyle(hours < 5 ? tone.attention : tone.accent)
                        .cornerRadius(3)
                        .opacity(selected == nil || selected?.id == n.id ? 1 : 0.4)
                        .accessibilityLabel(n.night.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue("\(SleepAnalysis.durationText(n.asleepSeconds)) asleep, from \(n.source.name)")
                }
            }
            if let average {
                RuleMark(y: .value("7-day average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(tone.ink)
                    .annotation(position: .top, alignment: .leading) {
                        Text("7-day average").textStyle(.caption).foregroundStyle(tone.ink2)
                    }
                    .accessibilityHidden(true)
            }
            if let s = selected {
                RuleMark(x: .value("Selected", s.night, unit: .day))
                    .foregroundStyle(tone.hairline)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(SleepAnalysis.durationText(s.asleepSeconds)).textStyle(.headline)
                            Text(s.source.name).textStyle(.caption)
                        }
                        .foregroundStyle(tone.onAccent)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).fill(tone.accent))
                    }
            }
        }
        .chartYScale(domain: 0...max(10, (nights.compactMap(\.asleepHours).max() ?? 8) + 1))
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0.0, 4.0, 7.0, 9.0]) { _ in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartXSelection(value: $selection)
        .sensoryFeedback(.selection, trigger: selection)
        .frame(minHeight: 180, maxHeight: 240)
    }
}

private struct HeartStat: View {
    let label: String
    let series: [DatedValue]
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            BigStat(label: label, value: series.last?.value, unit: unit, provenance: .measured)
            if let base = Readiness.baseline(series) {
                Text("Usually \(Format.number(base)) \(unit)").textStyle(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Needs a week of data to compare").textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ManualNightRow: View {
    @Environment(\.surfaceTone) private var tone
    let entry: SleepEntry
    let delete: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.night.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).textStyle(.headline).foregroundStyle(tone.ink)
                Text("\(SleepAnalysis.durationText(entry.asleepMinutes.map { $0 * 60 })) asleep")
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer()
            ProvenanceTag(provenance: entry.provenance)
            Menu {
                Button("Delete", systemImage: "trash", role: .destructive) { delete() }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Change this night")
        }
        .frame(minHeight: 52)
    }
}

// MARK: - Check-in

private struct CheckInPanel: View {
    @Environment(\.modelContext) private var context
    let today: RecoveryCheckIn?
    let isDemo: Bool

    @State private var fatigue: Int?
    @State private var soreness: Int?
    @State private var mood: Int?
    @State private var savedTick = 0

    var body: some View {
        Panel(title: "How you feel today", subtitle: today == nil ? "Takes a few seconds" : "Saved. Change it any time today.") {
            ScaleRow(title: "Tiredness", low: "Fresh", high: "Exhausted", value: $fatigue)
                .accessibilityIdentifier("checkin.fatigue")
            ScaleRow(title: "Soreness", low: "None", high: "Very sore", value: $soreness)
                .accessibilityIdentifier("checkin.soreness")
            ScaleRow(title: "Mood", low: "Low", high: "Great", value: $mood)
                .accessibilityIdentifier("checkin.mood")
            PrimaryButton(title: today == nil ? "Save check-in" : "Update check-in", isEnabled: fatigue != nil && soreness != nil && mood != nil) {
                save()
            }
            .accessibilityIdentifier("checkin.save")
        }
        .sensoryFeedback(.success, trigger: savedTick)
        .onAppear {
            fatigue = today?.fatigue; soreness = today?.soreness; mood = today?.mood
        }
    }

    private func save() {
        guard let fatigue, let soreness, let mood else { return }
        if let today {
            today.fatigue = fatigue; today.soreness = soreness; today.mood = mood; today.date = .now
        } else {
            context.insert(RecoveryCheckIn(fatigue: fatigue, soreness: soreness, mood: mood, isDemo: isDemo))
        }
        try? context.save()
        savedTick += 1
    }
}

private struct ScaleRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let low: String
    let high: String
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(title).textStyle(.headline).foregroundStyle(tone.ink)
                Spacer()
                Text("1 \(low.lowercased()), 5 \(high.lowercased())").textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            HStack(spacing: Space.xs) {
                ForEach(1...5, id: \.self) { n in
                    ChoiceChip(title: "\(n)", isSelected: value == n) { value = n }
                        .accessibilityLabel("\(title) \(n) of 5")
                }
            }
        }
    }
}

// MARK: - Manual sleep

struct ManualSleepSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let profile: Profile?
    let isDemo: Bool

    @State private var bedtime = Date.now
    @State private var wake = Date.now
    @State private var awakeMinutes = 0
    @State private var prepared = false

    private var night: SleepNight? {
        SleepAnalysis.manualNight(bedtime: bedtime, wakeTime: wake, awakeMinutes: Double(awakeMinutes), calendar: .current)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Numeral(value: night.map { Format.number(($0.asleepSeconds ?? 0) / 3600, decimals: 1) } ?? "—", unit: "hours asleep",
                            style: .numeralLarge)
                        .animation(Motion.number, value: awakeMinutes)
                        .listRowBackground(Color.clear)
                }
                Section {
                    DatePicker("Went to sleep", selection: $bedtime, in: ...Date.now)
                    DatePicker("Woke up", selection: $wake, in: ...Date.now)
                    Stepper(value: $awakeMinutes, in: 0...240, step: 5) {
                        LabeledContent("Awake in the night", value: "\(awakeMinutes) min")
                    }
                } footer: {
                    if night == nil {
                        Text("Wake time needs to be after bedtime, within 20 hours.")
                    } else {
                        Text("Replaces any night you logged for the same date. Apple Health nights stay as they are.")
                    }
                }
            }
            .navigationTitle("Log a night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(night == nil)
                        .accessibilityIdentifier("sleep.save")
                }
            }
        }
        .onAppear(perform: prepare)
    }

    /// Defaults to last night at your usual times (2:00 to 9:00 for the fixture).
    private func prepare() {
        guard !prepared else { return }
        prepared = true
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let bedMinutes = profile?.bedtimeMinutes ?? 23 * 60
        let wakeMinutes = profile?.wakeMinutes ?? 7 * 60
        var bed = today.addingTimeInterval(Double(bedMinutes) * 60)
        if bedMinutes >= 12 * 60 { bed = bed.addingTimeInterval(-86_400) }
        let wakeTime = today.addingTimeInterval(Double(wakeMinutes) * 60)
        bedtime = min(bed, .now)
        wake = min(wakeTime, .now)
    }

    private func save() {
        guard let night else { return }
        let manual = SleepEntry.Origin.manual.rawValue
        let key = night.night
        let descriptor = FetchDescriptor<SleepEntry>(predicate: #Predicate { $0.originRaw == manual && $0.night == key })
        for old in (try? context.fetch(descriptor)) ?? [] { context.delete(old) }
        context.insert(SleepEntry(night: night, origin: .manual, isDemo: isDemo))
        try? context.save()
        dismiss()
    }
}
