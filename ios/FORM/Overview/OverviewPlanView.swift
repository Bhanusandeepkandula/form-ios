import SwiftUI
import FormCore

/// This week's plan: a progress ring, the week's goal, each day with its targets and real
/// progress, the note about next week, diet tips and the AI disclaimer.
struct OverviewPlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    let context: OverviewContext?

    private var store: OverviewPlanStore { .shared }
    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    var body: some View {
        ScrollView {
            if let plan = store.plan, let context {
                let progress = OverviewWeekProgress.make(plan.targets, context: context, calendar: calendar)
                VStack(alignment: .leading, spacing: Space.l) {
                    summary(progress)
                    DashedHairline()
                    goal(plan)
                    ForEach(Array(progress.days.enumerated()), id: \.element.id) { i, day in
                        OverviewDayRow(day: day, text: plan.text.days.indices.contains(i) ? plan.text.days[i] : nil, metric: metric)
                        if i < progress.days.count - 1 { DashedHairline() }
                    }
                    PastelCard(.lemon) {
                        Text("Next week").textStyle(.headline)
                        Text(plan.text.upcomingNote).textStyle(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    notes(plan.targets)
                    dietTips(plan)
                    disclaimer(plan)
                }
                .padding(.horizontal, Space.gutter)
                .padding(.bottom, Space.xxl)
                .readableWidth()
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, Space.xxl)
            }
        }
        .scrollIndicators(.hidden)
        .tone(.canvas)
        .background(Palette.canvas.ignoresSafeArea())
        .canvasNavigationBar()
        .navigationTitle("Your plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    guard let context else { return }
                    Task { await store.refresh(context: context, ai: ai, force: true) }
                } label: {
                    if store.isWriting { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                }
                .canvasBarButton()
                .disabled(store.isWriting || context == nil)
                .accessibilityLabel("Rewrite this week's plan")
                .accessibilityIdentifier("overview.plan.rewrite")
            }
        }
        .sensoryFeedback(.success, trigger: store.writtenCount)
        .accessibilityIdentifier("overview.plan")
    }

    // MARK: Summary

    private func summary(_ p: OverviewWeekProgress) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Space.l) {
                totals(p)
                Spacer(minLength: 0)
                OverviewProgressRing(fraction: p.fraction).frame(width: 170, height: 170)
            }
            VStack(alignment: .leading, spacing: Space.l) {
                OverviewProgressRing(fraction: p.fraction).frame(width: 170, height: 170)
                totals(p)
            }
        }
        .padding(.top, Space.s)
    }

    private func totals(_ p: OverviewWeekProgress) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Plan progress").textStyle(.sectionTitle).accessibilityAddTraits(.isHeader)
            total(p.distanceMetersSoFar.map { Format.number(metric ? $0 / 1_000 : $0 / 1_609.344, decimals: 1) }, metric ? "km" : "mi", "Total distance")
            total(p.activeKcalSoFar.map { Format.number($0) }, "kcal", "Active energy")
            total(p.stepsSoFar.map { Format.number($0) }, nil, "Total steps")
        }
    }

    private func total(_ value: String?, _ unit: String?, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(value ?? Format.missing).textStyle(.numeralMedium)
                if let unit { Text(unit).textStyle(.caption) }
            }
            Text(label).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value ?? "no data") \(value == nil ? "" : unit ?? "")")
    }

    // MARK: Goal

    private func goal(_ plan: OverviewWeekPlan) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label("Week goal", systemImage: "calendar").textStyle(.headline).foregroundStyle(Palette.onCanvasSecondary)
            Text(plan.text.weekTitle).textStyle(.title).accessibilityAddTraits(.isHeader)
            Text(plan.text.goal).textStyle(.body).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                chip("moon.zzz.fill", "Sleep \(Format.number(plan.targets.sleepHours.lower)) to \(Format.number(plan.targets.sleepHours.upper)) h")
                chip("drop.fill", "Water \(Format.number(plan.targets.waterMl / 1000, decimals: 1)) L")
            }
            .padding(.top, Space.xxs)
        }
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .textStyle(.caption)
            .padding(.horizontal, Space.s)
            .frame(minHeight: 32)
            .background(Capsule().fill(Palette.onCanvas.opacity(0.14)))
    }

    // MARK: Notes, tips, disclaimer

    @ViewBuilder
    private func notes(_ t: OverviewTargets) -> some View {
        let lines = t.notes.compactMap(\.message)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(lines, id: \.self) { line in
                    Label(line, systemImage: "info.circle").textStyle(.footnote)
                        .foregroundStyle(Palette.onCanvasSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func dietTips(_ plan: OverviewWeekPlan) -> some View {
        GroupedPanel("Diet tips") {
            ForEach(Array(plan.text.dietTips.enumerated()), id: \.offset) { i, tip in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: ["flame.fill", "fork.knife", "drop.fill"][i % 3])
                        .foregroundStyle(Palette.panelAccent)
                        .accessibilityHidden(true)
                    Text(tip).textStyle(.callout).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.vertical, Space.xs)
            }
        }
    }

    private func disclaimer(_ plan: OverviewWeekPlan) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label {
                Text(plan.text.source == .ai
                     ? "Plan written with AI from your Apple Health data. Not medical advice."
                     : "Plan written by FORM from your Apple Health data. Not medical advice.")
            } icon: {
                Image(systemName: plan.text.source == .ai ? "sparkles" : "info.circle")
            }
            .textStyle(.footnote)
            Text("Targets come from your last 4 weeks and published guidelines. The AI only writes the words.")
                .textStyle(.footnote)
                .foregroundStyle(Palette.onCanvasSecondary)
            Label("Uses your Apple Health data", systemImage: "heart.fill")
                .textStyle(.caption)
                .padding(.horizontal, Space.s)
                .frame(minHeight: 28)
                .background(Capsule().strokeBorder(Palette.onCanvas.opacity(0.5), lineWidth: 1))
                .padding(.top, Space.xxs)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("overview.plan.disclaimer")
    }
}

