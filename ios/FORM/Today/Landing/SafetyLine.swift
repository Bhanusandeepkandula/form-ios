import SwiftUI

/// A safety notice kept to one short line on the canvas; the info button shows the full text.
struct SafetyLine: View {
    let symbol: String
    let text: String
    let detail: String
    var isAttention = false

    @State private var showDetail = false

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isAttention ? Palette.attentionOnCanvas : Palette.volt)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.callout).fontWeight(.semibold)
                .foregroundStyle(Palette.onCanvas)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { showDetail = true } label: {
                Image(systemName: "info.circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.onCanvas.opacity(0.85))
                    .frame(width: Size.minTouch, height: Size.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More about \(text.lowercased())")
            .accessibilityInputLabels([Text("Info"), Text("More about \(text.lowercased())")])
        }
        .padding(.leading, Space.s)
        .background(Capsule().fill(isAttention ? Palette.attentionOnCanvas.opacity(0.18) : Palette.canvasTrack.opacity(0.6)))
        .alert(text, isPresented: $showDetail) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(detail)
        }
        .accessibilityElement(children: .contain)
    }
}
