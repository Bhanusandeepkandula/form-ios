import SwiftUI
import FormCore

struct NutritionView: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScreenScroll {
                VStack(alignment: .leading, spacing: Space.m) {
                    DemoBanner()
                    if let p = model.plan {
                        HStack(alignment: .top) {
                            BigStat(label: "Protein", value: p.protein?.midpoint, unit: "g", provenance: .estimated)
                            BigStat(label: "Carbs", value: p.carbs?.midpoint, unit: "g", provenance: .estimated)
                            BigStat(label: "Fat", value: p.fat?.midpoint, unit: "g", provenance: .estimated)
                        }
                    }
                }
            } content: {
                Panel(title: "Daily ranges") {
                    if let p = model.plan {
                        VStack(spacing: 0) {
                            rangeRow("Energy", p.calories, "kcal")
                            Divider().overlay(Palette.hairline)
                            rangeRow("Protein", p.protein, "g")
                            Divider().overlay(Palette.hairline)
                            rangeRow("Carbs", p.carbs, "g")
                            Divider().overlay(Palette.hairline)
                            rangeRow("Fat", p.fat, "g")
                        }
                    }
                }
                Panel(title: "Your kitchen") {
                    if let profile = model.profile {
                        Text(profile.cuisines.isEmpty ? "No cuisines picked yet" : profile.cuisines.joined(separator: ", "))
                            .textStyle(.headline)
                        Text("\(profile.diet.title), $\(Format.number(profile.weeklyBudgetUSD)) a week")
                            .textStyle(.callout).foregroundStyle(.secondary)
                        if !profile.allergies.isEmpty {
                            Text("Blocked: \(profile.allergies.joined(separator: ", "))")
                                .textStyle(.callout).foregroundStyle(Palette.attention)
                        }
                    }
                }
                Panel(title: "Recipes and groceries") {
                    ContentStateView<Never, EmptyView>(
                        state: .empty,
                        emptyTitle: "Verified recipes come next",
                        emptyMessage: "Checked against USDA data before they reach your plan.") { _ in EmptyView() }
                }
            }
            .navigationTitle("Nutrition")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    private func rangeRow(_ label: String, _ range: ValueRange?, _ unit: String) -> some View {
        HStack {
            Text(label).textStyle(.body)
            Spacer()
            Text(range.map { "\(Format.range($0.lower, $0.upper)) \(unit)" } ?? "—")
                .textStyle(TextStyle(textStyle: .body, weight: .semibold, design: .rounded, monospacedDigits: true))
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }
}

struct TrainingView: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(AppModel.self) private var model
    @AppStorage("training.week1.done") private var doneRaw = ""

    private var done: Set<String> { Set(doneRaw.split(separator: ",").map(String.init)) }
    private var week: [WeekOne.Item] { WeekOne.plan(cleared: model.profile?.clearance == .cleared) }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                VStack(alignment: .leading, spacing: Space.m) {
                    DemoBanner()
                    Numeral(value: "\(done.count)", unit: "of 7 days done", style: .numeralHero)
                        .animation(Motion.number, value: done.count)
                    if model.profile?.clearance != .cleared {
                        Notice(text: PlanNote.exerciseLimitedUntilCleared.message)
                    }
                }
            } content: {
                Panel(title: "This week") {
                    VStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Divider().overlay(Palette.hairline) }
                            Button { toggle(item.id) } label: {
                                HStack(spacing: Space.s) {
                                    Image(systemName: done.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(done.contains(item.id) ? Palette.panelAccent : Palette.inkTertiary)
                                        .contentTransition(.symbolEffect(.replace))
                                    Text(item.day).textStyle(.headline).frame(width: 44, alignment: .leading)
                                    Text(item.plan).textStyle(.body).foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .sensoryFeedback(.success, trigger: done.contains(item.id))
                        }
                    }
                }
                Notice(text: "Stop and get urgent care if you have chest pain, fainting or severe breathlessness.", isAttention: true)
            }
            .navigationTitle("Training")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle("Week one")
        }
    }

    private func toggle(_ id: String) {
        var set = done
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        withAnimation(Motion.tap) { doneRaw = set.sorted().joined(separator: ",") }
    }
}

struct CoachView: View {
    @Environment(\.surfaceTone) private var tone
    var body: some View {
        NavigationStack {
            ScreenScroll {
                Text("Not connected yet.")
                    .textStyle(.body).foregroundStyle(tone.ink2)
            } content: {
                Panel(title: "How it works") {
                    bullet("Uses your real data, never invented numbers")
                    bullet("Proposes changes you approve")
                    bullet("Reads health data only if you allow it")
                    bullet("Never diagnoses or pushes extreme loss")
                }
            }
            .navigationTitle("Coach")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    private func bullet(_ text: String) -> some View {
        Text(text).textStyle(.callout)
    }
}
