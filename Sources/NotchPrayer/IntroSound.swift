import AVFoundation
import AppKit
import os
#if canImport(HaloCatch)
import HaloCatch
#endif

/// The intro's choir: one soft "aah" chord whose loudness and brightness follow the sun. It is
/// handed that curve (`IntroDay.voice`) and has no timings of its own. Made entirely from
/// oscillators and filters, rendered once, reverb included, on a background queue.
///
/// Turn it off with the `introSound` user default (default true).
final class IntroSound: @unchecked Sendable {
    static let shared = IntroSound()

    /// Menu: "Sound Effects". Covers the intro's choir and the reminder signal; haptics stay.
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: "introSound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "introSound") }
    }

    /// What to sing: the curve to follow, in seconds since the intro began.
    struct Score: Sendable {
        var length: Double
        /// The curve's landmarks, for checking the sound against: where it leaves silence, is at
        /// its highest, and starts its last fade.
        var rise = 0.0, peak = 0.0, fade = 0.0
        /// D major, open and low (MIDI notes).
        var chord: [Double] = [50, 57, 62, 66, 69]
        /// The loudest moment, in dBFS.
        var loudness = -14.0
        /// 0 silent, 1 loudest and brightest.
        var level: @Sendable (Double) -> Double
    }

    /// `log show --predicate 'subsystem == "com.weeklybuild.notchprayer"'` tells how it went.
    private static let logger = Logger(subsystem: "com.weeklybuild.notchprayer", category: "intro")
    private static func note(_ text: String, _ log: (@Sendable (String) -> Void)?) {
        logger.notice("\(text, privacy: .public)")
        log?(text)
    }

    private static let rate: Double = 44_100
    private static let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!

    // MARK: Staying quiet when the Mac can't play

    /// While the Mac is going to sleep, asleep, or just waking, there's no audio output to play
    /// into, and starting a sound then used to crash Halo. Sounds are simply skipped.
    private static let quiet = OSAllocatedUnfairLock(initialState: (asleep: false, until: 0.0))
    private static var isQuiet: Bool {
        quiet.withLock { $0.asleep || ProcessInfo.processInfo.systemUptime < $0.until }
    }
    private static let watching: Void = {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { _ in IntroSound.quiet.withLock { $0.asleep = true } }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { _ in
                IntroSound.quiet.withLock { $0.asleep = false; $0.until = ProcessInfo.processInfo.systemUptime + 3 }
            }
        }
    }()

    init() {
        _ = Self.watching
        // A new output device (headphones in or out, a display's speakers) stops the engine:
        // let go of it, and the next sound starts afresh.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.generation += 1; self.release() }
        }
    }

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "intro.sound", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var wired = false
    private var buffer: AVAudioPCMBuffer?
    /// Bumped by every play and stop, so an old play's clean-up can't cut off a newer one.
    private var generation = 0
    /// The second of the sound that the current play began at.
    private var playedFrom = 0.0

    // MARK: Playing

    /// Renders the sound and starts the audio device, so that `play` can be exact. The intro
    /// waits for this before its clock starts, but never for more than a second.
    func prepare(_ score: Score, always: Bool = false, log: (@Sendable (String) -> Void)? = nil) async {
        guard always || Self.isOn else { Self.note("Sound is off (introSound = false).", log); return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await withCheckedContinuation { done in self.queue.async { self.load(score, log: log); done.resume() } } }
            group.addTask { try? await Task.sleep(for: .seconds(1)) }
            await group.next()
            group.cancelAll()
        }
    }

    private func load(_ score: Score, log: (@Sendable (String) -> Void)?) {
        do {
            let began = ProcessInfo.processInfo.systemUptime
            let sound = try Self.render(score)
            buffer = sound
            if !wired {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: Self.format)
                wired = true
            }
            if !engine.isRunning { try engine.start() }
            Self.note(String(format: "Ready in %.0f ms: %.2f s of sound, peak %.1f dBFS, output delay %.1f ms.",
                        (ProcessInfo.processInfo.systemUptime - began) * 1000, Double(sound.frameLength) / Self.rate,
                        20 * log10(Self.peak(of: sound)), engine.outputNode.presentationLatency * 1000), log)
            guard log != nil else { return }
            Self.note(String(format: "Score: sunrise %.2f s, highest %.2f s, fades %.2f to %.2f s.",
                             score.rise, score.peak, score.fade, score.length), log)
            Self.note(String(format: "Measured against it: rise %+.0f ms, descent %+.0f ms, fade %+.0f ms.",
                             Self.lag(sound, score, from: score.rise, to: score.peak),
                             Self.lag(sound, score, from: score.peak, to: score.fade),
                             Self.lag(sound, score, from: score.fade - 0.2, to: score.length)), log)
        } catch {
            Self.note("Intro sound failed: \(error)", log)
        }
    }

    /// Plays the prepared sound so that its time zero is heard at `zero` (system uptime). If
    /// that has already passed, it joins in at the right place; the opening is silent.
    func play(zero: TimeInterval, log: (@Sendable (String) -> Void)? = nil) {
        queue.async { [self] in
            guard !Self.isQuiet else { Self.note("Not playing: the Mac is asleep or just waking.", log); release(); return }
            guard let buffer, engine.isRunning else {
                Self.note("Not playing: \(buffer == nil ? "nothing rendered" : "the audio engine isn't running").", log)
                return
            }
            let from = start(buffer, zero: zero)
            Self.note(String(format: "Playing from %.3f s; picture's zero in %.0f ms.", from,
                             (zero - ProcessInfo.processInfo.systemUptime) * 1000), log)
        }
    }

    /// Notes how far apart the picture and the sound are, as a frame showing second `t` of the
    /// intro goes up at `due`: where the speakers really are in the sound at that moment.
    func compare(_ moment: String, frame t: Double, due: Date) {
        let due = ProcessInfo.processInfo.systemUptime + due.timeIntervalSinceNow
        queue.async { [self] in
            guard player.isPlaying, let node = player.lastRenderTime, let at = player.playerTime(forNodeTime: node) else { return }
            let rendered = AVAudioTime.seconds(forHostTime: node.hostTime)
            let heard = playedFrom + Double(at.sampleTime) / at.sampleRate + due - rendered - engine.outputNode.presentationLatency
            Self.note(String(format: "%@: picture at %.3f s, sound at %.3f s, apart %.1f ms.", moment, t, heard, (heard - t) * 1000), nil)
        }
    }

    /// Fades out and lets go of the audio device.
    func stop() {
        queue.async { [self] in
            generation += 1
            if player.isPlaying { fade(over: 0.3) }
            release()
        }
    }

    private func start(_ sound: AVAudioPCMBuffer, zero: TimeInterval) -> Double {
        // Hand samples over early by the output's own delay, which is large on Bluetooth.
        let latency = engine.outputNode.presentationLatency
        let at = max(ProcessInfo.processInfo.systemUptime + 0.04, zero - latency)
        let from = max(0, at + latency - zero)
        guard let rest = Self.tail(of: sound, from: from) else { release(); return from }
        playedFrom = from
        player.volume = 1
        // The output must have run at least once before a sound can start at a set time; give a
        // just-started device a moment, and if it never runs (asleep, unplugged), skip the sound.
        var waited = 0
        while player.lastRenderTime == nil, waited < 10 { Thread.sleep(forTimeInterval: 0.03); waited += 1 }
        guard engine.isRunning, player.lastRenderTime != nil, !Self.isQuiet else {
            Self.note("Not playing: the audio output isn't running.", nil); release(); return from
        }
        // Even so, AVFoundation can still refuse at the last instant; a skipped sound is fine,
        // a crash is not.
        var reason: NSString?
        let started = HaloTry({
            self.player.scheduleBuffer(rest)
            self.player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: at)))
        }, &reason)
        guard started else { Self.note("Not playing: \((reason as String?) ?? "the audio output refused").", nil); release(); return from }

        generation += 1
        let mine = generation
        queue.asyncAfter(deadline: .now() + Double(sound.frameLength) / Self.rate - from + 0.7) { [self] in
            if generation == mine { release() }
        }
        return from
    }

    private func fade(over seconds: Double) {
        let steps = 40
        for i in 1...steps {
            let x = 1 - Float(i) / Float(steps)
            player.volume = x * x
            Thread.sleep(forTimeInterval: seconds / Double(steps))
        }
        _ = HaloTry({ self.player.stop() }, nil)
    }

    private func release() {
        _ = HaloTry({ self.player.stop(); self.engine.stop() }, nil)
        buffer = nil
    }

    /// The sound from `seconds` on, with a short fade in so joining midway doesn't click.
    private static func tail(of b: AVAudioPCMBuffer, from seconds: Double) -> AVAudioPCMBuffer? {
        let skip = max(0, Int(seconds * rate)), n = Int(b.frameLength) - skip
        guard n > 0, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        out.frameLength = AVAudioFrameCount(n)
        let ramp = Int(0.08 * rate)
        for c in 0..<2 {
            let src = b.floatChannelData![c], dst = out.floatChannelData![c]
            for i in 0..<n { dst[i] = src[skip + i] * (i < ramp ? Float(i) / Float(ramp) : 1) }
        }
        return out
    }

    // MARK: Rendering

    /// The choir, then a cathedral around them, then a gentle low-pass and a fixed peak.
    static func render(_ score: Score) throws -> AVAudioPCMBuffer {
        let dry = synthesize(score)
        let wet = try reverberate(dry)
        finish(wet, score)
        return wet
    }

    static func peak(of b: AVAudioPCMBuffer) -> Float {
        var top: Float = 0
        for c in 0..<2 {
            for x in UnsafeBufferPointer(start: b.floatChannelData![c], count: Int(b.frameLength)) { top = max(top, abs(x)) }
        }
        return top
    }

    private static func synthesize(_ score: Score) -> AVAudioPCMBuffer {
        let n = Int(score.length * rate)
        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        out.frameLength = AVAudioFrameCount(n)

        // Saw voices and warm sines are kept apart: only the saws go through the vowel.
        var saw = [[Float]](repeating: [Float](repeating: 0, count: n), count: 2)
        var sine = saw
        var random = Random(seed: 7)
        for note in score.chord {
            let hz = 440 * pow(2, (note - 69) / 12)
            // Lower parts carry more weight; the top ones only shine through.
            let weight = Float(pow(220 / max(hz, 110), 0.45))
            for v in 0..<6 {
                let side: Double = v % 2 == 0 ? -1 : 1
                let cents = side * random.next(in: 6...10) * (v < 2 ? 0.35 : 1)
                let pan = side * random.next(in: 0.1...0.6)
                let left = Float(cos((pan + 1) * .pi / 4)) * weight, right = Float(sin((pan + 1) * .pi / 4)) * weight
                let vibratoHz = random.next(in: 4.6...5.4), vibratoPhase = random.next(in: 0...(2 * .pi))
                var phase = random.next(in: 0...1), step = 0.0
                for i in 0..<n {
                    if i % 64 == 0 {
                        let t = Double(i) / rate
                                                step = hz * pow(2, (cents + 7 * sin(2 * .pi * vibratoHz * t + vibratoPhase)) / 1200) / rate
                    }
                    phase += step
                    if phase >= 1 { phase -= 1 }
                    // A sawtooth with its corner rounded (PolyBLEP), so it doesn't alias.
                    var s = 2 * phase - 1
                    if phase < step {
                        let x = phase / step
                        s -= x + x - x * x - 1
                    } else if phase > 1 - step {
                        let x = (phase - 1) / step
                        s -= x * x + x + x + 1
                    }
                    saw[0][i] += Float(s) * left
                    saw[1][i] += Float(s) * right
                    if v < 2 {
                        let w = Float(sin(2 * .pi * phase))
                        sine[0][i] += w * left
                        sine[1][i] += w * right
                    }
                }
            }
        }

        // The vowel "aah": three resonances, the upper ones opening as the sun climbs. Only the
        // brightness moves here; the loudness is set after the reverb, where it can be exact.
        let open = (0..<n / 64 + 2).map { Float(0.2 + 0.8 * score.level(Double($0 * 64) / rate)) }
        for c in 0..<2 {
            var f1 = Biquad.bandpass(700, q: 4, rate), f2 = Biquad.bandpass(1200, q: 6, rate)
            var f3 = Biquad.bandpass(2600, q: 7, rate), body = Biquad.lowpass(420, q: 0.6, rate)
            let dst = out.floatChannelData![c]
            for i in 0..<n {
                let k = i / 64, f = Float(i % 64) / 64
                let open = open[k] + (open[k + 1] - open[k]) * f
                let x = saw[c][i]
                let vowel = f1.run(x) + f2.run(x) * (0.35 + 0.45 * open) + f3.run(x) * 0.3 * open
                dst[i] = vowel + body.run(x) * 0.22 + sine[c][i] * 0.22
            }
        }

        // Well below full scale on the way into the reverb.
        let scale = 0.4 / max(peak(of: out), 1e-6)
        for c in 0..<2 { for i in 0..<n { out.floatChannelData![c][i] *= scale } }
        return out
    }

    /// Runs the dry sound through a cathedral, faster than real time.
    private static func reverberate(_ dry: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), reverb = AVAudioUnitReverb()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        reverb.loadFactoryPreset(.cathedral)
        reverb.wetDryMix = 35
        engine.attach(player)
        engine.attach(reverb)
        engine.connect(player, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        try engine.start()
        defer { engine.stop() }
        player.scheduleBuffer(dry)
        player.play()

        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: dry.frameLength)!
        let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
        while out.frameLength < dry.frameLength {
            let status = try engine.renderOffline(min(4096, dry.frameLength - out.frameLength), to: block)
            guard status == .success, block.frameLength > 0 else { throw CocoaError(.featureUnsupported) }
            for c in 0..<2 {
                (out.floatChannelData![c] + Int(out.frameLength))
                    .update(from: block.floatChannelData![c], count: Int(block.frameLength))
            }
            out.frameLength += block.frameLength
        }
        return out
    }

    /// Takes the edge off above 6 kHz, evens out the voices' own swells and the echo's lag, then
    /// gives the whole sound the score's loudness, sample by sample, with its peak at the score's.
    private static func finish(_ b: AVAudioPCMBuffer, _ score: Score) {
        let n = Int(b.frameLength)
        for c in 0..<2 {
            var low = Biquad.lowpass(6000, q: 0.707, rate)
            let d = b.floatChannelData![c]
            for i in 0..<n { d[i] = low.run(d[i]) }
        }
        let natural = loudness(b, window: 0.3, hop: 64)
        func at(_ x: [Double], _ i: Int) -> Double { x[i / 64] + (x[i / 64 + 1] - x[i / 64]) * Double(i % 64) / 64 }
        for i in 0..<n {
            let gain = Float(score.level(Double(i) / rate) / max(at(natural, i), 1e-4))
            for c in 0..<2 { b.floatChannelData![c][i] *= gain }
        }
        let scale = Float(pow(10, score.loudness / 20)) / max(peak(of: b), 1e-6)
        for c in 0..<2 { for i in 0..<n { b.floatChannelData![c][i] *= scale } }
    }

    /// Loudness (RMS over `window` seconds, centred) every `hop` samples.
    private static func loudness(_ b: AVAudioPCMBuffer, window: Double, hop: Int) -> [Double] {
        let n = Int(b.frameLength), half = Int(window * rate / 2)
        let l = b.floatChannelData![0], r = b.floatChannelData![1]
        var sum = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { sum[i + 1] = sum[i] + Double(l[i] * l[i] + r[i] * r[i]) }
        return (0...(n / hop + 1)).map { k in
            let i = min(n, k * hop), a = max(0, i - half), z = min(n, i + half)
            return sqrt((sum[z] - sum[a]) / Double(max(1, z - a)))
        }
    }

    /// How late the finished sound runs against its score, in milliseconds, between `a` and `b`
    /// seconds: the shift that lines its measured loudness up best with the curve.
    static func lag(_ sound: AVAudioPCMBuffer, _ score: Score, from a: Double, to b: Double) -> Double {
        let hop = 44, heard = loudness(sound, window: 0.1, hop: hop)
        let ks = Int(a * rate) / hop..<min(heard.count, Int(b * rate) / hop)
        func miss(_ ms: Int) -> Double {
            var hh = 0.0, hw = 0.0, ww = 0.0
            for k in ks {
                let w = score.level(Double(k * hop) / rate - Double(ms) / 1000)
                hh += heard[k] * heard[k]; hw += heard[k] * w; ww += w * w
            }
            return hh - hw * hw / max(ww, 1e-12)
        }
        return Double((-150...150).min { miss($0) < miss($1) } ?? 0)
    }

    /// The same "random" voices every time, so the sound never varies.
    private struct Random {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next(in r: ClosedRange<Double>) -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return r.lowerBound + (r.upperBound - r.lowerBound) * Double(state >> 33) / Double(1 << 31)
        }
    }

    /// A standard two-pole filter.
    private struct Biquad {
        var b0, b1, b2, a1, a2: Float
        var z1: Float = 0, z2: Float = 0

        static func bandpass(_ hz: Double, q: Double, _ rate: Double) -> Biquad {
            let w = 2 * .pi * hz / rate, alpha = sin(w) / (2 * q), a0 = 1 + alpha
            return Biquad(b0: Float(alpha / a0), b1: 0, b2: Float(-alpha / a0),
                          a1: Float(-2 * cos(w) / a0), a2: Float((1 - alpha) / a0))
        }

        static func lowpass(_ hz: Double, q: Double, _ rate: Double) -> Biquad {
            let w = 2 * .pi * hz / rate, alpha = sin(w) / (2 * q), a0 = 1 + alpha, b = (1 - cos(w)) / a0
            return Biquad(b0: Float(b / 2), b1: Float(b), b2: Float(b / 2),
                          a1: Float(-2 * cos(w) / a0), a2: Float((1 - alpha) / a0))
        }

        mutating func run(_ x: Float) -> Float {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }
}
