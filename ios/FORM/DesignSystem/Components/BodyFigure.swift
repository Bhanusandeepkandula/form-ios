import SwiftUI

/// Body sizes a figure is drawn from. Every value is optional: missing means "not known", and the
/// figure falls back to neutral proportions for it, never to an invented number on screen.
struct BodySize: Hashable, Sendable {
    var heightCm: Double?
    var weightKg: Double?
    var chestCm: Double?
    var waistCm: Double?
    var hipsCm: Double?

    init(heightCm: Double? = nil, weightKg: Double? = nil, chestCm: Double? = nil, waistCm: Double? = nil, hipsCm: Double? = nil) {
        self.heightCm = heightCm; self.weightKg = weightKg
        self.chestCm = chestCm; self.waistCm = waistCm; self.hipsCm = hipsCm
    }
}

/// A friendly, unisex front-view figure. The filled shape is the current body; a dashed outline
/// shows where it started and an optional dotted outline shows the goal. Changes morph with a
/// spring (a crossfade under Reduce Motion). One accessibility element.
///
///     BodyFigure(start: BodySize(heightCm: 178, weightKg: 98), current: BodySize(heightCm: 178, weightKg: 91))
///         .frame(height: 200)
struct BodyFigure: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let start: BodySize?
    let current: BodySize?
    var goal: BodySize? = nil
    /// Units for the VoiceOver label.
    var metric = true

    static let startStroke = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [4, 4])
    static let goalStroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [0.5, 5])
    /// Width to height of the drawing.
    nonisolated static let aspectRatio: CGFloat = 0.56

    private struct Key: Hashable { let start: BodySize?; let current: BodySize?; let goal: BodySize? }

    var body: some View {
        let key = Key(start: start, current: current, goal: goal)
        ZStack {
            figure
                .id(reduceMotion ? AnyHashable(key) : AnyHashable(0))
                .transition(.opacity)
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.7, bounce: 0.2), value: key)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(accessibilityText)
    }

    private var figure: some View {
        // With only one known body there is nothing to compare: it is drawn filled, alone.
        let filled = BodyShape(BodyProportions(current ?? start))
        let startOutline = current == nil ? nil : start.map { BodyShape(BodyProportions($0)) }
        let goalOutline = goal.map { BodyShape(BodyProportions($0)) }
        return ZStack {
            // Outlines under the fill read outside it; repeated on top in onAccent, clipped to the
            // fill, so the part inside stays visible against the accent.
            outlines(start: startOutline, goal: goalOutline, color: tone.ink2)
            filled.fill(tone.accent)
            outlines(start: startOutline, goal: goalOutline, color: tone.onAccent)
                .mask { filled }
        }
    }

    private func outlines(start: BodyShape?, goal: BodyShape?, color: Color) -> some View {
        ZStack {
            if let start { start.stroke(color, style: Self.startStroke) }
            if let goal { goal.stroke(color, style: Self.goalStroke) }
        }
    }

    private var accessibilityText: String {
        func weight(_ size: BodySize?) -> String? { size?.weightKg.map { AccountFormat.weight($0, metric: metric) } }
        var parts: [String] = []
        if let now = weight(current) {
            if let was = weight(start), was != now { parts.append("Start \(was), now \(now)") } else { parts.append("Now \(now)") }
        } else if let was = weight(start) {
            parts.append("Start \(was)")
        }
        if let target = weight(goal) { parts.append("goal \(target)") }
        return parts.isEmpty ? "Body outline" : "Body outline. " + parts.joined(separator: ", ") + "."
    }
}

/// Widths as fractions of the figure's height, clamped to plausible ranges.
struct BodyProportions: Equatable, Sendable {
    var stature: CGFloat     // drawn height as a fraction of the frame, taller people fill more of it
    var shoulder: CGFloat    // half widths from here on
    var chest: CGFloat
    var waist: CGFloat
    var hips: CGFloat
    var limb: CGFloat        // half width of the upper arm, also drives legs, neck and head

    init(stature: CGFloat, shoulder: CGFloat, chest: CGFloat, waist: CGFloat, hips: CGFloat, limb: CGFloat) {
        self.stature = stature; self.shoulder = shoulder; self.chest = chest
        self.waist = waist; self.hips = hips; self.limb = limb
    }

