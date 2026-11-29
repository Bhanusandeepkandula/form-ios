import SwiftUI
import SwiftData
import UIKit
import FormCore

/// Everything logged on one day: rings, meals, water, workouts, sleep, weight and body.
/// Missing values show a dash, never zero. Chevrons step to the previous or next day.
struct DayDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dts
    @Query(sort: \MealLog.slot) private var meals: [MealLog]
    @Query(sort: \WaterLog.date) private var water: [WaterLog]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @Query(sort: \WorkoutSessionRecord.startedAt) private var sessions: [WorkoutSessionRecord]
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @Query(sort: \BodyMeasurement.date) private var measurements: [BodyMeasurement]
    @Query(sort: \ProgressPhoto.takenAt) private var photos: [ProgressPhoto]
    @AppStorage("recovery.preferredSleepSource") private var preferredSleepSource = ""
    @AppStorage(WaterGoal.overrideKey) private var waterOverride: Double = 0
    @State private var day: Date
    @State private var steps: Double?
    @State private var photo: UIImage?
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 120

    init(date: Date) {
        _day = State(initialValue: Calendar.current.startOfDay(for: date))
    }

    private var calendar: Calendar { .current }
    private var isToday: Bool { calendar.isDateInToday(day) }
    private let canvas = SurfaceTone.canvas

    private func sameDay(_ date: Date) -> Bool { calendar.isDate(date, inSameDayAs: day) }

    private var dayMeals: [MealLog] { meals.filter { sameDay($0.day) } }
    private var dayWater: [WaterLog] { water.filter { sameDay($0.date) } }
    private var daySessions: [WorkoutSessionRecord] { sessions.filter { $0.status == .completed && sameDay($0.startedAt) } }
    private var dayMeasurements: [BodyMeasurement] { measurements.filter { sameDay($0.date) } }
    private var dayPhotos: [ProgressPhoto] { photos.filter { sameDay($0.takenAt) } }

    private var ledger: DayLedger? {
        let consumed = dayMeals.filter { [.eaten, .partial, .replaced].contains($0.status) }
        return consumed.isEmpty ? nil : DayLedger(entries: consumed.map(\.entry))
    }

    private var waterMl: Double? {
        dayWater.isEmpty ? nil : dayWater.map(\.ml).reduce(0, +)
    }

    private var weightKg: Double? {
        let todays = weights.filter { $0.supersededBy == nil && sameDay($0.date) }
        return todays.isEmpty ? nil : todays.map(\.kg).reduce(0, +) / Double(todays.count)
    }

    private var sleepHours: Double? {
        let nights = SleepAnalysis.onePerNight(sleep.filter { sameDay($0.night) }.map(\.sleepNight),
                                               preferredSourceID: preferredSleepSource.isEmpty ? nil : preferredSleepSource)
        guard let seconds = nights.first.flatMap({ $0.asleepSeconds ?? $0.inBedSeconds }), seconds > 0 else { return nil }
        return seconds / 3600
    }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.m) {
                header
                rings
            }
        } content: {
            // Section rhythm matches History: 32 pt between titled sections.
            VStack(alignment: .leading, spacing: Space.xl) {
                mealsPanel
                waterPanel
                workoutPanel
                bodyTiles
                measurementsPanel
            }
        }
        .task(id: day) { await load() }
        .accessibilityIdentifier("day.detail")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.s) {
            GlassIconButton(systemImage: "chevron.left", accessibilityLabel: "Previous day") { move(-1) }
                .accessibilityIdentifier("day.prev")
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.wide)))
                    .textStyle(.footnote).foregroundStyle(canvas.ink2)
                Text(day.formatted(.dateTime.day().month(.wide).year()))
                    .textStyle(.headline).foregroundStyle(canvas.ink)
                    .contentTransition(.numericText())
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("day.title")
            Spacer(minLength: 0)
            GlassIconButton(systemImage: "chevron.right", accessibilityLabel: "Next day") { move(1) }
                .disabled(isToday)
                .opacity(isToday ? 0.35 : 1)
                .accessibilityIdentifier("day.next")
        }
        .padding(.top, Space.s)
    }

    private func move(_ delta: Int) {
        guard let next = calendar.date(byAdding: .day, value: delta, to: day), next <= calendar.startOfDay(for: .now) else { return }
        withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { day = next }
    }

    // MARK: Rings

    private var rings: some View {
        let plan = model.plan
        let goal = StepGoal.current
        let stack = [
            RingStack.Ring(id: "energy", progress: fraction(ledger?.eatenKcal, of: plan?.calories?.lower), color: Palette.seriesEnergy),
            RingStack.Ring(id: "protein", progress: fraction(ledger?.eatenProteinG, of: plan?.protein?.lower), color: Palette.seriesProtein),
            RingStack.Ring(id: "steps", progress: fraction(steps, of: goal), color: Palette.seriesMove),
        ]
        let stacked = dts.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            RingStack(rings: stack, lineWidth: 12, gap: 3)
                .frame(width: min(ringSize, 160), height: min(ringSize, 160))
                .id(day)
            VStack(alignment: .leading, spacing: Space.xs) {
                RingLegendRow(color: Palette.seriesEnergy, label: "Energy, kcal",
                              value: ledger.map { Format.number($0.eatenKcal) } ?? Format.missing,
                              target: plan?.calories.map { Format.compact($0.lower) })
                RingLegendRow(color: Palette.seriesProtein, label: "Protein, g",
                              value: ledger.map { Format.number($0.eatenProteinG) } ?? Format.missing,
                              target: plan?.protein.map { Format.number($0.lower) })
                RingLegendRow(color: Palette.seriesMove, label: "Steps",
                              value: steps.map { Format.number($0) } ?? Format.missing, target: Format.compact(goal))
            }
            .fixedSize(horizontal: !stacked, vertical: false)
            if !stacked { Spacer(minLength: 0) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("day.rings")
    }

    private func fraction(_ value: Double?, of target: Double?) -> Double {
        guard let value, let target, target > 0 else { return 0 }
        return min(value / target, 1)
    }

    // MARK: Meals

    private var mealsPanel: some View {
        Panel(title: "Meals") {
            if dayMeals.isEmpty {
                Text("No meals logged").textStyle(.body).foregroundStyle(Palette.inkSecondary)
            } else {
                ForEach(dayMeals) { meal in
                    MealHistoryRow(meal: meal)
                    if meal.id != dayMeals.last?.id { Divider().overlay(Palette.hairline) }
                }
                if let ledger {
                    HStack(spacing: Space.l) {
                        Numeral(value: Format.number(ledger.eatenKcal), unit: "kcal", style: .numeralMedium)
                        Numeral(value: Format.number(ledger.eatenProteinG), unit: "g protein", style: .numeralMedium)
                        Spacer(minLength: 0)
                        if ledger.estimatedKcal > 0 { ProvenanceTag(provenance: .estimated) }
                    }
                    .padding(.top, Space.xxs)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day.meals")
    }

    // MARK: Water

    private var waterPanel: some View {
        Panel(title: "Water") {
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: waterMl.map { Format.number($0 / 1000, decimals: 1) } ?? Format.missing,
                        unit: waterMl == nil ? nil : "L", style: .numeralMedium)
                Spacer()
                let goal = HistoryTargets.waterGoal(weights: weights, profileWeightKg: model.profile?.weightKg,
                                                    overrideMl: waterOverride)
                Text("Goal \(Format.number(goal / 1000, decimals: 1)) L")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            if !dayWater.isEmpty {
                FlowLayout(spacing: Space.xs) {
                    ForEach(dayWater) { entry in
                        HStack(spacing: Space.xxs) {
                            Image(systemName: "drop.fill").font(.caption2).foregroundStyle(Palette.panelAccent)
                            Text("\(Format.number(entry.ml)) ml").textStyle(.caption).foregroundStyle(Palette.ink)
                            Text(entry.date.formatted(date: .omitted, time: .shortened))
                                .textStyle(.caption).foregroundStyle(Palette.inkTertiary)
                        }
                        .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                        .background(Capsule().fill(Palette.elevated))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day.water")
    }

    // MARK: Workouts

    private var workoutPanel: some View {
        Panel(title: "Workout") {
            if daySessions.isEmpty {
                Text("No workout").textStyle(.body).foregroundStyle(Palette.inkSecondary)
            } else {
                ForEach(daySessions) { session in
                    if session.id != daySessions.first?.id { Divider().overlay(Palette.hairline) }
                    HStack(spacing: Space.s) {
                        SymbolTile(symbol: "dumbbell.fill", size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.title).textStyle(.headline).foregroundStyle(Palette.ink).lineLimit(1)
                            Text("\(session.sets.filter { $0.status == .done }.count) sets")
                                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer(minLength: 0)
                        Numeral(value: Format.number((session.elapsed() / 60).rounded()), unit: "min", style: .numeralMedium)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day.workout")
    }

    // MARK: Body

    private var bodyTiles: some View {
        TileGrid {
            StatTile(symbol: "moon.zzz.fill", value: sleepHours.map { Format.number($0, decimals: 1) } ?? Format.missing,
                     unit: sleepHours == nil ? nil : "h", label: "Sleep", tint: Palette.panelAccent,
                     provenance: sleepHours == nil ? .missing : nil)
            StatTile(symbol: "scalemass.fill", value: weightKg.map { Format.number($0, decimals: 1) } ?? Format.missing,
                     unit: weightKg == nil ? nil : "kg", label: "Weight", tint: Palette.panelAccent,
                     provenance: weightKg == nil ? .missing : nil)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day.body")
    }

    @ViewBuilder
    private var measurementsPanel: some View {
        if !dayMeasurements.isEmpty || !dayPhotos.isEmpty {
            Panel(title: "Body") {
                ForEach(dayMeasurements) { m in
                    let unit = BodyLengthUnit(rawValue: m.enteredUnitRaw) ?? .centimeters
                    let parts: [MeasurementPart] = [("Waist", m.waistCm), ("Chest", m.chestCm), ("Arm", m.armCm), ("Hips", m.hipsCm)]
                        .compactMap { part in part.1.map { MeasurementPart(title: part.0, cm: $0) } }
                    ForEach(parts) { part in
                        measurementRow(part.title, value: Format.number(unit.fromCentimeters(part.cm), decimals: 1),
                                       unit: unit.symbol)
                    }
                    if let fat = m.bodyFatPercent {
                        measurementRow("Body fat", value: Format.number(fat, decimals: 1), unit: "%")
                    }
                }
                if let first = dayPhotos.first {
                    HStack(spacing: Space.s) {
                        Group {
                            if let photo {
                                Image(uiImage: photo).resizable().scaledToFill()
                            } else {
                                Image(systemName: "photo").font(.title2).foregroundStyle(Palette.inkTertiary)
                            }
                        }
                        .frame(width: 72, height: 96)
                        .background(Palette.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                        .accessibilityLabel("Progress photo")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dayPhotos.count == 1 ? "1 photo" : "\(dayPhotos.count) photos")
                                .textStyle(.headline).foregroundStyle(Palette.ink)
                            Text(first.takenAt.formatted(date: .omitted, time: .shortened))
                                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("day.measurements")
        }
    }

    private func measurementRow(_ title: String, value: String?, unit: String) -> some View {
        HStack {
            Text(title).textStyle(.body).foregroundStyle(Palette.ink)
            Spacer()
            Numeral(value: value ?? Format.missing, unit: value == nil ? nil : unit, style: .numeralMedium)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Loading

    private func load() async {
        photo = nil
        if model.isDemo {
            steps = HistoryDemo.steps(endingAt: .now).first { calendar.isDate($0.date, inSameDayAs: day) }?.value
        } else {
            steps = await model.health.dailySteps(from: day, through: day).first?.value
        }
        if let fileName = dayPhotos.first?.fileName {
            photo = await ProgressPhotoFiles.image(fileName: fileName, maxPixel: 300)
        }
    }
}

private struct MeasurementPart: Identifiable {
    let title: String
    let cm: Double
    var id: String { title }
}

/// One meal: status symbol, name, kcal. Skipped and planned meals keep their plan but read as not eaten.
private struct MealHistoryRow: View {
    let meal: MealLog

    private var symbol: String {
        switch meal.status {
        case .eaten: "checkmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .skipped: "xmark.circle"
        case .planned: "circle.dashed"
        case .replaced: "arrow.triangle.2.circlepath.circle.fill"
        }
    }

    private var statusTitle: String {
        switch meal.status {
        case .eaten: "Eaten"
        case .partial: "Partly eaten"
        case .skipped: "Skipped"
        case .planned: "Planned"
        case .replaced: "Replaced"
        }
    }

    private var counted: Bool { [.eaten, .partial, .replaced].contains(meal.status) }

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(counted ? Palette.panelAccent : Palette.inkTertiary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.name).textStyle(.body).foregroundStyle(counted ? Palette.ink : Palette.inkSecondary)
                    .lineLimit(2)
                HStack(spacing: Space.xs) {
                    Text(statusTitle).textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                    if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(counted ? Format.number(meal.kcal) : Format.missing)
                    .textStyle(.headline).monospacedDigit()
                    .foregroundStyle(counted ? Palette.ink : Palette.inkTertiary)
                Text("kcal").textStyle(.caption).foregroundStyle(Palette.inkTertiary)
            }
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("day.meal.\(meal.slot)")
    }
}