extension OverviewTargets.Note {
    /// Shown under the plan. Never shaming, always says what FORM did.
    var message: String? {
        switch self {
        case .starterSteps: "Starter steps target. Next week's comes from your own average."
        case .starterMinutes: "Starter minutes target until there's a week of activity data."
        case .maintainSteps: "You're past the range where more steps add much benefit, so the plan holds steady."
        case .maintainMinutes: "You're at the top of WHO's weekly range, so minutes hold steady."
        case .restricted: "Your clinician set limits, so FORM keeps your current level and adds no strength work."
        case .notCleared: "Walking and mobility only until you're cleared for exercise."
        case .pregnancy: "Pregnant or breastfeeding. Check these targets with your clinician."
        case .under18: "These targets are for adults. Check them with a parent and a clinician."
        case .olderAdult: "From 60, step benefits level off around 6,000 to 8,000, so the target tops out at 8,000."
        }
    }
}

// MARK: - Day row

private struct OverviewDayRow: View {
    let day: OverviewDayProgress
    let text: OverviewPlanText.Day?
    let metric: Bool

    private var isToday: Bool { day.status == .today }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(day.target.date.formatted(.dateTime.weekday(.wide))), \(text?.title ?? "")")
                    .textStyle(.headline)
                Spacer(minLength: Space.xs)
                status
            }
            if let reason = text?.reason {
                Text(reason).textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.m) {
                item("point.bottomleft.forward.to.point.topright.scurvepath",
                     Format.number(metric ? day.target.distanceMeters / 1_000 : day.target.distanceMeters / 1_609.344, decimals: 1) + (metric ? " km" : " mi"))
                if day.target.minutes > 0 { item("clock.fill", "\(Format.number(day.target.minutes)) min") }
                item("shoeprints.fill", Format.number(day.target.steps))
            }
            bar
        }
        .padding(isToday ? Space.s : 0)
        .background {
            if isToday {
                RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.onCanvas.opacity(0.12))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func item(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).textStyle(.caption)
    }

    private var bar: some View {
        Capsule()
            .fill(Palette.canvasTrack)
            .frame(height: 14)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    if let f = day.fraction, f > 0 {
                        Capsule().fill(Palette.volt).frame(width: max(geo.size.height, geo.size.width * CGFloat(f)))
                    }
                }
            }
    }

    @ViewBuilder
    private var status: some View {
        switch day.status {
        case .done: Label("Done", systemImage: "checkmark.circle.fill").textStyle(.caption).foregroundStyle(Palette.volt)
        case .lighter: Label("Lighter day", systemImage: "leaf").textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        case .noData: Text("No data").textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        case .today: Text("Today").textStyle(.caption).foregroundStyle(Palette.onCanvas)
        case .upcoming: EmptyView()
        }
    }

    private var accessibilityText: String {
        let weekday = day.target.date.formatted(.dateTime.weekday(.wide))
        var parts = ["\(weekday), \(text?.title ?? "")", "target \(Format.number(day.target.steps)) steps"]
        if day.target.minutes > 0 { parts.append("\(Format.number(day.target.minutes)) active minutes") }
        if let s = day.steps { parts.append("\(Format.number(s)) steps so far") }
        switch day.status {
        case .done: parts.append("done")
        case .lighter: parts.append("lighter day")
        case .noData: parts.append("no data")
        case .today: parts.append("today")
        case .upcoming: parts.append("upcoming")
        }
        return parts.joined(separator: ", ")
    }
}

/// GO-style ring of ticks with the percent in the middle.
struct OverviewProgressRing: View {
    let fraction: Double

    var body: some View {
        let accent = Palette.volt, track = Palette.canvasTrack
        ZStack {
            Canvas { context, size in
                let count = 72
                let filled = Int((Double(count) * min(max(fraction, 0), 1)).rounded())
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2, inner = outer - 18
                for i in 0..<count {
                    let angle = CGFloat(i) / CGFloat(count) * 2 * .pi - .pi / 2
                    var path = Path()
                    path.move(to: CGPoint(x: center.x + inner * cos(angle), y: center.y + inner * sin(angle)))
                    path.addLine(to: CGPoint(x: center.x + outer * cos(angle), y: center.y + outer * sin(angle)))
                    context.stroke(path, with: .color(i < filled ? accent : track), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
            Text("\(Int((fraction * 100).rounded(.down)))%").textStyle(.numeralMedium)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plan progress")
        .accessibilityValue("\(Int((fraction * 100).rounded(.down))) percent")
    }
}
