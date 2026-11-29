import AVFoundation
import AudioToolbox
import UserNotifications

/// The in-app alarm: a soft three-note chime that loops and grows louder over 45 seconds, with a
/// buzz every few seconds. It plays in the night's audio session (play and record, to the
/// speaker), so it rings with the phone locked and the ringer switch on silent as long as FORM is
/// still running. It plays at the phone's media volume.
@MainActor
final class NightAlarmTone {
    private var player: AVAudioPlayer?
    private var buzz: Task<Void, Never>?

    init() {}

    func play() {
        guard player == nil else { return }
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord { try? session.setCategory(.playback, mode: .default) }
        try? session.setActive(true)
        guard let player = try? AVAudioPlayer(data: Self.chime(), fileTypeHint: AVFileType.wav.rawValue) else { return }
        player.numberOfLoops = -1
        player.volume = 0.25
        player.prepareToPlay()
        player.play()
        player.setVolume(1, fadeDuration: 45)
        self.player = player
        buzz = Task { [weak self] in
            while !Task.isCancelled, self?.player != nil {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func stop() {
        buzz?.cancel()
        buzz = nil
        player?.stop()
        player = nil
    }

    /// E, G, C rising, then quiet: 16-bit mono WAV made in memory, so no sound file ships.
    private static func chime(sampleRate: Int = 44_100) -> Data {
        let rate = Double(sampleRate)
        var samples: [Int16] = []
        for frequency in [659.25, 783.99, 1046.5] {
            for i in 0..<Int(0.4 * rate) {
                let t = Double(i) / rate
                let envelope = exp(-5 * t) * min(1, t * 200)
                let wave = sin(2 * .pi * frequency * t) * 0.6 + sin(4 * .pi * frequency * t) * 0.15
                samples.append(Int16(max(-1, min(1, wave * envelope)) * 30_000))
            }
        }
        samples += Array(repeating: 0, count: Int(1.4 * rate))

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1))  // PCM, mono
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))
        append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(bytes)
        for sample in samples { append(sample) }
        return data
    }
}

/// One notification with a sound a minute after the window ends, for when iOS closed FORM in the
/// night and no system alarm could be set. Removed when the night ends.
enum NightAlarmNotification {
    static let id = "form.night.alarm"

    static func schedule(at date: Date) async {
        guard await NotificationScheduler.requestAuthorization() else { return }
        let content = UNMutableNotificationContent()
        content.title = "Good morning"
        content.body = "Your wake window is over. Open FORM to end the night and see how you slept."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
}
