import SwiftUI
import SwiftData
import FormCore

/// Log a night: when you went to sleep and when you woke. Defaults to last night at your usual
/// times, so most nights are one tap. Saves to Apple Health sleep when allowed.
struct SleepLogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let profile: Profile?
    let isDemo: Bool

    @State private var bedtime = Date.now
    @State private var wake = Date.now
    @State private var prepared = false
    @State private var isSaving = false

    private var night: SleepNight? {
        SleepAnalysis.manualNight(bedtime: bedtime, wakeTime: wake, calendar: .current)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Numeral(value: SleepTrackerPage.duration(night?.asleepSeconds), style: .numeralLarge)
                        .animation(Motion.number, value: night?.asleepSeconds)
                        .accessibilityLabel(night.map { "\(SleepAnalysis.durationText($0.asleepSeconds)) asleep" } ?? "Not a valid night")
                        .accessibilityIdentifier("sleepLog.duration")
                    GroupedPanel(nil) {
                        DatePicker(selection: $bedtime, in: ...Date.now) {
                            Label("Went to sleep", systemImage: "moon.fill").textStyle(.body)
                        }
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("sleepLog.bedtime")
                        DatePicker(selection: $wake, in: ...Date.now) {
                            Label("Woke up", systemImage: "sun.max.fill").textStyle(.body)
                        }
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("sleepLog.wake")
                    }
                    Text(night == nil ? "Wake time needs to be after bedtime, within 20 hours."
                                      : "Replaces a night you logged for the same date. Apple Health nights stay as they are.")
                        .textStyle(.footnote)
                        .foregroundStyle(night == nil ? Palette.attention : Palette.inkSecondary)
                }
                .padding(Space.gutter)
            }
            .navigationTitle("Log sleep")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Haptics.press()
                        Task { await save() }
                    }
                        .disabled(night == nil || isSaving)
                        .accessibilityIdentifier("sleep.save")
                }
            }
        }
        .onAppear(perform: prepare)
    }

    /// Last night at your usual times (2:00 to 9:00 for the fixture), never in the future.
    private func prepare() {
        guard !prepared else { return }
        prepared = true
        let today = Calendar.current.startOfDay(for: .now)
        let bedMinutes = profile?.bedtimeMinutes ?? 23 * 60
        let wakeMinutes = profile?.wakeMinutes ?? 7 * 60
        var bed = today.addingTimeInterval(Double(bedMinutes) * 60)
        if bedMinutes >= 12 * 60 { bed = bed.addingTimeInterval(-86_400) }
        bedtime = min(bed, .now)
        wake = min(today.addingTimeInterval(Double(wakeMinutes) * 60), .now)
    }

    private func save() async {
        guard let night else { return }
        isSaving = true
        let manual = SleepEntry.Origin.manual.rawValue
        let key = night.night
        let descriptor = FetchDescriptor<SleepEntry>(predicate: #Predicate { $0.originRaw == manual && $0.night == key })
        for old in (try? context.fetch(descriptor)) ?? [] { context.delete(old) }
        context.insert(SleepEntry(night: night, origin: .manual, isDemo: isDemo))
        try? context.save()
        if !isDemo { _ = await SleepService().saveSleep(bedtime: bedtime, wake: wake) }
        PlatformSync.writeSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load())
        Haptics.success()
        dismiss()
    }
}
