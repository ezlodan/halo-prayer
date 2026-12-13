import CoreMotion
import SwiftUI

/// What the tasbih's liquid is made of.
enum FluidStyle: String, CaseIterable, Identifiable {
    /// Water that takes the colours of the day as it fills: dawn, noon, dusk, night.
    case water
    /// Clear frosted glass, as if the light itself had turned liquid.
    case frosted
    /// The niyyah's molten light, growing into a fire.
    case ember
    var id: String { rawValue }
}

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
            v[i] += 150 * strength * exp(-d * d / 3)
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
    let style: FluidStyle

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
        let heights = (0...40).map { sim.height(at: CGFloat($0) / 40 * w, width: w) }
        return { x in
            let f = min(40, max(0, x / max(1, w) * 40)), i = Int(f), j = min(40, i + 1), u = f - CGFloat(i)
            let wv = wave ? heights[i] * (1 - u) + heights[j] * u : 0
            // At rest it still breathes, very slightly.
            return base + slope * (x - w / 2) + wv + 0.8 * CGFloat(sin(Double(x) * 0.012 + t * 0.7))
        }
    }

    private static let day: [Palette] = [.fajr, .sunrise, .morning, .dhuhr, .asr, .maghrib, .isha]

    /// The liquid's colours: its light at the surface, its middle and its depth, and its glow.
    func colours() -> (surface: RGB, mid: RGB, deep: RGB, glow: RGB) {
        let x = model.growth(at: t) * Double(Self.day.count - 1)
        let i = min(Self.day.count - 2, Int(x))
        let p = Self.day[i].mix(Self.day[i + 1], x - Double(i))
        switch style {
        case .ember:
            return (RGB(0xFFC46B), RGB(0xFF8A2A), RGB(0xC8420E), RGB(0xFF8226))
        case .frosted:
            return (RGB(0xFFFFFF).mix(p.accent, 0.12), RGB(0xDDE6F0).mix(p.accent, 0.08), RGB(0x9FB0C4),
                    p.glow.mix(RGB(0xFFFFFF), 0.4))
        case .water:
            let surface = p.accent.mix(p.glow, 0.3).mix(RGB(0xFFFFFF), 0.15)
            return (surface, surface.mix(RGB(0x2A7C99), 0.55), RGB(0x123E56).mix(p.skyTop, 0.2), p.glow)
        }
    }
}

/// The liquid's body, below its surface.
struct FluidBody: Shape {
    let surface: (CGFloat) -> CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY + 60))
        var x: CGFloat = 0
        while x <= r.width + 3 {
            p.addLine(to: CGPoint(x: x, y: surface(x)))
            x += 3
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 60))
        p.closeSubpath()
        return p
    }
}

