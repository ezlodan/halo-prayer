import AppKit
import Darwin

/// Direct access to the Force Touch trackpad's actuator through the private
/// MultitouchSupport framework. This gives much stronger, crisper clicks than the
/// three public NSHapticFeedbackManager patterns. Loaded at runtime; if anything is
/// missing we silently fall back to the public API.
final class TrackpadActuator {
    nonisolated(unsafe) static let shared = TrackpadActuator()

    private typealias CreateDefault = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias GetDeviceID = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias CreateFromID = @convention(c) (UInt64) -> UnsafeMutableRawPointer?
    private typealias Open = @convention(c) (UnsafeMutableRawPointer?) -> Int32
    private typealias Actuate = @convention(c) (UnsafeMutableRawPointer?, Int32, UInt32, Float, Float) -> Int32

    private var actuator: UnsafeMutableRawPointer?
    private var actuate: Actuate?
    /// The intro fires from its own queue, everything else from the main thread.
    private let lock = NSLock()

    private init() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let h = dlopen(path, RTLD_NOW),
              let c = dlsym(h, "MTDeviceCreateDefault"),
              let g = dlsym(h, "MTDeviceGetDeviceID"),
              let f = dlsym(h, "MTActuatorCreateFromDeviceID"),
              let o = dlsym(h, "MTActuatorOpen"),
              let a = dlsym(h, "MTActuatorActuate") else { return }

        guard let device = unsafeBitCast(c, to: CreateDefault.self)() else { return }
        var id: UInt64 = 0
        guard unsafeBitCast(g, to: GetDeviceID.self)(device, &id) == 0, id != 0,
              let act = unsafeBitCast(f, to: CreateFromID.self)(id),
              unsafeBitCast(o, to: Open.self)(act) == 0 else { return }
        actuator = act
        actuate = unsafeBitCast(a, to: Actuate.self)
    }

    var isAvailable: Bool { actuator != nil }

    /// Known waveform ids: 1 tiny, 3 weak, 4 medium, 5 firm, 6 strong.
    ///
    /// `strength` scales the waveform's amplitude and tones, `length` its duration. Both top
    /// out at 2, where the framework clamps to the trackpad's own ceiling; 0 plays the
    /// waveform's plain, toneless default (id 6: amplitude 48 for 6 ms, against 70 for 8 ms
    /// at full strength).
    @discardableResult
    func fire(_ waveform: Int32, strength: Float = 0, length: Float = 0) -> Bool {
        guard let actuator, let actuate else { return false }
        lock.lock()
        defer { lock.unlock() }
        return actuate(actuator, waveform, 0, strength, length) == 0
    }
}

/// Trackpad haptics vocabulary for the app.
@MainActor
enum Haptics {
    private static var last: TimeInterval = 0

    private static func play(_ waveform: Int32, fallback: NSHapticFeedbackManager.FeedbackPattern,
                             minGap: TimeInterval = 0.025) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= minGap else { return }
        last = now
        if !TrackpadActuator.shared.fire(waveform) {
            NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
        }
    }

    private static func later(_ delay: TimeInterval, _ waveform: Int32, _ fallback: NSHapticFeedbackManager.FeedbackPattern) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated { play(waveform, fallback: fallback, minGap: 0) }
        }
    }

    /// Detent while dragging the sun, every half hour of the day: firm but short.
    static func tick() { play(4, fallback: .generic, minGap: 0.045) }

    /// Picking the sun up.
    static func grab() { play(5, fallback: .alignment, minGap: 0) }

    /// Landing on a prayer, sunrise, midnight or the last third: one solid click.
    static func snap() { play(6, fallback: .levelChange, minGap: 0.06) }

    /// The sun crossing the horizon and becoming the moon (or back): a click and an echo.
    static func horizon() {
        play(6, fallback: .levelChange, minGap: 0)
        later(0.11, 4, .alignment)
    }

    static func flip() { play(4, fallback: .alignment) }
    static func open() { play(3, fallback: .alignment) }
    static func confirm() {
        play(6, fallback: .levelChange, minGap: 0)
        later(0.1, 3, .generic)
    }
}

/// The intro's own haptics: a few single taps that accompany the choir. Never a train: each
/// moment is one actuation, and light taps stay clear of the accents.
@MainActor
enum IntroHaptics {
    private static let queue = DispatchQueue(label: "intro.haptics", qos: .userInteractive)
    private static var last: TimeInterval = 0
    /// No light tap before this, so each accent stands alone.
    private static var quietUntil: TimeInterval = 0

    /// Set by `--haptic-test` to print what fires, and at what system uptime.
    static var log: (@Sendable (TimeInterval, String) -> Void)?

    /// An hour of the day going by: light while the sun is slow, medium at its fastest.
    static func tick(speed: Double) {
        guard ProcessInfo.processInfo.systemUptime >= quietUntil else { return }
        tap("hour", speed > 0.5 ? 4 : 3, fallback: .alignment)
    }

    /// The sun clearing the skyline, or setting behind it, as the chord changes: one firm tap.
    static func pulse() { tap("chord", 5, fallback: .generic, quiet: 0.15) }

    /// The sky landing on now, with the bell: one deep tap, the heaviest of the intro.
    static func land() { tap("landing", 6, strength: 1, fallback: .levelChange, quiet: 0.2) }

    /// The setup card settling.
    static func card() { tap("card", 3, fallback: .alignment) }

    /// Fires off the main thread, so drawing the intro can't delay it.
    private static func tap(_ name: String, _ waveform: Int32, strength: Float = 0,
                            fallback: NSHapticFeedbackManager.FeedbackPattern, quiet: TimeInterval = 0) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= 0.03 else { return }
        last = now
        quietUntil = now + quiet
        let log = log
        queue.async {
            let at = ProcessInfo.processInfo.systemUptime
            let fired = TrackpadActuator.shared.fire(waveform, strength: strength, length: strength)
            log?(at, "\(name): " + (fired ? "id \(waveform), strength \(strength)" : "public API fallback"))
            guard !fired else { return }
            DispatchQueue.main.async {
                NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
            }
        }
    }
}
