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
    @discardableResult
    func fire(_ waveform: Int32) -> Bool {
        guard let actuator, let actuate else { return false }
        return actuate(actuator, waveform, 0, 0, 0) == 0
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

    /// One tooth of the intro's dial: the strongest click at speed, a firm one where it is
    /// slow, never weak; at most one every 30 ms.
    static func sweepTick(speed: Double) { play(speed > 0.6 ? 6 : 5, fallback: .generic, minGap: 0.03) }

    /// The intro's sun clearing the skyline, or setting behind it: a strong click with a
    /// firm echo.
    static func pulse() {
        play(6, fallback: .levelChange, minGap: 0)
        later(0.055, 5, .alignment)
    }

    /// The intro's sweep landing on now: heavy, with a short echo.
    static func land() {
        play(6, fallback: .levelChange, minGap: 0)
        later(0.09, 6, .levelChange)
    }

    static func flip() { play(4, fallback: .alignment) }
    static func open() { play(3, fallback: .alignment) }
    static func confirm() {
        play(6, fallback: .levelChange, minGap: 0)
        later(0.1, 3, .generic)
    }
}
