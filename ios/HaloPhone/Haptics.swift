import CoreHaptics
import os
import UIKit

/// Every haptic Halo plays, by the Mac's names. The Mac's trackpad waveforms map onto the
/// Taptic Engine as transients: id 3 weak, id 4 a detent, id 5 firm, id 6 solid. One click per
/// meaning, never per pixel: each keeps a minimum gap from the one before.
enum Haptics {
    /// A half hour crossed while dragging the sun, a step of the Niyyah's length (id 4).
    static func tick() { play(0.45, 0.55, minGap: 0.045) }
    /// Picking the sun up (id 5).
    static func grab() { play(0.7, 0.35, minGap: 0) }
    /// Landing on a marker or a card (id 6).
    static func snap() { play(0.9, 0.6, minGap: 0.06) }
    /// The sun crossing the horizon: a click and an echo.
    static func horizon() {
        play(0.9, 0.6, minGap: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { play(0.45, 0.55, minGap: 0) }
    }
    /// Prayer · Niyyah, Done, +15 min, a style (id 4).
    static func flip() { play(0.5, 0.5) }
    /// A sheet or the Qibla opening (id 3).
    static func open() { play(0.3, 0.3) }
    /// A prayer arriving: one firm click as its words appear (id 5).
    static func arrive(after delay: TimeInterval = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { play(0.85, 0.4, minGap: 0) }
    }
    /// A sunnah ticked, a city chosen.
    static func confirm() {
        play(0.9, 0.6, minGap: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { play(0.35, 0.3, minGap: 0) }
    }

    /// One of a press-and-hold's taps: how many seconds into the hold, how hard, how crisp.
    struct HoldTap { let at: Double; let intensity, sharpness: Float }

    /// Holding to begin builds, as on the Mac: felt from the start, full by the end. Slow for a
    /// long while, then quickening, 3 a second up to 17, with a held breath before it lights.
    static let kindling: [HoldTap] = {
        let length = NiyyahModel.beginTime
        var taps = [HoldTap(at: 0, intensity: 0.5, sharpness: 0.4)], t = 0.3
        while t <= length - 0.08 {
            let x = t / length
            taps.append(.init(at: t, intensity: Float(0.4 + 0.6 * x), sharpness: Float(0.35 + 0.35 * x)))
            t += 1 / (3 + 14 * x * x)
        }
        return taps
    }()

    /// Holding to end fizzles out: a crackle that comes slower, softer and duller, till there's nothing.
    static let embers: [HoldTap] = {
        let taps: [(Double, Float)] = [(0.0, 0.8), (0.10, 0.7), (0.19, 0.55), (0.31, 0.6), (0.39, 0.42), (0.54, 0.44),
                                       (0.64, 0.34), (0.84, 0.28), (0.95, 0.2), (1.20, 0.16), (1.44, 0.1)]
        return taps.map { at, strength in HoldTap(at: at, intensity: strength, sharpness: 0.6 - 0.23 * Float(at)) }
    }()

    /// Plays a hold's taps from `from` seconds in. Rising, a low hum swells beneath them.
    static func hold(_ taps: [HoldTap], from: Double, rising: Bool) {
        let left = taps.filter { $0.at >= from }
        Engine.shared.hold(left.map { Engine.tap($0.at - from, $0.intensity, $0.sharpness) },
                           hum: rising ? (Float(from / NiyyahModel.beginTime), NiyyahModel.beginTime - from) : nil)
    }
    /// The finger lifted early: it stops with it.
    static func letGo() { Engine.shared.letGo() }

    /// It lights: a heavy double hit.
    static func ignite() {
        Engine.shared.letGo()
        Engine.shared.play([Engine.tap(0, 1, 0.5), Engine.tap(0.09, 1, 0.3)])
    }

    /// The Halo signal: two taps and a swell, like a heartbeat and a breath.
    static func signal(strong: Bool = false) {
        let k: Float = strong ? 1 : 0.8
        var events = [Engine.tap(0, 0.6 * k, 0.5), Engine.tap(0.24, 0.5 * k, 0.5)]
        for (i, s) in [0.3, 0.5, 0.8, 1, 0.8, 0.5, 0.3].enumerated() {
            events.append(Engine.tap(0.62 + 0.11 * Double(i), Float(s) * k, 0.6))
        }
        Engine.shared.play(events)
    }

    // The Qibla's dial (QiblaDial says when).

    /// One mark passing: crisp and light, a little firmer the nearer the Qibla.
    static func dialClick(_ nearness: Double) {
        let k = Float(max(0, min(1, nearness)))
        Engine.shared.play([Engine.tap(0, 0.28 + 0.3 * k, 0.95 - 0.1 * k)], "click")
    }
    /// The bolt dropping home: one heavy, low clunk and the second, shorter thud of it seating.
    static func dialLock() {
        Engine.shared.play([Engine.tap(0, 1, 0.25), Engine.tap(0.075, 0.65, 0.12)], "lock")
    }
    /// Turned away: it lets go.
    static func dialRelease() { Engine.shared.play([Engine.tap(0, 0.4, 0.5)], "release") }

    /// One drop landing in the tasbih's water: firmer as the round fills.
    static func droplet(progress: Double) {
        Engine.shared.play([Engine.tap(0, Float(0.4 + 0.4 * progress), Float(0.25 + 0.3 * progress)),
                            Engine.tap(0.06, Float(0.15 + 0.1 * progress), 0.1)])
    }
    /// The liquid meeting the card's wall as you tilt: a soft, low thud, its weight with the wave.
    static func slosh(_ strength: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSlosh > 0.18 else { return }
        lastSlosh = now
        let k = Float(min(1, strength))
        Engine.shared.play([Engine.tap(0, 0.15 + 0.4 * k, 0.05), Engine.tap(0.05, 0.1 + 0.2 * k, 0.02)])
    }
    private static var lastSlosh: TimeInterval = 0
    /// The moon waxing a little: one soft, round tap.
    static func glow(progress: Double) {
        Engine.shared.play([Engine.tap(0, Float(0.3 + 0.45 * progress), 0.12)])
    }
    /// A round of tasbih full: the signal's swell, once.
    static func roundDone() {
        Engine.shared.play([0.3, 0.5, 0.8, 1, 0.8, 0.5, 0.3].enumerated().map { i, s in
            Engine.tap(0.11 * Double(i), Float(s) * 0.8, 0.55)
        })
    }

    private static var last: TimeInterval = 0
    private static func play(_ intensity: Float, _ sharpness: Float, minGap: TimeInterval = 0.025) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= minGap else { return }
        last = now
        Engine.shared.play([Engine.tap(0, intensity, sharpness)])
    }
}

/// Core Haptics where it exists, a plain impact where it doesn't.
private final class Engine {
    static let shared = Engine()
    private var engine: CHHapticEngine?
    private let fallback = UIImpactFeedbackGenerator(style: .rigid)

