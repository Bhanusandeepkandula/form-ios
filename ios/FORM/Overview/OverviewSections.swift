import SwiftUI
import FormCore

// MARK: - Streaks

/// The streak card of the main page: the current streak and the best on one line, the last 7
/// days as circles (goal met, below, no data, today filling up). Tap for the streak page.
struct OverviewStreakSection: View {
    let streak: OverviewStreak
    var onOpen: (@MainActor () -> Void)? = nil

    private var todayFraction: Double {
        streak.goal > 0 ? min((streak.todaySteps ?? 0) / streak.goal, 1) : 0
    }

    var body: some View {
        Button {
            Haptics.tap()
            onOpen?()
        } label: {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.xs) {
                    Image(systemName: "flame.fill").foregroundStyle(Palette.glowWarm).accessibilityHidden(true)
                    Text("\(streak.current)-day streak").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                    Spacer(minLength: Space.xs)
                    Text("Best \(Self.days(streak.longest))").textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.onCanvasSecondary)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    ForEach(streak.week) { day in
                        VStack(spacing: Space.xxs) {
                            Text(day.date.formatted(.dateTime.weekday(.narrow))).textStyle(.caption)
                                .foregroundStyle(Palette.onCanvasSecondary)
                            StreakDayDot(dot: day.dot, todayFraction: todayFraction)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Last 7 days")
                .accessibilityValue(streak.week.map { day in
                    "\(day.date.formatted(.dateTime.weekday(.wide))), \(Self.spoken(day.dot))"
                }.joined(separator: ". "))
            }
            .padding(Space.m)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.canvasWell))
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your streaks")
        .accessibilityIdentifier("overview.streaks")
    }

    private static func days(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }

    private static func spoken(_ dot: OverviewStreak.Dot) -> String {
        switch dot {
        case .met: "goal met"
        case .below: "below goal"
        case .noData: "no data"
        case .today: "today, in progress"
        case .upcoming: "upcoming"
        }
    }
}

/// One day of the streak week: a filled accent dot with a tick when the goal was met, a ring
/// when it wasn't, a dashed ring without data, and today's ring filling with the steps so far.
private struct StreakDayDot: View {
    let dot: OverviewStreak.Dot
    let todayFraction: Double
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 32

    var body: some View {
        ZStack {
            switch dot {
            case .met:
                Circle().fill(Palette.volt)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(Palette.onVolt)
            case .below:
                Circle().strokeBorder(Palette.canvasTrack, lineWidth: 3)
            case .noData, .upcoming:
                Circle().strokeBorder(Palette.canvasTrack, style: StrokeStyle(lineWidth: 2, dash: [3, 4]))
            case .today:
                Circle().strokeBorder(Palette.canvasTrack, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: todayFraction)
                    .stroke(Palette.volt, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(1.5)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Tips

struct OverviewTipCard: View {
    let tip: OverviewTip
    /// Grows with Dynamic Type so a long title never clips.
    @ScaledMetric(relativeTo: .title2) private var height: CGFloat = 300

    var body: some View {
        // Owner-approved article card: pale card, title top-left, art fills ~70% bottom-aligned.
        VStack(alignment: .leading, spacing: Space.l - Space.xxs) {
            Text(tip.title).textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Image(tip.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityHidden(true)
        }
        .padding(Space.l - Space.xxs)
        .frame(width: 256, height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(tip.pastel))
        .environment(\.colorScheme, .light)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tip.title)
        .accessibilityHint("Opens the article with its sources")
        .accessibilityAddTraits(.isButton)
    }
}
