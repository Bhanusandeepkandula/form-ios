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
    @Environment(\.surfaceTone) private var tone
    @State private var night: NightSession?
    @State private var loaded = false
    @State private var player = NightClipPlayer()
    @State private var confirmDelete = false
    @State private var isSavingToHealth = false
    @State private var healthFailed = false
    @State private var healthAvailable = HKHealthStore.isHealthDataAvailable()

    var body: some View {
        NavigationStack {
            ScrollView {
                if let night {
                    report(night)
                } else if loaded {
                    Text("This night is no longer on this iPhone.")
                        .textStyle(.body)
                        .foregroundStyle(tone.ink2)
                        .frame(maxWidth: .infinity)
                        .padding(Space.xl)
                }
            }
            .navigationTitle(night.map { Self.title($0) } ?? "Night")
            .navigationBarTitleDisplayMode(.inline)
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
        .onAppear {
            guard !loaded else { return }
            night = NightStore.load(nightID)
            loaded = true
        }
        .onDisappear { player.stop() }
        .confirmationDialog("Delete this night?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete night", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes the night, its clips and its entry in your sleep log from this iPhone.")
        }
        .accessibilityIdentifier("nightReport")
    }

    @ViewBuilder
    private func report(_ night: NightSession) -> some View {
        let summary = NightEstimator.summary(night)
        VStack(alignment: .leading, spacing: Space.xl) {
            headline(night, summary)
            timeline(night, summary)
            score(summary)
            comparison(summary)
            sounds(night, summary)
            actions(night)
        }
        .padding(Space.gutter)
    }

    // MARK: Sections

    private func headline(_ night: NightSession, _ s: NightSummary) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Numeral(value: SleepTrackerPage.duration(s.asleepSeconds), style: .numeralLarge)
                HStack(spacing: Space.xs) {
                    Text("Asleep").textStyle(.subheadline).foregroundStyle(tone.ink2)
                    ProvenanceTag(provenance: .estimated)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(SleepAnalysis.durationText(s.asleepSeconds)) asleep, estimate")
            TrackerStats([
                TrackerStatItem(value: Self.time(s.fellAsleep), label: "Fell asleep"),
                TrackerStatItem(value: s.latencySeconds.map { "\(Int(($0 / 60).rounded()))" } ?? "–",
                                unit: s.latencySeconds == nil ? nil : "min", label: "To fall asleep"),
                TrackerStatItem(value: Self.time(night.wokeAt ?? s.wokeUp), label: "Woke up"),
            ])
            if night.endedEarly {
                Notice(text: "Tracking stopped at \(Self.time(night.recordedEnd)), most likely because iOS closed FORM. The night shows up to there.",
                       isAttention: true)
            } else if night.wokeBy == .smart, let woke = night.wokeAt {
                Notice(text: "The smart alarm woke you at \(Self.time(woke)), in a lighter moment.")
            }
        }
    }

    private func timeline(_ night: NightSession, _ s: NightSummary) -> some View {
        section("Timeline") {
            NightTimelineChart(segments: NightEstimator.timeline(night), start: night.start, end: night.recordedEnd, summary: s)
            Text(s.motionAvailable
                 ? "Estimated from movement and sound."
                 : "Estimated from sound. The phone felt no movement, so deep sleep can't be told apart.")
                .textStyle(.footnote)
                .foregroundStyle(tone.ink2)
        }
    }

    @ViewBuilder
    private func score(_ s: NightSummary) -> some View {
        if let score = NightScore.make(s) {
            section("Sleep score") {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Numeral(value: "\(score.value)", unit: "of 100", style: .numeralMedium)
                    ProvenanceTag(provenance: .estimated)
                }
                .accessibilityElement(children: .combine)
                GroupedPanel(nil) {
                    ForEach(score.parts) { part in
                        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(part.title).textStyle(.body).foregroundStyle(tone.ink)
                                Text(part.detail).textStyle(.footnote).foregroundStyle(tone.ink2)
                            }
                            Spacer(minLength: Space.s)
                            Text("\(part.points) of \(part.maximum)").textStyle(.body).foregroundStyle(tone.ink)
                                .monospacedDigit()
                        }
                        .padding(.vertical, Space.s)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text(NightScore.explanation).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
        }
    }

    @ViewBuilder
    private func comparison(_ s: NightSummary) -> some View {
        if let bedtime = s.fellAsleep, s.asleepSeconds > 0 {
            let compared = NightComparison.make(bedtime: bedtime, asleepSeconds: s.asleepSeconds,
                                                previous: history,
                                                calendar: .current)
            section("Your last 7 nights") {
                if compared.lines.isEmpty {
                    Text("A few more nights in your sleep log and this night compares with your week.")
                        .textStyle(.body)
                        .foregroundStyle(tone.ink2)
                } else {
                    ForEach(compared.lines, id: \.self) { line in
                        Text(line).textStyle(.body).foregroundStyle(tone.ink)
                    }
                }
            }
        }
    }

    private func sounds(_ night: NightSession, _ s: NightSummary) -> some View {
        section("Sounds") {
            if !night.soundDetection {
                Text(night.microphone ? "Sound detection was off." : "The microphone wasn't allowed, so no sounds were checked.")
                    .textStyle(.body)
                    .foregroundStyle(tone.ink2)
            } else if night.events.isEmpty {
                Text("No snoring, sleep talk or coughs heard.").textStyle(.body).foregroundStyle(tone.ink2)
            } else {
                TrackerStats([
                    TrackerStatItem(value: "\(s.snoringMinutes)", unit: "min", label: "Snoring"),
                    TrackerStatItem(value: "\(s.talkCount)", label: "Sleep talk"),
                    TrackerStatItem(value: "\(s.coughCount)", label: "Coughs"),
                ])
                GroupedPanel(nil) {
                    ForEach(night.events.sorted { $0.start < $1.start }) { event in
                        eventRow(event, in: night)
                    }
                }
                if night.events.contains(where: { $0.clipFile != nil }) {
                    Text("Clips stay on this iPhone and are deleted after \(NightStore.clipDays) days.")
                        .textStyle(.footnote)
                        .foregroundStyle(tone.ink2)
                }
            }
        }
    }

    private func eventRow(_ event: NightEvent, in night: NightSession) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: event.kind.symbol)
                .font(.body)
                .foregroundStyle(tone.ink)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(event.kind.title).textStyle(.body).foregroundStyle(tone.ink)
                Text("\(Self.time(event.start)), \(Self.seconds(event.duration))")
                    .textStyle(.footnote)
                    .foregroundStyle(tone.ink2)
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
                        .foregroundStyle(tone.ink)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? "Stop clip" : "Play clip")
                Button {
                    Haptics.warning()
                    if playing { player.stop() }
                    self.night = NightStore.deleteClip(event.id, in: night)
                } label: {
                    Image(systemName: "trash")
                        .font(.body)
                        .foregroundStyle(tone.attention)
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
    private func actions(_ night: NightSession) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !isDemo, healthAvailable, !NightEstimator.asleepIntervals(night).isEmpty {
                if night.savedToHealth {
                    Label("Saved to Apple Health", systemImage: "checkmark")
                        .textStyle(.body)
                        .foregroundStyle(tone.ink2)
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
                        .foregroundStyle(healthFailed ? tone.attention : tone.ink2)
                }
            }
            Button {
                Haptics.tap()
                confirmDelete = true
            } label: {
                Label("Delete this night", systemImage: "trash")
                    .textStyle(.headline)
                    .foregroundStyle(tone.attention)
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("nightReport.delete")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).textStyle(.sectionTitle).foregroundStyle(tone.ink).accessibilityAddTraits(.isHeader)
            content()
        }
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
            NightStore.save(updated)
            self.night = updated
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

/// Awake, light and deep lanes across the night (a hypnogram). One element for VoiceOver with
/// the totals.
struct NightTimelineChart: View {
    let segments: [NightEpoch]
    let start: Date
    let end: Date
    let summary: NightSummary

    @Environment(\.surfaceTone) private var tone
    @ScaledMetric(relativeTo: .caption) private var lane: CGFloat = 28

    private static let lanes: [NightStage] = [.awake, .light, .deep]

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
        .accessibilityValue("Light \(SleepAnalysis.durationText(summary.lightSeconds)), deep \(SleepAnalysis.durationText(summary.deepSeconds)), awake after falling asleep \(SleepAnalysis.durationText(summary.awakeSeconds))")
    }

    private func color(_ stage: NightStage) -> Color {
        switch stage {
        case .deep: tone.accent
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
