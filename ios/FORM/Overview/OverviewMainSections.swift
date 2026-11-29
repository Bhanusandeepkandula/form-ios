import SwiftUI
import UIKit
import StoreKit
import FormCore

// Main Overview page pieces: the progress pager pages, the carousel's plan card, the best time
// to walk, invite and rating. Real data only; a page or card without data is left out.

// MARK: - Progress pager

/// One page of the header pager: today's plan day, the step goal or the water goal. GO-style:
/// a Regular title with the pill, one bold line, small chips and the track.
struct OverviewMainProgressPage: Identifiable {
    enum Kind: Hashable { case plan, steps, water }

    struct Chip: Identifiable {
        var id: String { label }
        let symbol: String
        let value: String
        let unit: String?
        let label: String
    }

    let kind: Kind
    /// Regular title beside the pill ("Today's plan").
    let title: String
    /// The one bold line under it ("Steady walk").
    let headline: String
    let fraction: Double
    let action: String
    let chips: [Chip]
    /// What the track's percent is of, read by VoiceOver.
    let trackLabel: String
    var id: Kind { kind }

    /// "0.9" under 10 %, whole numbers above, always rounded down.
    static func percentText(_ fraction: Double) -> String {
        let p = (min(max(fraction, 0), 1) * 1000).rounded(.down) / 10
        return p < 10 && p != p.rounded(.down) ? Format.number(p, decimals: 1) : Format.number(p.rounded(.down))
    }

    static func pages(context: OverviewContext, plan: OverviewWeekPlan?, progress: OverviewWeekProgress?, metric: Bool,
                      calendar: Calendar) -> [Self] {
        var pages: [Self] = []
        let today = calendar.startOfDay(for: context.now)
        func distance(_ m: Double) -> String { Format.number(metric ? m / 1_000 : m / 1_609.344, decimals: 1) }
        let km = metric ? "km" : "mi"
        let route = "point.bottomleft.forward.to.point.topright.scurvepath"

        if let plan, let p = progress {
            if let i = p.todayIndex, p.days.indices.contains(i) {
                // Today's day of the plan: its name from the plan's words, its targets as chips.
                let day = p.days[i]
                let words = plan.text.days.indices.contains(i) ? plan.text.days : OverviewPlanWriter.template(plan.targets).days
                var chips = [Chip(symbol: route, value: distance(day.target.distanceMeters), unit: km, label: "Distance target")]
                if day.target.minutes > 0 {
                    chips.append(Chip(symbol: "clock.fill", value: Format.number(day.target.minutes), unit: "min", label: "Active minutes target"))
                }
                chips.append(Chip(symbol: "shoeprints.fill", value: Format.number(day.target.steps), unit: nil, label: "Step target"))
                pages.append(Self(kind: .plan, title: "Today's plan", headline: words.indices.contains(i) ? words[i].title : "Plan day",
                                  fraction: day.fraction ?? 0, action: "View plan", chips: chips,
                                  trackLabel: "Today's plan, steps done"))
            } else {
                var chips: [Chip] = []
                if let m = p.distanceMetersSoFar { chips.append(Chip(symbol: route, value: distance(m), unit: km, label: "Distance this week")) }
                if let k = p.activeKcalSoFar { chips.append(Chip(symbol: "flame.fill", value: Format.number(k), unit: "kcal", label: "Active energy this week")) }
                if let s = p.stepsSoFar { chips.append(Chip(symbol: "shoeprints.fill", value: Format.number(s), unit: nil, label: "Steps this week")) }
                pages.append(Self(kind: .plan, title: "This week's plan", headline: plan.text.weekTitle, fraction: p.fraction,
                                  action: "View plan", chips: chips, trackLabel: "This week's plan, done"))
            }
        }

        if context.stepGoal > 0, let steps = OverviewDates.byDay(context.steps, calendar: calendar)[today] {
            var chips: [Chip] = []
            if let m = OverviewDates.byDay(context.distanceMeters, calendar: calendar)[today] {
                chips.append(Chip(symbol: route, value: distance(m), unit: km, label: "Distance today"))
            }
            if let minutes = OverviewDates.byDay(context.activeMinutes, calendar: calendar)[today] {
                chips.append(Chip(symbol: "clock.fill", value: Format.number(minutes), unit: "min", label: "Active minutes today"))
            }
            if let k = OverviewDates.byDay(context.activeKcal, calendar: calendar)[today] {
                chips.append(Chip(symbol: "flame.fill", value: Format.number(k), unit: "kcal", label: "Active energy today"))
            }
            pages.append(Self(kind: .steps, title: "Steps today",
                              headline: "\(Format.number(steps)) of \(Format.number(context.stepGoal)) steps",
                              fraction: steps / context.stepGoal, action: "View steps", chips: chips, trackLabel: "Step goal"))
        }

        // Only for people who log water at all; nothing logged today is then a real 0.
        if let goal = context.person.waterGoalMl, goal > 0, !context.waterMl.isEmpty {
            let unit = WaterUnit(rawValue: UserDefaults.standard.string(forKey: WaterUnit.storageKey) ?? "") ?? .ml
            let todayDrinks = context.waterMl.filter { calendar.isDate($0.date, inSameDayAs: today) }
            let total = todayDrinks.reduce(0) { $0 + $1.value }
            let chips = [
                Chip(symbol: "cup.and.saucer.fill", value: "\(todayDrinks.count)", unit: todayDrinks.count == 1 ? "drink" : "drinks", label: "Drinks today"),
            ]
            pages.append(Self(kind: .water, title: "Water today", headline: "\(unit.total(total)) of \(unit.total(goal))",
                              fraction: total / goal, action: "View water", chips: chips, trackLabel: "Water goal"))
        }
        return pages
    }
}

