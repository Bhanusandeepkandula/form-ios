import SwiftUI
import CoreMotion

/// Water reads as real water on the blue canvas and on white: clear with a pale aqua tint that
/// deepens a little toward the floor, letting the glass show through, under a bright surface
/// line. Fixed across themes (the series colours turn green or brown on some canvases).
enum WaterTint {
    /// The top of the water.
    static var fill: Color { Color(hex: 0xBFE9F7) }
    /// The bottom of the water.
    static var deep: Color { Color(hex: 0x6CBBDD) }
    /// The surface line.
    static var surface: Color { Color(hex: 0xFFFFFF) }
}

/// The hero bottle: a photoreal glass render (design/bottles/README.md) over water that springs
/// up to `fraction`. The water is drawn first, masked by `-mask`, then `-glass` on top. With a
/// `tilt` the surface stays level with the real horizon as the phone rolls; a gentle wave runs
/// along it. Reduce Motion: a flat, still surface and a fade instead of the spring.
struct WaterBottle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var style: WaterBottleStyle = .squareBottle
    let fraction: Double
    var tilt: WaterTilt? = nil

    /// Starts at today's level, so swiping back to Water shows the bottle as it is instead of
    /// refilling it from empty. Logging a drink still springs the water up.
    @State private var shown: Double

    init(style: WaterBottleStyle = .squareBottle, fraction: Double, tilt: WaterTilt? = nil) {
        self.style = style
        self.fraction = fraction
        self.tilt = tilt
        _shown = State(initialValue: min(max(fraction, 0), 1))
    }

    var body: some View {
        ZStack {
            WaterBody(span: style.span, level: shown, tilt: reduceMotion ? nil : tilt, moving: !reduceMotion && scenePhase == .active && !LowPowerMode.shared.isOn)
                .mask { Image(style.maskImage).resizable().scaledToFit() }
            Image(style.glassImage).resizable().scaledToFit()
        }
        .aspectRatio(WaterBottleStyle.canvasAspect, contentMode: .fit)
        .onChange(of: fraction) { _, value in fill(to: value) }
        .accessibilityHidden(true)
    }

    private func fill(to value: Double) {
        let target = min(max(value, 0), 1)
        withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { shown = target }
    }
}

/// The water inside the bottle's canvas: a paler wave behind for depth, the body in a cyan
/// gradient, and a soft bright surface line. Reads `tilt.angle` here, so a motion update redraws
/// only this view.
private struct WaterBody: View {
    let span: WaterBottleStyle.Span
    let level: Double
    let tilt: WaterTilt?
    let moving: Bool

    /// The wave only runs for a few seconds after the bottle appears, fills or tilts, then the
    /// water rests still, so the page draws nothing while you just look at it (keeps the phone cool).
    @State private var awake = true
    @State private var sleeper: Task<Void, Never>?

    var body: some View {
        let angle = tilt?.angle ?? 0
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !moving || !awake)) { context in
            let t = moving ? context.date.timeIntervalSinceReferenceDate : 0
            // Each phase wraps at a full turn, so the waves never jump.
            let front = (t * 1.4).truncatingRemainder(dividingBy: 2 * .pi)
            let back = (t * 1.1).truncatingRemainder(dividingBy: 2 * .pi)
            let wave: CGFloat = moving && awake ? 0.008 : 0
            ZStack {
                WaterSurface(level: level, tilt: angle, phase: -back + 1.7, waveHeight: wave, span: span)
                    .fill(WaterTint.fill.opacity(0.3))
                WaterSurface(level: level, tilt: angle, phase: front, waveHeight: wave, span: span)
                    .fill(LinearGradient(colors: [WaterTint.fill.opacity(0.5), WaterTint.deep.opacity(0.68)],
                                         startPoint: UnitPoint(x: 0.5, y: span.top),
                                         endPoint: UnitPoint(x: 0.5, y: span.bottom)))
                WaterSurface(level: level, tilt: angle, phase: front, waveHeight: wave, span: span, surfaceOnly: true)
                    .stroke(WaterTint.surface.opacity(0.5), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                WaterSurface(level: level, tilt: angle, phase: front, waveHeight: wave, span: span, surfaceOnly: true)
                    .stroke(WaterTint.surface, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }
        .onAppear { wake() }
        .onChange(of: level) { wake() }
        // A real tilt (about 3 degrees) wakes the wave; sensor noise does not.
        .onChange(of: Int((angle * 180 / .pi) / 3)) { wake() }
        .onDisappear { sleeper?.cancel() }
    }

    private func wake() {
        awake = true
        sleeper?.cancel()
        sleeper = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { awake = false }
        }
    }
}

