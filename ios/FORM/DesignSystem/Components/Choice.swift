import SwiftUI

/// Single-choice row. Selected = accent fill + check (DESIGN.md §5.6). Not glass: it scrolls.
struct ChoiceRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    var detail: String? = nil
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.headline)
                    if let detail {
                        Text(detail)
                            .textStyle(.footnote)
                            .foregroundStyle(isSelected ? tone.onAccent : (tone == .panel ? tone.ink2 : tone.ink))
                    }
                }
                Spacer(minLength: Space.s)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? tone.onAccent : tone.ink3)
                    .contentTransition(.symbolEffect(.replace))
            }
            .foregroundStyle(isSelected ? tone.onAccent : tone.ink)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity, minHeight: Size.choiceRow, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                    .fill(isSelected ? tone.accent : tone.well)
            )
            .scaleEffect(isSelected ? 1 : 0.985)
            .animation(Motion.tap, value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Multi-select chip (cuisines, allergies).
struct ChoiceChip: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if isSelected {
                    Image(systemName: "checkmark").font(.footnote.weight(.bold))
                        .transition(.scale.combined(with: .opacity))
                }
                Text(title).textStyle(.callout)
            }
            .foregroundStyle(isSelected ? tone.onAccent : tone.ink)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTouch)
            .background(Capsule().fill(isSelected ? tone.accent : tone.well))
            .animation(Motion.tap, value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    /// Stepper haptics: `.increase` when `value` goes up, `.decrease` when it goes down. Silent for
    /// the first moment on screen, so a value set in `onAppear` plays nothing (no haptics on appear).
    func stepperFeedback<V: Comparable>(_ value: V) -> some View {
        modifier(StepperFeedback(value: value))
    }
}

private struct StepperFeedback<V: Comparable>: ViewModifier {
    let value: V
    @State private var appearedAt: Date?

    func body(content: Content) -> some View {
        content
            .onAppear { appearedAt = .now }
            .sensoryFeedback(trigger: value) { old, new in
                guard let appearedAt, Date.now.timeIntervalSince(appearedAt) > 0.5 else { return nil }
                return new > old ? .increase : (new < old ? .decrease : nil)
            }
    }
}

/// Wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let gap = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            if rows[rows.count - 1].width + gap + size.width > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let realGap = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            rows[rows.count - 1].indices.append(i)
            rows[rows.count - 1].width += size.width + realGap
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

/// Onboarding progress as a row of capsules. Status, not a control, so no glass.
struct StepCapsules: View {
    @Environment(\.surfaceTone) private var tone
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? tone.accent : tone.hairline)
                    .frame(width: i == current ? 28 : 12, height: 6)
            }
        }
        .animation(Motion.step, value: current)
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(total)")
    }
}

/// Field label above an input, sentence case, not an eyebrow.
struct FieldLabel: View {
    @Environment(\.surfaceTone) private var tone
    let text: String
    var body: some View {
        Text(text).textStyle(.callout).foregroundStyle(tone.ink2)
    }
}
