import SwiftUI
import Accessibility

/// The tracker hero chart (DESIGN.md §5): tall capsules growing from the baseline, past bars
/// muted at the measured 3:1 minimum, the highlighted bar (usually today) in full ink on a
/// canvas or the accent in a panel, an optional dashed goal line, y-axis labels on the left.
/// Tap a bar for its value. `nil` means no data and draws a dashed stub, never a zero bar.
struct CapsuleBarChart: View {
    private let values: [Double?]
    private let labels: [String]
    private let highlightIndex: Int?
    private let goal: Double?
    private let unit: String
    private let format: @Sendable (Double) -> String

    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var axisWidth: CGFloat = 34
    @State private var appeared = false
    @State private var selected: Int?

    init(values: [Double?], labels: [String], highlightIndex: Int? = nil, goal: Double? = nil,
         unit: String, format: @escaping @Sendable (Double) -> String) {
        self.values = values
        self.labels = labels
        self.highlightIndex = highlightIndex
        self.goal = goal
        self.unit = unit
        self.format = format
    }

    private var scaleMax: Double {
        Self.niceCeiling(max(values.compactMap { $0 }.max() ?? 0, goal ?? 0, 1))
    }

    /// Eight light ticks, like a ruler beside the bars.
    private var ticks: [Double] { (1...8).map { scaleMax * Double($0) / 8 } }

    /// Show at most about seven x labels (every label for a week, a stride for a month).
    private var labelStride: Int { max(1, Int((Double(values.count) / 7).rounded(.up))) }

    private var highlightColor: Color { tone == .panel ? tone.accent : tone.ink }

    var body: some View {
        VStack(spacing: Space.xxs) {
            HStack(alignment: .top, spacing: Space.xxs) {
                yAxis.frame(width: axisWidth)
                plot
            }
            .frame(minHeight: 120, maxHeight: .infinity)
            xAxis
        }
        .onAppear { appeared = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(goal.map { "\(unit.capitalized) chart, goal \(format($0)) \(unit)" } ?? "\(unit.capitalized) chart")
        .accessibilityChartDescriptor(CapsuleChartDescriptor(values: values, labels: labels, unit: unit, format: format))
    }

    private var yAxis: some View {
        GeometryReader { geo in
            ForEach(ticks, id: \.self) { tick in
                Text(format(tick))
                    .textStyle(.caption)
                    .foregroundStyle(tone.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: geo.size.width, alignment: .leading)
                    .position(x: geo.size.width / 2, y: geo.size.height * (1 - tick / scaleMax))
            }
        }
        .accessibilityHidden(true)
    }

    private var plot: some View {
        GeometryReader { geo in
            let count = max(values.count, 1)
            let slot = geo.size.width / CGFloat(count)
            let barWidth = min(slot * 0.7, 52)
            ZStack(alignment: .bottomLeading) {
                if let goal { goalLine(goal, size: geo.size) }
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(values.indices, id: \.self) { index in
                        bar(index, barWidth: barWidth, height: geo.size.height)
                            .frame(width: slot, height: geo.size.height, alignment: .bottom)
                    }
                }
            }
        }
    }

    private func goalLine(_ goal: Double, size: CGSize) -> some View {
        let y = size.height * (1 - goal / scaleMax)
        return ZStack(alignment: .topTrailing) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
            }
            .stroke(tone.ink2, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))
            Text("Goal \(format(goal))")
                .textStyle(.caption)
                .foregroundStyle(tone.ink2)
                .offset(y: max(0, y - 18))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func bar(_ index: Int, barWidth: CGFloat, height: CGFloat) -> some View {
        let value = values[index]
        let isHighlighted = index == highlightIndex
        let target = value.map { max(barWidth, height * CGFloat($0 / scaleMax)) } ?? barWidth * 1.4
        ZStack(alignment: .bottom) {
            if value == nil {
                Capsule()
                    .strokeBorder(tone.muted, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: barWidth, height: target)
            } else {
                Capsule()
                    .fill(isHighlighted ? highlightColor : tone.muted)
                    .frame(width: barWidth, height: appeared || reduceMotion ? target : barWidth)
                    .animation(reduceMotion ? nil : Motion.fill.delay(Double(index) * Motion.barStagger), value: appeared)
                    .overlay(alignment: .top) {
                        if selected == index, let value {
                            Text("\(format(value)) \(unit)")
                                .textStyle(.caption)
                                .foregroundStyle(tone.background)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(tone.ink))
                                .fixedSize()
                                .offset(y: -30)
                                .transition(.scale(scale: 0.8, anchor: .bottom).combined(with: .opacity))
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture {
            guard value != nil else { return }
            Haptics.selection()
            withAnimation(Motion.tap) { selected = selected == index ? nil : index }
        }
        .zIndex(selected == index ? 1 : 0)
        .accessibilityElement()
        .accessibilityLabel(labels.indices.contains(index) ? labels[index] : "")
        .accessibilityValue(value.map { "\(format($0)) \(unit)" } ?? "No data")
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    private var xAxis: some View {
        HStack(spacing: 0) {
            // Height 1: a bare Color.clear is vertically greedy and used to take half the
            // chart's height, pushing the day labels far below the bars.
            Color.clear.frame(width: axisWidth + Space.xxs, height: 1)
            ForEach(values.indices, id: \.self) { index in
                let show = index % labelStride == 0 || index == highlightIndex
                Text(show && labels.indices.contains(index) ? labels[index] : " ")
                    .textStyle(.caption)
                    .foregroundStyle(index == highlightIndex ? tone.ink : tone.ink2)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxWidth: .infinity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
    }

    /// Rounds up to 1, 2, 2.5, 5 or 10 times a power of ten so the four ticks read cleanly.
    static func niceCeiling(_ value: Double) -> Double {
        guard value > 0 else { return 1 }
        let magnitude = pow(10, floor(log10(value)))
        let step = [1, 2, 2.5, 4, 5, 8, 10].first { $0 * magnitude >= value } ?? 10
        return step * magnitude
    }
}

/// Audio graph and data table for VoiceOver.
private struct CapsuleChartDescriptor: AXChartDescriptorRepresentable {
    let values: [Double?]
    let labels: [String]
    let unit: String
    let format: @Sendable (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let present = values.compactMap { $0 }
        let x = AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: labels)
        let y = AXNumericDataAxisDescriptor(title: unit, range: 0...max(present.max() ?? 1, 1), gridlinePositions: []) { value in
            "\(format(value)) \(unit)"
        }
        let points: [AXDataPoint] = values.indices.compactMap { i in
            guard let value = values[i], labels.indices.contains(i) else { return nil }
            return AXDataPoint(x: labels[i], y: value)
        }
        let series = AXDataSeriesDescriptor(name: unit, isContinuous: false, dataPoints: points)
        return AXChartDescriptor(title: "\(unit.capitalized) by day", summary: nil, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}
