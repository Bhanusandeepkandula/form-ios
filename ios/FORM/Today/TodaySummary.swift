import SwiftUI
import SwiftData
import FormCore

/// Today's one-line summary under the title, the same on every Today page: distance walked and
/// active energy today (Apple Health) and last night's sleep. A missing value, or one still at
/// zero this morning, drops its clause; with nothing to say there is no line.
struct TodaySummary: Equatable {
    /// You > Appearance switch. Off by default.
    static let storageKey = "form.today.summaryLine"

    var metres: Double?
    var kcal: Double?
    var sleepSeconds: Double?
    var sleepEstimated = false
    var metric = true

    struct Clause: Equatable {
        var verb: String
        var symbol: String
        var value: String
        var tail = ""
    }

    var clauses: [Clause] {
        var out: [Clause] = []
        if let metres, metres >= 100 {
            let distance = metric ? metres / 1_000 : metres / 1_609.344
            out.append(Clause(verb: "walked", symbol: "shoeprints.fill",
                              value: "\(Format.number(distance, decimals: 1)) \(metric ? "km" : "mi")"))
        }
        if let kcal, kcal >= 1 {
            out.append(Clause(verb: "burned", symbol: "flame.fill", value: "\(Format.number(kcal)) kcal"))
        }
        if let sleepSeconds, sleepSeconds >= 60 {
            out.append(Clause(verb: sleepEstimated ? "slept about" : "slept", symbol: "moon.zzz.fill",
                              value: SleepTrackerPage.duration(sleepSeconds), tail: " last night"))
        }
        return out
    }

    /// "You slept" alone reads better than "You've slept ... last night".
    var opening: String { clauses.count == 1 && sleepSeconds != nil ? "You" : "You've" }

    /// The sentence without icons, for VoiceOver.
    var spoken: String {
        let parts = clauses.map { "\($0.verb) \($0.value)\($0.tail)" }
        return "\(opening) \(Self.joined(parts))."
    }

    /// "a", "a and b", "a, b and c".
    static func joined(_ parts: [String]) -> String {
        guard parts.count > 1 else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
    }
}

extension EnvironmentValues {
    /// Set by `TodaySummarySource` on Today only.
    @Entry var todaySummary: TodaySummary? = nil
}

/// The summary sentence: words in the secondary ink, each value in the primary ink after its
/// small symbol.
struct TodaySummaryLine: View {
    let summary: TodaySummary
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        sentence
            .textStyle(.headline)
            .foregroundStyle(tone.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(summary.spoken)
            .accessibilityIdentifier("today.summary")
    }

    private var sentence: Text {
        let clauses = summary.clauses
        var text = Text(verbatim: summary.opening)
        for (index, clause) in clauses.enumerated() {
            let joint = index == 0 ? " " : (index == clauses.count - 1 ? " and " : ", ")
            let value = Text("\(Image(systemName: clause.symbol)) \(clause.value)").foregroundStyle(tone.ink)
            text = Text("\(text)\(joint)\(clause.verb) \(value)\(clause.tail)")
        }
        return Text("\(text).")
    }
}

/// Loads the summary for Today and hands it to the fixed header and to every page, which keeps a
/// hidden copy so its layout makes room for the line. Nothing loads while the switch is off.
struct TodaySummarySource: ViewModifier {
    @AppStorage(TodaySummary.storageKey) private var enabled = false
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @AppStorage("recovery.preferredSleepSource") private var preferredSource = ""
    @State private var recovery = RecoveryModel()
    @State private var metres: Double?
    @State private var kcal: Double?

    func body(content: Content) -> some View {
        content
            .environment(\.todaySummary, enabled ? summary : nil)
            .task(id: "\(enabled)-\(model.isDemo)-\(model.health.accessRevision)") {
                guard enabled else { return }
                await loadActivity()
                // Brings last night in from Apple Health even if the Sleep page hasn't opened yet.
                await recovery.refresh(context: context, isDemo: model.isDemo)
            }
            .onChange(of: scenePhase) { _, phase in
                if enabled, phase == .active { Task { await loadActivity() } }
            }
            // A pull to refresh on any page reloads the activity.
            .onChange(of: model.stepsWeek) { if enabled { Task { await loadActivity() } } }
    }

    private var summary: TodaySummary {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let nights = SleepAnalysis.onePerNight(sleep.map(\.sleepNight),
                                               preferredSourceID: preferredSource.isEmpty ? nil : preferredSource)
        let lastNight = nights.last { $0.night == today }
        return TodaySummary(metres: metres, kcal: kcal, sleepSeconds: lastNight?.asleepSeconds,
                            sleepEstimated: lastNight?.source == NightEstimator.source,
                            metric: model.profile?.prefersMetric ?? true)
    }

    private func loadActivity() async {
        let now = Date.now
        let calendar = Calendar.current
        let activity = model.isDemo
            ? HistoryDemo.activity(from: now, through: now, calendar: calendar)
            : await model.health.activity(from: calendar.startOfDay(for: now), through: now)
        metres = StepsHistory.value(activity.distanceMeters, on: now, calendar: calendar)
        kcal = StepsHistory.value(activity.activeKcal, on: now, calendar: calendar)
    }
}
