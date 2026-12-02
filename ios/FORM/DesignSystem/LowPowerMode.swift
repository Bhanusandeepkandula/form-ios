import Foundation
import Observation

/// Low Power Mode, observable, so decorative always-on animations (the coach glyph, the water
/// wave, the splash drift) can hold still while it is on. Apple's guidance: reduce animation
/// and frame rates when `isLowPowerModeEnabled` is true.
@MainActor @Observable
final class LowPowerMode {
    static let shared = LowPowerMode()

    private(set) var isOn = ProcessInfo.processInfo.isLowPowerModeEnabled

    private init() {
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in LowPowerMode.shared.isOn = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }
}

import SwiftUI

/// A slow, small float for decorative objects and weather symbols: a few points up and down
/// with a hint of tilt, a few times each time it appears, then it rests (an endless float
/// redraws the page every frame for as long as it is open, which warms the phone). Holds still
/// with Reduce Motion or Low Power Mode on.
private struct GentleFloat: ViewModifier {
    let amplitude: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    func body(content: Content) -> some View {
        let still = reduceMotion || LowPowerMode.shared.isOn
        content
            .offset(y: still ? 0 : (up ? -amplitude : amplitude))
            .rotationEffect(.degrees(still ? 0 : (up ? -2 : 2)))
            .onAppear {
                guard !still, !up else { return }
                // An odd count, so it ends on the way up, where `up` leaves it.
                withAnimation(.easeInOut(duration: 2.6).repeatCount(3, autoreverses: true)) { up = true }
            }
            // Floats again the next time it appears.
            .onDisappear { up = false }
    }
}

extension View {
    func gentleFloat(_ amplitude: CGFloat = 4) -> some View {
        modifier(GentleFloat(amplitude: amplitude))
    }
}
