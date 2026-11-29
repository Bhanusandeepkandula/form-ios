import SwiftUI
import FormCore

/// Plan progress: this week's totals beside a stadium tick ring, then the plan breakdown (week
/// title, goal, Day 1 to Day 7 with targets and real progress), the note about next week, a link
/// to activity history, and a darker band with diet tips from the plan's targets, the AI
/// disclaimer with its sources and where the data comes from.
struct OverviewPlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    let context: OverviewContext?

    @State private var showHistory = false
    @State private var rewriteFailed = false
    @AppStorage(WaterUnit.storageKey) private var waterUnitRaw = WaterUnit.ml.rawValue

    private var store: OverviewPlanStore { model.isDemo ? .sample : .shared }
    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    var body: some View {
        ScrollView {
            if let plan = store.plan, let context {
                let progress = OverviewWeekProgress.make(plan.targets, context: context, calendar: calendar)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: Space.l) {
                        header
                        summary(progress)
                        DashedHairline()
                        breakdown(plan, progress: progress)
                        upcoming(plan, context: context)
                        historyRow
                        if context.isSampleData {
                            Text("Sample data. Your own numbers show here once Apple Health has some.")
                                .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                        }
                    }
                    .padding(.horizontal, Space.gutter)
                    .padding(.bottom, Space.xl)
                    .readableWidth()
                    footer(plan)
                }
            } else {
                ProgressView()
                    .tint(Palette.onCanvas)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.xxl)
                    .accessibilityLabel("Loading your plan")
            }
        }
        .scrollIndicators(.hidden)
        .tone(.canvas)
        .background(Palette.canvas.ignoresSafeArea())
        .canvasNavigationBar()
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showHistory) { HistoryView() }
        .accessibilityIdentifier("overview.plan")
    }

    // MARK: Header and summary

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Plan progress").textStyle(.largeTitle).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            Text("Track this week against your plan.").textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
        }
        .padding(.top, Space.xs)
    }

    private func summary(_ p: OverviewWeekProgress) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Space.m) {
                totals(p)
                Spacer(minLength: 0)
                OverviewStadiumRing(fraction: p.fraction).frame(width: 200, height: 136)
            }
            VStack(alignment: .leading, spacing: Space.l) {
                OverviewStadiumRing(fraction: p.fraction).frame(width: 200, height: 136)
                totals(p)
            }
        }
    }

    private func totals(_ p: OverviewWeekProgress) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            total("point.bottomleft.forward.to.point.topright.scurvepath",
                  p.distanceMetersSoFar.map { Format.number(metric ? $0 / 1_000 : $0 / 1_609.344, decimals: 2) },
                  metric ? "km" : "mi", "Total distance")
            total("flame.fill", p.activeKcalSoFar.map { Format.number($0, decimals: 1) }, "kcal", "Total calories")
            total("shoeprints.fill", p.stepsSoFar.map { Format.number($0) }, nil, "Total steps")
        }
    }

    private func total(_ symbol: String, _ value: String?, _ unit: String?, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Numeral(value: value ?? Format.missing, unit: value == nil ? nil : unit, style: .numeralMedium)
            Label {
                Text(label).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
            } icon: {
                Image(systemName: symbol).font(.caption).foregroundStyle(Palette.volt)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) this week")
        .accessibilityValue(value.map { "\($0) \(unit ?? "")" } ?? "No data")
    }

    // MARK: Breakdown

    private func breakdown(_ plan: OverviewWeekPlan, progress: OverviewWeekProgress) -> some View {
        let fallback = OverviewPlanWriter.template(plan.targets).days
        return VStack(alignment: .leading, spacing: Space.l) {
            Label("Plan breakdown", systemImage: "list.bullet.rectangle.portrait.fill")
                .textStyle(.sectionTitle)
                .foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Week \(store.weekNumber(of: plan, calendar: calendar))")
                    Text(plan.text.weekTitle)
                }
                .textStyle(.sectionTitle)
                .foregroundStyle(Palette.onCanvas)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Text("\(Text("Goal:").font(TextStyle.headline.font)) \(plan.text.goal)")
                    .textStyle(.body)
                    .foregroundStyle(Palette.onCanvas)
                    .fixedSize(horizontal: false, vertical: true)
                Label("Sleep \(Format.number(plan.targets.sleepHours.lower)) to \(Format.number(plan.targets.sleepHours.upper)) hours a night",
                      systemImage: "moon.zzz.fill")
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.onCanvasSecondary)
                notes(plan.targets)
            }
            VStack(alignment: .leading, spacing: 0) {
                DashedHairline()
                ForEach(Array(progress.days.enumerated()), id: \.element.id) { i, day in
                    let text = plan.text.days.indices.contains(i) ? plan.text.days[i]
                        : (fallback.indices.contains(i) ? fallback[i] : nil)
                    OverviewDayRow(number: i + 1, day: day, text: text, metric: metric)
                        .padding(.vertical, Space.l)
                    DashedHairline()
                }
            }
        }
    }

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
            .padding(.top, Space.xxs)
        }
    }

    // MARK: Upcoming and history

    private func upcoming(_ plan: OverviewWeekPlan, context: OverviewContext) -> some View {
        PastelCard(.lemon) {
            Text("Upcoming activity").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(plan.text.upcomingNote).textStyle(.body).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Next week's plan is written on Monday from this week's Apple Health data.")
                .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if store.canUseAI(ai, context: context) {
                Button {
                    Haptics.press()
                    rewriteFailed = false
                    let before = store.plan?.generatedAt
                    Task {
                        await store.refresh(context: context, ai: ai, force: true)
                        // The AI's words replace FORM's only when it answered; otherwise say so.
                        if store.plan?.text.source == .ai, store.plan?.generatedAt != before {
                            Haptics.success()
                        } else {
                            rewriteFailed = true
                            Haptics.error()
                        }
                    }
                } label: {
                    HStack(spacing: Space.xs) {
                        if store.isWriting { ProgressView().tint(Color.white) }
                        Text(store.isWriting ? "Writing" : "Rewrite with latest data")
                    }
                    .textStyle(.headline)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: Size.pill)
                    .background(Capsule().fill(Palette.ink))
                }
                .buttonStyle(.plain)
                .disabled(store.isWriting)
                .padding(.top, Space.xs)
                .accessibilityLabel("Rewrite this week's plan with your latest data")
                .accessibilityIdentifier("overview.plan.rewrite")
                if rewriteFailed {
                    Text("Couldn't rewrite the plan just now. This week's plan is still here. Try again in a moment.")
                        .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier("overview.plan.upcoming")
    }

    private var historyRow: some View {
        Button {
            Haptics.tap()
            showHistory = true
        } label: {
            HStack(spacing: Space.s) {
                Label("Activity history", systemImage: "clock.arrow.circlepath")
                    .textStyle(.sectionTitle)
                    .foregroundStyle(Palette.onCanvas)
                Spacer(minLength: Space.xs)
                Image(systemName: "chevron.right")
                    .font(.headline)
                    .foregroundStyle(Palette.onCanvasSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens every metric, any past day")
        .accessibilityIdentifier("overview.plan.history")
    }

    // MARK: Darker band: diet tips, disclaimer, sources

    private func footer(_ plan: OverviewWeekPlan) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            dietTips(plan)
            disclaimer(plan)
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.xxl * 2)
        .readableWidth()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bandShade.opacity(0.3))
    }

    /// Darker under light text, lighter under ink (Daylight, Ember, Jade): a black band under ink
    /// text drops it below 4.5:1.
    private var bandShade: Color {
        colorScheme == .dark || ThemeStore.shared.theme.colors.canvasUsesLightText ? .black : .white
    }

    private func dietTips(_ plan: OverviewWeekPlan) -> some View {
        let t = plan.targets
        return VStack(alignment: .leading, spacing: Space.m) {
            Text("Diet tips").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            if let kcal = t.calories {
                tip("flame.fill", "Calories:", "About \(Format.number(kcal.lower)) to \(Format.number(kcal.upper)) kcal a day.")
            }
            tip("waterbottle.fill", "Hydration:", "About \((WaterUnit(rawValue: waterUnitRaw) ?? .ml).total(t.waterMl)) of water a day.")
            if let protein = t.proteinG {
                tip("fork.knife", "Protein:", "\(Format.number(protein.lower)) to \(Format.number(protein.upper)) g a day, spread over your meals.")
            }
            ForEach(Array(plan.text.dietTips.enumerated()), id: \.offset) { _, line in
                tip("leaf.fill", nil, line)
            }
        }
        .accessibilityIdentifier("overview.plan.dietTips")
    }

    private func tip(_ symbol: String, _ title: String?, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(Palette.onCanvas)
                .frame(width: 24)
                .accessibilityHidden(true)
            Group {
                if let title {
                    Text("\(Text(title).font(TextStyle.headline.font)) \(text)")
                } else {
                    Text(text)
                }
            }
            .textStyle(.body)
            .foregroundStyle(Palette.onCanvas)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func disclaimer(_ plan: OverviewWeekPlan) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: "info.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Palette.onCanvas)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Disclaimer").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                    Text(plan.text.source == .ai
                         ? "This plan is written with AI from your Apple Health data. FORM's safety rules set every number. It is not medical advice."
                         : "This plan is written by FORM from your Apple Health data. It is not medical advice.")
                        .textStyle(.subheadline).foregroundStyle(Palette.onCanvas)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Targets come from your last 4 weeks and the research below.")
                        .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("overview.plan.disclaimer")

            VStack(alignment: .leading, spacing: 0) {
                ForEach(OverviewPlanSource.all) { source in
                    Button {
                        Haptics.tap()
                        openURL(source.url)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.title).textStyle(.subheadline).foregroundStyle(Palette.onCanvas)
                                    .multilineTextAlignment(.leading)
                                Text(source.detail).textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                            }
                            Spacer(minLength: Space.xs)
                            Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
                        .padding(.vertical, Space.xs)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the source in Safari")
                }
            }
            .padding(.leading, 24 + Space.s)

            Label("Data from Apple Health", systemImage: "heart.fill")
                .textStyle(.caption)
                .foregroundStyle(Palette.onCanvas)
                .padding(.horizontal, Space.s)
                .frame(minHeight: 28)
                .background(Capsule().strokeBorder(Palette.onCanvas.opacity(0.6), lineWidth: 1))
                .padding(.leading, 24 + Space.s)
        }
    }
}