    init(_ size: BodySize?) {
        func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        let height = size?.heightCm.map { clamp($0, 120...220) }
        var bmi = 22.0
        if let w = size?.weightKg, let height { bmi = clamp(w / ((height / 100) * (height / 100)), 15...50) }
        // 0 at BMI 22, about 1 at BMI 42.
        let fat = clamp((bmi - 22) / 20, -0.3...1.2)

        // A measured circumference wins over the BMI estimate, as a ratio to height.
        func ratio(_ cm: Double?, estimate: Double, _ range: ClosedRange<Double>) -> Double {
            if let cm, let height { return clamp(cm / height, range) }
            return clamp(estimate, range)
        }
        let chestRatio = ratio(size?.chestCm, estimate: 0.54 + fat * 0.16, 0.45...0.9)
        let waistRatio = ratio(size?.waistCm, estimate: 0.44 + fat * 0.22, 0.36...0.85)
        let hipsRatio = ratio(size?.hipsCm, estimate: 0.55 + fat * 0.16, 0.46...0.9)

        stature = CGFloat(height.map { 0.86 + (clamp($0, 140...200) - 140) / 60 * 0.14 } ?? 0.94)
        // Circumference to half the front width: c / π / 2, widened a little for an oval section.
        chest = CGFloat(chestRatio * 0.19)
        waist = CGFloat(min(waistRatio * 0.185, max(chestRatio, hipsRatio) * 0.19 + 0.02))
        hips = CGFloat(hipsRatio * 0.19)
        shoulder = CGFloat(max(0.118 + fat * 0.022, chestRatio * 0.19 * 0.95))
        limb = CGFloat(0.03 + fat * 0.014)
    }
}

/// The silhouette: head, neck, torso and legs as one smooth outline, arms hanging just clear of
/// the sides, all unioned so a stroke draws a single clean outline.
struct BodyShape: Shape {
    var p: BodyProportions

