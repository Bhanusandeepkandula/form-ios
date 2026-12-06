import AVFoundation
import CoreML
import CoreMotion
import SoundAnalysis
import FormCore

/// What the sensor needs for one night.
struct NightSensorConfig: Sendable {
    var start: Date
    var soundDetection: Bool
    var keepClips: Bool
}

/// Overnight sensing, off the main actor and on this iPhone only:
/// - the microphone through `AVAudioEngine`: loudness per buffer, and Apple's built-in sound
///   classifier (`SNClassifySoundRequest(classifierIdentifier: .version1)`) for sleep talk and
///   coughs, and night right's trained snore model (`SnoreClassifier.mlmodel`, see NOTICES.md) for
///   snoring. If that model can't load, Apple's classifier hears snoring too;
/// - the accelerometer through `CMMotionManager` at 10 samples a second, for movement.
/// Every piece of state lives on one serial queue; audio, classifier, motion and timer callbacks
/// run on it or hop onto it. Those closures are formed here, in nonisolated code, never in a
/// main-actor context (a main-actor closure called on an audio thread traps under Swift 6, see
/// Dictation.swift). Audio is never stored, except short clips of detected sounds when the person
/// turned that on: about 10 s each, at most 20 a night and one per sound every 10 minutes.
final class NightSensor: @unchecked Sendable {
    typealias MinuteHandler = @Sendable (NightMinute, [NightEvent]) -> Void
    typealias InterruptionHandler = @Sendable () -> Void

    private static let movementThreshold = 0.02  // g between two samples
    private static let clipSeconds = 10.0
    private static let preRollSeconds = 3.0
    private static let maxClips = 20
    private static let clipGap: TimeInterval = 10 * 60
    /// A sound event closes after this long without a hit, or once it is this long.
    private static let eventQuiet: TimeInterval = 20
    private static let eventMaximum: TimeInterval = 10 * 60

    private let queue = DispatchQueue(label: "app.form.night.sensor", qos: .default)
    private let motion = CMMotionManager()
    private var motionQueue: OperationQueue?
    private var engine: AVAudioEngine?
    /// The microphone was running at start, so an interruption or reset should bring it back.
    private var wantsAudio = false
    private var format: AVAudioFormat?
    private var analyzer: SNAudioStreamAnalyzer?
    private var soundObserver: NightSoundObserver?
    private var snoreObserver: NightSoundObserver?
    /// night right's snore model is running, so snoring comes from it, not Apple's classifier.
    private var snoreModelActive = false
    private var timer: DispatchSourceTimer?
    private var notificationTokens: [NSObjectProtocol] = []

    private var config: NightSensorConfig?
    private var onMinute: MinuteHandler?
    private var onInterruption: InterruptionHandler?

    // The minute being collected.
    private var levelSum = 0.0
    private var levelCount = 0
    private var peak: Double?
    private var movedSamples = 0
    private var motionSamples = 0
    private var lastAcceleration: (x: Double, y: Double, z: Double)?
    private var hits: [NightSound: Int] = [:]
    private var breathingHits = 0
    private var buffers = 0
    private var lastIndex = -1
    // Orientation: 1 s averages of gravity, against where the phone lay at the minute's start.
    private var gravitySum = (x: 0.0, y: 0.0, z: 0.0, n: 0)
    private var restingGravity: (x: Double, y: Double, z: Double)?
    private var lastGravity: (x: Double, y: Double, z: Double)?
    private var maxTilt: Double?

    // Sound events.
    private var recentHits: [NightSound: [Date]] = [:]
    private var active: [NightSound: NightEvent] = [:]
    private var lastHit: [NightSound: Date] = [:]
    private var closed: [NightEvent] = []

    // Clips (only with keepClips).
    private var preRoll: [AVAudioPCMBuffer] = []
    private var preRollFrames: AVAudioFrameCount = 0
    private var clip: AVAudioFile?
    private var clipFramesLeft: AVAudioFramePosition = 0
    private var clipsKept = 0
    private var lastClip: [NightSound: Date] = [:]

    init() {}