/// Research behind the plan's targets (docs/revamp/OVERVIEW.md, verified 2026-11-29).
struct OverviewPlanSource: Identifiable {
    let title: String
    let detail: String
    let url: URL
    var id: String { title }

    static let all: [OverviewPlanSource] = [
        .init(title: "Daily steps and all-cause mortality", detail: "Paluch et al., Lancet Public Health, 2022",
              url: URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC9289978/")!),
        .init(title: "WHO guidelines on physical activity", detail: "Bull et al., Br J Sports Med, 2020",
              url: URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7719906/")!),
        .init(title: "Sleep duration recommendations", detail: "Hirshkowitz et al., Sleep Health, 2015",
              url: URL(string: "https://pubmed.ncbi.nlm.nih.gov/29073412/")!),
        .init(title: "Dietary reference values for water", detail: "EFSA NDA Panel, EFSA Journal, 2010",
              url: URL(string: "https://www.efsa.europa.eu/en/press/news/nda100326")!),
        .init(title: "Protein and resistance training", detail: "Morton et al., Br J Sports Med, 2018",
              url: URL(string: "https://pubmed.ncbi.nlm.nih.gov/28698222/")!),
    ]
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

/// "Day 3: Steady walk", why, the targets as chips and a thick bar from measured steps.
/// Future days show an empty bar.
private struct OverviewDayRow: View {
    let number: Int
    let day: OverviewDayProgress
    let text: OverviewPlanText.Day?
    let metric: Bool

    private var title: String { "Day \(number): \(text?.title ?? "Plan day")" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(title).textStyle(.headline).foregroundStyle(Palette.onCanvas)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.xs)
                    status
                }
                if let reason = text?.reason {
                    Text(reason).textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.l) { chips }
                VStack(alignment: .leading, spacing: Space.xs) { chips }
            }
            bar
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityText)
    }

    @ViewBuilder
    private var chips: some View {
        chip("point.bottomleft.forward.to.point.topright.scurvepath",
             Format.number(metric ? day.target.distanceMeters / 1_000 : day.target.distanceMeters / 1_609.344, decimals: 1)
                + (metric ? " km" : " mi"))
        if day.target.minutes > 0 { chip("clock.fill", "\(Format.number(day.target.minutes)) min") }
        chip("shoeprints.fill", Format.number(day.target.steps))
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).textStyle(.subheadline).foregroundStyle(Palette.onCanvas).monospacedDigit()
        } icon: {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(Palette.volt)
        }
    }

    private var bar: some View {
        Capsule()
            .fill(Palette.canvasTrack)
            .frame(height: 24)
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
        let weekday = Text(day.target.date.formatted(.dateTime.weekday(.abbreviated)))
        switch day.status {
        case .done: Label { Text("Done") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.volt) }
            .textStyle(.caption).foregroundStyle(Palette.onCanvas)
        case .lighter: Text("Lighter day").textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        case .noData: Text("No data").textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        case .today: Text("Today").textStyle(.caption).foregroundStyle(Palette.onCanvas)
        case .upcoming: weekday.textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        }
    }

    private var accessibilityText: String {
        var parts = [day.target.date.formatted(.dateTime.weekday(.wide))]
        if let reason = text?.reason { parts.append(reason) }
        parts.append("target \(Format.number(day.target.steps)) steps")
        if day.target.minutes > 0 { parts.append("\(Format.number(day.target.minutes)) active minutes") }
        if let s = day.steps { parts.append("\(Format.number(s)) steps walked") }
        switch day.status {
        case .done: parts.append("done")
        case .lighter: parts.append("lighter day")
        case .noData: parts.append("no data")
        case .today: parts.append("today, \(Int(((day.fraction ?? 0) * 100).rounded(.down))) percent")
        case .upcoming: parts.append("upcoming")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Rings

/// GO-style stadium of ticks, filled clockwise from the top centre, with a knob at the current
/// point and the percent in the middle.
struct OverviewStadiumRing: View {
    let fraction: Double

    private var percent: Int { Int((min(max(fraction, 0), 1) * 100).rounded(.down)) }

    var body: some View {
        let accent = Palette.volt, track = Palette.canvasTrack
        let f = min(max(fraction, 0), 1)
        ZStack {
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
                let tick = min(22, rect.height * 0.18)
                let count = 96
                let filled = Int((Double(count) * f).rounded())
                for i in 0..<count {
                    let (p, n) = Self.point(at: Double(i) / Double(count), in: rect)
                    var path = Path()
                    path.move(to: p)
                    path.addLine(to: CGPoint(x: p.x - n.x * tick, y: p.y - n.y * tick))
                    context.stroke(path, with: .color(i < filled ? accent : track),
                                   style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
                let (p, n) = Self.point(at: f, in: rect)
                var knob = context
                knob.translateBy(x: p.x - n.x * tick / 2, y: p.y - n.y * tick / 2)
                knob.rotate(by: .radians(atan2(n.y, n.x) + .pi / 2))
                knob.fill(Path(roundedRect: CGRect(x: -17, y: -tick / 2 - 2, width: 34, height: tick + 4),
                               cornerRadius: tick / 2 + 2), with: .color(accent))
            }
            Text("\(percent)%")
                .textStyle(.numeralLarge)
                .foregroundStyle(Palette.onCanvas)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, Space.xl)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plan progress this week")
        .accessibilityValue("\(percent) percent")
    }

    /// Point on the stadium's outline at `t` (0...1, clockwise from the top centre) and the
    /// outward normal there.
    nonisolated static func point(at t: Double, in rect: CGRect) -> (CGPoint, CGPoint) {
        let r = rect.height / 2
        let straight = max(0, rect.width - 2 * r)
        let arc = Double.pi * r
        var s = t.truncatingRemainder(dividingBy: 1) * (2 * straight + 2 * arc)
        if s < straight / 2 { return (CGPoint(x: rect.midX + s, y: rect.minY), CGPoint(x: 0, y: -1)) }
        s -= straight / 2
        if s < arc {
            let a = -Double.pi / 2 + s / r
            return (CGPoint(x: rect.maxX - r + r * cos(a), y: rect.midY + r * sin(a)), CGPoint(x: cos(a), y: sin(a)))
        }
        s -= arc
        if s < straight { return (CGPoint(x: rect.maxX - r - s, y: rect.maxY), CGPoint(x: 0, y: 1)) }
        s -= straight
        if s < arc {
            let a = Double.pi / 2 + s / r
            return (CGPoint(x: rect.minX + r + r * cos(a), y: rect.midY + r * sin(a)), CGPoint(x: cos(a), y: sin(a)))
        }
        s -= arc
        return (CGPoint(x: rect.minX + r + s, y: rect.minY), CGPoint(x: 0, y: -1))
    }
}