/// The liquid itself: one body with one gradient flowing slowly through it, a soft light just
/// under its surface, a fine bright meniscus, and drops that are beads of the same liquid.
/// Frosted is clear glass: whatever is behind it blurs, lit at its edge.
struct FluidLayer: View {
    let fluid: Fluid
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let (level, draining) = fluid.model.level(at: fluid.t)
        let surface = fluid.surface(level: level)
        let c = fluid.colours()
        let shape = FluidBody(surface: surface)
        let t = fluid.t
        let top = Fluid.surfaceY(level: level, height: fluid.size.height) / max(1, fluid.size.height)
        ZStack {
            if draining > 0.001 {
                FluidBody(surface: fluid.surface(level: draining, wave: false))
                    .fill(LinearGradient(colors: [c.mid.color.opacity(0.35), c.deep.color.opacity(0.5)], startPoint: .top, endPoint: .bottom))
            }
            if fluid.style == .frosted {
                if !reduceTransparency { shape.fill(.ultraThinMaterial) }
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04), c.deep.color.opacity(0.12)],
                                          startPoint: UnitPoint(x: 0.5, y: top), endPoint: .bottom))
            } else {
                // One gradient, turning slowly through the body, and a pool of light drifting in it.
                let a = t * 0.12
                shape.fill(LinearGradient(
                    stops: [.init(color: c.surface.color.opacity(0.92), location: 0),
                            .init(color: c.mid.color.opacity(0.94), location: 0.38),
                            .init(color: c.deep.color, location: 1)],
                    startPoint: UnitPoint(x: 0.5 + 0.25 * sin(a), y: top - 0.02),
                    endPoint: UnitPoint(x: 0.5 - 0.25 * sin(a), y: 1)))
                shape.fill(RadialGradient(
                    colors: [c.surface.color.opacity(0.45), c.surface.color.opacity(0)],
                    center: UnitPoint(x: 0.5 + 0.32 * sin(t * 0.19), y: top + 0.18 + 0.08 * cos(t * 0.15)),
                    startRadius: 0, endRadius: fluid.size.width * 0.7))
                    .blendMode(.plusLighter)
            }
            Canvas { ctx, size in draw(&ctx, size: size, surface: surface, colours: c) }
        }
        .allowsHitTesting(false)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, surface: @escaping (CGFloat) -> CGFloat,
                      colours c: (surface: RGB, mid: RGB, deep: RGB, glow: RGB)) {
        let t = fluid.t, w = size.width
        let body = FluidBody(surface: surface).path(in: CGRect(origin: .zero, size: size))
        var edge = Path()
        edge.move(to: CGPoint(x: 0, y: surface(0)))
        var x: CGFloat = 3
        while x <= w + 3 { edge.addLine(to: CGPoint(x: x, y: surface(x))); x += 3 }
        let frosted = fluid.style == .frosted

        // Light caught just under the surface.
        ctx.drawLayer { l in
            l.clip(to: body)
            l.addFilter(.blur(radius: 9))
            l.stroke(edge.offsetBy(dx: 0, dy: 10), with: .color(.white.opacity(frosted ? 0.35 : 0.22)), lineWidth: 16)
        }
        // The glow off the surface, and the meniscus: bright in the middle, fading to the walls.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 10))
            l.stroke(edge, with: .color(c.glow.color.opacity(frosted ? 0.25 : fluid.style == .ember ? 0.8 : 0.45)), lineWidth: 8)
        }
        ctx.stroke(edge, with: .linearGradient(Gradient(colors: [.white.opacity(0.15), .white.opacity(0.9), .white.opacity(0.15)]),
                                               startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: 1.1)

        // Drops: beads of the same liquid, lit from above, stretched by their speed.
        for d in fluid.model.drops where t >= d.tapped && t < d.lands {
            let a = t - d.tapped
            let y = d.y0 + 0.5 * TasbihModel.gravity * CGFloat(a * a)
            guard y < surface(d.x) else { continue }
            let r: CGFloat = 5.5
            let stretch = min(12, TasbihModel.gravity * CGFloat(a) / 140)
            var drop = Path()
            drop.move(to: CGPoint(x: d.x, y: y - r - stretch))
            drop.addCurve(to: CGPoint(x: d.x + r, y: y), control1: CGPoint(x: d.x + r * 0.3, y: y - r - stretch * 0.5),
                          control2: CGPoint(x: d.x + r, y: y - r * 0.6))
            drop.addArc(center: CGPoint(x: d.x, y: y), radius: r, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
            drop.addCurve(to: CGPoint(x: d.x, y: y - r - stretch), control1: CGPoint(x: d.x - r, y: y - r * 0.6),
                          control2: CGPoint(x: d.x - r * 0.3, y: y - r - stretch * 0.5))
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: c.glow.color.opacity(frosted ? 0.4 : 0.7), radius: 8))
                l.fill(drop, with: .radialGradient(
                    Gradient(colors: frosted ? [.white.opacity(0.9), .white.opacity(0.35), .white.opacity(0.15)]
                                             : [.white, c.surface.color, c.mid.color]),
                    center: CGPoint(x: d.x - r * 0.35, y: y - r * 0.4), startRadius: 0, endRadius: r * 1.8))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: d.x - r * 0.55, y: y - r * 0.55, width: r * 0.5, height: r * 0.38)),
                     with: .color(.white.opacity(0.9)))
        }

        // Where each lands: a few beads thrown up, each shaded like the drop.
        for d in fluid.model.drops {
            let a = t - d.lands
            guard a > 0 && a < 0.5 else { continue }
            var rng = SeededRandom(seed: UInt64(d.id) &* 7919)
            let base = surface(d.x)
            for _ in 0..<4 {
                let vx = CGFloat(rng.range(-70, 70)), vy = CGFloat(rng.range(-210, -120))
                let bx = d.x + vx * CGFloat(a)
                let by = base + vy * CGFloat(a) + 0.5 * 1300 * CGFloat(a * a)
                guard by < base else { continue }
                let r = CGFloat(rng.range(1.1, 2.2)) * CGFloat(1 - a / 0.5)
                ctx.fill(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [.white, c.surface.color.opacity(0.7)]),
                                               center: CGPoint(x: bx - r * 0.3, y: by - r * 0.3), startRadius: 0, endRadius: r * 1.4))
            }
        }

        if fluid.style == .ember { drawFire(&ctx, w: w, surface: surface) }
    }

    /// Ember: a glowing bed that grows into a fire as the count fills.
    private func drawFire(_ ctx: inout GraphicsContext, w: CGFloat, surface: (CGFloat) -> CGFloat) {
        let t = fluid.t
        let g = fluid.model.growth(at: t)
        let mid = surface(w / 2)
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 12))
            l.blendMode = .plusLighter
            let bed = CGFloat(18 + 90 * g)
            l.fill(Path(ellipseIn: CGRect(x: -w * 0.1, y: mid - bed * 0.9, width: w * 1.2, height: bed * 1.6)),
                   with: .radialGradient(Gradient(colors: [Color(hex: 0xFFB347).opacity(0.35 + 0.35 * g),
                                                           Color(hex: 0xFF7A22).opacity(0.18), .clear]),
                                         center: CGPoint(x: w / 2, y: mid), startRadius: 0, endRadius: w * 0.55))
        }
        var tips: [(CGFloat, CGFloat)] = []
        for u in [0.06, 0.17, 0.31, 0.4, 0.55, 0.63, 0.78, 0.92] {
            let fx = CGFloat(u) * w
            tips.append((fx, surface(fx)))
        }
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 5))
            l.blendMode = .plusLighter
            for (i, tip0) in tips.enumerated() {
                let fi = Double(i)
                let fx = tip0.0 + CGFloat(sin(t * 0.9 + fi * 1.3) * 6)
                let foot = tip0.1 + 3
                let flick = sin(t * (4.6 + 0.7 * fi) + fi * 2.1) * 0.22 + sin(t * 7.9 + fi) * 0.08
                let tall = CGFloat((12 + 120 * g * (0.3 + 0.7 * abs(sin(fi * 1.9 + 0.4)))) * (1 + flick))
                let half = CGFloat(12 + 8 * g)
                let lean = CGFloat(sin(t * 2.2 + fi) * 8) + CGFloat(tan(-fluid.lean)) * tall * 0.6
                let wave = CGFloat(sin(t * 3.1 + fi * 1.7)) * half * 0.8
                var tip = Path()
                tip.move(to: CGPoint(x: fx - half, y: foot))
                tip.addCurve(to: CGPoint(x: fx + lean, y: foot - tall), control1: CGPoint(x: fx - half * 1.1, y: foot - tall * 0.35),
                             control2: CGPoint(x: fx + wave, y: foot - tall * 0.7))
                tip.addCurve(to: CGPoint(x: fx + half, y: foot), control1: CGPoint(x: fx + wave + half * 0.5, y: foot - tall * 0.6),
                             control2: CGPoint(x: fx + half * 1.1, y: foot - tall * 0.3))
                tip.closeSubpath()
                l.fill(tip, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFF1D0).opacity(0.6), Color(hex: 0xFFB347).opacity(0.42),
                                                                    Color(hex: 0xFF7A22).opacity(0)]),
                                                  startPoint: CGPoint(x: 0, y: foot), endPoint: CGPoint(x: 0, y: foot - tall)))
            }
        }
        ctx.blendMode = .plusLighter
        var rng = SeededRandom(seed: 7)
        for _ in 0..<Int(6 + 20 * g) {
            let from = rng.next(), along = rng.next(), phase = rng.next() * 6.28, sway = rng.next() * 2 - 1
            let life = 1.6 + 1.4 * along
            let turn = t / life + phase
            let p = turn - floor(turn)
            let ex = CGFloat((from + floor(turn) * 0.618).truncatingRemainder(dividingBy: 1)) * w
            let base = surface(ex)
            let y = base - CGFloat(90 + 120 * along) * CGFloat(1 - pow(1 - p, 1.6))
            let curl = sin(Double(y) * 0.05 + t * 1.9 + phase) * 10 * p + sway * 12 * p
            let alpha = min(1, p * 10) * pow(1 - p, 0.9) * 0.85
            let s = CGFloat(1.1 + 1.2 * along) * CGFloat(1 - 0.5 * p)
            let pt = CGPoint(x: ex + CGFloat(curl), y: y)
            let heat = RGB(0xFFEFC4).mix(RGB(0xEE5F18), p).color
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - s * 4, y: pt.y - s * 4, width: s * 8, height: s * 8)),
                     with: .radialGradient(Gradient(colors: [heat.opacity(0.4 * alpha), heat.opacity(0)]), center: pt,
                                           startRadius: 0, endRadius: s * 4))
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - s / 2, y: pt.y - s / 2, width: s, height: s)), with: .color(heat.opacity(alpha)))
        }
    }
}
