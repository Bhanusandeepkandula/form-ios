import SwiftUI
import FormCore

struct NutritionView: View {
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
                Panel(title: "Daily ranges", subtitle: "Midpoints above. Anywhere inside the range is on plan.") {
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
                        Text(profile.cuisines.isEmpty ? "No cuisines picked yet" : profile.cuisines.joined(separator: " · "))
                            .textStyle(.headline).foregroundStyle(Palette.ink)
                        Text("\(profile.diet.title) · $\(Format.number(profile.weeklyBudgetUSD)) a week")
                            .textStyle(.callout).foregroundStyle(Palette.inkSecondary)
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
                        emptyMessage: "Every recipe will be checked against USDA FoodData Central before it reaches your plan. FORM won't show AI-guessed nutrition as fact.") { _ in EmptyView() }
                }
            }
            .navigationTitle("Nutrition")
        }
    }

    private func rangeRow(_ label: String, _ range: ValueRange?, _ unit: String) -> some View {
        HStack {
            Text(label).textStyle(.body).foregroundStyle(Palette.ink)
            Spacer()
            Text(range.map { "\(Format.range($0.lower, $0.upper)) \(unit)" } ?? "—")
                .textStyle(TextStyle(textStyle: .body, weight: .semibold, design: .rounded, monospacedDigits: true))
                .foregroundStyle(Palette.ink)
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }
}

struct TrainingView: View {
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
                Panel(title: "This week", subtitle: "Missed a day? It moves. It never doubles up.") {
                    VStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Divider().overlay(Palette.hairline) }
                            Button { toggle(item.id) } label: {
                                HStack(spacing: Space.s) {
                                    Image(systemName: done.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(done.contains(item.id) ? Palette.accent : Palette.inkTertiary)
                                        .contentTransition(.symbolEffect(.replace))
                                    Text(item.day).textStyle(.headline).foregroundStyle(Palette.ink).frame(width: 44, alignment: .leading)
                                    Text(item.plan).textStyle(.body).foregroundStyle(Palette.inkSecondary)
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
                Notice(text: "Stop for chest pain, fainting or severe breathlessness, and get urgent care.",
                       systemImage: "cross.case", isAttention: true)
            }
            .navigationTitle("Training")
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
    var body: some View {
        NavigationStack {
            ScreenScroll {
                Text("The coach runs on FORM's own server, so no AI key ever lives on your phone. It isn't connected yet.")
                    .textStyle(.body).foregroundStyle(Palette.inkSecondary)
            } content: {
                Panel(title: "What it will and won't do") {
                    bullet("Uses your logged data and FORM's calculations — never invents numbers")
                    bullet("Proposes changes; nothing changes until you accept")
                    bullet("Reads health data only if you turn on sharing, and only summaries")
                    bullet("Won't diagnose, prescribe, or push starvation or extreme loss")
                }
            }
            .navigationTitle("Coach")
        }
    }

    private func bullet(_ text: String) -> some View {
        Label {
            Text(text).textStyle(.callout).foregroundStyle(Palette.ink)
        } icon: {
            Image(systemName: "checkmark").foregroundStyle(Palette.accent)
        }
    }
}
