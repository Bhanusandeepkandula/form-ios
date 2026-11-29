import SwiftUI
import SwiftData
import FormCore

/// Compact water card for the Today tab: ring, "1.2 of 2.8 L", and a +250 button. Tapping the
/// card opens the full water screen in a sheet. Reads its own data from the environment.
struct WaterTodayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query private var logs: [WaterLog]
    @Query private var latestWeight: [WeightLog]
    @Query private var sessions: [WorkoutSessionRecord]
    @AppStorage(WaterGoal.overrideKey) private var goalOverride: Double = 0

    @State private var showsWater = false
    @State private var addCount = 0

    private static let quickMl = 250.0

    init() {
        let today = Calendar.current.startOfDay(for: .now)
        _logs = Query(filter: #Predicate<WaterLog> { $0.date >= today }, sort: \WaterLog.date)
        var weight = FetchDescriptor<WeightLog>(predicate: #Predicate { $0.supersededBy == nil },
                                                sortBy: [SortDescriptor(\.date, order: .reverse)])
        weight.fetchLimit = 1
        _latestWeight = Query(weight)
        _sessions = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= today })
    }

    var body: some View {
        let day = WaterDay(logs: logs, isDemo: model.isDemo, weightKg: latestWeight.first?.kg ?? model.profile?.weightKg,
                           sessions: sessions, overrideMl: goalOverride)
        HStack(spacing: Space.s) {
            Button { showsWater = true } label: {
                HStack(spacing: Space.m) {
                    WaterRing(fraction: day.fraction)
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                            Text(Hydration.litresValue(day.consumed))
                                .textStyle(.numeralMedium)
                                .foregroundStyle(Palette.ink)
                                .contentTransition(.numericText(value: day.consumed))
                            Text("of \(Hydration.litres(day.goal))")
                                .textStyle(.callout)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        HStack(spacing: Space.xs) {
                            Text("Water")
                            Text(verbatim: "\(day.percent)%").monospacedDigit().contentTransition(.numericText(value: Double(day.percent)))
                        }
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Water")
            .accessibilityValue("\(Hydration.volume(day.consumed)) of \(Hydration.litres(day.goal)), \(day.percent) percent")
            .accessibilityHint("Opens water")
            .accessibilityIdentifier("water.card.open")

            Button(action: addQuick) {
                HStack(spacing: 2) {
                    Image(systemName: "plus").font(.footnote.weight(.bold))
                    Text("250")
                }
                .textStyle(TextStyle(textStyle: .headline, weight: .semibold, design: .rounded, monospacedDigits: true))
                .foregroundStyle(Palette.onPanelAccent)
                .padding(.horizontal, Space.m)
                .frame(minHeight: Size.minTouch)
                .background(Capsule().fill(Palette.panelAccent))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add 250 millilitres")
            .accessibilityIdentifier("water.card.add")
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .animation(Motion.resolve(Motion.number, reduceMotion: reduceMotion), value: day.consumed)
        .sensoryFeedback(.increase, trigger: addCount)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("water.card")
        .sheet(isPresented: $showsWater) {
            NavigationStack {
                WaterView()
                    .navigationTitle("Water")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarColorScheme(.dark, for: .navigationBar)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { showsWater = false } label: { Image(systemName: "xmark") }
                                .accessibilityLabel("Close")
                                .accessibilityIdentifier("sheet.close")
                        }
                    }
            }
            .formSheet(detents: [.large])
        }
    }

    private func addQuick() {
        WaterActions.add(Self.quickMl, context: context, isDemo: model.isDemo)
        addCount += 1
    }
}
