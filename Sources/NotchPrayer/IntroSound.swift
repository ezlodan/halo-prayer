import AVFoundation

/// The intro's choir: a soft "aah" that swells with the sun and settles at dusk, made entirely
/// from oscillators and filters. It is rendered once, reverb included, on a background queue,
/// then played against the same clock as the haptics.
///
/// Turn it off with the `introSound` user default (default true).
final class IntroSound: @unchecked Sendable {
    static let shared = IntroSound()

    static var isOn: Bool { UserDefaults.standard.object(forKey: "introSound") as? Bool ?? true }

    /// The moments the sound is shaped to, in seconds since the intro began.
    struct Cues: Sendable {
        /// The sun starts to move, clears the skyline, moves fastest, and sets behind the skyline.
        var start, clear, peak, set: Double
        /// The sweep is over, and the sky has landed on now.
        var end, landed: Double
        /// The sun's speed at a given time, 0 (at rest) to 1 (fastest).
        var speed: @Sendable (Double) -> Double
    }

    /// Length of the whole sound, including its last echo.
    static let length: Double = 9.5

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

    /// Renders the sound and plays it so that its time zero falls at `zero` (system uptime).
    /// If zero has already passed, it joins in at the right place; the opening is silent.
    func play(_ cues: Cues, zero: TimeInterval, log: (@Sendable (String) -> Void)? = nil) {
        guard Self.isOn else { log?("Sound is off (introSound = false)."); return }
        queue.async { [self] in
            do {
                let began = ProcessInfo.processInfo.systemUptime
                let sound = try Self.render(cues)
                buffer = sound
                log?(String(format: "Rendered %.1f s of sound in %.0f ms, peak %.1f dBFS.", Self.length,
                            (ProcessInfo.processInfo.systemUptime - began) * 1000, 20 * log10(Self.peak(of: sound))))
                let from = try start(sound, zero: zero)
                log?(String(format: "Playing from %.3f s.", from))
            } catch {
                log?("Intro sound failed: \(error)")
                NSLog("Intro sound: \(error)")
            }
        }
    }

    /// Skip: fades what's playing, then picks up where the intro's clock jumps to.
    func jump(zero: TimeInterval) {
        queue.async { [self] in
            guard let buffer, player.isPlaying else { return }
            fade(over: 0.2)
            do { _ = try start(buffer, zero: zero) } catch { NSLog("Intro sound: \(error)") }
        }
    }

    /// Fades out and lets go of the audio device.
    func stop() {
        queue.async { [self] in
            generation += 1
            if player.isPlaying { fade(over: 0.5) }
            release()
        }
    }

