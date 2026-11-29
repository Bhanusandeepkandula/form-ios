import SwiftUI
import FormCore

// MARK: - Streaks

/// Days at the step goal in a row, what's left today, and this month as dots.
struct OverviewStreakSection: View {
    let streak: OverviewStreak

    private var metThisMonth: Int { streak.month.filter { $0.dot == .met }.count }
    private var daysSoFar: Int { streak.month.filter { $0.dot != .upcoming }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DashedHairline()
            Text("Streaks").textStyle(.display)
                .accessibilityAddTraits(.isHeader)
            Label("Daily step goal \(Format.number(streak.goal))", systemImage: "flag.fill")
                .textStyle(.callout)
                .foregroundStyle(Palette.onCanvasSecondary)
            VStack(alignment: .leading, spacing: 2) {
                if streak.stepsLeftToday > 0 {
                    Text(Format.number(streak.stepsLeftToday)).textStyle(.numeralLarge).contentTransition(.numericText())
                    Text(streak.current > 0 ? "Steps left today to keep it going" : "Steps left today to start one")
                        .textStyle(.callout).foregroundStyle(Palette.onCanvasSecondary)
                } else {
                    Text("Done for today").textStyle(.title)
                    Text("Goal reached, the streak lives on.").textStyle(.callout).foregroundStyle(Palette.onCanvasSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: Space.l) {
                count(streak.current, "Current streak")
                count(streak.longest, "Longest streak")
            }
            calendar
        }
        .accessibilityIdentifier("overview.streaks")
    }

    private func count(_ days: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text("\(days)").textStyle(.numeralMedium)
                Text(days == 1 ? "day" : "days").textStyle(.callout)
            }
            Text(label).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(days) \(days == 1 ? "day" : "days")")
    }

    private var calendar: some View {
        let cal = Calendar.current
        let lead = streak.month.first.map { (cal.component(.weekday, from: $0.date) - cal.firstWeekday + 7) % 7 } ?? 0
        let symbols = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1 + $0) % 7] }
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 7)
        return LazyVGrid(columns: columns, spacing: Space.xs) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in
                Text(s).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
            }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 22) }
            ForEach(streak.month) { day in dot(day.dot).frame(height: 22) }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.onCanvas.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This month, \(metThisMonth) of \(daysSoFar) days at your step goal")
    }

    @ViewBuilder
    private func dot(_ dot: OverviewStreak.Dot) -> some View {
        switch dot {
        case .met: Circle().fill(Palette.volt).frame(width: 18, height: 18)
        case .below: Circle().strokeBorder(Palette.canvasTrack, lineWidth: 2).frame(width: 18, height: 18)
        case .noData: Capsule().fill(Palette.canvasTrack).frame(width: 8, height: 2)
        case .today: Circle().strokeBorder(Palette.onCanvas, style: StrokeStyle(lineWidth: 2, dash: [3, 3])).frame(width: 18, height: 18)
        case .upcoming: Circle().fill(Palette.canvasTrack.opacity(0.5)).frame(width: 5, height: 5)
        }
    }
}

// MARK: - Tips

struct OverviewTipCard: View {
    let tip: OverviewTip

    var body: some View {
        // Owner-approved article card: pale card, title top-left, art fills ~70% bottom-aligned.
        VStack(alignment: .leading, spacing: 20) {
            Text(tip.title).textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Image(tip.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityHidden(true)
        }
        .padding(20)
        .frame(width: 256, height: 300, alignment: .topLeading)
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
                                        Text(source.title).textStyle(.callout).foregroundStyle(Palette.ink)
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
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
