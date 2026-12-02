import SwiftUI
import UIKit
import StoreKit
import FormCore

// Main Overview page pieces: the carousel's plan card, the best time to walk, invite and rating.
// Real data only; a card without data is left out. Today's tiles are in OverviewTodayTiles.swift.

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
    @Environment(\.surfaceTone) private var tone
    let fraction: Double

    /// "0.9" under 10 %, whole numbers above, always rounded down.
    private var percent: String {
        let p = (min(max(fraction, 0), 1) * 1000).rounded(.down) / 10
        return p < 10 && p != p.rounded(.down) ? Format.number(p, decimals: 1) : Format.number(p.rounded(.down))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            OverviewCardHeader(symbol: "map.fill", title: "This week's plan", chip: Palette.elevated)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(percent)%").textStyle(.numeralHero)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(Palette.panelAccent)
                Text("of this week's plan done").textStyle(.headline).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GeometryReader { geo in
                let f = min(max(fraction, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.elevated)
                    Capsule().fill(Palette.panelAccent).frame(width: f > 0 ? max(geo.size.height, geo.size.width * f) : 0)
                }
            }
            .frame(height: 14)
            HStack(spacing: Space.xxs) {
                Text("Open the plan").textStyle(.subheadline)
                Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }
            .foregroundStyle(Palette.panelAccent)
            .padding(.top, Space.xxs)
        }
        .padding(Space.l - Space.xxs)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // On a white surface the plan card takes the panel grey, so it keeps its edge.
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(tone == .panel ? Palette.elevated : Palette.surface))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private var advisor: WalkTimeAdvisor { .shared }

    /// The weather scene's width on the card's right side, and the part of it text keeps out of.
    private static let sceneWidth: CGFloat = 168
    private static let sceneClear: CGFloat = 96

    var body: some View {
        // The weather of the best hour once there is a forecast, else the time of day. The
        // clock is read each minute so morning turns into day and evening into night.
        TimelineView(.everyMinute) { timeline in
            let live = advisor.current
            let mood = WalkTimeMood.of(advisor.state, live: live, now: timeline.date)
            // At accessibility text sizes the words take the whole card.
            let showsScene = !typeSize.isAccessibilitySize
            PastelCard(fill: mood.fill) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Best time to walk").textStyle(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    message
                    button
                }
                .padding(.trailing, showsScene ? Self.sceneClear : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A night is a dark card with a moon and stars.
            .night(mood == .night)
            // The sky hangs from the top edge and the hill runs off the right and bottom edges.
            .art(Group {
                if mood == .night {
                    LinearGradient(colors: [Color(hex: 0x1D2266), Color(hex: 0x0E1137)], startPoint: .top, endPoint: .bottom)
                }
                if showsScene {
                    WeatherScene(sky: live.map { WeatherScene.Sky(code: $0.code) } ?? .clear,
                                 isDay: live?.isDay ?? (mood != .night), windKmh: live?.windKmh ?? 0)
                        .frame(width: Self.sceneWidth)
                        // Fades in from the left, so clouds and rain never end on a hard line.
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.28)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
            })
            .animation(Motion.resolve(.smooth(duration: 0.6), reduceMotion: reduceMotion), value: mood)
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
                if let now = advisor.current {
                    Text("Now \(temperature(now.temperatureC)), \(wind(now.windKmh))")
                        .textStyle(.subheadline).foregroundStyle(Palette.ink)
                }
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

    private var isNight: Bool { WalkTimeMood.of(advisor.state, live: advisor.current, now: .now) == .night }

    private func pill(_ title: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Haptics.press()
            Task { await action() }
        } label: {
            Text(title).textStyle(.headline)
                .padding(.horizontal, Space.l)
                .frame(minHeight: Size.pill)
                // Dark on light, light on dark: the pill flips with the night card.
                .background(Capsule().fill(Palette.ink))
                .foregroundStyle(isNight ? Color(hex: 0x0B0A1F) : Color.white)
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

    /// "calm" under 5 km/h, else the speed in km/h or mph.
    private func wind(_ kmh: Double) -> String {
        if kmh < 5 { return "calm" }
        return metric ? "wind \(Format.number(kmh)) km/h" : "wind \(Format.number(kmh * 0.621371)) mph"
    }

    private func temperature(_ c: Double) -> String {
        metric ? "\(Format.number(c))°C" : "\(Format.number(c * 9 / 5 + 32))°F"
    }
}

/// The walk card's look: the weather of the moment on a colour that keeps it readable (a dark
/// navy night, a slate rainy day, warm sunrise and sunset, a pale icy cold). From the forecast's
/// best hour when there is one (rain, cold, heat, strong sun, or a clear sky), else from the
/// time of day (sunrise, day, sunset, night).
enum WalkTimeMood: Equatable {
    case sunrise, day, sunset, night, rain, cold, hot, strongSun

    static func of(_ state: WalkTimeAdvisor.State, live: WalkTimeForecast.Now? = nil, now: Date,
                   calendar: Calendar = .current) -> Self {
        // The weather right now, when the forecast brought it.
        if let live {
            if !live.isDay { return .night }
            switch WeatherScene.Sky(code: live.code) {
            case .rain, .storm: return .rain
            case .snow: return .cold
            default: return live.temperatureC > 28 ? .hot : .day
            }
        }
        switch state {
        case .ready(let advice):
            switch advice.reason {
            case .wetDay: return .rain
            case .cold: return .cold
            case .hot: return .hot
            case .strongSun: return .strongSun
            case .ideal: return .day
            }
        case .noDaylight:
            return .night
        default:
            switch calendar.component(.hour, from: now) {
            case 5..<10: return .sunrise
            case 10..<17: return .day
            case 17..<20: return .sunset
            default: return .night
            }
        }
    }

    /// Behind the scene: sky blue for a clear day, slate for rain, warm peach, orange and yellow
    /// for sunrise, sunset, heat and strong sun, pale ice for cold, deep navy for the night, so the
    /// sun, moon, clouds and trees all stand out. Never mint, the "Last 7 days" card right under it.
    @MainActor var fill: Color {
        switch self {
        case .day: Pastel.sky.color
        case .sunrise: Color(hex: 0xFFD9A6)
        case .rain: Color(hex: 0xB4C3DA)
        case .strongSun: Color(hex: 0xFFE27A)
        case .sunset: Color(hex: 0xFFB79B)
        case .hot: Color(hex: 0xFFC9A2)
        case .cold: Color(hex: 0xDCEBFA)
        // Deep navy; the card draws a gradient over it, with a moon and stars.
        case .night: Color(hex: 0x141852)
        }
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
                        .gentleFloat()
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
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            DashedHairline()
            HStack(alignment: .top, spacing: Space.s) {
                Text("Enjoying FORM?").textStyle(.title)
                    .foregroundStyle(tone.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                GlassIconButton(systemImage: "arrow.up.right", accessibilityLabel: "Rate FORM") { requestReview() }
                    .accessibilityIdentifier("overview.rate")
            }
            .padding(.top, Space.s)
            Text("A quick rating helps us improve and helps others find FORM.")
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
