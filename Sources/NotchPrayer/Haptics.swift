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

/// The intro's own haptics, in time with the choir. Every tap is firm, about 30% under the
/// strongest the trackpad makes, and each stays a tap of its own: closer together than about 50 ms they blur into a
/// buzz, so nothing here comes near that except the two hits of an accent.
@MainActor
enum IntroHaptics {
    private static let queue = DispatchQueue(label: "intro.haptics", qos: .userInteractive)
    /// No sweep tap before this, so each accent stands alone.
    private static var quietUntil: TimeInterval = 0

    /// Set by `--haptic-test` to print what fires, and at what system uptime.
    static var log: (@Sendable (TimeInterval, String) -> Void)?

    /// One tap of the sweep.
    static func tick() {
        guard ProcessInfo.processInfo.systemUptime >= quietUntil else { return }
        tap("sweep", fallback: .generic)
    }

    /// The sun clearing the skyline, or setting behind it: a double tap.
    static func horizon() { tap("horizon", count: 2, spacing: 0.04, fallback: .levelChange, quiet: 0.14) }

    /// The sky landing on now: a wider double tap, so it feels heavier still.
    static func land() { tap("landing", count: 2, spacing: 0.055, fallback: .levelChange, quiet: 0.2) }

    /// The setup card settling.
    static func card() { tap("card", 4, strength: 0.7, length: 1, fallback: .alignment) }

    /// Strength isn't linear near the top: 2 is clamped to amplitude 70, and 1 plays 48.
    /// Fires off the main thread, so drawing the intro can't delay it.
    private static func tap(_ name: String, _ waveform: Int32 = 6, strength: Float = 1, length: Float = 2,
                            count: Int = 1, spacing: TimeInterval = 0, fallback: NSHapticFeedbackManager.FeedbackPattern,
                            quiet: TimeInterval = 0) {
        let first = ProcessInfo.processInfo.systemUptime
        quietUntil = max(quietUntil, first + quiet)
        let log = log
        queue.async {
            for i in 0..<count {
                let wait = first + spacing * Double(i) - ProcessInfo.processInfo.systemUptime
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                let at = ProcessInfo.processInfo.systemUptime
                let fired = TrackpadActuator.shared.fire(waveform, strength: strength, length: length)
                log?(at, "\(name) \(i + 1)/\(count): " + (fired ? "id \(waveform), strength \(strength)" : "public API fallback"))
                guard !fired else { continue }
                DispatchQueue.main.async {
                    NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
                }
                return
            }
        }
    }
}
