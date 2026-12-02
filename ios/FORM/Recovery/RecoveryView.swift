import SwiftUI
import SwiftData
import Charts
import FormCore

/// Readiness ring with today's decision and its main reason, three numbers, one insight, then
/// sleep, reasons, heart data and nights you logged. How you feel opens as a bottom sheet.
/// Needs a `RecoveryModel` in the environment (the Sleep page and the program provide one).
struct RecoveryView: View {
    @Environment(AppModel.self) private var model
    @Environment(RecoveryModel.self) private var recovery
    @Environment(\.modelContext) private var context
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @Query(sort: \RecoveryCheckIn.date) private var checkIns: [RecoveryCheckIn]
    @Query(sort: \WorkoutSessionRecord.startedAt) private var sessions: [WorkoutSessionRecord]
    @AppStorage("recovery.preferredSleepSource") private var preferredSource = ""
    @State private var showLogSleep = false
    @State private var showCheckIn = false

    private var snapshot: RecoverySnapshot.Result {
        RecoverySnapshot.make(sleep: sleep, checkIns: checkIns, sessions: sessions,
                              restingHeartRate: recovery.restingHeartRate, hrv: recovery.hrv,
                              preferredSourceID: preferredSource.isEmpty ? nil : preferredSource)
    }

    var body: some View {
        let r = snapshot
        ScreenScroll(funFact: .sleep) {
            summary(r)
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                overnightHeadsUp
                insight(r)
                sleepPanel(r)
                readinessPanel(r)
                heartPanel
                nightsPanel(r)
            }
        }
        .navigationTitle("Recovery")
        .canvasNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    showLogSleep = true
                } label: { Image(systemName: "plus") }
                    .canvasBarButton()
                    .accessibilityLabel("Log a night")
                    .accessibilityIdentifier("recovery.logSleep")
            }
        }
        .refreshable { await recovery.refresh(context: context, isDemo: model.isDemo, force: true) }
        .task { await recovery.refresh(context: context, isDemo: model.isDemo) }
        .sheet(isPresented: $showLogSleep) {
            SleepLogSheet(profile: model.profile, isDemo: model.isDemo)
                .formSheetStyle()
        }
        .sheet(isPresented: $showCheckIn) {
            CheckInSheet(today: r.todayCheckIn, isDemo: model.isDemo)
                .formSheetStyle()
        }
    }

    // MARK: Summary

    private func summary(_ r: RecoverySnapshot.Result) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            HStack(alignment: .center, spacing: Space.l) {
                ReadinessRing(level: r.assessment.level, size: 116, lineWidth: 12)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(Self.headline(r.assessment.proposal)).textStyle(.title).foregroundStyle(Palette.onCanvas)
                        .fixedSize(horizontal: false, vertical: true)
                    if let reason = Self.mainReason(r) {
                        Text(reason).textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if r.assessment.level == .low {
                        Label(r.assessment.foodNote, systemImage: "fork.knife")
                            .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            TrackerStats([
                TrackerStatItem(value: hours(r.lastNight?.asleepSeconds), unit: "h", label: "Last night"),
                TrackerStatItem(value: hours(r.week.averageAsleepSeconds), unit: "h", label: "7-day sleep"),
                heartStat,
            ])
        }
    }

    /// HRV when Apple Health has it, else resting heart rate, else a dash.
    private var heartStat: TrackerStatItem {
        if let hrv = recovery.hrv.last?.value { return TrackerStatItem(value: Format.number(hrv), unit: "ms", label: "HRV") }
        if let hr = recovery.restingHeartRate.last?.value { return TrackerStatItem(value: Format.number(hr), unit: "bpm", label: "Resting HR") }
        return TrackerStatItem(value: "–", label: "Heart")
    }

    private func hours(_ seconds: Double?) -> String {
        seconds.map { Format.number($0 / 3600, decimals: 1) } ?? Format.missing
    }

    static func headline(_ proposal: SessionProposalKind) -> String {
        switch proposal {
        case .asPlanned: "Train as planned"
        case .lighter: "Go lighter today"
        case .restOrWalk: "Rest or walk today"
        }
    }

    // MARK: Insight

    /// The reason behind today's decision, shown under the headline.
    static func mainReason(_ r: RecoverySnapshot.Result) -> String? {
        (r.assessment.reasons.first { $0.effect == .strongNegative || $0.effect == .negative } ?? r.assessment.reasons.first)?.text
    }

    /// One insight under the numbers: check in when today has none, else the sleep trend. The
    /// readiness decision itself is the hero, so it is not repeated here.
    private func insight(_ r: RecoverySnapshot.Result) -> some View {
        Group {
            if r.todayCheckIn == nil {
                PastelCard(.lemon) {
                    Text("How do you feel today? It shapes the plan.").textStyle(.headline)
                    Button("Check in") {
                        Haptics.tap()
                        showCheckIn = true
                    }
                        .textStyle(.headline)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityIdentifier("recovery.checkIn")
                }
            } else if let change = r.week.changeVsPriorWeekSeconds, abs(change) >= 600 {
                PastelCard(change > 0 ? .mint : .peach) {
                    Text(change > 0 ? "Sleep is up, keep going" : "Aim for an earlier night").textStyle(.headline)
                    Text("\(SleepAnalysis.durationText(abs(change))) \(change > 0 ? "more" : "less") a night than last week")
                        .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
        }
        .accessibilityIdentifier("recovery.insight")
    }

    // MARK: Readiness

    private func readinessPanel(_ r: RecoverySnapshot.Result) -> some View {
        Panel(title: "Why") {
            ForEach(Array(r.assessment.reasons.enumerated()), id: \.offset) { _, reason in
                ReasonRow(reason: reason)
            }
        }
        .accessibilityIdentifier("recovery.readiness")
    }

    // MARK: Sleep

    private func sleepPanel(_ r: RecoverySnapshot.Result) -> some View {
        let recent = Array(r.nights.suffix(14))
        let sources = RecoverySnapshot.sources(in: sleep)
        let state: ContentState<[SleepNight]>
        if !recent.isEmpty { state = .loaded(recent) } else if recovery.syncState == .syncing { state = .loading } else { state = .empty }
        return Panel(title: "Sleep") {
            ContentStateView(state: state,
                             emptyTitle: "No sleep yet",
                             emptyMessage: "Log a night or connect Apple Health.") { nights in
                SleepChart(nights: nights, average: r.week.averageAsleepSeconds.map { $0 / 3600 })
                    .accessibilityIdentifier("recovery.sleepChart")
                if let c = r.week.consistency, let spread = r.week.bedtimeSpreadMinutes {
                    Label("\(c.title), ±\(Format.number(spread)) min bedtime", systemImage: "clock")
                        .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
            }
            if let last = r.lastNight {
                Label(last.source.name, systemImage: "applewatch")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    .accessibilityLabel("Last night from \(last.source.name)")
                    .accessibilityIdentifier("recovery.source")
            }
            if sources.count > 1 {
                Picker("Preferred source", selection: $preferredSource) {
                    Text("Automatic").tag("")
                    ForEach(sources, id: \.id) { Text($0.name).tag($0.id) }
                }
                .onChange(of: preferredSource) { _, _ in Haptics.selection() }
                .accessibilityIdentifier("recovery.sourcePicker")
            }
        }
    }

    // MARK: Heart

    /// Overnight readings from a watch or band against the person's usual. Hidden without one:
    /// a phone-only person never sees an empty heart panel.
    @ViewBuilder
    private var heartPanel: some View {
        let stats: [(String, [DatedValue], String, Int)] = [
            ("Resting heart rate", recovery.restingHeartRate, "bpm", 0),
            ("Heart rate variability", recovery.hrv, "ms", 0),
            ("Breathing rate", recovery.breathingRate, "/min", 1),
            ("Wrist temperature", recovery.wristTemperature, "°C", 2),
        ].filter { !$0.1.isEmpty }
        if !stats.isEmpty {
            Panel(title: "Overnight") {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                          alignment: .leading, spacing: Space.m) {
                    ForEach(stats, id: \.0) { stat in
                        HeartStat(label: stat.0, series: stat.1, unit: stat.2, decimals: stat.3)
                    }
                }
            }
            .accessibilityIdentifier("recovery.overnight")
        }
    }

    /// Two nights in a row with two or more readings outside the usual range. Says what moved,
    /// not what it means.
    @ViewBuilder
    private var overnightHeadsUp: some View {
        if let outside = OvernightCheck.headsUp(recovery.overnightReadings, asOf: .now, calendar: .current) {
            PastelCard(.peach) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label { Text("Your overnight readings have been outside your usual range for two nights.").textStyle(.headline) }
                        icon: { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }
                    Text(outside.map { "\($0.signal.title) \($0.isHigh ? "higher" : "lower") than usual" }.joined(separator: ", ") + ".")
                        .textStyle(.subheadline)
                    Text("This often follows a hard week, alcohol, short sleep or getting ill. Take it easy today; see a doctor if you feel unwell.")
                        .textStyle(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("recovery.headsUp")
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
                        .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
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
        // One tick per night, not per pixel of the drag.
        .sensoryFeedback(.selection, trigger: selected?.id)
        .frame(minHeight: 180, maxHeight: 240)
    }
}

private struct HeartStat: View {
    let label: String
    let series: [DatedValue]
    let unit: String
    var decimals = 0

    var body: some View {
        let now = Date.now
        VStack(alignment: .leading, spacing: Space.xxs) {
            BigStat(label: label, value: series.last?.value, decimals: decimals, unit: unit, provenance: .measured)
            if let band = PersonalBaseline.band(series, asOf: now, calendar: .current) {
                Text("Usual \(Format.range(band.lowerBound, band.upperBound, decimals: decimals)) \(unit)")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            } else {
                Text("Learning your usual, \(PersonalBaseline.daysCounted(series, asOf: now, calendar: .current)) of \(PersonalBaseline.minimumDays) days")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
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
                Button("Delete", systemImage: "trash", role: .destructive) {
                    Haptics.warning()
                    delete()
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Change this night")
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
    }
}

// MARK: - Check-in

/// How you feel today, as a bottom sheet.
private struct CheckInSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let today: RecoveryCheckIn?
    let isDemo: Bool

    @State private var fatigue: Int?
    @State private var soreness: Int?
    @State private var mood: Int?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    ScaleRow(symbol: "battery.50percent", title: "Tiredness", low: "Fresh", high: "Exhausted", value: $fatigue)
                        .accessibilityIdentifier("checkin.fatigue")
                    ScaleRow(symbol: "bandage.fill", title: "Soreness", low: "None", high: "Very sore", value: $soreness)
                        .accessibilityIdentifier("checkin.soreness")
                    ScaleRow(symbol: "face.smiling", title: "Mood", low: "Low", high: "Great", value: $mood)
                        .accessibilityIdentifier("checkin.mood")
                }
                .padding(Space.gutter)
            }
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle("How you feel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
            }
            .bottomBar {
                PrimaryButton(title: today == nil ? "Save" : "Update", haptic: false) { save() }
                    .disabled(fatigue == nil || soreness == nil || mood == nil)
                    .accessibilityIdentifier("checkin.save")
            }
        }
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
        // Saved straight away: the one haptic for this tap.
        Haptics.success()
        dismiss()
    }
}

private struct ScaleRow: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let title: String
    let low: String
    let high: String
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                SymbolTile(symbol: symbol, size: 32)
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
