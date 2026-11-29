import SwiftUI

/// Onboarding selection row (DESIGN.md §5.7). Selected = volt fill + check.
struct ChoiceRow: View {
    let title: String
    var detail: String? = nil
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.headline)
                    if let detail {
                        Text(detail).textStyle(.caption).opacity(0.75)
                    }
                }
                Spacer(minLength: Space.s)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolEffect(.bounce, value: isSelected)
                    .contentTransition(.symbolEffect(.replace))
            }
            .foregroundStyle(isSelected ? Palette.onVolt : Palette.onHero)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                    .fill(isSelected ? Palette.volt : Palette.onHero.opacity(0.12))
            )
            .scaleEffect(isSelected ? 1 : 0.985)
            .animation(Motion.tap, value: isSelected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Compact multi-select chip (cuisines, allergies).
struct ChoiceChip: View {
    let title: String
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                Text(title).textStyle(.callout.original)
            }
            .foregroundStyle(isSelected ? Palette.onVolt : Palette.onHero)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTouch)
            .background(Capsule().fill(isSelected ? Palette.volt : Palette.onHero.opacity(0.12)))
            .animation(Motion.tap, value: isSelected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
            if rows[rows.count - 1].width + size.width > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let gap = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            rows[rows.count - 1].indices.append(i)
            rows[rows.count - 1].width += size.width + gap
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

/// Step progress as a row of capsules (onboarding header).
struct StepCapsules: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? Palette.volt : Palette.onHero.opacity(0.25))
                    .frame(height: 6)
                    .frame(maxWidth: i == current ? 28 : 12)
            }
        }
        .animation(Motion.step, value: current)
        .accessibilityElement()
        .accessibilityLabel("step \(current + 1) of \(total)")
    }
}
