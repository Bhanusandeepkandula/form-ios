import AVFoundation
import HealthKit
import SwiftUI
import SwiftData
import FormCore

/// The morning report for one tracked night: time asleep, the estimated timeline (awake, light,
/// deep, labelled as estimated from movement and sound), when you fell asleep, the score with
/// every point explained, how it compares with the last 7 nights, and the sounds heard (with
/// playback when a clip was kept). The night is in the sleep log already; Apple Health only on
/// request. Delete removes the night, its clips and its log entry.
struct NightReportView: View {
    let nightID: UUID
    /// One night per date from the sleep log, for the comparison.
    let history: [SleepNight]
    let isDemo: Bool

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var nights: [NightSession] = []
    @State private var summaries: [UUID: NightSummary] = [:]
    @State private var selectedID: UUID?
    @State private var loaded = false
    @State private var player = NightClipPlayer()
    @State private var confirmDelete = false
    @State private var isSavingToHealth = false
    @State private var healthFailed = false
    @State private var healthAvailable = HKHealthStore.isHealthDataAvailable()
    @State private var vitals = NightVitals()
    @State private var healthMessage: String?

    private var calendar: Calendar { .current }
    private var night: NightSession? { nights.first { $0.id == selectedID } }

    enum Part: String, CaseIterable, Identifiable {
        case stages, sounds, vitals, diary, environment
        var id: String { rawValue }
        var title: String {
            switch self {
            case .stages: "Sleep stages"
            case .sounds: "Sounds"
            case .vitals: "Vitals"
            case .diary: "Diary"
            case .environment: "Environment"
            }
        }
        var symbol: String {
            switch self {
            case .stages: "bed.double.fill"
            case .sounds: "waveform"
            case .vitals: "heart.fill"
            case .diary: "book.closed.fill"
            case .environment: "speaker.wave.2.fill"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if let night, let s = summaries[night.id] {
                        VStack(spacing: 0) {
                            header(night, s)
                            details(night, s, proxy: proxy)
                        }
                    } else if loaded {
                        Text("This night is no longer on this iPhone.")
                            .textStyle(.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(Space.xl)
                    }
                }
                .background(Palette.surface)
            }
            .navigationTitle(night.map { Self.title($0) } ?? "Night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.canvasNight, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.tap()
                        dismiss()
                    }
                    .accessibilityIdentifier("nightReport.done")
                }
            }
        }
        .onAppear(perform: load)
        .task(id: selectedID) { await loadVitals() }
        .onDisappear { player.stop() }
        .alert("Delete this night?", isPresented: $confirmDelete) {
            Button("Delete night", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Removes the night, its clips and its entry in your sleep log from this iPhone.")
        }
        .accessibilityIdentifier("nightReport")
    }

    // MARK: Header (night canvas)

    private func header(_ night: NightSession, _ s: NightSummary) -> some View {
        let score = NightScore.make(s)
        let quality = NightQuality.make(s, comparison: comparison(s))
        let focus = quality.focus(s)
        return VStack(spacing: Space.l) {
            weekStrip
            NightScoreGauge(value: score?.value)
            VStack(spacing: Space.m) {
                HStack(spacing: Space.l) {
                    NightQualityBar(title: "Sufficiency", value: quality.sufficiency)
                    NightQualityBar(title: "Efficiency", value: quality.efficiency)
                }
                HStack(spacing: Space.l) {
                    NightQualityBar(title: "Recovery", value: quality.recovery)
                    NightQualityBar(title: "Consistency", value: quality.consistency)
                }
            }
            NightFocusCard(focus: focus)
            if night.endedEarly {
                Notice(text: "Tracking stopped at \(Self.time(night.recordedEnd)), most likely because iOS closed FORM. The night shows up to there.",
                       isAttention: true)
            } else if night.wokeBy == .smart, let woke = night.wokeAt {
                Notice(text: "The smart alarm woke you at \(Self.time(woke)), in a lighter moment.")
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.s)
        .padding(.bottom, Space.xl)
        .frame(maxWidth: .infinity)
        .tone(.night)
        // Reaches up under the bar and past the top when pulled down.
        .background { Palette.canvasNight.padding(.top, -800) }
    }

    /// The seven nights ending with today (or the night shown, if older), each with its score ring.
    private var weekStrip: some View {
        let days = stripDays
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let found = session(on: day)
                let score = found.flatMap { summaries[$0.id] }.flatMap { NightScore.make($0) }?.value
                NightDayChip(day: day, score: score, hasNight: found != nil, selected: found != nil && found?.id == selectedID) {
                    guard let found else { return }
                    Haptics.selection()
                    player.stop()
                    withAnimation(.snappy) { selectedID = found.id }
                }
            }
        }
    }

    // MARK: Details (white)

    private func details(_ night: NightSession, _ s: NightSummary, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            jumpBar(proxy)
            VStack(alignment: .leading, spacing: Space.xl) {
                stages(night, s).id(Part.stages)
                sounds(night, s).id(Part.sounds)
                vitalsSection(night).id(Part.vitals)
                diary(night).id(Part.diary)
                environment(night).id(Part.environment)
                comparisonSection(s)
                scoreDetails(s)
                actions(night)
            }
            .padding(.horizontal, Space.gutter)
        }
        .padding(.vertical, Space.l)
        .tone(.panel)
    }

    private func jumpBar(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(Part.allCases) { part in
                    Button {
                        Haptics.selection()
                        withAnimation(.snappy) { proxy.scrollTo(part, anchor: .top) }
                    } label: {
                        Label(part.title, systemImage: part.symbol)
                            .textStyle(.subheadline)
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, Space.m)
                            .frame(minHeight: Size.minTouch)
                            .background(Capsule().fill(Palette.elevated))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Scrolls to \(part.title)")
                }
            }
        }
        .contentMargins(.horizontal, Space.gutter, for: .scrollContent)
        .scrollIndicators(.hidden)
    }

    private func stages(_ night: NightSession, _ s: NightSummary) -> some View {
        let days = stripDays
        let labels = days.map { $0.formatted(.dateTime.weekday(.narrow)) }
        let selectedIndex = days.firstIndex { SleepAnalysis.nightKey(for: night.start, calendar: calendar) == $0 } ?? days.count - 1
        let week = days.map { day in session(on: day).flatMap { summaries[$0.id] } }
        let asleep = week.map { $0.map { $0.asleepSeconds / 3600 } }
        let inBed = week.map { $0.map { $0.inBedSeconds / 3600 } }
        let deep = week.map { w in w.flatMap { $0.motionAvailable && $0.asleepSeconds > 0 ? $0.deepSeconds / $0.asleepSeconds : nil } }
        let latency = week.map { $0.flatMap(\.latencySeconds).map { $0 / 60 } }
        return section("Sleep stages") {
            NightTimelineChart(segments: NightEstimator.timeline(night), start: night.start, end: night.recordedEnd, summary: s)
            HStack(spacing: Space.l) {
                legend("Awake", s.awakeSeconds, color: Palette.attention)
                legend("Light", s.lightSeconds, color: Palette.panelAccent.opacity(0.5))
                if s.motionAvailable {
                    legend("Deep", s.deepSeconds, color: Palette.panelAccent)
                    legend("REM", s.remSeconds, color: Palette.seriesSleep)
                }
            }
            if s.motionAvailable, s.asleepSeconds > 0 {
                TrackerStats([
                    TrackerStatItem(value: Self.percent(s.lightSeconds, of: s.asleepSeconds), unit: "%", label: "Light"),
                    TrackerStatItem(value: Self.percent(s.deepSeconds, of: s.asleepSeconds), unit: "%", label: "Deep"),
                    TrackerStatItem(value: Self.percent(s.remSeconds, of: s.asleepSeconds), unit: "%", label: "REM"),
                ])
            }
            Text(s.motionAvailable
                 ? "Estimated from movement, sound and phone use. REM comes from sleep cycle timing, a phone can't measure it."
                 : "Estimated from sound. The phone felt no movement, so deep and REM sleep can't be told apart. Put the phone on the mattress next time.")
                .textStyle(.footnote)
                .foregroundStyle(Palette.inkSecondary)
            phoneUse(night)
            VStack(spacing: Space.m) {
                NightMetricCard(symbol: "clock.fill", title: "Time asleep",
                                value: SleepTrackerPage.duration(s.asleepSeconds), unit: nil,
                                detail: average(asleep).map { "Week avg \(SleepAnalysis.durationText($0 * 3600))" } ?? "Your first tracked night",
                                status: NightStatus.asleep(s.asleepSeconds),
                                bars: asleep, labels: labels, selected: selectedIndex, goal: 7)
                NightMetricCard(symbol: "alarm.fill", title: "Time in bed",
                                value: SleepTrackerPage.duration(s.inBedSeconds), unit: nil,
                                detail: "\(Self.time(night.start)) to \(Self.time(night.recordedEnd))",
                                status: nil, bars: inBed, labels: labels, selected: selectedIndex, goal: nil)
                if s.motionAvailable, s.asleepSeconds > 0 {
                    let share = s.deepSeconds / s.asleepSeconds
                    NightMetricCard(symbol: "moon.fill", title: "Deep sleep",
                                    value: "\(Int((share * 100).rounded()))", unit: "%",
                                    detail: average(deep).map { "Week avg \(Int(($0 * 100).rounded()))%" } ?? "",
                                    status: NightStatus.deep(share: share),
                                    bars: deep, labels: labels, selected: selectedIndex, goal: NightQuality.deepTarget)
                }
                if let l = s.latencySeconds {
                    NightMetricCard(symbol: "bed.double.fill", title: "Fell asleep in",
                                    value: "\(Int((l / 60).rounded()))", unit: "min",
                                    detail: average(latency).map { "Week avg \(Int($0.rounded())) min" } ?? "",
                                    status: NightStatus.latency(seconds: l),
                                    bars: latency, labels: labels, selected: selectedIndex, goal: 20)
                }
            }
        }
    }

    @ViewBuilder
    private func phoneUse(_ night: NightSession) -> some View {
        let uses = (night.phoneUses ?? []).sorted { $0.start < $1.start }
        if !uses.isEmpty {
            Text("Phone use").textStyle(.headline).foregroundStyle(Palette.ink).padding(.top, Space.xs)
            GroupedPanel(nil) {
                ForEach(uses) { use in
                    HStack(spacing: Space.s) {
                        Image(systemName: use.kind == .unlocked ? "iphone" : "hand.raised.fill")
                            .font(.body)
                            .foregroundStyle(Palette.ink)
                            .frame(width: 28)
                            .accessibilityHidden(true)
                        Text(Self.phoneUseText(use, nightEnd: night.recordedEnd))
                            .textStyle(.body)
                            .foregroundStyle(Palette.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, Space.s)
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Counted as awake.").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
    }

    static func phoneUseText(_ use: NightPhoneUse, nightEnd: Date) -> String {
        let end = use.end ?? nightEnd
        switch use.kind {
        case .unlocked: return "Phone used \(time(use.start)) to \(time(end))"
        case .pickedUp:
            return end.timeIntervalSince(use.start) > 90 ? "Phone picked up \(time(use.start)) to \(time(end))"
                                                          : "Phone picked up at \(time(use.start))"
        }
    }

    private static func percent(_ part: Double, of whole: Double) -> String {
        "\(Int((part / max(whole, 1) * 100).rounded()))"
    }

    private func legend(_ title: String, _ seconds: Double, color: Color) -> some View {
        HStack(spacing: Space.xs) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12).accessibilityHidden(true)
            Text(title).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            Text(SleepAnalysis.durationText(seconds)).textStyle(.footnote).foregroundStyle(Palette.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func sounds(_ night: NightSession, _ s: NightSummary) -> some View {
        section("Sounds") {
            if !night.soundDetection {
                Text(night.microphone ? "Sound detection was off." : "The microphone wasn't allowed, so no sounds were checked.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkSecondary)
            } else if !night.minutes.isEmpty, night.minutes.allSatisfy({ $0.level == nil }) {
                Text("The microphone didn't record this night, so no sounds were checked.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkSecondary)
            } else {
                TrackerStats([
                    TrackerStatItem(value: "\(s.snoringMinutes)", unit: "min", label: "Snoring"),
                    TrackerStatItem(value: "\(s.snoringEvents)", label: "Snore bouts"),
                    TrackerStatItem(value: "\(s.talkCount)", label: "Sleep talk"),
                    TrackerStatItem(value: "\(s.coughCount)", label: "Coughs"),
                ])
                if night.events.isEmpty {
                    Text("No snoring, sleep talk or coughs heard.").textStyle(.body).foregroundStyle(Palette.inkSecondary)
                } else {
                    Text("Recordings").textStyle(.headline).foregroundStyle(Palette.ink).padding(.top, Space.xs)
                    GroupedPanel(nil) {
                        ForEach(night.events.sorted { $0.start < $1.start }) { event in
                            eventRow(event, in: night)
                        }
                    }
                    Text(night.events.contains(where: { $0.clipFile != nil })
                         ? "Clips stay on this iPhone and are deleted after \(NightStore.clipDays) days."
                         : "Turn on Keep clips when you start a night to play these back.")
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }

    private func eventRow(_ event: NightEvent, in night: NightSession) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: event.kind.symbol)
                .font(.body)
                .foregroundStyle(Palette.ink)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(event.kind.title).textStyle(.body).foregroundStyle(Palette.ink)
                Text("\(Self.time(event.start)), \(Self.seconds(event.duration))")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s)
            if let clip = event.clipFile {
                let playing = player.playing == event.id
                Button {
                    Haptics.tap()
                    player.toggle(event.id, file: clip)
                } label: {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.body)
                        .foregroundStyle(Palette.ink)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? "Stop clip" : "Play clip")
                Button {
                    Haptics.warning()
                    if playing { player.stop() }
                    replace(NightStore.deleteClip(event.id, in: night))
                } label: {
                    Image(systemName: "trash")
                        .font(.body)
                        .foregroundStyle(Palette.attention)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete clip")
            }
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
    }

    @ViewBuilder
    private func vitalsSection(_ night: NightSession) -> some View {
        section("Nightly vitals") {
            if !vitals.isEmpty {
                GroupedPanel(nil) {
                    if let heart = vitals.heart {
                        vitalRow("heart.fill", "Heart rate", Format.number(heart.average), "bpm",
                                 "Low \(Format.number(heart.low)), high \(Format.number(heart.high))")
                    }
                    if let breathing = vitals.breathing {
                        vitalRow("lungs.fill", "Breathing rate", Format.number(breathing.average, decimals: 1), "/min",
                                 "Low \(Format.number(breathing.low, decimals: 1)), high \(Format.number(breathing.high, decimals: 1))")
                    }
                    if let oxygen = vitals.oxygen {
                        vitalRow("drop.fill", "Blood oxygen", Format.number(oxygen.average * 100), "%",
                                 "Lowest \(Format.number(oxygen.low * 100))%")
                    }
                }
                Text("From Apple Health, between \(Self.time(night.start)) and \(Self.time(night.recordedEnd)).")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            } else {
                Text(isDemo
                     ? "Sample nights have no vitals. With an Apple Watch on at night, heart rate, breathing rate and blood oxygen show up here."
                     : "Wear an Apple Watch to bed and FORM reads your heart rate, breathing rate and blood oxygen for the night from Apple Health.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkSecondary)
                if !isDemo, healthAvailable {
                    SecondaryButton(title: "Connect Apple Health", systemImage: "heart.fill") {
                        Task {
                            healthMessage = await HealthKitService.shared.connect()
                            await loadVitals()
                        }
                    }
                    .accessibilityIdentifier("nightReport.vitals.connect")
                    if let healthMessage {
                        Text(healthMessage).textStyle(.footnote).foregroundStyle(Palette.attention)
                    }
                }
            }
        }
    }

    private func vitalRow(_ symbol: String, _ title: String, _ value: String, _ unit: String, _ detail: String) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol).font(.body).foregroundStyle(Palette.panelAccent).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).textStyle(.body).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: Space.s)
            Numeral(value: value, unit: unit, style: .numeralMedium)
        }
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .combine)
    }

    private func diary(_ night: NightSession) -> some View {
        section("Sleep diary") {
            Text("How did you wake up?").textStyle(.headline).foregroundStyle(Palette.ink)
            HStack(spacing: Space.xs) {
                ForEach(WakeMood.allCases) { mood in
                    let on = night.mood == mood
                    Button {
                        Haptics.selection()
                        var updated = night
                        updated.mood = on ? nil : mood
                        save(updated)
                    } label: {
                        VStack(spacing: Space.xxs) {
                            Image(systemName: mood.symbol).font(.title3)
                            Text(mood.title).textStyle(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(on ? Palette.onPanelAccent : Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                            .fill(on ? Palette.panelAccent : Palette.elevated))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mood.title)
                    .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
                }
            }
            if let mood = night.mood {
                Text(mood.sentence).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            Text("Before bed").textStyle(.headline).foregroundStyle(Palette.ink).padding(.top, Space.xs)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.xs)], alignment: .leading, spacing: Space.xs) {
                ForEach(BedtimeTag.allCases) { tag in
                    let on = night.tags?.contains(tag) ?? false
                    Button {
                        Haptics.selection()
                        var updated = night
                        var tags = updated.tags ?? []
                        if on { tags.removeAll { $0 == tag } } else { tags.append(tag) }
                        updated.tags = tags
                        save(updated)
                    } label: {
                        Label(tag.title, systemImage: tag.symbol)
                            .textStyle(.subheadline)
                            .lineLimit(1)
                            .foregroundStyle(on ? Palette.onPanelAccent : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                            .background(Capsule().fill(on ? Palette.panelAccent : Palette.elevated))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
                }
            }
            Text("Your notes stay on this iPhone. Over time FORM shows which ones change your nights.")
                .textStyle(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
    }

    private func environment(_ night: NightSession) -> some View {
        section("Environment") {
            if let noise = NightNoise.make(night) {
                Label(noise.verdict.title, systemImage: noise.verdict == .quiet ? "speaker.fill" : "speaker.wave.3.fill")
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                NightNoiseChart(noise: noise, start: night.start, end: night.recordedEnd)
                TrackerStats([
                    TrackerStatItem(value: "\(noise.loudMinutes)", unit: "min", label: "Loud"),
                    TrackerStatItem(value: Self.time(noise.noisiest), label: "Noisiest"),
                ])
                Text("Loudness compared with your room's own quiet level. An iPhone microphone isn't a sound meter, so FORM doesn't show decibels.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            } else {
                Text("The microphone was off, so the room wasn't measured.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private func comparisonSection(_ s: NightSummary) -> some View {
        if let compared = comparison(s) {
            section("Your last 7 nights") {
                if compared.lines.isEmpty {
                    Text("A few more nights in your sleep log and this night compares with your week.")
                        .textStyle(.body)
                        .foregroundStyle(Palette.inkSecondary)
                } else {
                    ForEach(compared.lines, id: \.self) { line in
                        Text(line).textStyle(.body).foregroundStyle(Palette.ink)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func scoreDetails(_ s: NightSummary) -> some View {
        if let score = NightScore.make(s) {
            section("How the score adds up") {
                GroupedPanel(nil) {
                    ForEach(score.parts) { part in
                        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(part.title).textStyle(.body).foregroundStyle(Palette.ink)
                                Text(part.detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                            }
                            Spacer(minLength: Space.s)
                            Text("\(part.points) of \(part.maximum)").textStyle(.body).foregroundStyle(Palette.ink)
                                .monospacedDigit()
                        }
                        .padding(.vertical, Space.s)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text(NightScore.explanation).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private func actions(_ night: NightSession) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !isDemo, healthAvailable, !NightEstimator.asleepIntervals(night).isEmpty {
                if night.savedToHealth {
                    Label("Saved to Apple Health", systemImage: "checkmark")
                        .textStyle(.body)
                        .foregroundStyle(Palette.inkSecondary)
                } else {
                    // The title says the save is under way; Apple Health can take a moment.
                    SecondaryButton(title: isSavingToHealth ? "Saving to Apple Health" : "Save to Apple Health",
                                    systemImage: "heart.fill") {
                        Task { await saveToHealth(night) }
                    }
                    .disabled(isSavingToHealth)
                    .accessibilityIdentifier("nightReport.health")
                    Text(healthFailed ? "Apple Health didn't take it. Check FORM's sleep access in the Health app."
                                      : "Saves the estimated asleep times as sleep.")
                        .textStyle(.footnote)
                        .foregroundStyle(healthFailed ? Palette.attention : Palette.inkSecondary)
                }
            }
            Button {
                Haptics.tap()
                confirmDelete = true
            } label: {
                Label("Delete this night", systemImage: "trash")
                    .textStyle(.headline)
                    .foregroundStyle(Palette.attention)
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("nightReport.delete")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).textStyle(.sectionTitle).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Data

    private func load() {
        guard !loaded else { return }
        let all = NightStore.all().filter { $0.end != nil || $0.id == nightID }
        nights = all
        summaries = Dictionary(all.map { ($0.id, NightEstimator.summary($0)) }, uniquingKeysWith: { a, _ in a })
        selectedID = all.contains { $0.id == nightID } ? nightID : nil
        loaded = true
    }

    private var stripDays: [Date] {
        let today = SleepAnalysis.nightKey(for: .now, calendar: calendar)
        let shown = night.map { SleepAnalysis.nightKey(for: $0.start, calendar: calendar) } ?? today
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        // A night from this week sits in this week; an older one ends its own week.
        let last = shown >= weekAgo ? today : shown
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: last) }
    }

    /// The newest finished night on that date.
    private func session(on day: Date) -> NightSession? {
        nights.first { SleepAnalysis.nightKey(for: $0.start, calendar: calendar) == day }
    }

    private func average(_ values: [Double?]) -> Double? {
        let present = values.compactMap { $0 }
        guard present.count >= 2 else { return nil }
        return present.reduce(0, +) / Double(present.count)
    }

    private func comparison(_ s: NightSummary) -> NightComparison? {
        guard let bedtime = s.fellAsleep, s.asleepSeconds > 0 else { return nil }
        return NightComparison.make(bedtime: bedtime, asleepSeconds: s.asleepSeconds, previous: history, calendar: calendar)
    }

    private func save(_ updated: NightSession) {
        NightStore.save(updated)
        replace(updated)
    }

    private func replace(_ updated: NightSession) {
        if let i = nights.firstIndex(where: { $0.id == updated.id }) { nights[i] = updated }
    }

    private func loadVitals() async {
        vitals = NightVitals()
        guard !isDemo, healthAvailable, let night else { return }
        let start = night.start, end = night.recordedEnd
        let health = HealthKitService.shared
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let heart = await health.spread(.heartRate, unit: perMinute, from: start, to: end)
        let breathing = await health.spread(.respiratoryRate, unit: perMinute, from: start, to: end)
        let oxygen = await health.spread(.oxygenSaturation, unit: .percent(), from: start, to: end)
        guard selectedID == night.id else { return }
        vitals = NightVitals(heart: heart, breathing: breathing, oxygen: oxygen)
    }

    // MARK: Actions

    private func saveToHealth(_ night: NightSession) async {
        isSavingToHealth = true
        let service = SleepService()
        var saved = true
        for interval in NightEstimator.asleepIntervals(night) {
            let ok = await service.saveSleep(bedtime: interval.start, wake: interval.end)
            saved = saved && ok
        }
        isSavingToHealth = false
        healthFailed = !saved
        if saved {
            var updated = night
            updated.savedToHealth = true
            save(updated)
            Haptics.success()
        } else {
            Haptics.error()
        }
    }

    private func delete() {
        guard let night else { return }
        Haptics.warning()
        player.stop()
        NightLog.delete(night, context: context)
        dismiss()
    }

    // MARK: Text

    static func title(_ night: NightSession) -> String {
        let key = SleepAnalysis.nightKey(for: night.start, calendar: .current)
        if Calendar.current.isDateInToday(key) { return "Last night" }
        return key.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    static func time(_ date: Date?) -> String {
        date?.formatted(date: .omitted, time: .shortened) ?? "–"
    }

    private static func seconds(_ duration: TimeInterval) -> String {
        let s = Int(duration.rounded())
        return s < 60 ? "\(max(1, s)) s" : SleepAnalysis.durationText(duration)
    }
}

/// Heart rate, breathing rate and blood oxygen for a night, from Apple Health.
struct NightVitals: Equatable {
    var heart: VitalSpread?
    var breathing: VitalSpread?
    var oxygen: VitalSpread?
    var isEmpty: Bool { heart == nil && breathing == nil && oxygen == nil }
}

/// Awake, light and deep lanes across the night (a hypnogram). One element for VoiceOver with
/// the totals.
struct NightTimelineChart: View {
    let segments: [NightEpoch]
    let start: Date
    let end: Date
    let summary: NightSummary

    @Environment(\.surfaceTone) private var tone
    @ScaledMetric(relativeTo: .caption) private var lane: CGFloat = 28

    private static let lanes: [NightStage] = [.awake, .rem, .light, .deep]

    var body: some View {
        let span = max(1, end.timeIntervalSince(start))
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.lanes, id: \.self) { stage in
                    Text(stage.title).textStyle(.caption).foregroundStyle(tone.ink2)
                        .frame(height: lane, alignment: .center)
                }
            }
            VStack(spacing: Space.xxs) {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(Self.lanes.enumerated()), id: \.offset) { index, _ in
                            RoundedRectangle(cornerRadius: Radius.chip / 2, style: .continuous)
                                .fill(tone.track)
                                .frame(height: lane - Space.xs)
                                .offset(y: CGFloat(index) * lane + Space.xxs)
                        }
                        ForEach(segments) { segment in
                            let x = geo.size.width * CGFloat(segment.start.timeIntervalSince(start) / span)
                            let width = geo.size.width * CGFloat(segment.end.timeIntervalSince(segment.start) / span)
                            RoundedRectangle(cornerRadius: Radius.chip / 2, style: .continuous)
                                .fill(color(segment.stage))
                                .frame(width: max(2, width), height: lane - Space.xs)
                                .offset(x: x, y: CGFloat(Self.lanes.firstIndex(of: segment.stage) ?? 0) * lane + Space.xxs)
                        }
                    }
                }
                .frame(height: lane * CGFloat(Self.lanes.count))
                HStack {
                    Text(NightReportView.time(start))
                    Spacer()
                    Text(NightReportView.time(end))
                }
                .textStyle(.caption)
                .foregroundStyle(tone.ink2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Estimated timeline, \(NightReportView.time(start)) to \(NightReportView.time(end))")
        .accessibilityValue("Light \(SleepAnalysis.durationText(summary.lightSeconds)), deep \(SleepAnalysis.durationText(summary.deepSeconds)), REM \(SleepAnalysis.durationText(summary.remSeconds)), awake after falling asleep \(SleepAnalysis.durationText(summary.awakeSeconds))")
    }

    private func color(_ stage: NightStage) -> Color {
        switch stage {
        case .deep: tone.accent
        case .rem: Palette.seriesSleep
        case .light: tone.accent.opacity(0.5)
        case .awake: tone.attention
        }
    }
}

/// Plays one kept clip at a time through the speaker.
@MainActor
@Observable
final class NightClipPlayer {
    private(set) var playing: UUID?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var finish: Task<Void, Never>?

    init() {}

    func toggle(_ id: UUID, file: String) {
        if playing == id {
            stop()
            return
        }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard let player = try? AVAudioPlayer(contentsOf: NightStore.clipURL(file)) else {
            Haptics.error()
            return
        }
        player.play()
        self.player = player
        playing = id
        let length = player.duration
        finish = Task { [weak self] in
            try? await Task.sleep(for: .seconds(length + 0.2))
            guard !Task.isCancelled, self?.playing == id else { return }
            self?.stop()
        }
    }

    func stop() {
        finish?.cancel()
        finish = nil
        player?.stop()
        player = nil
        if playing != nil {
            playing = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
