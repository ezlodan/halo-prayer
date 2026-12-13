import CoreMotion
import SwiftUI

/// What the tasbih's liquid is made of.
enum FluidStyle: String, CaseIterable, Identifiable {
    /// Clear water that takes the colours of the day as it fills: dawn, noon, dusk, night.
    case classic
    /// The niyyah's molten light, with embers rising off it.
    case ember
    var id: String { rawValue }
    var title: String { self == .classic ? "Classic" : "Ember" }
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
            // Rolling the phone to the right tips the water to the right.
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
        // An underdamped spring: about one visible slosh, then still.
        let k = 38.0, c = 3.2
        let before = speed
        speed += (k * (target - angle) - c * speed) * dt
        angle += speed * dt
        // The wave turning back at the wall: a soft thud, as heavy as the wave was fast.
        if haptics, before * speed < 0, abs(before) > 0.35 { Haptics.slosh(abs(before) / 1.5) }
        return angle
    }
}

/// The liquid's shape and light at one moment.
@MainActor
struct Fluid {
    let model: TasbihModel
    let t: Double
    let size: CGSize
    let lean: Double
    let style: FluidStyle

    /// The surface's resting height for a pool filled to `level`. Empty, a thin line still shows.
    static func surfaceY(level: Double, height: CGFloat) -> CGFloat {
        height - 20 - CGFloat(level) * height * 0.64
    }

    /// The surface at any x: level, lean, a slow swell and the rings of drops that have landed.
    func surface(level: Double, seed: Double) -> (CGFloat) -> CGFloat {
        let base = Self.surfaceY(level: level, height: size.height)
        let w = size.width
        let slope = CGFloat(tan(-lean)) * 0.9
        let ripples = model.drops.filter { t > $0.lands && t - $0.lands < 2.6 }
        let t = self.t
        return { x in
            var y = base + slope * (x - w / 2)
                + 1.8 * CGFloat(sin(Double(x) * 0.021 + t * 1.05 + seed))
                + 1.0 * CGFloat(sin(Double(x) * 0.047 - t * 1.55 + seed * 2))
            for d in ripples {
                let a = t - d.lands, dx = abs(x - d.x)
                guard dx < CGFloat(a) * 230 else { continue }
                y += CGFloat(5.5 * exp(-a * 2.3) * exp(-Double(dx) * 0.011) * cos(Double(dx) * 0.085 - a * 10))
            }
            return y
        }
    }

    // MARK: Colour

    /// How far through the hundred: after salah the three rounds walk through one day.
    func dayProgress(level: Double) -> Double {
        switch model.mode {
        case .afterSalah:
            let before = Dhikr.allCases.prefix(model.round).reduce(0) { $0 + $1.target }
            return model.finished ? 1 : min(1, (Double(before) + level * Double(model.target)) / 100)
        case .free: return level
        }
    }

    private static let day: [Palette] = [.fajr, .sunrise, .morning, .dhuhr, .asr, .maghrib, .isha]

    /// The liquid's colour at its surface and in its depth.
    func colours(level: Double) -> (surface: RGB, deep: RGB, glow: RGB) {
        if style == .ember {
            return (RGB(0xFFB347), RGB(0xE85A12), RGB(0xFF8226))
        }
        let x = dayProgress(level: level) * Double(Self.day.count - 1)
        let i = min(Self.day.count - 2, Int(x))
        let p = Self.day[i].mix(Self.day[i + 1], x - Double(i))
        // Clear water: the hour's light at the surface, its high sky in the depth.
        // The body stays clear water, deep blue-teal; the day only tints its surface and glow.
        return (p.accent.mix(p.glow, 0.3).mix(RGB(0xFFFFFF), 0.15), RGB(0x174B63).mix(p.skyTop, 0.2), p.glow)
    }
}

/// The liquid's body, below its surface.
struct FluidBody: Shape {
    let surface: (CGFloat) -> CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY + 40))
        var x: CGFloat = 0
        while x <= r.width + 4 {
            p.addLine(to: CGPoint(x: x, y: surface(x)))
            x += 4
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 40))
        p.closeSubpath()
        return p
    }
}

