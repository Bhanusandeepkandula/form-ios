import SwiftUI
import FormCore

/// The share posters for the Steps page. Loads today and everything since the person started
/// using FORM from the same sources as the Steps page: Apple Health, or the sample days in sample
/// mode. While a walk runs, today's steps follow the walk the same way the page headline does.
struct StepsShareSheet: View {
    @Environment(AppModel.self) private var model
    @State private var today: ShareStepsDay?
    @State private var overall: ShareStepsTotal?

    var body: some View {
        ShareCardsView(today: today, overall: overall,
                       metric: model.profile?.prefersMetric ?? true, isSample: model.isDemo)
            .task(id: model.isDemo) { await load() }
    }

    private func load() async {
        let calendar = Calendar.current
        let now = Date.now
        let since = calendar.startOfDay(for: min(model.profile?.startDate ?? now, now))
        let history = model.isDemo
            ? HistoryDemo.activity(from: since, through: now, calendar: calendar)
            : await model.health.activity(from: since, through: now)

        let measured = StepsHistory.value(history.steps, on: now, calendar: calendar)
        var steps = measured
        let walk = WalkSession.shared
        if walk.isRunning { steps = max(measured ?? 0, Double(walk.baseSteps + walk.steps)) }

        today = ShareStepsDay(date: now, steps: steps,
                              distanceMeters: StepsHistory.value(history.distanceMeters, on: now, calendar: calendar),
                              activeKcal: StepsHistory.value(history.activeKcal, on: now, calendar: calendar),
                              floors: StepsHistory.value(history.flights, on: now, calendar: calendar))
        // The walk's steps not yet in Health count toward the total too.
        let extra = (steps ?? 0) - (measured ?? 0)
        overall = ShareStepsTotal(since: since,
                                  steps: Self.total(history.steps, from: since).map { $0 + extra } ?? (extra > 0 ? extra : nil),
                                  distanceMeters: Self.total(history.distanceMeters, from: since))
    }

    /// Sum of the days from `start` on, or nil when there are none (missing, never zero).
    private static func total(_ days: [DatedValue], from start: Date) -> Double? {
        let kept = days.filter { $0.date >= start }
        return kept.isEmpty ? nil : kept.reduce(0) { $0 + $1.value }
    }
}

/// A tracker headline with a round share button beside its action pill: light glass with a
/// hairline and an ink symbol, like the pill. Stacks under the headline at accessibility sizes.
struct ShareHeadlineRow<Headline: View>: View {
    let accessibilityID: String
    let share: @MainActor () -> Void
    @ViewBuilder var headline: Headline

    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s))
        layout {
            headline
            Button {
                Haptics.tap()
                share()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.headline)
                    .foregroundStyle(tone.ink)
                    .frame(width: Size.pill, height: Size.pill)
                    .glassBackground(Circle())
                    .overlay(Circle().strokeBorder(tone.hairline, lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
            .accessibilityHint("Makes a poster of your steps")
            .accessibilityIdentifier(accessibilityID)
        }
    }
}