    private init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    static func tap(_ t: TimeInterval, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)], relativeTime: t)
    }

    private var holding: CHHapticPatternPlayer?

    /// A hold's own pattern, which can be stopped, with a hum that swells from `level` to full.
    func hold(_ taps: [CHHapticEvent], hum: (level: Float, length: Double)?) {
        letGo()
        guard let engine else { play(Array(taps.prefix(1))); return }
        var events = taps, curves: [CHHapticParameterCurve] = []
        if let hum, hum.length > 0.1 {
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: 0.5), .init(parameterID: .hapticSharpness, value: 0.1)],
                relativeTime: 0, duration: hum.length - 0.08))
            // The curve scales the whole pattern, so it starts near full and only the hum, soft by itself, is shaped by it.
            curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 0.6 + 0.4 * hum.level), .init(relativeTime: hum.length, value: 1)], relativeTime: 0))
        }
        guard let pattern = try? CHHapticPattern(events: events, parameterCurves: curves) else { return }
        try? engine.start()
        holding = try? engine.makePlayer(with: pattern)
        try? holding?.start(atTime: CHHapticTimeImmediate)
    }

    func letGo() {
        try? holding?.stop(atTime: CHHapticTimeImmediate)
        holding = nil
    }

    /// `-HaloHapticLog YES` writes each one to the log, for a simulator that can't be felt.
    private static let logs = UserDefaults.standard.bool(forKey: "HaloHapticLog")
    private static let log = Logger(subsystem: "com.weeklybuild.halo.phone", category: "haptics")

    func play(_ events: [CHHapticEvent], _ name: String = "tap") {
        if Self.logs {
            let felt = events.map { e in
                String(format: "%.3f s i%.2f s%.2f", e.relativeTime, e.eventParameters[0].value, e.eventParameters[1].value)
            }.joined(separator: " + ")
            Self.log.notice("\(name, privacy: .public): \(felt, privacy: .public)")
        }
        guard let engine, let pattern = try? CHHapticPattern(events: events, parameters: []) else {
            fallback.impactOccurred(intensity: CGFloat(events.first?.eventParameters.first?.value ?? 0.6))
            return
        }
        try? engine.start()
        try? engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
    }
}