/// The water in the bottle's 1:2 canvas (the mask clips it to the inner volume). The surface sits
/// at `level` of the span, turned by `tilt` (radians, clockwise on screen) about the middle of the
/// inner width, with a wave of `waveHeight` (a fraction of the height) that flattens near empty
/// and full. A full bottle has no air to tilt, so the tilt fades out near the top. Only the level
/// animates; the timeline moves the wave and the motion model moves the tilt.
struct WaterSurface: Shape {
    var level: Double
    var tilt: Double
    var phase: Double
    var waveHeight: CGFloat
    let span: WaterBottleStyle.Span
    /// Just the surface line, for the highlight stroke.
    var surfaceOnly = false

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in r: CGRect) -> Path {
        let level = min(level, 1)
        guard level > 0.001 else { return Path() }
        let top = r.minY + r.height * span.top
        let bottom = r.minY + r.height * span.bottom
        let surface = bottom - (bottom - top) * CGFloat(level)
        let x0 = r.minX + r.width * span.minX
        let inner = max(r.width * (span.maxX - span.minX), 1)
        let mid = x0 + inner / 2
        let slope = CGFloat(tan(tilt) * min(max((1 - level) * 5, 0), 1))
        let amplitude = r.height * waveHeight * CGFloat(min(max(min(level, 1 - level) * 4, 0), 1))
        let steps = max(Int(r.width / 3), 8)
        var p = Path()
        for i in 0...steps {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(steps)
            let wave = amplitude * CGFloat(sin(Double((x - x0) / inner) * 2 * .pi * 1.2 + phase))
            let point = CGPoint(x: x, y: surface + (x - mid) * slope + wave)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        if !surfaceOnly {
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
        return p
    }
}

// MARK: - Tilt

/// The angle that keeps the water level with the real horizon: the phone's roll from
/// `deviceMotion` gravity at 30 Hz, turned the other way on screen, clamped to about 25 degrees
/// and followed by a lightly damped spring, so the water sloshes past and settles. Flat on a
/// table the roll fades to zero. Device motion needs no permission prompt. Run it only while the
/// Water page is on screen.
@MainActor
@Observable
final class WaterTilt {
    /// Radians, clockwise on screen (SwiftUI's direction).
    private(set) var angle: Double = 0

    /// Made on the first start: SwiftUI may create and discard this model with each page init.
    @ObservationIgnored private var motion: CMMotionManager?
    @ObservationIgnored private var velocity: Double = 0
    @ObservationIgnored private var lastTime: TimeInterval?
    /// Drops samples that were already on their way to the main actor when updates stopped.
    @ObservationIgnored private var isRunning = false

    private static let limit = 25.0 * .pi / 180
    /// About 1.3 Hz with 45 % damping: a small overshoot, settled within a second.
    private static let stiffness = 70.0
    private static let damping = 7.5

    init() {}

    func start() {
        let motion = self.motion ?? CMMotionManager()
        self.motion = motion
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        let queue = OperationQueue()
        queue.name = "app.form.water.tilt"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        velocity = 0
        lastTime = nil
        isRunning = true
        motion.deviceMotionUpdateInterval = 1.0 / 20
        // The handler runs on `queue`. It is formed in nonisolated code and only hands plain
        // numbers to the main actor, so no main-actor closure ever runs off the main thread.
        motion.startDeviceMotionUpdates(to: queue, withHandler: Self.handler { [weak self] sample in
            let tilt = self
            Task { @MainActor in tilt?.apply(sample) }
        })
    }

    func stop() {
        guard let motion, motion.isDeviceMotionActive else { return }
        motion.stopDeviceMotionUpdates()
        isRunning = false
        velocity = 0
        lastTime = nil
        angle = 0
    }

    private struct Sample: Sendable {
        let x: Double
        let y: Double
        let time: TimeInterval
    }

    private nonisolated static func handler(_ deliver: @escaping @Sendable (Sample) -> Void) -> CMDeviceMotionHandler {
        { data, _ in
            guard let data else { return }
            deliver(Sample(x: data.gravity.x, y: data.gravity.y, time: data.timestamp))
        }
    }

    private func apply(_ sample: Sample) {
        guard isRunning else { return }
        // Portrait upright: gravity is (0, -1). Rolling the phone clockwise by r turns gravity
        // to (sin r, -cos r), so the water turns by -r on screen. The in-plane share of gravity
        // fades the roll out as the phone lies flat, where it is only noise.
        let roll = atan2(sample.x, -sample.y)
        let inPlane = min(hypot(sample.x, sample.y) / 0.5, 1)
        let target = min(max(-roll * inPlane, -Self.limit), Self.limit)
        let dt = min(max(sample.time - (lastTime ?? sample.time - 1.0 / 30), 1.0 / 120), 1.0 / 10)
        lastTime = sample.time
        let acceleration = Self.stiffness * (target - angle) - Self.damping * velocity
        velocity += acceleration * dt
        angle = min(max(angle + velocity * dt, -Self.limit * 1.25), Self.limit * 1.25)
    }
}
