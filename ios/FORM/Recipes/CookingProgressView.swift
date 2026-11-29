import SwiftUI

/// Waiting state while the AI writes recipes: a pan on a flickering flame, ingredients dropping in,
/// steam rising, and the stages of the work ticking off underneath. Stages advance on a clock (the
/// request has no real progress to report), and the last one waits until the result lands.
/// Reduce Motion shows the pan still and the stages without animation.
struct CookingProgressView: View {
    let title: String
    var subtitle: String = "This takes about half a minute."

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    private static let stages: [(name: String, at: TimeInterval)] = [
        ("Picking ingredients", 0),
        ("Prepping", 5),
        ("Cooking", 11),
        ("Plating", 19),
        ("Almost done", 26),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
            let elapsed = timeline.date.timeIntervalSince(start)
            VStack(spacing: Space.l) {
                CookingScene(t: t)
                    .frame(width: 200, height: 170)
                    .accessibilityHidden(true)
                VStack(spacing: Space.xxs) {
                    Text(title).textStyle(.headline).foregroundStyle(Palette.ink)
                    Text(subtitle).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
                .multilineTextAlignment(.center)
                stageList(current: currentStage(elapsed))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.l)
        .accessibilityElement(children: .combine)
    }

    private func currentStage(_ elapsed: TimeInterval) -> Int {
        Self.stages.lastIndex { elapsed >= $0.at } ?? 0
    }

    private func stageList(current: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(Self.stages.enumerated()), id: \.offset) { index, stage in
                HStack(spacing: Space.s) {
                    ZStack {
                        if index < current {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Palette.success)
                                .transition(.scale.combined(with: .opacity))
                        } else if index == current {
                            Circle().strokeBorder(Palette.panelAccent, lineWidth: 2)
                                .overlay(Circle().fill(Palette.panelAccent).padding(5))
                        } else {
                            Circle().strokeBorder(Palette.hairline, lineWidth: 1.5)
                        }
                    }
                    .font(.body)
                    .frame(width: 22, height: 22)
                    Text(stage.name)
                        .textStyle(index == current ? .headline : .subheadline)
                        .foregroundStyle(index > current ? Palette.inkTertiary : Palette.ink)
                }
                .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: current)
            }
        }
        .frame(maxWidth: 260, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now: \(Self.stages[current].name)")
    }
}

/// The animated pan. Everything is a function of `t` (seconds), so it is cheap and never drifts.
private struct CookingScene: View {
    let t: TimeInterval

    private static let ingredients = ["carrot.fill", "leaf.fill", "fish.fill", "leaf.fill"]
    private static let tints: [Color] = [Color(hex: 0xFF7A2F), Color(hex: 0x2FB36B), Color(hex: 0x5B8CFF), Color(hex: 0x7BCB3A)]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let panY = h * 0.62
            let tilt = sin(t * 2.2) * 3
            ZStack {
                // Steam: three wisps rising and fading on offset cycles.
                ForEach(0..<3, id: \.self) { i in
                    let phase = (t / 2.4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Steam()
                        .stroke(Palette.inkTertiary.opacity(0.55 * (1 - phase)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 18, height: 46)
                        .position(x: w * (0.36 + 0.14 * Double(i)), y: panY - 34 - phase * 40)
                }
                // Ingredients dropping into the pan one after another.
                ForEach(0..<Self.ingredients.count, id: \.self) { i in
                    let phase = (t / 1.6 + Double(i) / Double(Self.ingredients.count)).truncatingRemainder(dividingBy: 1)
                    let fall = min(phase / 0.7, 1)
                    Image(systemName: Self.ingredients[i])
                        .font(.title2)
                        .foregroundStyle(Self.tints[i])
                        .rotationEffect(.degrees(phase * 220))
                        .opacity(phase < 0.75 ? 1 : max(0, 1 - (phase - 0.75) * 4))
                        .position(x: w * (0.32 + 0.12 * Double(i)), y: 8 + fall * fall * (panY - 18))
                }
                // Pan and handle, rocking gently.
                ZStack {
                    Capsule()
                        .fill(Palette.ink)
                        .frame(width: w * 0.62, height: 26)
                    Capsule()
                        .fill(Palette.ink)
                        .frame(width: w * 0.3, height: 10)
                        .offset(x: w * 0.44)
                    Capsule()
                        .fill(Palette.panelAccent.opacity(0.9))
                        .frame(width: w * 0.5, height: 6)
                        .offset(y: -8)
                }
                .rotationEffect(.degrees(tilt), anchor: .center)
                .position(x: w * 0.5, y: panY)
                // Flame under the pan.
                Image(systemName: "flame.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFC83D), Color(hex: 0xFF5A1F)], startPoint: .top, endPoint: .bottom))
                    .scaleEffect(x: 1 + sin(t * 9) * 0.06, y: 1 + sin(t * 7 + 1) * 0.12, anchor: .bottom)
                    .position(x: w * 0.5, y: panY + 36)
            }
        }
    }
}

/// One S-shaped steam wisp.
private struct Steam: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY),
                   control1: CGPoint(x: rect.minX - rect.width * 0.4, y: rect.maxY - rect.height * 0.35),
                   control2: CGPoint(x: rect.maxX + rect.width * 0.4, y: rect.minY + rect.height * 0.35))
        return p
    }
}
