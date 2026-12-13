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

/// The intro's own haptics, as heavy as the trackpad goes: every actuation is the strongest
/// waveform at full strength. Bursts are timed on their own queue so drawing the intro can't
/// smear them, and a new one never starts until `minGap` after the last actuation, so they
/// never overlap or pile up.
@MainActor
enum IntroHaptics {
    private nonisolated static let waveform: Int32 = 6
    private nonisolated static let strength: Float = 2
    private nonisolated static let length: Float = 2

    private static let minGap: TimeInterval = 0.03
    private static let queue = DispatchQueue(label: "intro.haptics", qos: .userInteractive)
    /// When the latest burst's final actuation is due.
    private static var last: TimeInterval = 0

    /// Set by `--haptic-test` to print what fires, and at what system uptime.
    static var log: (@Sendable (TimeInterval, String) -> Void)?

    /// The hum underneath. Thumps silence it while they play.
    static let hum = IntroHum()

    static func startHum(zero: TimeInterval, end: Double, note: @escaping @Sendable (Double) -> IntroHum.Note?) {
        let log = log
        hum.start(zero: zero, end: end, note: note, log: log) { stats in
            log?(ProcessInfo.processInfo.systemUptime, "hum done: " + stats.summary)
        }
    }

    /// One tooth of the dial. While the hum runs it's a stronger click within it.
    /// Otherwise, where the teeth are at least 60 ms apart, a second actuation
    /// 10 ms later deepens it. Dropped if it comes too soon after the last.
    static func tick(gap: TimeInterval) {
        guard ProcessInfo.processInfo.systemUptime - last >= minGap else { return }
        if hum.isRunning {
            last = ProcessInfo.processInfo.systemUptime
            hum.accent()
            return
        }
        burst("tick", count: gap >= 0.06 ? 2 : 1, spacing: 0.010)
    }

    /// The sun clearing the skyline, or setting behind it: a deep thump.
    static func pulse() { burst("pulse", count: 3, spacing: 0.015) }

    /// The sweep landing on now: the same thump, slightly wider.
    static func land() { burst("land", count: 3, spacing: 0.018) }

    /// `count` actuations, starting now or as soon as the last burst is clear.
    private static func burst(_ name: String, count: Int, spacing: TimeInterval) {
        let clear = hum.makeWay()
        let first = max(ProcessInfo.processInfo.systemUptime, last + minGap, clear)
        last = first + spacing * Double(count - 1)
        hum.resume(after: last)
        let log = log
        queue.async {
            for i in 0..<count {
                let wait = first + spacing * Double(i) - ProcessInfo.processInfo.systemUptime
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                let at = ProcessInfo.processInfo.systemUptime
                let fired = TrackpadActuator.shared.fire(waveform, strength: strength, length: length)
                if let log {
                    log(at, "\(name) \(i + 1)/\(count)  "
                        + (fired ? "id \(waveform), strength \(strength), length \(length)" : "public API fallback"))
                }
                if !fired {
                    DispatchQueue.main.async {
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    }
                    return
                }
            }
        }
    }
}
