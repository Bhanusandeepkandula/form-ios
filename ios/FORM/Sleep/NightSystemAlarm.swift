import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// A system alarm (AlarmKit, iOS 26 and later) as the backstop a minute after the wake window
/// ends: it rings like the Clock app even if iOS closed FORM in the night or the phone is on
/// silent. AlarmKit needs no paid entitlement, only the NSAlarmKitUsageDescription prompt.
/// Before iOS 26, or when the person says no, `schedule` returns nil and FORM uses a notification.
/// Everything AlarmKit lives in this file: if it ever stops compiling, change the `canImport`
/// lines to `#if false` and the night falls back to the notification.
enum NightSystemAlarm {
    /// True when this iPhone can show a system alarm (it may still ask for permission).
    static var isSupported: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    @MainActor
    static func schedule(at date: Date) async -> UUID? {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return await NightAlarmKit.schedule(at: date) }
        #endif
        return nil
    }

    @MainActor
    static func cancel(_ id: UUID) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { NightAlarmKit.cancel(id) }
        #endif
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct NightAlarmMetadata: AlarmMetadata {}

@available(iOS 26.0, *)
@MainActor
private enum NightAlarmKit {
    static func schedule(at date: Date) async -> UUID? {
        let manager = AlarmManager.shared
        switch manager.authorizationState {
        case .authorized:
            break
        case .notDetermined:
            guard (try? await manager.requestAuthorization()) == .authorized else { return nil }
        default:
            return nil
        }
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        let alert = AlarmPresentation.Alert(title: "Good morning", stopButton: stop)
        let attributes = AlarmAttributes<NightAlarmMetadata>(presentation: AlarmPresentation(alert: alert),
                                                             metadata: NightAlarmMetadata(),
                                                             tintColor: Palette.nightAccent)
        let configuration = AlarmManager.AlarmConfiguration<NightAlarmMetadata>(countdownDuration: nil, schedule: .fixed(date),
                                                                                attributes: attributes)
        let id = UUID()
        do {
            _ = try await manager.schedule(id: id, configuration: configuration)
            return id
        } catch {
            return nil
        }
    }

    static func cancel(_ id: UUID) {
        try? AlarmManager.shared.cancel(id: id)
    }
}
#endif
