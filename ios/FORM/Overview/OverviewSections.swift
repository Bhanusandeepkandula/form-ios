import SwiftUI
import FormCore

// MARK: - Streaks

/// The streak block of the main page: heading with a round button to the streak page, the step
/// goal, steps left today on a stadium track, and current and longest streak over a warm glow.
/// The month calendar lives on the streak page.
struct OverviewStreakSection: View {
    let streak: OverviewStreak
    var onOpen: (@MainActor () -> Void)? = nil

    private var todayFraction: Double {
        streak.goal > 0 ? min((streak.todaySteps ?? 0) / streak.goal, 1) : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DashedHairline()
            HStack(alignment: .center, spacing: Space.s) {
                Text("Streaks").textStyle(.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if let onOpen {
                    GlassIconButton(systemImage: "chevron.right", accessibilityLabel: "Open streaks", action: onOpen)
                        .accessibilityIdentifier("overview.streaks.open")
                }
            }
            Label("Daily step goal: \(Format.number(streak.goal))", systemImage: "flag.fill")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Space.m) {
                    stepsLeft.frame(maxWidth: .infinity, alignment: .leading)
                    track.frame(width: 170)
                }
                VStack(alignment: .leading, spacing: Space.m) {
                    stepsLeft
                    track.frame(maxWidth: 240)
                }
            }
            HStack(alignment: .top, spacing: Space.l) {
                count(streak.current, "Current streak")
                count(streak.longest, "Longest streak")
            }
            .padding(.vertical, Space.m)
            .background {
                GlowBackground(.streak)
                    .padding(.horizontal, -Space.gutter)
                    .padding(.vertical, -Space.xl)
            }
        }
        .accessibilityIdentifier("overview.streaks")
    }

    private var stepsLeft: some View {
        VStack(alignment: .leading, spacing: 2) {
            if streak.stepsLeftToday > 0 {
                Text(Format.number(streak.stepsLeftToday)).textStyle(.numeralMedium).contentTransition(.numericText())
                Text(streak.current > 0 ? "Steps to keep your streak" : "Steps to start a streak")
                    .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
            } else {
                Text("Done for today").textStyle(.numeralMedium)
                Text("Goal reached, the streak lives on.").textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var track: some View {
        OverviewMainStadiumTrack(fraction: todayFraction, label: "Today's step goal")
            .frame(height: 80)
    }

    private func count(_ days: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Numeral(value: "\(days)", unit: "d", style: .numeralLarge)
            Text(label).textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(days) \(days == 1 ? "day" : "days")")
    }
}

// MARK: - Tips

struct OverviewTipCard: View {
    let tip: OverviewTip
    /// Grows with Dynamic Type so a long title never clips.
    @ScaledMetric(relativeTo: .title2) private var height: CGFloat = 300

    var body: some View {
        // Owner-approved article card: pale card, title top-left, art fills ~70% bottom-aligned.
        VStack(alignment: .leading, spacing: 20) {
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
        .padding(20)
        .frame(width: 256, height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Color(hex: 0xE8ECF6)))
        .environment(\.colorScheme, .light)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tip.title)
        .accessibilityHint("Opens a short read with its sources")
        .accessibilityAddTraits(.isButton)
    }
}

/// A short read with its sources, in a white sheet.
struct OverviewTipArticle: View {
    let tip: OverviewTip
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Image(tip.image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 200)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(tip.title).textStyle(.title).accessibilityAddTraits(.isHeader)
                        Text(tip.summary).textStyle(.headline).foregroundStyle(Palette.inkSecondary)
                    }
                    ForEach(tip.paragraphs, id: \.self) { p in
                        Text(p).textStyle(.body).fixedSize(horizontal: false, vertical: true)
                    }
                    GroupedPanel("Sources") {
                        ForEach(tip.sources) { source in
                            if let url = URL(string: source.url) {
                                Link(destination: url) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(source.title).textStyle(.body).foregroundStyle(Palette.ink)
                                            .multilineTextAlignment(.leading)
                                        Text("\(source.publisher), \(String(source.year))").textStyle(.footnote)
                                            .foregroundStyle(Palette.inkSecondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                    .padding(.vertical, Space.xs)
                                }
                                .accessibilityHint("Opens the source in Safari")
                            }
                        }
                    }
                    Text("General information, not medical advice.")
                        .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
                .padding(Space.gutter)
                .readableWidth()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.press()
                        dismiss()
                    }
                }
            }
        }
    }
}
