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
