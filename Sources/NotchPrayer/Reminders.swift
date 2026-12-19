import AppKit

/// Halo's own signal: two soft taps and a longer swell, like a heartbeat and a breath. Played on
/// the trackpad, and quietly by the same voices as the intro's choir, so it also reaches you with
/// your hands elsewhere.
enum HaloSignal {
    case prayer(strong: Bool)
    /// The end of a niyyah: the same shape, lower and warmer.
    case niyyah

    private static let queue = DispatchQueue(label: "halo.signal", qos: .userInteractive)
    private static let sound = IntroSound()
    /// Seconds from one round of the pattern to the next.
    private static let round = 1.9

    private var rounds: Int { if case .prayer(strong: true) = self { 2 } else { 1 } }
    private var force: Float { if case .prayer(strong: false) = self { 0.8 } else { 1 } }

    /// The sound's loudness over time: the taps at 0 and 0.24 s, then the swell, highest at 0.95 s.
    @Sendable private static func shape(_ t: Double) -> Double {
        func hit(_ at: Double, _ level: Double) -> Double {
            t < at ? 0 : level * min(1, (t - at) / 0.025) * exp(-(t - at) / 0.07)
        }
        let swell = t < 0.95 ? Beat.ease(t, 0.5, 0.95) : 1 - Beat.ease(t, 0.95, 1.75)
        return max(hit(0, 0.55), hit(0.24, 0.45), swell)
    }

    /// The trackpad's version: two taps, then seven that rise and fall, spaced so that each stays
    /// a tap and the run never turns into a buzz.
    private static let taps: [(at: Double, waveform: Int32, strength: Float)] =
        [(0, 4, 0.6), (0.24, 4, 0.5)]
        + zip(0..., [Float(0.3), 0.5, 0.8, 1, 0.8, 0.5, 0.3]).map { (0.62 + 0.11 * Double($0), 6, $1) }

    func play() {
        let rounds = rounds, force = force
        let score: IntroSound.Score
        if case .niyyah = self {
            score = .init(length: Self.round, chord: [43, 50, 55, 59], loudness: -20, level: Self.shape)
        } else {
            score = .init(length: Self.round * Double(rounds), loudness: rounds > 1 ? -19 : -22) {
                Self.shape($0.truncatingRemainder(dividingBy: Self.round))
            }
        }
        HapticLog.note("halo signal \(self)", "starts")
        Task {
            // Sound Effects off: the same pattern on the trackpad alone.
            if IntroSound.isOn { await Self.sound.prepare(score) }
            let zero = ProcessInfo.processInfo.systemUptime + 0.1
            if IntroSound.isOn { Self.sound.play(zero: zero) }
            for r in 0..<rounds {
                for tap in Self.taps {
                    let due = zero + Self.round * Double(r) + tap.at - ProcessInfo.processInfo.systemUptime
                    Self.queue.asyncAfter(deadline: .now() + max(0, due)) {
                        if !TrackpadActuator.shared.fire(tap.waveform, strength: tap.strength * force, length: 1), tap.at < 0.7 {
                            DispatchQueue.main.async {
                                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                            }
                        }
                    }
                }
            }
        }
    }

    /// `--reminder-test`: the three signals, one after the other.
    static func test() async {
        for signal in [HaloSignal.prayer(strong: false), .prayer(strong: true), .niyyah] {
            print(signal); signal.play()
            try? await Task.sleep(for: .seconds(5))
        }
    }
}

/// Signals ten minutes before the current prayer's time ends, and again, twice, at five.
@MainActor
final class Reminders {
    private static let key = "reminders.on"
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    private var sent: Set<String> = []

    /// Marks are passed, never looked up, so one that went by before the app started (or while
    /// the Mac slept) stays silent.
    func tick(from previous: Date, to now: Date, window: PrayerWindow?) {
        guard Self.isOn, let window, window.kind.isPrayer, !window.isWaiting else { return }
        for minutes in [10, 5] {
            let mark = window.end.addingTimeInterval(Double(-minutes) * 60)
            guard previous < mark, mark <= now, now.timeIntervalSince(mark) < 30 else { continue }
            let id = "\(window.kind.rawValue) \(Calendar.current.startOfDay(for: window.start)) \(minutes)"
            guard sent.insert(id).inserted, !Haptics.isMuted else { continue }
            HapticLog.note("reminder", "\(window.kind.title) ends in \(minutes) min")
            HaloSignal.prayer(strong: minutes == 5).play()
        }
    }
}
