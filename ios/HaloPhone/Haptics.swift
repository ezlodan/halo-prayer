import CoreHaptics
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

    /// The Niyyah's hold: taps that gather and grow with it (id 4 under 35%, id 6 above).
    static func gather(_ level: Double) {
        play(Float(min(1, 0.25 + level)), level < 0.35 ? 0.5 : 0.6, minGap: 0.03)
    }
    /// The hold catching: one full, round hit.
    static func complete() {
        Engine.shared.play([Engine.tap(0, 1, 0.45), Engine.tap(0.05, 0.6, 0.2)])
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

    /// Finding the Qibla, as Find My finds an item: one pulse, heavier and sharper the closer you face.
    static func qibla(_ closeness: Double) {
        let c = Float(max(0, min(1, closeness)))
        Engine.shared.play([Engine.tap(0, 0.25 + 0.75 * c * c, 0.2 + 0.6 * c)])
    }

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
    /// A tree or the wheat growing a little: a soft rustle, two light taps.
    static func rustle(progress: Double) {
        Engine.shared.play([Engine.tap(0, Float(0.3 + 0.3 * progress), 0.15),
                            Engine.tap(0.045, Float(0.18 + 0.2 * progress), 0.2)])
    }
    /// The moon waxing a little, or an ember catching: one soft, round tap.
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

    func play(_ events: [CHHapticEvent]) {
        guard let engine, let pattern = try? CHHapticPattern(events: events, parameters: []) else {
            fallback.impactOccurred(intensity: CGFloat(events.first?.eventParameters.first?.value ?? 0.6))
            return
        }
        try? engine.start()
        try? engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
    }
}
