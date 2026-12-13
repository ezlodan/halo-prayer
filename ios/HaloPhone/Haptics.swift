import CoreHaptics
import UIKit

/// Every haptic the app plays, by name. Soft and short, like the Mac's trackpad detents.
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notice = UINotificationFeedbackGenerator()

    /// A tab, a toggle, a step on a dial.
    static func detent() { selection.selectionChanged() }
    /// A sunnah prayer ticked.
    static func tick() { rigid.impactOccurred(intensity: 0.7) }
    static func untick() { soft.impactOccurred(intensity: 0.5) }
    /// The madhab flipping.
    static func flip() { light.impactOccurred(intensity: 0.8) }
    static func confirm() { notice.notificationOccurred(.success) }
    /// A prayer time arriving while the app is open.
    static func arrival() { Pattern.shared.play(Pattern.arrival) }

    /// One droplet landing: a little firmer as the round fills, and softer drops otherwise.
    static func droplet(progress: Double) {
        Pattern.shared.play(Pattern.drop(intensity: 0.45 + 0.35 * progress, sharpness: 0.25 + 0.3 * progress))
    }
    /// A round of tasbih complete: a swell and two taps.
    static func roundDone() { Pattern.shared.play(Pattern.swell) }

    // MARK: Hold to begin

    /// A continuous hum that rises while a finger holds, for the Niyyah's hold-to-begin.
    static func beginHold() { Pattern.shared.startHold() }
    static func updateHold(_ progress: Double) { Pattern.shared.updateHold(progress) }
    static func endHold(completed: Bool) {
        Pattern.shared.stopHold()
        if completed { Pattern.shared.play(Pattern.begin) }
    }
}

/// Core Haptics where it exists, quietly nothing where it doesn't.
private final class Pattern {
    static let shared = Pattern()
    private var engine: CHHapticEngine?
    private var hold: CHHapticAdvancedPatternPlayer?

    private init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    func play(_ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) {
        guard let engine, let pattern = try? CHHapticPattern(events: events, parameterCurves: curves) else { return }
        try? engine.start()
        try? engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
    }

    private static func tap(_ t: TimeInterval, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)], relativeTime: t)
    }

    static func drop(intensity: Double, sharpness: Double) -> [CHHapticEvent] {
        [tap(0, Float(intensity), Float(sharpness)), tap(0.06, Float(intensity * 0.3), 0.1)]
    }

    static let swell: [CHHapticEvent] = [
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 0.5), .init(parameterID: .hapticSharpness, value: 0.1)],
                      relativeTime: 0, duration: 0.35),
        tap(0.38, 0.8, 0.4), tap(0.52, 0.5, 0.3),
    ]

    static let arrival: [CHHapticEvent] = [tap(0, 0.6, 0.3), tap(0.18, 0.4, 0.2), tap(0.36, 0.25, 0.1)]

    static let begin: [CHHapticEvent] = [tap(0, 1, 0.5), tap(0.12, 0.4, 0.2)]

    func startHold() {
        guard let engine else { return }
        let hum = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 1), .init(parameterID: .hapticSharpness, value: 0.15)],
                                relativeTime: 0, duration: 30)
        guard let pattern = try? CHHapticPattern(events: [hum], parameters: []) else { return }
        try? engine.start()
        hold = try? engine.makeAdvancedPlayer(with: pattern)
        updateHold(0)
        try? hold?.start(atTime: CHHapticTimeImmediate)
    }

    func updateHold(_ p: Double) {
        let i = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: Float(0.08 + 0.55 * p * p), relativeTime: 0)
        let s = CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: Float(0.05 + 0.35 * p), relativeTime: 0)
        try? hold?.sendParameters([i, s], atTime: CHHapticTimeImmediate)
    }

    func stopHold() {
        try? hold?.stop(atTime: CHHapticTimeImmediate)
        hold = nil
    }
}
