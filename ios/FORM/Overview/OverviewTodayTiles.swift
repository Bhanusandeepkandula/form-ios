import SwiftUI
import FormCore

/// Today at a glance, under the greeting: four pastel tiles in a 2 x 2 grid (Steps, Food, Water,
/// Sleep), each with a bold number, what it is out of and a small progress bar. No swiping:
/// everything is on screen at once, and a tap opens that page. A missing value is a dash and an
/// empty bar, never a zero. "View plan" opens the week's plan.
struct OverviewTodayTiles: View {
    enum Kind: Hashable { case steps, food, water, sleep }

    struct Tile: Identifiable {
        let kind: Kind
        let title: String
        let symbol: String
        let pastel: Pastel
        /// nil: no data yet.
        let value: String?
        /// "of 6,000", "of 2,300 kcal"; for a missing value, what to do.
        let detail: String
        let fraction: Double?
        var id: Kind { kind }
    }

    let tiles: [Tile]
    let onOpen: (Kind) -> Void
    /// nil when there is no plan yet.
    let onPlan: (() -> Void)?

    init(tiles: [Tile], onOpen: @escaping (Kind) -> Void, onPlan: (() -> Void)?) {
        self.tiles = tiles
        self.onOpen = onOpen
        self.onPlan = onPlan
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.s) {
                Text("Today").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let onPlan {
                    Button {
                        Haptics.tap()
                        onPlan()
                    } label: {
                        Label("View plan", systemImage: "chevron.right")
                            .labelStyle(TrailingIconLabel())
                            .textStyle(.headline)
                            .padding(.horizontal, Space.m)
                            .frame(minHeight: Size.pill)
                            .foregroundStyle(Palette.onCanvas)
                            .glassBackground(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("overview.viewPlan")
                }
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s), count: typeSize.isAccessibilitySize ? 1 : 2)
            LazyVGrid(columns: columns, spacing: Space.s) {
                ForEach(tiles) { tile in
                    TileView(tile: tile) { onOpen(tile.kind) }
                }
            }
        }
        .accessibilityIdentifier("overview.todayTiles")
    }

    // MARK: Building

    /// The four tiles from the Overview's own numbers, the same ones the Today pages show.
    @MainActor
    static func tiles(context: OverviewContext, todayFood: DayLedger?, sleepHours: Double?, sleepTarget: ValueRange,
                      calendar: Calendar) -> [Tile] {
        let today = calendar.startOfDay(for: context.now)
        var out: [Tile] = []

        let steps = OverviewDates.byDay(context.steps, calendar: calendar)[today]
        out.append(Tile(kind: .steps, title: "Steps", symbol: "shoeprints.fill", pastel: .mint,
                        value: steps.map { Format.number($0) },
                        detail: steps == nil ? "No steps yet" : (context.stepGoal > 0 ? "of \(Format.number(context.stepGoal))" : "today"),
                        fraction: steps.flatMap { s in context.stepGoal > 0 ? s / context.stepGoal : nil }))

        let target = context.person.calories?.midpoint
        out.append(Tile(kind: .food, title: "Food", symbol: "fork.knife", pastel: .lemon,
                        value: todayFood.map { Format.number($0.eatenKcal) },
                        detail: todayFood == nil ? "Log a meal" : (target.map { "of \(Format.number($0)) kcal" } ?? "kcal"),
                        fraction: todayFood.flatMap { food in target.flatMap { $0 > 0 ? food.eatenKcal / $0 : nil } }))

        // Only for people who log water at all; nothing logged today is then a real 0.
        let unit = WaterUnit(rawValue: UserDefaults.standard.string(forKey: WaterUnit.storageKey) ?? "") ?? .ml
        let logsWater = !context.waterMl.isEmpty
        let drunk = context.waterMl.filter { calendar.isDate($0.date, inSameDayAs: today) }.reduce(0) { $0 + $1.value }
        let waterGoal = context.person.waterGoalMl
        out.append(Tile(kind: .water, title: "Water", symbol: "drop.fill", pastel: .sky,
                        value: logsWater ? unit.total(drunk) : nil,
                        detail: !logsWater ? "Log a drink" : (waterGoal.map { "of \(unit.total($0))" } ?? "today"),
                        fraction: logsWater ? waterGoal.flatMap { $0 > 0 ? drunk / $0 : nil } : nil))

        let hasSleep = (sleepHours ?? 0) > 0
        out.append(Tile(kind: .sleep, title: "Sleep", symbol: "moon.zzz.fill", pastel: .lilac,
                        value: hasSleep ? SleepTrackerPage.duration((sleepHours ?? 0) * 3600) : nil,
                        detail: hasSleep ? "of \(Format.number(sleepTarget.lower)) h" : "No sleep last night",
                        fraction: hasSleep ? (sleepHours ?? 0) / sleepTarget.lower : nil))
        return out
    }
}

/// One tile: symbol, name, the bold number with what it is out of, and a small bar.
private struct TileView: View {
    let tile: OverviewTodayTiles.Tile
    let onTap: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onTap()
        } label: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Image(systemName: tile.symbol)
                    .font(.body.weight(.semibold))
                    .accessibilityHidden(true)
                Text(tile.title).textStyle(.subheadline)
                    .padding(.top, Space.xs)
                Text(tile.value ?? "–")
                    .textStyle(.title)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                Text(tile.detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                bar.padding(.top, Space.xs)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(tile.pastel.color))
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
            .environment(\.colorScheme, .light)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens \(tile.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("overview.tile.\(tile.title.lowercased())")
    }

    /// The track and, when there is a value, how far along it is (full past the goal).
    private var bar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.ink.opacity(0.12))
                if let fraction = tile.fraction {
                    Capsule().fill(Palette.ink)
                        .frame(width: max(geo.size.width * min(max(fraction, 0), 1), fraction > 0 ? 8 : 0))
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private var accessibilityText: String {
        guard let value = tile.value else { return "\(tile.title), \(tile.detail)" }
        var text = "\(tile.title), \(value) \(tile.detail)"
        if let fraction = tile.fraction { text += ", \(Int((min(fraction, 9.99) * 100).rounded())) percent" }
        return text
    }
}
