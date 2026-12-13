import CoreMotion
import SwiftUI

/// What the tasbih's liquid is made of.
enum FluidStyle: String, CaseIterable, Identifiable {
    /// Water that takes the colours of the day as it fills: dawn, noon, dusk, night.
    case water
    /// Clear frosted glass, as if the light itself had turned liquid.
    case frosted
    /// The niyyah's molten light: one warm glow that deepens as it fills.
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
        let heights = (0...80).map { sim.height(at: CGFloat($0) / 80 * w, width: w) }
        return { x in
            let f = min(80, max(0, x / max(1, w) * 80)), i = Int(f), j = min(80, i + 1), u = f - CGFloat(i)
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
        // It runs past both sides and the foot of the screen, so only its surface ever shows an edge.
        p.move(to: CGPoint(x: r.minX - 40, y: r.maxY + 60))
        p.addLine(to: CGPoint(x: r.minX - 40, y: surface(0)))
        var x: CGFloat = 0
        while x <= r.width + 3 {
            p.addLine(to: CGPoint(x: x, y: surface(x)))
            x += 3
        }
        p.addLine(to: CGPoint(x: r.maxX + 40, y: surface(r.width)))
        p.addLine(to: CGPoint(x: r.maxX + 40, y: r.maxY + 60))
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
        let level = fluid.model.level(at: fluid.t).shown
        let surface = fluid.surface(level: level)
        let c = fluid.colours()
        let shape = FluidBody(surface: surface)
        let t = fluid.t
        let top = Fluid.surfaceY(level: level, height: fluid.size.height) / max(1, fluid.size.height)
        ZStack {
            if fluid.style == .frosted {
                NightSky(t: t, heading: t * 0.25, warmth: 0.35)
                aurora(t: t, top: top)
                glass(shape)
                iridescence(shape, t: t, top: top)
            } else {
                if fluid.style == .ember {
                    // Its warmth in the air above: one soft glow, with the surface at its heart.
                    let g = fluid.model.growth(at: t)
                    EllipticalGradient(colors: [Color(hex: 0xFF8A2E).opacity(0.34 + 0.22 * g), Color(hex: 0xD8480F).opacity(0.14 + 0.1 * g), .clear],
                                       center: .center)
                        .frame(width: fluid.size.width * 2.1, height: 420 + 160 * g)
                        .scaleEffect(1 + 0.02 * sin(t * 0.9))
                        .position(x: fluid.size.width / 2, y: top * fluid.size.height)
                }
            }
            Canvas { ctx, size in draw(&ctx, size: size, surface: surface, colours: c) }
            if fluid.style == .frosted { glassDrops(surface) }
        }
        .allowsHitTesting(false)
    }

    private static let iris: [Color] = [Color(hex: 0x8FE9FF), Color(hex: 0xA6A8FF), Color(hex: 0xFFA9E0), Color(hex: 0xFFD3A0), Color(hex: 0x9CF5D2)]