/// The liquid itself, drawn each frame. Its body is frosted glass: whatever is behind it (the
/// count, the phrase) blurs as the liquid rises over it, tinted by the liquid's colour. Over
/// that, light: caustics in the depth, a bright meniscus, drops, splashes, bubbles or embers.
struct FluidLayer: View {
    let fluid: Fluid
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let (level, draining) = fluid.model.level(at: fluid.t)
        let surface = fluid.surface(level: level, seed: 0)
        let c = fluid.colours(level: level)
        let shape = FluidBody(surface: surface)
        ZStack {
            if draining > 0.001 {
                let old = fluid.surface(level: draining, seed: 3)
                let oc = fluid.colours(level: 1)
                FluidBody(surface: old)
                    .fill(LinearGradient(colors: [oc.surface.color.opacity(0.35), oc.deep.color.opacity(0.6)],
                                         startPoint: .top, endPoint: .bottom))
            }
            if !reduceTransparency {
                shape.fill(.ultraThinMaterial)
            }
            shape.fill(LinearGradient(
                stops: [.init(color: c.surface.color.opacity(0.5), location: 0),
                        .init(color: c.deep.color.opacity(0.62), location: 0.55),
                        .init(color: c.deep.mix(RGB(0x000000), 0.4).color.opacity(0.85), location: 1)],
                startPoint: UnitPoint(x: 0.5, y: Fluid.surfaceY(level: level, height: fluid.size.height) / max(1, fluid.size.height) - 0.02),
                endPoint: .bottom))
            Canvas { ctx, size in draw(&ctx, size: size, surface: surface, colours: c) }
        }
        .allowsHitTesting(false)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, surface: @escaping (CGFloat) -> CGFloat,
                      colours c: (surface: RGB, deep: RGB, glow: RGB)) {
        let t = fluid.t, w = size.width, h = size.height
        let body = FluidBody(surface: surface).path(in: CGRect(origin: .zero, size: size))
        var edge = Path()
        edge.move(to: CGPoint(x: 0, y: surface(0)))
        var x: CGFloat = 4
        while x <= w + 4 { edge.addLine(to: CGPoint(x: x, y: surface(x))); x += 4 }
        let top = surface(w / 2)

        // Light inside the liquid.
        ctx.drawLayer { l in
            l.clip(to: body)
            // Caustics: soft bright threads that drift and cross in the depth.
            l.drawLayer { k in
                k.addFilter(.blur(radius: 3))
                k.blendMode = .plusLighter
                for i in 0..<5 {
                    var band = Path()
                    let fi = Double(i)
                    let y0 = top + 18 + CGFloat(i) * 30
                    guard y0 < h + 10 else { break }
                    var bx: CGFloat = -10
                    band.move(to: CGPoint(x: bx, y: y0))
                    while bx <= w + 10 {
                        let wobble = 7 * sin(Double(bx) * (0.028 + 0.006 * fi) + t * (0.8 + 0.25 * fi) + fi * 1.7)
                            + 4 * sin(Double(bx) * 0.061 - t * 1.3 + fi)
                        band.addLine(to: CGPoint(x: bx, y: y0 + CGFloat(wobble)))
                        bx += 6
                    }
                    k.stroke(band, with: .color(c.surface.mix(RGB(0xFFFFFF), 0.6).color.opacity(0.13 - 0.018 * fi)),
                             lineWidth: 5 - CGFloat(i) * 0.6)
                }
            }
            // Bubbles rise in water; in ember, sparks of heat glow in the depth.
            var rng = SeededRandom(seed: 41)
            for _ in 0..<12 {
                let bx = CGFloat(rng.next()) * w
                let speed = rng.range(16, 36)
                let r = CGFloat(rng.range(0.9, 2.4))
                let span = Double(h - top + 30)
                guard span > 10 else { break }
                let y = h + 10 - CGFloat((t * speed + rng.next() * span).truncatingRemainder(dividingBy: span))
                let wob = CGFloat(sin(t * 2 + Double(bx))) * 2.5
                let rect = CGRect(x: bx + wob - r, y: y - r, width: r * 2, height: r * 2)
                if fluid.style == .ember {
                    l.fill(Path(ellipseIn: rect.insetBy(dx: -1, dy: -1)), with: .color(Color(hex: 0xFFE3B0).opacity(0.35)))
                } else {
                    l.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.4)), lineWidth: 0.6)
                    l.fill(Path(ellipseIn: CGRect(x: rect.minX + r * 0.5, y: rect.minY + r * 0.4, width: r * 0.6, height: r * 0.6)),
                           with: .color(.white.opacity(0.5)))
                }
            }
        }

        // The surface: a glow under it, then a bright meniscus line.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: fluid.style == .ember ? 9 : 6))
            l.stroke(edge, with: .color(c.glow.color.opacity(fluid.style == .ember ? 0.9 : 0.6)), lineWidth: 6)
        }
        ctx.drawLayer { l in
            l.clip(to: body)
            l.addFilter(.blur(radius: 2.5))
            l.stroke(edge.offsetBy(dx: 0, dy: 3), with: .color(.white.opacity(0.22)), lineWidth: 4)
        }
        ctx.stroke(edge, with: .linearGradient(Gradient(colors: [.white.opacity(0.25), .white.opacity(0.85), .white.opacity(0.25)]),
                                               startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: 1)

        // Drops in flight: clear beads with a glint, stretched by speed.
        for d in fluid.model.drops where t >= d.tapped && t < d.lands {
            let a = t - d.tapped
            let y = d.y0 + 0.5 * TasbihModel.gravity * CGFloat(a * a)
            guard y < surface(d.x) else { continue }
            let stretch = min(13, 3 + TasbihModel.gravity * CGFloat(a) / 130)
            var drop = Path()
            drop.move(to: CGPoint(x: d.x, y: y - stretch - 5))
            drop.addQuadCurve(to: CGPoint(x: d.x + 4.5, y: y), control: CGPoint(x: d.x + 4, y: y - stretch * 0.5))
            drop.addArc(center: CGPoint(x: d.x, y: y), radius: 4.5, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
            drop.addQuadCurve(to: CGPoint(x: d.x, y: y - stretch - 5), control: CGPoint(x: d.x - 4, y: y - stretch * 0.5))
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: c.glow.color.opacity(0.8), radius: 6))
                l.fill(drop, with: .linearGradient(Gradient(colors: [c.surface.color.opacity(0.2), c.surface.color.opacity(0.75), .white]),
                                                   startPoint: CGPoint(x: d.x, y: y - stretch - 5), endPoint: CGPoint(x: d.x, y: y + 5)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: d.x - 2.4, y: y - 2.2, width: 1.6, height: 2.2)), with: .color(.white.opacity(0.9)))
        }

        // Where each lands: a crown of beads and a ring opening on the surface.
        for d in fluid.model.drops {
            let a = t - d.lands
            guard a > 0 && a < 0.6 else { continue }
            var rng = SeededRandom(seed: UInt64(d.id) &* 7919)
            let base = surface(d.x)
            for _ in 0..<6 {
                let vx = CGFloat(rng.range(-80, 80)), vy = CGFloat(rng.range(-240, -130))
                let bx = d.x + vx * CGFloat(a)
                let by = base + vy * CGFloat(a) + 0.5 * 1300 * CGFloat(a * a)
                guard by < base + 1 else { continue }
                let r = CGFloat(rng.range(0.9, 2)) * CGFloat(1 - a / 0.6)
                ctx.fill(Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)),
                         with: .color(c.surface.mix(RGB(0xFFFFFF), 0.5).color.opacity(0.9)))
            }
            let ring = CGFloat(a) * 64
            ctx.stroke(Path(ellipseIn: CGRect(x: d.x - ring, y: base - ring * 0.11, width: ring * 2, height: ring * 0.22)),
                       with: .color(.white.opacity(0.55 * (1 - a / 0.6))), lineWidth: 0.8)
        }

        // Ember: it begins as a glowing bed and grows into a fire as the count fills.
        if fluid.style == .ember {
            let g = fluid.model.growth(at: t)
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: 12))
                l.blendMode = .plusLighter
                // One body of light over the whole bed, then tongues that rise from it and merge.
                let mid = surface(w / 2)
                let bed = CGFloat(18 + 70 * g)
                l.fill(Path(ellipseIn: CGRect(x: -w * 0.1, y: mid - bed * 0.9, width: w * 1.2, height: bed * 1.6)),
                       with: .radialGradient(Gradient(colors: [Color(hex: 0xFFB347).opacity(0.35 + 0.35 * g), Color(hex: 0xFF7A22).opacity(0.18),
                                                               .clear]),
                                             center: CGPoint(x: w / 2, y: mid), startRadius: 0, endRadius: w * 0.55))
                let count = 5
                for i in 0..<count {
                    let fi = Double(i)
                    let fx = (fi + 0.5) / Double(count) * Double(w) + sin(t * 0.7 + fi * 2) * 8
                    let foot = surface(CGFloat(fx)) + 6
                    let beat = sin(t * (2.3 + 0.5 * fi) + fi * 1.7) * 0.22 + sin(t * 4.1 + fi * 3) * 0.08
                    let tall = CGFloat((10 + 95 * g * (0.65 + 0.35 * sin(fi * 2.3 + 1))) * (1 + beat))
                    let lean = CGFloat(sin(t * 1.3 + fi) * 8) + CGFloat(tan(-fluid.lean)) * tall * 0.6
                    let half = CGFloat(34 + 20 * g)
                    var flame = Path()
                    flame.move(to: CGPoint(x: CGFloat(fx) - half, y: foot))
                    flame.addQuadCurve(to: CGPoint(x: CGFloat(fx) + lean, y: foot - tall),
                                       control: CGPoint(x: CGFloat(fx) - half * 0.5, y: foot - tall * 0.5))
                    flame.addQuadCurve(to: CGPoint(x: CGFloat(fx) + half, y: foot),
                                       control: CGPoint(x: CGFloat(fx) + half * 0.5, y: foot - tall * 0.5))
                    flame.closeSubpath()
                    l.fill(flame, with: .linearGradient(
                        Gradient(colors: [Color(hex: 0xFFD08A).opacity(0.5 + 0.3 * g), Color(hex: 0xFF8A2A).opacity(0.4),
                                          Color(hex: 0xD04A14).opacity(0)]),
                        startPoint: CGPoint(x: 0, y: foot), endPoint: CGPoint(x: 0, y: foot - tall)))
                }
            }
            // Sharper tips inside the glow, so it reads as flame.
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: 4.5))
                l.blendMode = .plusLighter
                for i in 0..<7 {
                    let fi = Double(i)
                    let fx = CGFloat((fi + 0.5) / 7) * w + CGFloat(sin(t * 0.9 + fi * 1.3) * 6)
                    let foot = surface(fx) + 2
                    let flick = sin(t * (5 + fi) + fi * 2.1) * 0.25 + sin(t * 8.3 + fi) * 0.1
                    let tall = CGFloat((10 + 80 * g * (0.35 + 0.65 * abs(sin(fi * 1.9 + 0.4)))) * (1 + flick))
                    let half = CGFloat(10 + 6 * g)
                    let lean = CGFloat(sin(t * 2.2 + fi) * 7) + CGFloat(tan(-fluid.lean)) * tall * 0.6
                    // A tongue that curls: wide at its foot, an S-bend up to a fine tip.
                    let wave = CGFloat(sin(t * 3.1 + fi * 1.7)) * half * 0.8
                    var tip = Path()
                    tip.move(to: CGPoint(x: fx - half, y: foot))
                    tip.addCurve(to: CGPoint(x: fx + lean, y: foot - tall),
                                 control1: CGPoint(x: fx - half * 1.1, y: foot - tall * 0.35),
                                 control2: CGPoint(x: fx + wave, y: foot - tall * 0.7))
                    tip.addCurve(to: CGPoint(x: fx + half, y: foot),
                                 control1: CGPoint(x: fx + wave + half * 0.5, y: foot - tall * 0.6),
                                 control2: CGPoint(x: fx + half * 1.1, y: foot - tall * 0.3))
                    tip.closeSubpath()
                    l.fill(tip, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFF1D0).opacity(0.55), Color(hex: 0xFFB347).opacity(0.4),
                                                                        Color(hex: 0xFF7A22).opacity(0)]),
                                                      startPoint: CGPoint(x: 0, y: foot), endPoint: CGPoint(x: 0, y: foot - tall)))
                }
            }
            ctx.blendMode = .plusLighter
            var rng = SeededRandom(seed: 7)
            for _ in 0..<Int(6 + 18 * fluid.model.growth(at: t)) {
                let from = rng.next(), along = rng.next(), phase = rng.next() * 6.28, sway = rng.next() * 2 - 1
                let life = 1.6 + 1.4 * along
                let turn = t / life + phase
                let p = turn - floor(turn)
                let ex = CGFloat((from + floor(turn) * 0.618).truncatingRemainder(dividingBy: 1)) * w
                let base = surface(ex)
                let y = base - CGFloat(70 + 60 * along) * CGFloat(1 - pow(1 - p, 1.6))
                let curl = sin(Double(y) * 0.05 + t * 1.9 + phase) * 10 * p + sway * 10 * p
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
}
