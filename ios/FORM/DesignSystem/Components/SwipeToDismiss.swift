import SwiftUI
import UIKit

extension View {
    /// Lets a full-screen page close with a swipe down, like a sheet, as well as with its close
    /// button. The drag must start in the top part of the page (the title and hero area) and run
    /// mostly downward, so lists and charts inside still scroll and swipe as before. The page
    /// follows the finger with resistance, fades and shrinks a little, vibrates more as it goes,
    /// and closes past the break point or on a quick flick; otherwise it springs back.
    func swipeDownToDismiss(enabled: Bool = true) -> some View {
        modifier(SwipeDownToDismiss(enabled: enabled))
    }
}

private struct SwipeDownToDismiss: ViewModifier {
    let enabled: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var tracking: Bool?
    @State private var tension = TensionHaptic()

    /// Only drags that start this far from the top count.
    private static let grabZone: CGFloat = 220
    private static let breakPoint: CGFloat = 140

    func body(content: Content) -> some View {
        content
            .offset(y: offset)
            .scaleEffect(1 - min(offset / 2000, 0.06), anchor: .top)
            .opacity(1 - min(offset / 900, 0.25))
            .simultaneousGesture(enabled ? drag : nil)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { value in
                if tracking == nil {
                    let t = value.translation
                    tracking = value.startLocation.y < Self.grabZone && t.height > 0 && t.height > abs(t.width) * 1.3
                }
                guard tracking == true else { return }
                let pull = max(0, value.translation.height)
                // Rubber band: easy at first, heavier the further it goes.
                offset = reduceMotion ? 0 : pull * (1 - min(pull / 1200, 0.5))
                tension.update(Double(pull / Self.breakPoint), speed: abs(value.velocity.height))
            }
            .onEnded { value in
                defer { tracking = nil }
                guard tracking == true else { return }
                tension.stop()
                let pull = value.translation.height
                if pull > Self.breakPoint || value.predictedEndTranslation.height > Self.breakPoint * 2.5 {
                    tension.snap()
                    dismiss()
                } else {
                    withAnimation(.interpolatingSpring(mass: 0.9, stiffness: 300, damping: 24,
                                                       initialVelocity: Double(value.velocity.height / 300))) { offset = 0 }
                }
            }
    }
}

extension View {
    /// A soft tap when this scroll view reaches its very bottom (once per arrival; it re-arms
    /// after scrolling back up a little). Silent for content that fits without scrolling.
    func bottomReachedHaptic() -> some View {
        modifier(BottomReachedHaptic())
    }
}

private struct BottomReachedHaptic: ViewModifier {
    @State private var atBottom = true

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Bool?.self) { g in
            // nil while the content fits: nothing to reach.
            guard g.contentSize.height > g.containerSize.height + 1 else { return nil }
            return g.contentOffset.y + g.containerSize.height >= g.contentSize.height + g.contentInsets.bottom - 2
        } action: { _, reached in
            guard let reached else { return }
            if reached && !atBottom { UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.9) }
            atBottom = reached
        }
    }
}