    init(_ proportions: BodyProportions) { p = proportions }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>,
                                       AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(p.stature, p.shoulder), .init(.init(p.chest, p.waist), .init(p.hips, p.limb))) }
        set {
            p.stature = newValue.first.first; p.shoulder = newValue.first.second
            p.chest = newValue.second.first.first; p.waist = newValue.second.first.second
            p.hips = newValue.second.second.first; p.limb = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.height, rect.width / BodyFigure.aspectRatio) * p.stature
        let top = rect.maxY - scale
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.midX + x * scale, y: top + y * scale) }

        let fat = (p.limb - 0.03) / 0.014                  // back to the 0...1 scale for derived parts
        let S = p.shoulder, C = p.chest, W = p.waist, P = p.hips, A = p.limb
        let neck = 0.03 + fat * 0.008
        let gap: CGFloat = 0.008                            // half the space between the thighs
        let kneeCenter = max(0.045, P * 0.5)
        let kneeHalf = 0.028 + fat * 0.012
        let ankleCenter = kneeCenter * 0.9
        let ankleHalf = 0.018 + fat * 0.006
        let ko = kneeCenter + kneeHalf, ki = max(0.006, kneeCenter - kneeHalf)
        let ao = ankleCenter + ankleHalf, ai = max(0.006, ankleCenter - ankleHalf)

        // Right half, from the top of the neck down the outside, up the inside leg to the crotch.
        typealias Seg = (c1: CGPoint, c2: CGPoint, to: CGPoint)
        let origin = CGPoint(x: neck, y: 0.11)
        let right: [Seg] = [
            (CGPoint(x: neck, y: 0.125), CGPoint(x: neck, y: 0.135), CGPoint(x: neck, y: 0.145)),
            (CGPoint(x: neck, y: 0.168), CGPoint(x: S - 0.05, y: 0.17), CGPoint(x: S, y: 0.195)),
            (CGPoint(x: S + 0.012, y: 0.205), CGPoint(x: C, y: 0.235), CGPoint(x: C, y: 0.27)),
            (CGPoint(x: C, y: 0.32), CGPoint(x: W, y: 0.35), CGPoint(x: W, y: 0.40)),
            (CGPoint(x: W, y: 0.445), CGPoint(x: P, y: 0.46), CGPoint(x: P, y: 0.50)),
            (CGPoint(x: P, y: 0.58), CGPoint(x: ko + 0.008, y: 0.65), CGPoint(x: ko, y: 0.72)),
            (CGPoint(x: ko + 0.006, y: 0.79), CGPoint(x: ao + 0.004, y: 0.87), CGPoint(x: ao, y: 0.93)),
            (CGPoint(x: ao, y: 0.955), CGPoint(x: ao + 0.014, y: 0.965), CGPoint(x: ao + 0.012, y: 0.985)),
            (CGPoint(x: ao + 0.01, y: 1.0), CGPoint(x: ai, y: 1.0), CGPoint(x: ai - 0.002, y: 0.985)),
            (CGPoint(x: ai - 0.002, y: 0.965), CGPoint(x: ai, y: 0.95), CGPoint(x: ai, y: 0.93)),
            (CGPoint(x: ai - 0.003, y: 0.86), CGPoint(x: ki - 0.004, y: 0.79), CGPoint(x: ki, y: 0.72)),
            (CGPoint(x: ki, y: 0.65), CGPoint(x: gap + 0.01, y: 0.56), CGPoint(x: gap, y: 0.54)),
            (CGPoint(x: gap * 0.5, y: 0.53), CGPoint(x: 0.002, y: 0.528), CGPoint(x: 0, y: 0.528)),
        ]
        func mirror(_ q: CGPoint) -> CGPoint { CGPoint(x: -q.x, y: q.y) }

        var outline = Path()
        outline.move(to: pt(origin.x, origin.y))
        for s in right { outline.addCurve(to: pt(s.to.x, s.to.y), control1: pt(s.c1.x, s.c1.y), control2: pt(s.c2.x, s.c2.y)) }
        // Left half: the same segments mirrored and walked backwards, back up to the neck.
        for i in right.indices.reversed() {
            let s = right[i]
            let from = i == 0 ? origin : right[i - 1].to
            let c1 = mirror(s.c2), c2 = mirror(s.c1), to = mirror(from)
            outline.addCurve(to: pt(to.x, to.y), control1: pt(c1.x, c1.y), control2: pt(c2.x, c2.y))
        }
        outline.closeSubpath()

        var parts = Path()
        let headRX = 0.052 + fat * 0.006, headRY: CGFloat = 0.062
        parts.addEllipse(in: CGRect(origin: pt(-headRX, 0.065 - headRY),
                                    size: CGSize(width: headRX * 2 * scale, height: headRY * 2 * scale)))

        // Arms angle out just enough for the hands to clear the widest of chest, waist and hips.
        let hand = max(C, W, P) + A + 0.016
        let elbow = (S + hand) / 2 + 0.004
        for side: CGFloat in [1, -1] {
            func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { pt(x * side, y) }
            parts.move(to: q(S - 0.01, 0.185))
            parts.addCurve(to: q(elbow + A * 0.9, 0.37), control1: q(S + A * 1.4, 0.20), control2: q(elbow + A, 0.30))
            parts.addCurve(to: q(hand + A * 0.75, 0.52), control1: q(elbow + A * 0.85, 0.43), control2: q(hand + A * 0.75, 0.48))
            parts.addCurve(to: q(hand - A * 0.75, 0.52), control1: q(hand + A * 0.95, 0.585), control2: q(hand - A * 0.95, 0.585))
            parts.addCurve(to: q(elbow - A * 0.85, 0.37), control1: q(hand - A * 0.7, 0.47), control2: q(elbow - A * 0.8, 0.43))
            parts.addCurve(to: q(S - 0.03, 0.25), control1: q(elbow - A * 0.9, 0.31), control2: q(S - 0.02, 0.28))
            parts.closeSubpath()
        }
        return outline.union(parts)
    }
}

/// A legend row for `BodyFigure`: a small swatch in the figure's style, a label and a value.
struct BodyFigureKey: View {
    enum Style { case current, start, goal }
    @Environment(\.surfaceTone) private var tone
    let style: Style
    let label: String
    let value: String

    init(_ style: Style, label: String, value: String) {
        self.style = style; self.label = label; self.value = value
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            Group {
                switch style {
                case .current: Circle().fill(tone.accent)
                case .start: Circle().stroke(tone.ink2, style: BodyFigure.startStroke)
                case .goal: Circle().stroke(tone.ink2, style: BodyFigure.goalStroke)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
                Text(value).textStyle(.headline).monospacedDigit().foregroundStyle(tone.ink)
                    .contentTransition(.numericText())
            }
        }
        .accessibilityElement(children: .combine)
    }
}
