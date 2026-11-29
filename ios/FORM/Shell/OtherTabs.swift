import SwiftUI
import FormCore

struct NutritionView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            HeroPage {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack { Text("nutrition").textStyle(.label).foregroundStyle(Palette.onHeroSecondary); Spacer(); DemoBanner() }
                    Text("your daily ranges.").textStyle(.display).foregroundStyle(Palette.onHero)
                    if let p = model.plan {
                        HStack(alignment: .top) {
                            BigStat(label: "protein g", value: p.protein?.midpoint, provenance: .estimated, onHero: true)
                            BigStat(label: "carbs g", value: p.carbs?.midpoint, provenance: .estimated, onHero: true)
                            BigStat(label: "fat g", value: p.fat?.midpoint, provenance: .estimated, onHero: true)
                        }
                    }
                }
            } content: {
                SheetSection(title: "ranges", subtitle: "midpoints above; aim anywhere inside") {
                    if let p = model.plan {
                        VStack(spacing: Space.s) {
                            rangeRow("energy", p.calories, "kcal")
                            rangeRow("protein", p.protein, "g")
                            rangeRow("carbs", p.carbs, "g")
                            rangeRow("fat", p.fat, "g")
                        }
                    }
                }
                SheetSection(title: "your kitchen") {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if let profile = model.profile {
                            Text(profile.cuisines.isEmpty ? "no cuisines picked yet." : profile.cuisines.joined(separator: " · "))
                                .textStyle(.headline.original).foregroundStyle(Palette.ink)
                            Text("\(profile.diet.title) · $\(Format.number(profile.weeklyBudgetUSD)) a week")
                                .textStyle(.callout).foregroundStyle(Palette.inkSecondary)
                            if !profile.allergies.isEmpty {
                                Text("blocked: \(profile.allergies.joined(separator: ", "))")
                                    .textStyle(.callout).foregroundStyle(Palette.flare)
                            }
                        }
                    }
                }
                SheetSection(title: "recipes & groceries") {
                    ContentStateView<Never, EmptyView>(
                        state: .empty,
                        emptyTitle: "verified recipes come next.",
                        emptyMessage: "every recipe will be checked against USDA FoodData Central before it reaches your plan — FORM won't show AI-guessed nutrition as fact.") { _ in EmptyView() }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    private func rangeRow(_ label: String, _ range: ValueRange?, _ unit: String) -> some View {
        HStack {
            Text(label).textStyle(.headline).foregroundStyle(Palette.ink)
            Spacer()
            Text(range.map { "\(Format.range($0.lower, $0.upper)) \(unit)" } ?? "—")
                .textStyle(.headline).monospacedDigit().foregroundStyle(Palette.ink)
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }
}

struct TrainingView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("training.week1.done") private var doneRaw = ""

    private var done: Set<String> { Set(doneRaw.split(separator: ",").map(String.init)) }

    private var week: [(id: String, day: String, plan: String)] {
        let cleared = model.profile?.clearance == .cleared
        return [
            ("mon", "monday", cleared ? "upper body · 1–2 light sets" : "easy walk · 10–15 min"),
            ("tue", "tuesday", "easy walk · 15–20 min"),
            ("wed", "wednesday", cleared ? "lower body · 1–2 light sets" : "gentle mobility · 10 min"),
            ("thu", "thursday", "recovery · stretch"),
            ("fri", "friday", cleared ? "full body · light" : "easy walk · 15–20 min"),
            ("sat", "saturday", "easy walk or cycle"),
            ("sun", "sunday", "rest · meal prep"),
        ]
    }

    var body: some View {
        NavigationStack {
            HeroPage {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack { Text("training").textStyle(.label).foregroundStyle(Palette.onHeroSecondary); Spacer(); DemoBanner() }
                    Text("week one.").textStyle(.display).foregroundStyle(Palette.onHero)
                    Numeral(value: "\(done.count)", unit: "of 7 done", style: .numeralHero, color: Palette.onHero)
                        .animation(Motion.number, value: done.count)
                    if model.profile?.clearance != .cleared {
                        Text(PlanNote.exerciseLimitedUntilCleared.message).textStyle(.callout).foregroundStyle(Palette.onHeroSecondary)
                    }
                }
            } content: {
                SheetSection(title: "this week", subtitle: "missed a day? it moves, it never doubles up.") {
                    VStack(spacing: 0) {
                        ForEach(week, id: \.id) { item in
                            Button { toggle(item.id) } label: {
                                HStack {
                                    Image(systemName: done.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(done.contains(item.id) ? Palette.heroCanvas : Palette.inkTertiary)
                                        .contentTransition(.symbolEffect(.replace))
                                    VStack(alignment: .leading) {
                                        Text(item.day).textStyle(.label).foregroundStyle(Palette.inkSecondary)
                                        Text(item.plan).textStyle(.headline).foregroundStyle(Palette.ink)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 56)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .sensoryFeedback(.success, trigger: done.contains(item.id))
                        }
                    }
                }
                Label("stop for chest pain, fainting or severe breathlessness, and get urgent care.", systemImage: "cross.case")
                    .textStyle(.callout).foregroundStyle(Palette.inkSecondary)
            }
            .toolbarBackground(.hidden, for: .navigationBar)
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
            HeroPage {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("coach").textStyle(.label).foregroundStyle(Palette.onHeroSecondary)
                    Text("your coach, soon.").textStyle(.display).foregroundStyle(Palette.onHero)
                    Text("the coach runs on FORM's own server so no AI key ever lives on your phone.")
                        .textStyle(.body).foregroundStyle(Palette.onHeroSecondary)
                }
            } content: {
                ContentStateView<Never, EmptyView>(state: .offline) { _ in EmptyView() }
                SheetSection(title: "what it will and won't do") {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        bullet("uses your logged data and FORM's calculations — never invents numbers")
                        bullet("proposes changes; nothing changes until you accept")
                        bullet("reads health data only if you turn on sharing, and only summaries")
                        bullet("won't diagnose, prescribe, or push starvation or extreme loss")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    private func bullet(_ text: String) -> some View {
        Label(text, systemImage: "checkmark").textStyle(.callout).foregroundStyle(Palette.ink)
    }
}
