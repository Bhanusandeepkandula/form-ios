import SwiftUI
import SwiftData
import Charts
import FormCore

/// Finished workouts with a weekly chart of volume, sessions or active minutes.
struct WorkoutHistoryView: View {
    @Query(filter: #Predicate<WorkoutSessionRecord> { $0.statusRaw == "completed" },
           sort: \WorkoutSessionRecord.startedAt, order: .reverse)
    private var sessions: [WorkoutSessionRecord]
    @State private var metric: Metric = .sessions
    @State private var opened: SheetID<UUID>?

    enum Metric: String, CaseIterable, Identifiable {
        case sessions = "Sessions", volume = "Volume", minutes = "Minutes"
        var id: String { rawValue }
        var unit: String {
            switch self {
            case .sessions: "sessions"
            case .volume: "kg"
            case .minutes: "min"
            }
        }
    }

    struct WeekPoint: Identifiable {
        var id: Date { week }
        let week: Date
        let value: Double
    }

    private var weeks: [WeekPoint] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: sessions) { TrainingModel.monday(of: $0.startedAt, calendar: calendar) }
        guard let first = grouped.keys.min() else { return [] }
        let thisWeek = TrainingModel.monday(of: .now, calendar: calendar)
        let start = max(first, calendar.date(byAdding: .weekOfYear, value: -11, to: thisWeek) ?? first)
        var points: [WeekPoint] = []
        var week = start
        while week <= thisWeek {
            let items = grouped[week] ?? []
            let value: Double
            switch metric {
            case .sessions: value = Double(items.count)
            case .volume:
                value = items.compactMap { s in WorkoutMath.summary(s.exerciseLogs, durationSeconds: nil).totalLoadVolumeKg }.reduce(0, +)
            case .minutes: value = Double(items.map(\.activeMinutes).reduce(0, +))
            }
            points.append(WeekPoint(week: week, value: value))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        return points
    }

    private var last30Days: [WorkoutSessionRecord] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .distantPast
        return sessions.filter { $0.startedAt >= cutoff }
    }

    var body: some View {
        ScreenScroll(funFact: .exercise) {
            VStack(alignment: .leading, spacing: Space.m) {
                DemoBanner()
                Numeral(value: "\(sessions.count)", unit: sessions.count == 1 ? "workout" : "workouts", style: .numeralHero)
                TrackerStats([
                    TrackerStatItem(value: "\(last30Days.count)", label: "Last 30 days"),
                    TrackerStatItem(value: "\(last30Days.map(\.activeMinutes).reduce(0, +))", unit: "min", label: "Active, 30 days"),
                ])
            }
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                Panel(title: "By week") {
                    Picker("Show", selection: $metric.animation(Motion.step)) {
                        ForEach(Metric.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: metric) { _, _ in Haptics.selection() }
                    ContentStateView(state: sessions.isEmpty ? .empty : .loaded(weeks),
                                     emptyTitle: "No workouts yet",
                                     emptyMessage: "Finished sessions show up here.") { points in
                        WeeklyBarChart(points: points, unit: metric.unit)
                            .accessibilityIdentifier("history.chart")
                    }
                }
                Panel(title: "Sessions") {
                    ContentStateView(state: sessions.isEmpty ? .empty : .loaded(sessions),
                                     emptyTitle: "Nothing logged yet",
                                     emptyMessage: "Log a workout or start one from Exercise.") { list in
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, session in
                                if i > 0 { RowDivider() }
                                Button {
                                    Haptics.tap()
                                    opened = SheetID(value: session.id)
                                } label: {
                                    HistoryRow(session: session, detail: detail(session))
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Open", systemImage: "arrow.up.forward.app") {
                                        Haptics.tap()
                                        opened = SheetID(value: session.id)
                                    }
                                }
                                .accessibilityIdentifier("history.row.\(i)")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("History")
        .canvasNavigationBar()
        .sheet(item: $opened) { item in
            TrainingSheetHost {
                if let record = sessions.first(where: { $0.id == item.value }) { WorkoutSummaryView(session: record) }
            }
            .formSheetStyle()
        }
    }

    private func detail(_ s: WorkoutSessionRecord) -> String {
        var parts = [s.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))]
        parts.append(WorkoutClock.text(s.elapsed()))
        if let kg = WorkoutMath.summary(s.exerciseLogs, durationSeconds: nil).totalLoadVolumeKg {
            parts.append("\(Format.number(kg)) kg")
        }
        if s.hadPain { parts.append("pain flagged") }
        return parts.joined(separator: ", ")
    }
}

private struct HistoryRow: View {
    @Environment(\.surfaceTone) private var tone
    let session: WorkoutSessionRecord
    let detail: String

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: session.hadPain ? "exclamationmark.triangle.fill" : session.symbol,
                       tint: session.hadPain ? tone.attention : nil, size: 36)
            LinkRow(title: session.title, detail: detail)
        }
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .combine)
    }
}

private struct WeeklyBarChart: View {
    @Environment(\.surfaceTone) private var tone
    let points: [WorkoutHistoryView.WeekPoint]
    let unit: String
    @State private var selection: Date?

    private var selected: WorkoutHistoryView.WeekPoint? {
        guard let selection else { return nil }
        return points.min { abs($0.week.timeIntervalSince(selection)) < abs($1.week.timeIntervalSince(selection)) }
    }

    var body: some View {
        Chart {
            ForEach(points) { p in
                BarMark(x: .value("Week", p.week, unit: .weekOfYear), y: .value(unit, p.value))
                    .foregroundStyle(p.week == points.last?.week ? tone.accent : tone.ink2)
                    .cornerRadius(4)
                    .opacity(selected == nil || selected?.week == p.week ? 1 : 0.4)
                    .accessibilityLabel("Week of \(p.week.formatted(.dateTime.day().month(.abbreviated)))")
                    .accessibilityValue("\(Format.number(p.value)) \(unit)")
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.week, unit: .weekOfYear))
                    .foregroundStyle(tone.hairline)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(Format.number(selected.value)) \(unit)")
                            .textStyle(.caption)
                            .foregroundStyle(tone.onAccent)
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(Capsule().fill(tone.accent))
                    }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) { _ in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartXSelection(value: $selection)
        // Once per week bar while scrubbing, not per point of movement.
        .onChange(of: selected?.week) { _, week in
            if week != nil { Haptics.selection() }
        }
        .frame(minHeight: 180, maxHeight: 240)
    }
}