    private func start(_ sound: AVAudioPCMBuffer, zero: TimeInterval) throws -> Double {
        if !wired {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: Self.format)
            wired = true
        }
        if !engine.isRunning { try engine.start() }
        // Hand samples over early by the output's own delay, which is large on Bluetooth.
        let latency = engine.outputNode.presentationLatency
        let at = max(ProcessInfo.processInfo.systemUptime + 0.04, zero - latency)
        let from = at + latency - zero
        guard let rest = Self.tail(of: sound, from: from) else { release(); return from }
        player.volume = 1
        player.scheduleBuffer(rest)
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: at)))

        generation += 1
        let mine = generation
        queue.asyncAfter(deadline: .now() + Self.length - from + 0.5) { [self] in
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

    /// Choir and bell, then a cathedral around them, then a gentle low-pass and a fixed peak.
    static func render(_ cues: Cues) throws -> AVAudioPCMBuffer {
        let dry = synthesize(cues)
        let wet = try reverberate(dry)
        finish(wet)
        return wet
    }

    static func peak(of b: AVAudioPCMBuffer) -> Float {
        var top: Float = 0
        for c in 0..<2 {
            for x in UnsafeBufferPointer(start: b.floatChannelData![c], count: Int(b.frameLength)) { top = max(top, abs(x)) }
        }
        return top
    }

    /// One held chord: when it enters, when it gives way to the next, and its notes (MIDI).
    private struct Chord {
        let from, to, attack, release: Double
        let notes: [Double]
    }

    private static func synthesize(_ cues: Cues) -> AVAudioPCMBuffer {
        let n = Int(length * rate)
        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        out.frameLength = AVAudioFrameCount(n)

        // Each change lands on something seen and felt: D at first light, G/D as the sun clears
        // the skyline, A sus into the fastest stretch, and home to D add9 as it sets.
        let rush = max(cues.clear + 0.2, cues.peak - 0.2)
        let chords = [
            Chord(from: cues.start - 0.2, to: cues.clear, attack: 0.7, release: 0.35, notes: [50, 57, 62, 66]),
            Chord(from: cues.clear - 0.08, to: rush, attack: 0.28, release: 0.3, notes: [50, 59, 62, 67, 71]),
            Chord(from: rush - 0.08, to: cues.set, attack: 0.28, release: 0.4, notes: [45, 57, 64, 69, 74, 76]),
            Chord(from: cues.set - 0.1, to: length, attack: 0.35, release: 0.1, notes: [50, 57, 64, 66, 69, 74]),
        ]

        // Saw voices and warm sines are kept apart: only the saws go through the vowel.
        var saw = [[Float]](repeating: [Float](repeating: 0, count: n), count: 2)
        var sine = saw
        var random = Random(seed: 7)
        for chord in chords {
            let first = max(0, Int(chord.from * rate))
            let last = min(n, Int((chord.to + chord.release) * rate))
            for note in chord.notes {
                let hz = 440 * pow(2, (note - 69) / 12)
                // Lower parts carry more weight; the top ones only shine through.
                let weight = Float(pow(220 / max(hz, 110), 0.45))
                for v in 0..<6 {
                    let side: Double = v % 2 == 0 ? -1 : 1
                    let cents = side * random.next(in: 6...10) * (v < 2 ? 0.35 : 1)
                    let pan = side * random.next(in: 0.1...0.6)
                    let left = Float(cos((pan + 1) * .pi / 4)), right = Float(sin((pan + 1) * .pi / 4))
                    let vibratoHz = random.next(in: 4.6...5.4), vibratoPhase = random.next(in: 0...(2 * .pi))
                    let late = random.next(in: 0...0.05)
                    var phase = random.next(in: 0...1), step = 0.0
                    var gain: Float = 0, gainStep: Float = 0
                    // Pitch and level move every 64 samples, the level interpolated between.
                    for i in first..<last {
                        if (i - first) % 64 == 0 {
                            let t = Double(i) / rate, into = t - chord.from
                            let depth = 7 * smooth(into, 0.1, 0.7)
                            let bend = cents + depth * sin(2 * .pi * vibratoHz * t + vibratoPhase)
                            step = hz * pow(2, bend / 1200) / rate
                            let level = smooth(into - late, 0, chord.attack)
                                * (1 - smooth(t, chord.to, chord.to + chord.release))
                            gainStep = (Float(level) * weight - gain) / 64
                        }
                        gain += gainStep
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
                        let x = Float(s) * gain
                        saw[0][i] += x * left
                        saw[1][i] += x * right
                        if v < 2 {
                            let w = Float(sin(2 * .pi * phase)) * gain
                            sine[0][i] += w * left
                            sine[1][i] += w * right
                        }
                    }
                }
            }
        }

        // The vowel "aah": three resonances, the upper ones opening as the sun speeds up.
        let swell = (0..<n / 64 + 2).map { k -> (level: Float, open: Float) in
            let t = Double(k * 64) / rate
            // A little ahead of the sun, since the echo builds up behind the voices.
            let speed = cues.speed(t + 0.2)
            let rise = smooth(t, cues.start - 0.3, cues.clear - 0.2)
            let settled = 0.38 * smooth(t, cues.peak, cues.end)
            let away = 1 - smooth(t, cues.landed, length - 1.6)
            return (Float((0.42 * rise * (1 - smooth(t, cues.peak, cues.set + 0.1)) + settled + 0.58 * speed * rise) * away),
                    Float(0.25 + 0.75 * speed))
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

        // A soft bell on the landing: a few partials over D, the higher the quicker they die.
        let bell: [(ratio: Double, level: Double, decay: Double, pan: Double)] = [
            (1, 1, 1.5, 0), (2.0, 0.45, 1.0, -0.3), (2.76, 0.22, 0.6, 0.3), (4.07, 0.08, 0.3, 0.1),
        ]
        let hit = max(0, Int(cues.landed * rate))
        let loudest = peak(of: out)
        for p in bell where hit < n {
            let left = cos((p.pan + 1) * .pi / 4), right = sin((p.pan + 1) * .pi / 4)
            for i in hit..<n {
                let t = Double(i - hit) / rate
                let x = sin(2 * .pi * 587.33 * p.ratio * t) * p.level * exp(-t / p.decay) * min(1, t / 0.006)
                out.floatChannelData![0][i] += Float(x * left) * loudest * 0.22
                out.floatChannelData![1][i] += Float(x * right) * loudest * 0.22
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

    /// Takes the edge off above 6 kHz, fades the last second, and sets the peak to -14 dBFS.
    private static func finish(_ b: AVAudioPCMBuffer) {
        let n = Int(b.frameLength), fade = Int(1.2 * rate)
        for c in 0..<2 {
            var low = Biquad.lowpass(6000, q: 0.707, rate)
            let d = b.floatChannelData![c]
            for i in 0..<n {
                let left = min(1, Float(n - 1 - i) / Float(fade))
                d[i] = low.run(d[i]) * left * left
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