    /// Starts sensing. Returns whether the microphone runs (false: movement only).
    func start(_ config: NightSensorConfig, microphone: Bool,
               onMinute: @escaping MinuteHandler, onInterruption: @escaping InterruptionHandler) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            queue.async {
                self.config = config
                self.onMinute = onMinute
                self.onInterruption = onInterruption
                let audio = microphone && self.startAudio()
                self.wantsAudio = audio
                self.startMotion()
                self.startTimer()
                continuation.resume(returning: audio)
            }
        }
    }

    /// Stops everything and returns the last, partial minute (when it has 20 s or more) and the
    /// sound events still open. Leaves the audio session active, so an alarm tone can keep playing.
    func stop() async -> (NightMinute?, [NightEvent]) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(NightMinute?, [NightEvent]), Never>) in
            queue.async {
                let last = self.collectMinute(now: Date(), final: true)
                let events = self.closed
                self.closed = []
                self.teardown()
                continuation.resume(returning: (last, events))
            }
        }
    }

    static func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Audio (on `queue`)

    private func startAudio() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            // Play and record to the speaker: recording keeps FORM running with the phone locked
            // (UIBackgroundModes audio) and the alarm tone can play in the same session.
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
            // iOS mutes haptics and system sounds while recording by default: without this the
            // alarm never vibrates and the night screen's press haptics never play.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
        } catch {
            return false
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // 0 Hz means no input route (microphone not allowed, or the session didn't activate).
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }

        if config?.soundDetection == true, let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) {
            request.overlapFactor = 0.5
            let analyzer = SNAudioStreamAnalyzer(format: format)
            let snore = Self.snoreModel().flatMap { model -> NightSoundObserver? in
                guard let snoreRequest = try? SNClassifySoundRequest(mlModel: model) else { return nil }
                snoreRequest.overlapFactor = 0.5
                let observer = NightSoundObserver(sensor: self, source: .snoreModel)
                return (try? analyzer.add(snoreRequest, withObserver: observer)) != nil ? observer : nil
            }
            let observer = NightSoundObserver(sensor: self, source: snore == nil ? .apple : .appleWithoutSnoring)
            if (try? analyzer.add(request, withObserver: observer)) != nil {
                self.analyzer = analyzer
                soundObserver = observer
                snoreObserver = snore
                snoreModelActive = snore != nil
            }
        }
        installTap(on: input, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            analyzer = nil
            soundObserver = nil
            snoreObserver = nil
            snoreModelActive = false
            return false
        }
        self.engine = engine
        self.format = format
        if notificationTokens.isEmpty { observeSession() }
        return true
    }

    private func installTap(on input: AVAudioInputNode, format: AVAudioFormat) {
        let sensor = self
        input.installTap(onBus: 0, bufferSize: 8192, format: format) { buffer, time in
            nonisolated(unsafe) let pcm = buffer
            let frame = time.sampleTime
            sensor.queue.async { sensor.process(pcm, frame: frame) }
        }
    }

    private func process(_ buffer: AVAudioPCMBuffer, frame: AVAudioFramePosition) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        let samples = channels[0]
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = Double((sum / Float(count)).squareRoot())
        let decibels = rms > 0 ? max(-120, 20 * log10(rms)) : -120
        levelSum += decibels
        levelCount += 1
        buffers += 1
        peak = max(peak ?? decibels, decibels)

        if config?.keepClips == true { keepAudio(buffer) }
        // Results come back through `NightSoundObserver`, which hops onto `queue`.
        analyzer?.analyze(buffer, atAudioFramePosition: frame)
    }

    private func observeSession() {
        let center = NotificationCenter.default
        let sensor = self
        notificationTokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began
            sensor.queue.async { sensor.interrupted(began: began) }
        })
        notificationTokens.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { _ in
            sensor.queue.async { sensor.restartAudio() }
        })
        // A new microphone route (headphones in or out) stops the engine.
        notificationTokens.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { _ in
            sensor.queue.async { sensor.restartAudio() }
        })
    }

    private func interrupted(began: Bool) {
        if began {
            onInterruption?()
        } else {
            restartAudio()
        }
    }

    /// Once a minute: iOS does not always post an interruption's end (Siri, an alarm, another app
    /// taking the microphone), which used to leave the microphone dead for the rest of the night.
    /// No buffers in a whole minute, or a stopped engine, rebuilds it.
    private func checkAudio() {
        guard wantsAudio else { return }
        if buffers == 0 || engine?.isRunning != true { restartAudio() }
    }

    /// A call, Siri or a reset stopped the microphone: build the engine again.
    private func restartAudio() {
        // Not `engine != nil`: a restart that failed mid-call (route change) leaves no engine, and
        // the interruption's end must still bring the microphone back.
        guard config != nil, wantsAudio else { return }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        analyzer = nil
        soundObserver = nil
        snoreObserver = nil
        snoreModelActive = false
        clip = nil
        preRoll = []
        preRollFrames = 0
        _ = startAudio()
    }

    // MARK: Sounds (on `queue`)

    /// night right's snore model, compiled into the app. nil if it is missing or fails to load.
    private static func snoreModel() -> MLModel? {
        guard let url = Bundle.main.url(forResource: "SnoreClassifier", withExtension: "mlmodelc") else { return nil }
        return try? MLModel(contentsOf: url)
    }

    /// Classifier confidences for one window (about every half second). Each classifier reports
    /// only the sounds it owns, so a sound missing from `scores` is left alone.
    fileprivate func classified(_ scores: [NightSound: Double], breathing: Double?) {
        queue.async { self.handle(scores, breathing: breathing, at: Date()) }
    }

    private func handle(_ scores: [NightSound: Double], breathing: Double?, at now: Date) {
        if let breathing, breathing >= 0.3 { breathingHits += 1 }
        for sound in NightSound.allCases {
            guard let score = scores[sound] else { continue }
            let minimum = sound == .snoring && snoreModelActive ? NightSound.snoreModelConfidence : sound.minimumConfidence
            guard score >= minimum else {
                closeIfQuiet(sound, now: now)
                continue
            }
            hits[sound, default: 0] += 1
            var recent = (recentHits[sound] ?? []).filter { now.timeIntervalSince($0) <= sound.hitWindow }
            recent.append(now)
            recentHits[sound] = recent
            lastHit[sound] = now
            if var event = active[sound] {
                event.duration = now.timeIntervalSince(event.start)
                event.confidence = max(event.confidence, score)
                active[sound] = event
                if event.duration >= Self.eventMaximum { closeIfQuiet(sound, now: now, force: true) }
            } else if NightSound.opensEvent(sound, hits: recent, now: now) {
                let lead = max(0.5, now.timeIntervalSince(recent.first ?? now))
                var event = NightEvent(kind: sound, start: now.addingTimeInterval(-lead), duration: lead, confidence: score)
                event.clipFile = startClip(for: sound, at: now)
                active[sound] = event
            }
        }
    }

    private func closeIfQuiet(_ sound: NightSound, now: Date, force: Bool = false) {
        guard let event = active[sound] else { return }
        let quiet = lastHit[sound].map { now.timeIntervalSince($0) >= Self.eventQuiet } ?? true
        guard force || quiet else { return }
        closed.append(event)
        active[sound] = nil
    }

    // MARK: Clips (on `queue`)

    private func startClip(for sound: NightSound, at now: Date) -> String? {
        guard config?.keepClips == true, clip == nil, clipsKept < Self.maxClips, let format,
              lastClip[sound].map({ now.timeIntervalSince($0) >= Self.clipGap }) ?? true else { return nil }
        let name = "\(UUID().uuidString).m4a"
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC,
                                       AVSampleRateKey: format.sampleRate,
                                       AVNumberOfChannelsKey: Int(format.channelCount)]
        guard let file = try? AVAudioFile(forWriting: NightStore.clipURL(name), settings: settings,
                                          commonFormat: format.commonFormat, interleaved: format.isInterleaved) else { return nil }
        for buffer in preRoll { try? file.write(from: buffer) }
        preRoll = []
        preRollFrames = 0
        clip = file
        clipFramesLeft = AVAudioFramePosition(format.sampleRate * (Self.clipSeconds - Self.preRollSeconds))
        clipsKept += 1
        lastClip[sound] = now
        return name
    }

    /// While a clip is open, writes to it; otherwise keeps the last 3 seconds for the next clip.
    private func keepAudio(_ buffer: AVAudioPCMBuffer) {
        if let clip {
            try? clip.write(from: buffer)
            clipFramesLeft -= AVAudioFramePosition(buffer.frameLength)
            // Releasing the file finishes it.
            if clipFramesLeft <= 0 { self.clip = nil }
            return
        }
        guard let copy = Self.copy(buffer) else { return }
        preRoll.append(copy)
        preRollFrames += copy.frameLength
        let keep = AVAudioFrameCount((format?.sampleRate ?? 48_000) * Self.preRollSeconds)
        while let first = preRoll.first, preRollFrames - first.frameLength >= keep {
            preRoll.removeFirst()
            preRollFrames -= first.frameLength
        }
    }

    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let source = buffer.floatChannelData, let target = copy.floatChannelData else { return nil }
        copy.frameLength = buffer.frameLength
        let interleaved = buffer.format.isInterleaved
        let channels = interleaved ? 1 : Int(buffer.format.channelCount)
        let samples = Int(buffer.frameLength) * (interleaved ? Int(buffer.format.channelCount) : 1)
        for channel in 0..<channels { target[channel].update(from: source[channel], count: samples) }
        return copy
    }

    // MARK: Motion and minutes (on `queue`)

    private func startMotion() {
        guard motion.isAccelerometerAvailable else { return }
        let operations = OperationQueue()
        operations.maxConcurrentOperationCount = 1
        operations.underlyingQueue = queue
        motionQueue = operations
        motion.accelerometerUpdateInterval = 0.1
        let sensor = self
        motion.startAccelerometerUpdates(to: operations) { data, _ in
            guard let a = data?.acceleration else { return }
            sensor.addMotion(x: a.x, y: a.y, z: a.z)
        }
    }

    private func addMotion(x: Double, y: Double, z: Double) {
        gravitySum = (gravitySum.x + x, gravitySum.y + y, gravitySum.z + z, gravitySum.n + 1)
        if gravitySum.n >= 10 {
            let n = Double(gravitySum.n)
            let g = (x: gravitySum.x / n, y: gravitySum.y / n, z: gravitySum.z / n)
            gravitySum = (0, 0, 0, 0)
            if let rest = restingGravity {
                let tilt = Self.angle(rest, g)
                maxTilt = max(maxTilt ?? 0, tilt)
            } else {
                restingGravity = g
            }
            lastGravity = g
        }
        if let last = lastAcceleration {
            let dx = x - last.x, dy = y - last.y, dz = z - last.z
            motionSamples += 1
            if (dx * dx + dy * dy + dz * dz).squareRoot() > Self.movementThreshold { movedSamples += 1 }
        }
        lastAcceleration = (x, y, z)
    }

    /// Degrees between two gravity readings.
    private static func angle(_ a: (x: Double, y: Double, z: Double), _ b: (x: Double, y: Double, z: Double)) -> Double {
        let la = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot(), lb = (b.x * b.x + b.y * b.y + b.z * b.z).squareRoot()
        guard la > 0.1, lb > 0.1 else { return 0 }
        let cosine = max(-1, min(1, (a.x * b.x + a.y * b.y + a.z * b.z) / (la * lb)))
        return acos(cosine) * 180 / .pi
    }

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(2))
        let sensor = self
        timer.setEventHandler {
            sensor.checkAudio()
            guard let minute = sensor.collectMinute(now: Date(), final: false) else { return }
            let events = sensor.closed
            sensor.closed = []
            sensor.onMinute?(minute, events)
        }
        timer.resume()
        self.timer = timer
    }

    /// Closes the minute that just ended. `final` closes the current partial minute and every
    /// open sound event.
    private func collectMinute(now: Date, final: Bool) -> NightMinute? {
        guard let config else { return nil }
        let elapsed = now.timeIntervalSince(config.start) / 60
        let index = final ? Int(elapsed.rounded(.down)) : Int(elapsed.rounded()) - 1
        for sound in NightSound.allCases { closeIfQuiet(sound, now: now, force: final) }
        let partialTooShort = final && (elapsed - elapsed.rounded(.down)) * 60 < 20
        defer {
            buffers = 0
            breathingHits = 0
            maxTilt = nil
            // The next minute's tilt is measured from where the phone lies now.
            restingGravity = lastGravity
            levelSum = 0
            levelCount = 0
            peak = nil
            movedSamples = 0
            motionSamples = 0
            hits = [:]
        }
        guard index > lastIndex, index >= 0, !partialTooShort else { return nil }
        lastIndex = index
        return NightMinute(index: index,
                           level: levelCount > 0 ? levelSum / Double(levelCount) : nil,
                           peak: peak,
                           movement: motionSamples > 0 ? Double(movedSamples) / Double(motionSamples) : nil,
                           snoring: hits[.snoring] ?? 0, talking: hits[.talking] ?? 0, coughing: hits[.coughing] ?? 0,
                           breathing: analyzer != nil ? breathingHits : nil,
                           tilt: motionSamples > 0 ? (maxTilt ?? 0) : nil)
    }

    private func teardown() {
        timer?.cancel()
        timer = nil
        motion.stopAccelerometerUpdates()
        motionQueue = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        analyzer?.removeAllRequests()
        analyzer = nil
        soundObserver = nil
        snoreObserver = nil
        snoreModelActive = false
        clip = nil
        preRoll = []
        preRollFrames = 0
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        notificationTokens = []
        config = nil
        wantsAudio = false
        onMinute = nil
        onInterruption = nil
    }
}

/// Receives the classifier's results on the analyzer's own thread and passes plain numbers on.
private final class NightSoundObserver: NSObject, SNResultsObserving, @unchecked Sendable {
    enum Source {
        /// Apple's classifier for all three sounds.
        case apple
        /// Apple's classifier for talk and coughs; snoring comes from the snore model.
        case appleWithoutSnoring
        /// night right's snore model: snoring only.
        case snoreModel
    }

    private weak var sensor: NightSensor?
    private let source: Source

    init(sensor: NightSensor, source: Source) {
        self.sensor = sensor
        self.source = source
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        var scores: [NightSound: Double] = [:]
        switch source {
        case .snoreModel:
            scores[.snoring] = result.classification(forIdentifier: "snoring")?.confidence ?? 0
            sensor?.classified(scores, breathing: nil)
        case .apple, .appleWithoutSnoring:
            for sound in NightSound.allCases where !(source == .appleWithoutSnoring && sound == .snoring) {
                scores[sound] = result.classification(forIdentifier: sound.classifierLabel)?.confidence ?? 0
            }
            sensor?.classified(scores, breathing: result.classification(forIdentifier: "breathing")?.confidence ?? 0)
        }
    }
}