struct OverviewMainProgressView: View {
    let page: OverviewMainProgressPage
    let onOpen: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Space.s) {
                    titleText
                    Spacer(minLength: 0)
                    pill
                }
                VStack(alignment: .leading, spacing: Space.s) {
                    titleText
                    pill
                }
            }
            Text(page.headline).textStyle(.headline).foregroundStyle(Palette.onCanvas)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.xs)
            if !page.chips.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.m) { chips }
                    VStack(alignment: .leading, spacing: Space.xs) { chips }
                }
            }
            OverviewTickTrack(fraction: page.fraction, solidDone: true, label: page.trackLabel)
                .padding(.top, Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("overview.progress.\(page.id)")
    }

    private var titleText: some View {
        Text(page.title).textStyle(TextStyle.title.regular())
            .foregroundStyle(Palette.onCanvas)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var pill: some View {
        Button {
            Haptics.tap()
            onOpen()
        } label: {
            Label(page.action, systemImage: "chevron.right")
                .labelStyle(TrailingIconLabel())
                .textStyle(.headline)
                .padding(.horizontal, Space.m)
                .frame(minHeight: Size.pill)
                .foregroundStyle(Palette.onCanvas)
                .glassBackground(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(page.kind == .plan ? "overview.viewPlan" : "overview.view.\(page.id)")
    }

    @ViewBuilder
    private var chips: some View {
        ForEach(page.chips) { chip in
            HStack(spacing: Space.xs) {
                Image(systemName: chip.symbol).font(.subheadline).accessibilityHidden(true)
                Text(chip.unit.map { "\(chip.value) \($0)" } ?? chip.value).textStyle(.subheadline).monospacedDigit()
            }
            .foregroundStyle(Palette.onCanvas)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(chip.label), \(chip.value) \(chip.unit ?? "")")
        }
    }
}

extension TextStyle {
    /// The same role in Regular (one of the ramp's three weights). The Overview's calm greeting
    /// and pager titles use Title 1 this way, GO-style, without a new role.
    func regular() -> TextStyle {
        var style = self
        style.weight = .regular
        return style
    }
}

// MARK: - Carousel

/// The insight carousel: the plan card first, then the engine's cards in the GO Club order.
enum OverviewMainCarouselItem: Identifiable {
    case plan(Double)
    case insight(OverviewCard)

    var id: String {
        switch self {
        case .plan: "plan"
        case .insight(let card): card.id
        }
    }

    static func items(plan: OverviewWeekProgress?, cards: [OverviewCard]) -> [Self] {
        let order = ["today", "week", "year", "water", "capsules", "sleep", "protein"]
        let sorted = cards.sorted { (order.firstIndex(of: $0.id) ?? order.count) < (order.firstIndex(of: $1.id) ?? order.count) }
        return (plan.map { [.plan($0.fraction)] } ?? []) + sorted.map(Self.insight)
    }
}

/// White card: the week's plan percent, huge, in the panel accent, and one line. Tapping opens the plan.
struct OverviewMainPlanCard: View {
    let fraction: Double

    private var percent: String {
        OverviewMainProgressPage.percentText(fraction)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Spacer(minLength: 0)
            Text("\(percent)%").textStyle(.numeralHero)
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Palette.panelAccent)
            Text("of this week's plan done").textStyle(.sectionTitle).foregroundStyle(Palette.panelAccent)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.l - Space.xxs)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .environment(\.colorScheme, .light)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week's plan, \(percent) percent completed")
        .accessibilityHint("Opens the plan")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Best time to walk

/// GO-style: lemon (the strongest yellow pastel), a bold two-line title, one short line and a
/// black pill. The answer replaces the line; the reason goes to VoiceOver.
struct WalkTimeCard: View {
    let metric: Bool
    @Environment(\.openURL) private var openURL
    private var advisor: WalkTimeAdvisor { .shared }

    var body: some View {
        PastelCard(fill: PastelCard<EmptyView>.sunshine) {
            HStack(alignment: .top, spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Find the best time to walk").textStyle(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    message
                    button
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image("Objects/map-pin")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .accessibilityHidden(true)
            }
        }
        .task { await advisor.refreshIfAllowed() }
        .accessibilityIdentifier("overview.walkTime")
    }

    @ViewBuilder
    private var message: some View {
        switch advisor.state {
        case .idle:
            line("Turn on location to see the best hour today.")
        case .working:
            line("Checking the forecast near you.")
        case .ready(let a):
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Best today: \(a.start.formatted(.dateTime.hour())), \(temperature(a.temperatureC)), \(rain(a.rainChance))")
                    .textStyle(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Forecast from Open-Meteo").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint(a.reason.sentence)
        case .noDaylight:
            line("No daylight left today. Check back tomorrow morning.")
        case .denied:
            line("Location is off for FORM. Turn it on in Settings.")
        case .offline:
            line("You're offline. Try again once you're connected.")
        case .failed:
            line("The forecast didn't load. Try again in a moment.")
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var button: some View {
        switch advisor.state {
        case .idle: pill("Continue") { await find() }
        case .offline, .failed: pill("Try again") { await find() }
        case .denied:
            pill("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .working:
            ProgressView().frame(minHeight: Size.pill).accessibilityLabel("Checking the forecast")
        case .ready, .noDaylight:
            EmptyView()
        }
    }

    private func pill(_ title: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Haptics.press()
            Task { await action() }
        } label: {
            Text(title).textStyle(.headline)
                .padding(.horizontal, Space.l)
                .frame(minHeight: Size.pill)
                .background(Capsule().fill(Palette.ink))
                .foregroundStyle(Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("overview.walkTime.action")
    }

    private func find() async {
        if await advisor.find() {
            Haptics.success()
        } else if advisor.state != .denied {
            Haptics.error()
        }
    }

    /// "dry" under a 10 % chance, else the chance itself.
    private func rain(_ chance: Int) -> String {
        chance < 10 ? "dry" : "\(chance)% rain"
    }

    private func temperature(_ c: Double) -> String {
        metric ? "\(Format.number(c))°C" : "\(Format.number(c * 9 / 5 + 32))°F"
    }
}

// MARK: - Invite

struct OverviewMainInviteCard: View {
    private let message = "I'm keeping track of my steps, water and sleep with FORM. It's free. Come walk with me."

    var body: some View {
        ShareLink(item: message) {
            PastelCard(.lemon) {
                HStack(alignment: .center, spacing: Space.s) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Invite").textStyle(.sectionTitle)
                        Text("Bring a friend along. Habits stick better with company.")
                            .textStyle(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image("Objects/paper-plane")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 80, height: 80)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Palette.ink)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Invite a friend")
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
        .accessibilityHint("Opens the share sheet")
        .accessibilityIdentifier("overview.invite")
    }
}

// MARK: - Rating

/// Quiet rating prompt: secondary ink at Title 1 (4.5:1 on every canvas), one round button.
struct OverviewMainReviewSection: View {
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            DashedHairline()
            HStack(alignment: .top, spacing: Space.s) {
                Text("Enjoying FORM?").textStyle(.title)
                    .foregroundStyle(Palette.onCanvasSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                GlassIconButton(systemImage: "arrow.up.right", accessibilityLabel: "Rate FORM") { requestReview() }
                    .accessibilityIdentifier("overview.rate")
            }
            .padding(.top, Space.s)
            Text("A quick rating helps us improve and helps others find FORM.")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Stadium track

/// Ticks around a stadium (a capsule outline), filled with the accent clockwise from the top
/// centre up to `fraction`, with an accent pill at the head. Used by the streak section.
struct OverviewMainStadiumTrack: View {
    let fraction: Double
    let label: String

    var body: some View {
        let accent = Palette.volt, track = Palette.canvasTrack
        let f = min(max(fraction, 0), 1)
        Canvas { context, size in
            let tickLength: CGFloat = 14, spacing: CGFloat = 5
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: tickLength / 2 + 2, dy: tickLength / 2 + 2)
            guard rect.width > rect.height, rect.height > 0 else { return }
            let r = rect.height / 2, straight = rect.width - rect.height
            let perimeter = 2 * straight + 2 * .pi * r
            let count = max(8, Int(perimeter / spacing))
            for i in 0..<count {
                let s = perimeter * CGFloat(i) / CGFloat(count)
                let (p, n) = Self.point(s, rect: rect, r: r, straight: straight)
                var line = Path()
                line.move(to: CGPoint(x: p.x - n.dx * tickLength / 2, y: p.y - n.dy * tickLength / 2))
                line.addLine(to: CGPoint(x: p.x + n.dx * tickLength / 2, y: p.y + n.dy * tickLength / 2))
                let filled = Double(i) / Double(count) < f
                context.stroke(line, with: .color(filled ? accent : track), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            // The pill at the head, along the track.
            let (head, normal) = Self.point(perimeter * CGFloat(f), rect: rect, r: r, straight: straight)
            let angle = Angle(radians: atan2(normal.dy, normal.dx) + .pi / 2)
            var pill = context
            pill.translateBy(x: head.x, y: head.y)
            pill.rotate(by: angle)
            let pillRect = CGRect(x: -24, y: -tickLength / 2 - 2, width: 48, height: tickLength + 4)
            pill.fill(Path(roundedRect: pillRect, cornerRadius: pillRect.height / 2), with: .color(accent))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((f * 100).rounded(.down))) percent")
    }

    /// The point `s` along the stadium, clockwise from the top centre, and its outward normal.
    nonisolated static func point(_ s: CGFloat, rect: CGRect, r: CGFloat, straight: CGFloat) -> (CGPoint, CGVector) {
        let half = straight / 2, arc = CGFloat.pi * r
        let left = CGPoint(x: rect.minX + r, y: rect.midY), right = CGPoint(x: rect.maxX - r, y: rect.midY)
        var d = s
        if d < half { return (CGPoint(x: rect.midX + d, y: rect.minY), CGVector(dx: 0, dy: -1)) }
        d -= half
        if d < arc {
            let a = -CGFloat.pi / 2 + d / r
            return (CGPoint(x: right.x + r * cos(a), y: right.y + r * sin(a)), CGVector(dx: cos(a), dy: sin(a)))
        }
        d -= arc
        if d < straight { return (CGPoint(x: rect.maxX - r - d, y: rect.maxY), CGVector(dx: 0, dy: 1)) }
        d -= straight
        if d < arc {
            let a = CGFloat.pi / 2 + d / r
            return (CGPoint(x: left.x + r * cos(a), y: left.y + r * sin(a)), CGVector(dx: cos(a), dy: sin(a)))
        }
        d -= arc
        return (CGPoint(x: rect.minX + r + min(d, half), y: rect.minY), CGVector(dx: 0, dy: -1))
    }
}
