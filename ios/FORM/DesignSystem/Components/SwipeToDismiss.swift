import SwiftUI

extension View {
    /// Lets a full-screen page close with a swipe down, like a sheet, as well as with its close
    /// button. The drag must start in the top part of the page (the title and hero area) and run
    /// mostly downward, so lists and charts inside still scroll and swipe as before. The page
    /// follows the finger with resistance, fades and shrinks a little, gives firming haptic ticks,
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
    @State private var ticks = 0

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
                    ticks = 0
                }
                guard tracking == true else { return }
                let pull = max(0, value.translation.height)
                // Rubber band: easy at first, heavier the further it goes.
                offset = reduceMotion ? 0 : pull * (1 - min(pull / 1200, 0.5))
                let level = Int(min(pull / Self.breakPoint, 1) * 3.999)
                if level > ticks, level < 4 {
                    ticks = level
                    Haptics.tension(Double(level) / 3)
                }
            }
            .onEnded { value in
                defer { tracking = nil; ticks = 0 }
                guard tracking == true else { return }
                let pull = value.translation.height
                if pull > Self.breakPoint || value.predictedEndTranslation.height > Self.breakPoint * 2.5 {
                    Haptics.snap()
                    dismiss()
                } else {
                    withAnimation(.interpolatingSpring(mass: 0.9, stiffness: 300, damping: 24,
                                                       initialVelocity: Double(value.velocity.height / 300))) { offset = 0 }
                }
            }
    }
}
