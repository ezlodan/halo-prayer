import Darwin
import Foundation

/// The intro's hum, made by the trackpad alone: clicks fired fast enough to run together into
/// a low buzz whose pitch is their rate. It runs on its own real-time thread.
///
/// What the trackpad takes, measured on a 2024 MacBook Pro: light clicks (ids 1 and 3) up to
/// about 250 a second, medium (4) about 160, strong (6) at its plain strength about 120. Past
/// that they queue up and lag. Strong clicks at full strength jam the driver for a second or
/// more from somewhere above 90 a second, and
/// even one just after a hum click can. So the hum never uses those, and leaves a gap on both
/// sides of a thump.
final class IntroHum: @unchecked Sendable {
    /// One moment of the hum: how many clicks a second, and which one.
    struct Note: Sendable {
        var rate: Double
        var waveform: Int32
    }

    struct Stats: Sendable {
        var fired = 0, refused = 0
        /// Longest the driver held up a click, and the latest one fired, in seconds.
        var slowest = 0.0, latest = 0.0
        var jammed = false
        var summary: String {
            String(format: "%d clicks, %d refused, slowest call %.1f ms, latest %.1f ms%@",
                   fired, refused, slowest * 1000, latest * 1000, jammed ? ", STOPPED EARLY (driver jammed)" : "")
        }
    }

    private let lock = NSLock()
    private var running = false
    private var quietUntil: TimeInterval = 0
    private var accented = false
    private var lastClick: TimeInterval = 0

    var isRunning: Bool { lock.withLock { running } }

    /// Hums from `zero` (system uptime) until `end` seconds later. `note` gives the hum at each
    /// moment, or nil for silence.
    func start(zero: TimeInterval, end: Double, note: @escaping @Sendable (Double) -> Note?,
               log: (@Sendable (TimeInterval, String) -> Void)? = nil,
               done: (@Sendable (Stats) -> Void)? = nil) {
        guard TrackpadActuator.shared.isAvailable else { done?(Stats()); return }
        lock.withLock { running = true; quietUntil = 0; accented = false; lastClick = 0 }
        let thread = Thread { [self] in
            Self.makeRealTime()
            let stats = run(zero: zero, end: end, note: note, log: log)
            lock.withLock { running = false }
            done?(stats)
        }
        thread.name = "intro.hum"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { lock.withLock { running = false } }

    /// Makes the next click a strong one, felt as a tooth of the dial while the hum is light.
    func accent() { lock.withLock { accented = true } }

    /// Silences the hum for a thump, and returns the earliest time the thump is safe to fire.
    /// Follow with `resume(after:)`.
    func makeWay() -> TimeInterval {
        lock.withLock { quietUntil = .infinity; return lastClick + 0.03 }
    }

    /// Lets the hum back in once the thump ending at `time` has cleared the trackpad.
    func resume(after time: TimeInterval) { lock.withLock { quietUntil = time + 0.04 } }

    private func run(zero: TimeInterval, end: Double, note: (Double) -> Note?,
                     log: (@Sendable (TimeInterval, String) -> Void)?) -> Stats {
        var stats = Stats()
        var due = max(zero, ProcessInfo.processInfo.systemUptime)
        var lastLogged = -1.0
        while due - zero < end {
            Self.wait(until: due)
            guard isRunning else { break }
            guard let n = note(due - zero) else { due += 0.005; continue }
            let at = ProcessInfo.processInfo.systemUptime
            let (quiet, accent) = lock.withLock { () -> (Bool, Bool) in
                if at < quietUntil { return (true, false) }
                defer { accented = false }
                lastClick = at
                return (false, accented)
            }
            if !quiet {
                let ok = TrackpadActuator.shared.fire(accent ? 6 : n.waveform)
                let took = ProcessInfo.processInfo.systemUptime - at
                stats.fired += 1
                if !ok { stats.refused += 1 }
                stats.slowest = max(stats.slowest, took)
                stats.latest = max(stats.latest, at - due)
                if accent { log?(at, "tick within the hum") }
                if abs(n.rate - lastLogged) >= 10 {
                    lastLogged = n.rate
                    log?(at, String(format: "hum at %.0f Hz, id %d", n.rate, n.waveform))
                }
                // A refusal or a long stall means the driver is backing up: give it up rather
                // than hold the trackpad away from the thumps.
                if !ok || took > 0.06 { stats.jammed = true; break }
            }
            due += 1 / n.rate
            // Never try to catch up after a late click; that's what backs the driver up.
            due = max(due, ProcessInfo.processInfo.systemUptime)
        }
        return stats
    }

    /// Asleep until just before `time`, then spinning for the last few tenths of a millisecond.
    private static func wait(until time: TimeInterval) {
        let left = time - ProcessInfo.processInfo.systemUptime - 0.0003
        if left > 0 {
            mach_wait_until(mach_absolute_time() + UInt64(left * 1e9 * ticksPerNanosecond))
        }
        while ProcessInfo.processInfo.systemUptime < time {}
    }

    private static let ticksPerNanosecond: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.denom) / Double(base.numer)
    }()

    /// Asks the scheduler to wake this thread on time even while the window is drawing.
    private static func makeRealTime() {
        let ms = 1e6 * ticksPerNanosecond
        var policy = thread_time_constraint_policy_data_t(
            period: UInt32(8 * ms), computation: UInt32(1 * ms), constraint: UInt32(2 * ms), preemptible: 1)
        let count = MemoryLayout<thread_time_constraint_policy_data_t>.size / MemoryLayout<integer_t>.size
        let thread = mach_thread_self()
        withUnsafeMutablePointer(to: &policy) {
            $0.withMemoryRebound(to: integer_t.self, capacity: count) {
                _ = thread_policy_set(thread, thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), $0,
                                      mach_msg_type_number_t(count))
            }
        }
        mach_port_deallocate(mach_task_self_, thread)
    }

    // MARK: Test

    /// `--buzz-test`: a ladder of steady rates, each printed as it plays.
    static func ladder() async {
        let steps: [(String, Int32, [Double])] = [
            ("strong", 6, [30, 45, 60, 75, 90, 110]),
            ("medium", 4, [90, 120, 140, 160]),
            ("light", 3, [160, 200, 250]),
        ]
        var number = 0
        for (name, waveform, rates) in steps {
            for rate in rates {
                number += 1
                print(String(format: "%2d. %@ clicks, %.0f Hz", number, name, rate))
                let stats = await play(seconds: 0.9) { _ in Note(rate: rate, waveform: waveform) }
                print("      \(stats.summary)")
                try? await Task.sleep(for: .milliseconds(stats.jammed ? 2500 : 450))
            }
        }
        number += 1
        print(String(format: "%2d. strong clicks, 90 Hz with a shimmer", number))
        print("      \(await play(seconds: 1.5, note: { Note(rate: shimmer(90, at: $0), waveform: 6) }).summary)")
    }

    static func play(seconds: Double, note: @escaping @Sendable (Double) -> Note?) async -> Stats {
        await withCheckedContinuation { c in
            IntroHum().start(zero: ProcessInfo.processInfo.systemUptime, end: seconds, note: note, done: { c.resume(returning: $0) })
        }
    }

    /// A slow waver in the rate, the nearest one trackpad gets to several voices at once. (Two
    /// overlapping trains would collide and jam it.)
    static func shimmer(_ rate: Double, at t: Double) -> Double {
        rate * (1 + 0.035 * sin(2 * .pi * 5.5 * t) + 0.02 * sin(2 * .pi * 3.7 * t))
    }
}
