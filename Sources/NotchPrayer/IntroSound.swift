import AVFoundation
import os

/// The intro's choir: one soft "aah" chord that swells and brightens with the sun, eases down
/// into dusk, and fades out exactly as the setup card fades in. Made entirely from oscillators
/// and filters, rendered once, reverb included, on a background queue.
///
/// Turn it off with the `introSound` user default (default true).
final class IntroSound: @unchecked Sendable {
    static let shared = IntroSound()

    static var isOn: Bool { UserDefaults.standard.object(forKey: "introSound") as? Bool ?? true }

    /// The moments the sound is shaped to, in seconds since the intro began.
    struct Cues: Sendable {
        /// The horizon warms, and the sun is at its fastest.
        var start, peak: Double
        /// The setup card starts to appear, and is fully in.
        var cardIn, cardDone: Double
    }

    /// `log show --predicate 'subsystem == "com.weeklybuild.notchprayer"'` tells how it went.
    private static let logger = Logger(subsystem: "com.weeklybuild.notchprayer", category: "intro")
    private static func note(_ text: String, _ log: (@Sendable (String) -> Void)?) {
        logger.notice("\(text, privacy: .public)")
        log?(text)
    }

    private static let rate: Double = 44_100
    private static let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "intro.sound", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var wired = false
    private var buffer: AVAudioPCMBuffer?
    /// Bumped by every play and stop, so an old play's clean-up can't cut off a newer one.
    private var generation = 0

    // MARK: Playing

    /// Renders the sound and starts the audio device, so that `play` can be exact. The intro
    /// waits for this before its clock starts, but never for more than a second.
    func prepare(_ cues: Cues, log: (@Sendable (String) -> Void)? = nil) async {
        guard Self.isOn else { Self.note("Sound is off (introSound = false).", log); return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await withCheckedContinuation { done in self.queue.async { self.load(cues, log: log); done.resume() } } }
            group.addTask { try? await Task.sleep(for: .seconds(1)) }
            await group.next()
            group.cancelAll()
        }
    }

    private func load(_ cues: Cues, log: (@Sendable (String) -> Void)?) {
        do {
            let began = ProcessInfo.processInfo.systemUptime
            let sound = try Self.render(cues)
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
        } catch {
            Self.note("Intro sound failed: \(error)", log)
        }
    }

    /// Plays the prepared sound so that its time zero is heard at `zero` (system uptime). If
    /// that has already passed, it joins in at the right place; the opening is silent.
    func play(zero: TimeInterval, log: (@Sendable (String) -> Void)? = nil) {
        queue.async { [self] in
            guard let buffer, engine.isRunning else {
                Self.note("Not playing: \(buffer == nil ? "nothing rendered" : "the audio engine isn't running").", log)
                return
            }
            let from = start(buffer, zero: zero)
            Self.note(String(format: "Playing from %.3f s; picture's zero in %.0f ms.", from,
                             (zero - ProcessInfo.processInfo.systemUptime) * 1000), log)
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
        player.volume = 1
        player.scheduleBuffer(rest)
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: at)))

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
        player.stop()
    }

    private func release() {
        player.stop()
        engine.stop()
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
    static func render(_ cues: Cues) throws -> AVAudioPCMBuffer {
        let dry = synthesize(cues)
        let wet = try reverberate(dry)
        finish(wet, cues)
        return wet
    }

    static func peak(of b: AVAudioPCMBuffer) -> Float {
        var top: Float = 0
        for c in 0..<2 {
            for x in UnsafeBufferPointer(start: b.floatChannelData![c], count: Int(b.frameLength)) { top = max(top, abs(x)) }
        }
        return top
    }

    /// D major, open and low (MIDI notes).
    private static let chord: [Double] = [50, 57, 62, 66, 69]

    private static func synthesize(_ cues: Cues) -> AVAudioPCMBuffer {
        let n = Int((cues.cardDone + 0.05) * rate)
        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        out.frameLength = AVAudioFrameCount(n)

        // Saw voices and warm sines are kept apart: only the saws go through the vowel.
        var saw = [[Float]](repeating: [Float](repeating: 0, count: n), count: 2)
        var sine = saw
        var random = Random(seed: 7)
        for note in chord {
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
                        let depth = 7 * smooth(t, cues.start, cues.start + 0.7)
                        step = hz * pow(2, (cents + depth * sin(2 * .pi * vibratoHz * t + vibratoPhase)) / 1200) / rate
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

        // The vowel "aah": three resonances, the upper ones opening with the swell.
        let lead = 0.1
        let swell = (0..<n / 64 + 2).map { k -> (level: Float, open: Float) in
            let t = Double(k * 64) / rate
            // A little ahead of the sun, since the echo builds up behind the voices.
            let ahead = t + lead
            let swell = smooth(ahead, cues.start, cues.peak) * (1 - 0.75 * smooth(ahead, cues.peak, cues.cardIn))
            return (Float(swell), Float(0.2 + 0.8 * swell))
        }
        for c in 0..<2 {
            var f1 = Biquad.bandpass(700, q: 4, rate), f2 = Biquad.bandpass(1200, q: 6, rate)
            var f3 = Biquad.bandpass(2600, q: 7, rate), body = Biquad.lowpass(420, q: 0.6, rate)
            let dst = out.floatChannelData![c]
            for i in 0..<n {
                let k = i / 64, f = Float(i % 64) / 64
                let level = swell[k].level + (swell[k + 1].level - swell[k].level) * f
                let open = swell[k].open + (swell[k + 1].open - swell[k].open) * f
                let x = saw[c][i]
                let vowel = f1.run(x) + f2.run(x) * (0.35 + 0.45 * open) + f3.run(x) * 0.3 * open
                dst[i] = (vowel + body.run(x) * 0.22 + sine[c][i] * 0.22) * level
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

    /// Takes the edge off above 6 kHz, fades out, echo and all, as the card fades in, and sets
    /// the peak to -14 dBFS.
    private static func finish(_ b: AVAudioPCMBuffer, _ cues: Cues) {
        let n = Int(b.frameLength)
        for c in 0..<2 {
            var low = Biquad.lowpass(6000, q: 0.707, rate)
            let d = b.floatChannelData![c]
            for i in 0..<n {
                d[i] = low.run(d[i]) * Float(1 - smooth(Double(i) / rate, cues.cardIn, cues.cardDone))
            }
        }
        let scale = pow(10, -14 / 20) / max(peak(of: b), 1e-6)
        for c in 0..<2 { for i in 0..<n { b.floatChannelData![c][i] *= scale } }
    }

    /// 0 → 1 between `a` and `b`, eased in and out.
    private static func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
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
