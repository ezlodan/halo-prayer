import CoreMotion
import SwiftUI

/// The phone's tilt, as an angle the liquid's surface leans against. The surface follows it
/// like a real liquid: it lags, overshoots a little and settles, so turning the phone sloshes.
@MainActor
final class Tilt: ObservableObject {
    private let motion = CMMotionManager()
    private var target = 0.0
    private var angle = 0.0, speed = 0.0
    private var last: Double?
    private var users = 0
    /// Feel the liquid meet the wall as it sloshes.
    var haptics = true

    func start() {
        users += 1
        guard users == 1, motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let g = m?.gravity else { return }
            MainActor.assumeIsolated { self?.target = max(-0.6, min(0.6, atan2(g.x, -g.y))) }
        }
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 { motion.stopDeviceMotionUpdates() }
    }

    /// The surface's lean at `t`, stepped on from the last time it was asked.
    func angle(at t: Double) -> Double {
        let dt = min(0.05, max(0, t - (last ?? t)))
        last = t
        let k = 38.0, c = 3.2
        let before = speed
        speed += (k * (target - angle) - c * speed) * dt
        angle += speed * dt
        if haptics, before * speed < 0, abs(before) > 0.35 { Haptics.slosh(abs(before) / 1.5) }
        return angle
    }
}

/// The liquid's surface as a real wave: a row of columns, each pulled by its neighbours and
/// back to rest, so a drop's dip spreads out both ways, reflects off the walls and dies away.
@MainActor
final class WaveSim: ObservableObject {
    static let columns = 80
    private var h = [Double](repeating: 0, count: WaveSim.columns)
    private var v = [Double](repeating: 0, count: WaveSim.columns)
    private var last: Double?
    private var felt = Set<Int>()

    /// Steps the wave on to `t`, dipping the surface where any drop has landed since.
    func step(to t: Double, drops: [TasbihModel.Drop], width: CGFloat) {
        guard let l = last else { last = t; return }
        let dt = min(0.05, max(0, t - l))
        last = t
        for d in drops where d.lands <= t && !felt.contains(d.id) {
            felt.insert(d.id)
            if t - d.lands < 0.2 { impulse(at: d.x / max(1, width), strength: 1) }
        }
        let n = Self.columns, sub = 4, s = dt / Double(sub)
        for _ in 0..<sub {
            for i in 0..<n {
                let left = h[max(0, i - 1)], right = h[min(n - 1, i + 1)]
                let a = 1100 * (left + right - 2 * h[i]) - 10 * h[i] - 2.4 * v[i]
                v[i] += a * s
            }
            for i in 0..<n { h[i] += v[i] * s }
        }
    }

    func impulse(at x: CGFloat, strength: Double) {
        let n = Self.columns
        let c = Double(x) * Double(n - 1)
        for i in 0..<n {
            let d = Double(i) - c
            v[i] += 95 * strength * exp(-d * d / 18)      // a round dip, not a nick
        }
    }

    /// The wave's height at x, in points (down is positive).
    func height(at x: CGFloat, width: CGFloat) -> CGFloat {
        let f = min(1, max(0, x / max(1, width))) * CGFloat(Self.columns - 1)
        let i = Int(f), j = min(Self.columns - 1, i + 1), u = Double(f - CGFloat(i))
        return CGFloat(h[i] * (1 - u) + h[j] * u)
    }
}

/// The liquid's shape and light at one moment.
@MainActor
struct Fluid {
    let model: TasbihModel
    let sim: WaveSim
    let t: Double
    let size: CGSize
    let lean: Double

    /// How high the liquid stands for a pool filled to `level`. Empty, a thin line still shows.
    static func surfaceY(level: Double, height: CGFloat) -> CGFloat {
        height - 40 - CGFloat(level) * height * 0.62
    }

    /// The surface at any x: level, lean, and the wave.
    func surface(level: Double, wave: Bool = true) -> (CGFloat) -> CGFloat {
        let base = Self.surfaceY(level: level, height: size.height)
        let w = size.width
        let slope = CGFloat(tan(-lean)) * 0.9
        let t = self.t
        let heights = (0...80).map { sim.height(at: CGFloat($0) / 80 * w, width: w) }
        return { x in
            let f = min(80, max(0, x / max(1, w) * 80)), i = Int(f), j = min(80, i + 1), u = f - CGFloat(i)
            let wv = wave ? heights[i] * (1 - u) + heights[j] * u : 0
            // At rest it still breathes, very slightly.
            return base + slope * (x - w / 2) + wv + 0.8 * CGFloat(sin(Double(x) * 0.012 + t * 0.7))
        }
    }

    private static let day: [Palette] = [.fajr, .sunrise, .morning, .dhuhr, .asr, .maghrib, .isha]

    /// The water takes the colours of the day as it fills, dawn to night: its light just under the
    /// surface, and its depth.
    func colours() -> (near: RGB, deep: RGB) {
        let x = model.growth(at: t) * Double(Self.day.count - 1)
        let i = min(Self.day.count - 2, Int(x))
        let p = Self.day[i].mix(Self.day[i + 1], x - Double(i))
        return (RGB(0x3FA9D6).mix(p.accent, 0.22), RGB(0x0B4C74).mix(p.skyBottom, 0.18))
    }
}

/// The water and its falling drops as one body of clear glass (Glass.metal), bending the stars
/// behind it.
struct FluidLayer: View {
    let fluid: Fluid
    let palette: Palette

    var body: some View {
        let surface = fluid.surface(level: fluid.model.level(at: fluid.t).shown)
        StarSky(palette: palette, t: fluid.t)
            .layerEffect(glass(surface), maxSampleOffset: CGSize(width: 120, height: 120))
            .allowsHitTesting(false)
    }

    private func glass(_ surface: (CGFloat) -> CGFloat) -> Shader {
        let t = fluid.t, w = fluid.size.width, c = fluid.colours()
        let heights = (0...80).map { Float(surface(CGFloat($0) / 80 * w)) }
        var beads: [Float] = []
        // A bead stays a moment after it meets the surface, so the two join before it's gone.
        for d in fluid.model.drops.suffix(16) where t >= d.tapped && t < d.lands + 0.1 {
            let a = CGFloat(t - d.tapped)
            beads += [Float(d.x), Float(d.y0 + 0.5 * TasbihModel.gravity * a * a), Float(11 * min(1, a / 0.12))]
        }
        if beads.isEmpty { beads = [0, 0, 0] }
        return ShaderLibrary.tasbihGlass(.float2(fluid.size), .floatArray(heights), .floatArray(beads),
                                         .color(c.near.color), .color(c.deep.color))
    }
}
