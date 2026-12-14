import AppKit
import Darwin
import os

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
    private var connect: (() -> UnsafeMutableRawPointer?)?
    private var lastConnect: TimeInterval = 0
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

        connect = {
            guard let device = unsafeBitCast(c, to: CreateDefault.self)() else { return nil }
            var id: UInt64 = 0
            guard unsafeBitCast(g, to: GetDeviceID.self)(device, &id) == 0, id != 0,
                  let act = unsafeBitCast(f, to: CreateFromID.self)(id),
                  unsafeBitCast(o, to: Open.self)(act) == 0 else { return nil }
            return act
        }
        actuate = unsafeBitCast(a, to: Actuate.self)
        actuator = connect?()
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
        lock.lock()
        defer { lock.unlock() }
        guard let actuate else { return false }
        if let actuator, actuate(actuator, waveform, 0, strength, length) == 0 { return true }
        // Hibernation leaves the connection dead while still calling itself open, so a tap that
        // fails connects afresh: at most once a second, as there may be no trackpad to find.
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastConnect > 1, let fresh = connect?() else { return false }
        lastConnect = now
        actuator = fresh
        let ok = actuate(fresh, waveform, 0, strength, length) == 0
        HapticLog.note("trackpad", ok ? "reconnected" : "reconnected, but the tap failed")
        return ok
    }
}

/// Every haptic the app plays, by name: `log show --predicate 'category == "haptics"'`.
enum HapticLog {
    private static let log = Logger(subsystem: "com.weeklybuild.notchprayer", category: "haptics")
    /// The intro's time zero (system uptime) while it is on screen.
    nonisolated(unsafe) static var zero: TimeInterval?

    static func note(_ name: String, _ detail: String) {
        let t = zero.map { String(format: "%.3f s ", ProcessInfo.processInfo.systemUptime - $0) } ?? ""
        log.log("\(t, privacy: .public)\(name, privacy: .public): \(detail, privacy: .public)")
    }
}

/// Trackpad haptics vocabulary for the app.
@MainActor
enum Haptics {
    private static var last: TimeInterval = 0
    /// While the setup window is up, and as it hands over to the notch, only the intro taps.
    static var isMuted = false

    private static func play(_ waveform: Int32, fallback: NSHapticFeedbackManager.FeedbackPattern,
                             minGap: TimeInterval = 0.025, from source: String = #function) {
        guard !isMuted else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= minGap else { return }
        last = now
        HapticLog.note("notch \(source)", "id \(waveform)")
        if !TrackpadActuator.shared.fire(waveform) {
            NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
        }
    }

    private static func later(_ delay: TimeInterval, _ waveform: Int32, _ fallback: NSHapticFeedbackManager.FeedbackPattern,
                              from source: String = #function) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated { play(waveform, fallback: fallback, minGap: 0, from: source + " echo") }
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

    /// One of a press-and-hold's taps: how many seconds into the hold, and how hard.
    struct HoldTap { let at: Double; let waveform: Int32; let strength, length: Float }

    /// Holding to begin builds: already felt at the start, the trackpad's hardest tap by the end.
    /// Slow for a long while, then quickening, 3 a second up to 17 (the fastest that still lands
    /// as separate taps), with a held breath before it lights.
    static let kindling: [HoldTap] = {
        let length = NiyyahModel.beginTime
        var taps: [HoldTap] = [], t = 0.15
        while t <= length - 0.08 {
            let x = t / length
            taps.append(.init(at: t, waveform: 6, strength: Float(0.8 + 1.2 * x), length: Float(1 + x)))
            t += 1 / (3 + 14 * x * x)
        }
        return taps
    }()

    /// Holding to end fizzles out: a few firm cracks, then embers, uneven, fainter and further apart.
    static let embers: [HoldTap] = [
        .init(at: 0.10, waveform: 6, strength: 1.4, length: 1), .init(at: 0.19, waveform: 6, strength: 1.1, length: 1),
        .init(at: 0.31, waveform: 6, strength: 1.2, length: 1), .init(at: 0.39, waveform: 6, strength: 0.75, length: 1),
        .init(at: 0.54, waveform: 6, strength: 0.8, length: 1), .init(at: 0.64, waveform: 4, strength: 0.7, length: 1),
        .init(at: 0.84, waveform: 4, strength: 0.6, length: 1), .init(at: 0.95, waveform: 4, strength: 0.4, length: 1),
        .init(at: 1.20, waveform: 4, strength: 0.3, length: 1), .init(at: 1.46, waveform: 3, strength: 0.25, length: 1),
    ]

    static func play(_ tap: HoldTap) { hold(String(format: "%.2f s", tap.at), tap) }

    /// It lights: a heavy double hit. (Ending has none; its last ember is the end.)
    static func ignite() {
        let hit = HoldTap(at: 0, waveform: 6, strength: 2, length: 2)
        hold("lit", hit, .levelChange)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            MainActor.assumeIsolated { hold("lit echo", hit, .levelChange) }
        }
    }

    private static func hold(_ name: String, _ tap: HoldTap, _ fallback: NSHapticFeedbackManager.FeedbackPattern = .generic) {
        guard !isMuted else { return }
        let fired = TrackpadActuator.shared.fire(tap.waveform, strength: tap.strength, length: tap.length)
        HapticLog.note("niyyah hold", "\(name), " + (fired ? "id \(tap.waveform), strength \(tap.strength)" : "public API fallback"))
        if !fired { NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now) }
    }

    static func flip() { play(4, fallback: .alignment) }
    static func open() { play(3, fallback: .alignment) }
    /// A prayer begins and the notch opens for it.
    static func arrive() { play(5, fallback: .levelChange) }

    static func confirm() {
        play(6, fallback: .levelChange, minGap: 0)
        later(0.1, 3, .generic)
    }
}

/// The intro's one haptic: the click of a dial, always the same.
@MainActor
enum IntroHaptics {
    private static let queue = DispatchQueue(label: "intro.haptics", qos: .userInteractive)

    /// Set by `--haptic-test` to print what fires, and at what system uptime.
    static var log: (@Sendable (TimeInterval, String) -> Void)?

    /// Short and crisp, about 30% under the strongest the trackpad makes (strength 2 is clamped
    /// to amplitude 70; 1 plays 48). Fires off the main thread, so drawing can't delay it.
    static func click(_ n: Int) {
        let log = log
        queue.async {
            let at = ProcessInfo.processInfo.systemUptime
            let fired = TrackpadActuator.shared.fire(6, strength: 1, length: 1)
            HapticLog.note("intro click \(n)", fired ? "id 6, strength 1" : "public API fallback")
            log?(at, "click \(n)")
            guard !fired else { return }
            DispatchQueue.main.async {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
    }
}