    /// Slow pools of colour low in the sky, for the glass to bend.
    private func aurora(t: Double, top: CGFloat) -> some View {
        let w = fluid.size.width, h = fluid.size.height
        return Canvas { ctx, _ in
            ctx.blendMode = .plusLighter
            for (i, hue) in Self.iris.enumerated() {
                let f = Double(i)
                let c = CGPoint(x: w * CGFloat(0.5 + 0.42 * sin(t * 0.13 + f * 1.9)), y: h * CGFloat(0.5 + 0.12 * f + 0.07 * cos(t * 0.17 + f * 2.3)))
                let r = w * 0.62
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [hue.opacity(0.26), hue.opacity(0)]), center: c, startRadius: 0, endRadius: r))
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: max(0, top - 0.06)), .init(color: .white, location: min(1, top + 0.12))],
                             startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder private func glass(_ shape: FluidBody) -> some View {
        if reduceTransparency {
            shape.fill(Color(hex: 0x1B2033))
        } else if #available(iOS 26.0, *) {
            Color.clear.glassEffect(Glass.clear, in: shape)
        } else {
            shape.fill(.ultraThinMaterial).opacity(0.6)
        }
    }

    /// The colours glass throws at its edge: a band of pearl under the surface, fading with depth.
    private func iridescence(_ shape: FluidBody, t: Double, top: CGFloat) -> some View {
        let a = t * 0.16
        return shape.fill(LinearGradient(colors: Self.iris + [Self.iris[0]],
                                         startPoint: UnitPoint(x: -0.2 + 0.25 * sin(a), y: top), endPoint: UnitPoint(x: 1.2 + 0.25 * sin(a), y: top + 0.3)))
            .mask(LinearGradient(stops: [.init(color: .white.opacity(0.5), location: top), .init(color: .white.opacity(0.2), location: min(1, top + 0.14)),
                                         .init(color: .white.opacity(0.07), location: 1)], startPoint: .top, endPoint: .bottom))
            .blendMode(.plusLighter)
    }

    /// Each drop in the air, as a bead of the same glass.
    private func glassDrops(_ surface: (CGFloat) -> CGFloat) -> some View {
        let t = fluid.t
        let falling = fluid.model.drops.filter { t >= $0.tapped && t < $0.lands }
        return ForEach(falling, id: \.id) { d in
            let a = CGFloat(t - d.tapped)
            let stretch = min(10, TasbihModel.gravity * a / 170)
            let bead = Capsule()
            Group {
                if #available(iOS 26.0, *), !reduceTransparency { Color.clear.glassEffect(Glass.clear, in: bead) }
                else { bead.fill(.white.opacity(0.25)) }
            }
            .overlay(bead.fill(LinearGradient(colors: [.white.opacity(0.55), Self.iris[1].opacity(0.25), Self.iris[2].opacity(0.4)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(bead.strokeBorder(.white.opacity(0.7), lineWidth: 0.75))
            .frame(width: 20 - stretch * 0.3, height: 20 + stretch)
            .shadow(color: Self.iris[1].opacity(0.6), radius: 8)
            .position(x: d.x, y: d.y0 + 0.5 * TasbihModel.gravity * a * a)
        }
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

        let base = surface(w / 2)
        if !frosted {
            // One gradient, turning slowly through the body, and a pool of light drifting in it.
            let a = sin(t * 0.12) * 0.25
            ctx.fill(body, with: .linearGradient(
                Gradient(stops: [.init(color: c.surface.color.opacity(0.92), location: 0),
                                 .init(color: c.mid.color.opacity(0.94), location: 0.38),
                                 .init(color: c.deep.color, location: 1)]),
                startPoint: CGPoint(x: w * (0.5 + a), y: base - size.height * 0.02), endPoint: CGPoint(x: w * (0.5 - a), y: size.height)))
            var pool = ctx
            pool.blendMode = .plusLighter
            let light = fluid.style == .ember ? 0.4 : 0.16
            pool.fill(body, with: .radialGradient(
                Gradient(colors: [c.surface.color.opacity(light), c.surface.color.opacity(0)]),
                center: CGPoint(x: w * (0.5 + 0.32 * sin(t * 0.19)), y: base + size.height * (0.18 + 0.08 * cos(t * 0.15))),
                startRadius: 0, endRadius: w * 0.7))
        }
        // Light caught just under the surface, and the glow off it: bands that follow the wave,
        // plain gradients with no blur, so the liquid moves as freely full as it does empty.
        func band(_ from: CGFloat, _ to: CGFloat) -> Path {
            var p = Path()
            var x: CGFloat = 0
            p.move(to: CGPoint(x: 0, y: surface(0) + from))
            while x <= w + 6 { p.addLine(to: CGPoint(x: x, y: surface(x) + from)); x += 6 }
            while x >= 0 { p.addLine(to: CGPoint(x: x, y: surface(x) + to)); x -= 6 }
            p.closeSubpath()
            return p
        }
        for k in 0..<10 {
            let f = Double(k) / 10, fall = (1 - f) * (1 - f)
            ctx.fill(band(CGFloat(k) * 3, CGFloat(k + 1) * 3), with: .color(.white.opacity((frosted ? 0.24 : 0.2) * fall)))
            let glow = frosted ? 0.18 : fluid.style == .ember ? 0.42 : 0.24
            ctx.fill(band(-CGFloat(k + 1) * 2, -CGFloat(k) * 2), with: .color(c.glow.color.opacity(glow * fall)))
        }
        ctx.stroke(edge, with: .linearGradient(Gradient(colors: [.white.opacity(0.15), .white.opacity(0.9), .white.opacity(0.15)]),
                                               startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: 1.1)

        // Drops: beads of the same liquid, lit from above, stretched by their speed.
        for d in fluid.model.drops where !frosted && t >= d.tapped && t < d.lands {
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
        for d in fluid.model.drops where fluid.style == .water {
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

    }
}
