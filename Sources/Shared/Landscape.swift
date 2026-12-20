import SwiftUI

/// The scenery under the sun path: the city on the water (the welcome intro alone raises the
/// city in depth, layer by layer):
/// today's skyline standing crisp on the waterline, mirrored in calm
/// water below. The reflection is softened and broken into slowly drifting ripples, lit
/// windows smear into the water at night, and the sun or moon lays a column of glints across
/// it. With the glass fade, the water dissolves into the glass.
///
/// `horizon` is the y (in this view) where the waterline sits.
struct Landscape: View {
    let palette: Palette
    let seed: UInt64
    let horizon: CGFloat
    let city: City?
    /// The sun's (or moon's) x in this view, and whether it is above the horizon.
    var orbX: CGFloat? = nil
    var orbAbove = true
    /// The welcome intro's city in depth (far haze, skyline, near roofs, raised layer by layer)
    /// in place of the city on the water everyone else sees.
    var inDepth = false
    /// The welcome intro raises the three city layers from below the horizon, each with its
    /// own offset (pt, downwards) and opacity. Settled is all zero and fully opaque.
    var rise: LayerRise = .settled
    /// A city asleep that wakes: its windows light one by one as `wake` goes 0 to 1. `wakeAlpha`
    /// is how much of the city this is, in place of its usual night lights (0 = none of it).
    var wake = 0.0, wakeAlpha = 0.0
    /// Widgets are still pictures: the water doesn't move.
    var still = false

    struct LayerRise: Equatable {
        var far: CGFloat = 0, mid: CGFloat = 0, near: CGFloat = 0
        var farAlpha = 1.0, midAlpha = 1.0, nearAlpha = 1.0
        static let settled = LayerRise()
    }

    var body: some View {
        Group {
            if !inDepth && still {
                Canvas { ctx, size in draw(&ctx, size: size, time: 0) }
            } else if !inDepth {
                // 15 fps, the same clock as the stars: the ripples and glints move a fraction of a
                // point a frame, and every frame is also the window server recompositing the glass.
                TimelineView(.animation(minimumInterval: 1.0 / 15.0)) { tl in
                    let time = tl.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        draw(&ctx, size: size, time: time)
                    }
                }
            } else if still || palette.stars < 0.2 {
                Canvas { ctx, size in drawCity(&ctx, size: size, time: nil) }
            } else {
                // Night: the windows twinkle, slowly, so a few frames a second are plenty.
                TimelineView(.animation(minimumInterval: 1.0 / 12.0)) { tl in
                    Canvas { ctx, size in drawCity(&ctx, size: size, time: tl.date.timeIntervalSinceReferenceDate) }
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Every layer's colour comes from one rule, the same at every hour: the further away, the
    /// closer to the sky behind it. The sky at the horizon (with its glow) is 0, the darkest
    /// ground is 1. So far things are always paler than near ones, and at night nothing stands
    /// brighter than the sky.
    private struct Depth {
        let sky, dark: RGB
        /// The sky just above the skyline (a little up from the horizon colour, never the
        /// sunset glow, so nothing far away looks lit). At night the ground goes nearer black,
        /// so the few shades between the night sky and the street still step clearly.
        init(_ p: Palette) {
            sky = p.skyBottom.mix(p.skyTop, 0.12)
            let night = min(1, max(0, (p.stars - 0.15) / 0.6))
            dark = p.hills[3].mix(RGB(0x020208), 0.55 * night)
        }
        func at(_ t: Double) -> RGB { sky.mix(dark, t) }
        static let hills = 0.32, closeHills = 0.38, far = 0.45, mid = 0.62, ground = 0.75, near = 0.86
    }

    /// Lit windows on one grid for the whole city, so floors line up and overlapping parts of a
    /// building never double up. The light is spread evenly along the whole skyline: every
    /// building gets about the same share (a little more or less, never all or nothing), floors
    /// are lit in runs like offices and flats, and even a slim or low building shows a window or
    /// two, so no stretch of the city goes dark while another is ablaze.
    /// The windows come in groups that twinkle out of step (see `fillWindows`); the last
    /// groups are the dimmer windows. Built once per city, day and size.
    private func litWindows(_ bodies: [CGRect], seed: UInt64, chance: Double, size: CGSize = CGSize(width: 1, height: 1.3)) -> LitWindows {
        let key = "\(seed)|\(city?.id ?? "-")|\(bodies.count)|\(Int(bodies.first?.minX ?? 0))|\(Int(bodies.last?.maxX ?? 0))|\(Int(bodies.first?.maxY ?? 0))|\(chance)|\(size.width)"
        return LitWindows.cached(key) {
            var groups = Array(repeating: Path(), count: LitWindows.groups)
            var taken = Set<Int>()
            var r = SeededRandom(seed: seed)
            let dx: CGFloat = 2.4, dy: CGFloat = 3
            func add(_ row: Int, _ col: Int) {
                let rect = CGRect(x: CGFloat(col) * dx, y: CGFloat(row) * dy, width: size.width, height: size.height)
                groups[Int(r.next() * Double(LitWindows.groups)) % LitWindows.groups].addRect(rect)
            }
            for body in bodies {
                let c0 = Int(ceil((body.minX + 0.8) / dx)), c1 = Int(floor((body.maxX - 0.8 - size.width) / dx))
                let r0 = Int(ceil((body.minY + 1.6) / dy)), r1 = Int(floor((body.maxY - 3) / dy))
                guard c1 >= c0, r1 >= r0 else { continue }
                let busy = chance * r.range(0.75, 1.25)
                var free: [(Int, Int)] = []
                var lit = 0
                for row in r0...r1 {
                    // A floor is mostly lit or only sparsely lit, never wholly dark.
                    let floor = min(0.9, r.chance(0.65) ? busy * 1.3 : busy * 0.45)
                    for col in c0...c1 {
                        let key = row &* 100_003 &+ col
                        guard !taken.contains(key) else { continue }
                        taken.insert(key)
                        if r.chance(floor) { add(row, col); lit += 1 } else { free.append((row, col)) }
                    }
                }
                // However small, a building that has room for windows keeps a light on.
                let want = (Double(lit + free.count) * chance * 0.5).rounded(.down)
                while Double(lit) < max(1, want), !free.isEmpty {
                    let (row, col) = free.remove(at: Int(r.next() * Double(free.count)) % free.count)
                    add(row, col); lit += 1
                }
            }
            var all = Path()
            for g in groups { all.addPath(g) }
            return LitWindows(groups: groups, all: all)
        }
    }

    /// Fills the windows. At night (`time` given) they twinkle: slowly and softly, but enough to
    /// see. Each group of windows has its own pace (about 5 to 12 seconds) and spends most of it
    /// steady, then dims to about a third and comes back up, out of step with the others; one group
    /// never changes. So at any moment a few windows across the city are visibly fading or
    /// returning, like lights going off and on in flats, without the city ever blinking.
    private func fillWindows(_ c: inout GraphicsContext, _ w: LitWindows, clip: Path?, alpha: Double, time: Double?) {
        let lamp = Color(hex: 0xFFD08A)
        c.drawLayer { l in
            if let clip { l.clip(to: clip) }
            for (k, g) in w.groups.enumerated() {
                let base = k < LitWindows.groups - 3 ? 1.0 : 0.6
                var breath = 1.0
                if let time, k > 0 {
                    breath = 1 - 0.65 * LitWindows.dip(time, period: 5 + 0.62 * Double(k), phase: Double(k) * 2.4)
                }
                l.fill(g, with: .color(lamp.opacity(alpha * base * breath)))
            }
        }
    }

    /// The waking windows in the order they light, as small groups, each with its brightness now.
    private func wakingWindows(_ bodies: [CGRect], seed: UInt64) -> [(Path, Double)] {
        guard wakeAlpha > 0.01, wake > 0.01 else { return [] }
        let groups = 48
        var paths = Array(repeating: Path(), count: groups)
        var r = SeededRandom(seed: seed)
        for body in bodies {
            var y = body.minY + 2.2
            while y < body.maxY - 3 {
                var x = body.minX + 1.4
                while x < body.maxX - 1.6 {
                    if r.chance(0.42) { paths[min(groups - 1, Int(r.next() * Double(groups)))].addRect(CGRect(x: x, y: y, width: 1, height: 1.3)) }
                    x += 2.4
                }
                y += 3
            }
        }
        return paths.enumerated().compactMap { i, p in
            let on = min(1, max(0, (wake - 0.9 * Double(i) / Double(groups)) / 0.1))
            return on > 0 ? (p, on * wakeAlpha) : nil
        }
    }

    /// The mountains behind the city: the far range, any close one, and snow on the peaks
    /// that catches the low sun (rose at dusk, faint at night).
    private func drawHills(_ c: inout GraphicsContext, _ layers: SkylineCache.Layers, depth: Depth, ground g: CGFloat, night: Double) {
        // Rock is greyed a little, so a warm sky never turns a mountain into a glowing slab.
        func rock(_ t: Double) -> RGB { let v = depth.at(t); return v.mix(RGB(r: (v.r + v.g + v.b) / 3, g: (v.r + v.g + v.b) / 3, b: (v.r + v.g + v.b) / 3), 0.3) }
        for (path, t) in [(layers.hills, Depth.hills), (layers.closeHills, Depth.closeHills)] where !path.isEmpty {
            c.fill(path, with: .linearGradient(Gradient(colors: [rock(t).color, rock(t * 0.7).color]),
                                               startPoint: CGPoint(x: 0, y: g - 30), endPoint: CGPoint(x: 0, y: g)))
        }
        if !layers.snow.isEmpty {
            // Snow is the mountain's own colour lifted towards white (towards the glow at dusk),
            // softly fading out at the snowline rather than ending in a hard edge.
            let base = rock(Depth.hills)
            let snow = base.mix(RGB(0xF4F6FA).mix(palette.glow, 0.3), 0.5 - 0.36 * night)
            for (path, _) in layers.snow { c.fill(path, with: .color(snow.color)) }
        }
    }

    /// City in depth: three layers of architecture, each a step closer and darker.
    private func drawCity(_ ctx: inout GraphicsContext, size: CGSize, time: Double?) {
        let w = size.width
        let g = horizon + 2
        let night = min(1, max(0, (palette.stars - 0.15) / 0.6)) * (1 - wakeAlpha)
        let lamp = Color(hex: 0xFFD08A)
        let depth = Depth(palette)

        // Ground under everything.
        ctx.fill(Path(CGRect(x: 0, y: g, width: w, height: size.height - g)),
                 with: .linearGradient(Gradient(colors: [depth.at(Depth.ground).color, depth.at(1).color]),
                                       startPoint: CGPoint(x: 0, y: g), endPoint: CGPoint(x: 0, y: g + 40)))

        // 1. The mountains, then the far city in the haze, one flat tone.
        let layers = SkylineCache.layers(seed: seed, city: city, width: w, ground: g)
        let far = layers.far
        risen(&ctx, by: rise.far, alpha: rise.farAlpha, above: g + 1, width: w) { c in
            drawHills(&c, layers, depth: depth, ground: g, night: night)
            c.fill(far.path, with: .color(depth.at(Depth.far).color))
            if night > 0 { fillWindows(&c, litWindows(far.bodies, seed: seed &+ 31, chance: 0.14, size: CGSize(width: 0.9, height: 1.1)), clip: far.path, alpha: 0.5 * night, time: time) }
        }

        // 2. The skyline: landmarks, towers, mosques and minarets.
        let mid = layers.mid
        let midColor = depth.at(Depth.mid)
        risen(&ctx, by: rise.mid, alpha: rise.midAlpha, above: g + 2, width: w) { c in
            c.fill(mid.path, with: .color(midColor.color))
            if night > 0 { fillWindows(&c, litWindows(mid.bodies, seed: seed &+ 77, chance: 0.34), clip: mid.path, alpha: 0.95 * night, time: time) }
            for (p, on) in wakingWindows(mid.bodies, seed: seed &+ 99) { c.fill(p, with: .color(lamp.opacity(0.95 * on))) }
        }

        // The river under a bridge: a band of water lying flat, a little paler than the street,
        // with the sky caught along its far edge and a few slow ripples.
        for r in mid.water {
            var river = Path()
            river.move(to: CGPoint(x: r.lowerBound, y: g))
            river.addLine(to: CGPoint(x: r.upperBound, y: g))
            river.addLine(to: CGPoint(x: r.upperBound + 3, y: g + 10))
            river.addLine(to: CGPoint(x: r.lowerBound - 3, y: g + 10))
            river.closeSubpath()
            ctx.fill(river, with: .linearGradient(Gradient(colors: [depth.at(Depth.ground - 0.06).color, depth.at(Depth.near).color]),
                                                  startPoint: CGPoint(x: 0, y: g), endPoint: CGPoint(x: 0, y: g + 10)))
            var ripples = Path()
            let span = r.upperBound - r.lowerBound
            for (u, dy, l) in [(0.16, 2.6, 0.2), (0.6, 4, 0.26), (0.3, 6, 0.3), (0.74, 7.6, 0.22)] as [(CGFloat, CGFloat, CGFloat)] {
                ripples.addRect(CGRect(x: r.lowerBound + span * u, y: g + dy, width: span * l, height: 0.5))
            }
            ctx.fill(ripples, with: .color(depth.at(Depth.far).color.opacity(0.25)))
        }

        // A soft band of haze at street level separates the skyline from the rooftops.
        let haze = depth.at(Depth.far).color
        ctx.fill(Path(CGRect(x: 0, y: g - 6, width: w, height: 14)),
                 with: .linearGradient(Gradient(colors: [haze.opacity(0), haze.opacity(0.3), haze.opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: g - 6), endPoint: CGPoint(x: 0, y: g + 8)))

        // 3. Near rooftops, darkest, a little lower, with the odd window still lit.
        let near = layers.near
        let nearColor = depth.at(Depth.near)
        risen(&ctx, by: rise.near, alpha: rise.nearAlpha, above: g + 11, width: w) { c in
            c.fill(near.path, with: .color(nearColor.color))
            if night > 0 { fillWindows(&c, litWindows(near.bodies, seed: seed &+ 5, chance: 0.12), clip: near.path, alpha: 0.6 * night, time: time) }
        }
        ctx.fill(Path(CGRect(x: 0, y: g + 9, width: w, height: size.height - g - 9)),
                 with: .linearGradient(Gradient(colors: [nearColor.color, depth.at(1).color]),
                                       startPoint: CGPoint(x: 0, y: g + 9), endPoint: CGPoint(x: 0, y: g + 40)))
    }

    /// Draws one city layer, pushed down by `offset` and cut off at the street line `above`, so
    /// it rises out of the ground rather than sliding over it. Settled layers draw directly.
    private func risen(_ ctx: inout GraphicsContext, by offset: CGFloat, alpha: Double, above clipY: CGFloat,
                       width w: CGFloat, _ body: (inout GraphicsContext) -> Void) {
        if offset == 0 && alpha >= 1 { body(&ctx); return }
        guard alpha > 0.001 else { return }
        ctx.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: -10, y: -400, width: w + 20, height: clipY + 400)))
            layer.translateBy(x: 0, y: offset)
            layer.opacity = alpha
            body(&layer)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, time: Double) {
        let w = size.width
        let water = horizon + 1
        let night = min(1, max(0, (palette.stars - 0.15) / 0.6)) * (1 - wakeAlpha)

        // Water: the low sky's colour at the waterline, deepening below.
        let depth = Depth(palette)
        let surface = depth.at(0.45)
        let deep = depth.at(0.95)
        ctx.fill(Path(CGRect(x: 0, y: water, width: w, height: size.height - water)),
                 with: .linearGradient(Gradient(colors: [surface.color, deep.color]),
                                       startPoint: CGPoint(x: 0, y: water),
                                       endPoint: CGPoint(x: 0, y: water + 46)))

        let layers = SkylineCache.layers(seed: seed, city: city, width: w, ground: water)
        let skyline = layers.mid
        let building = depth.at(Depth.mid)
        let lit = night > 0 ? litWindows(skyline.bodies, seed: seed &+ 77, chance: 0.34) : .empty
        let windows = lit.all
        let lamp = Color(hex: 0xFFD08A)
        let waking = wakingWindows(skyline.bodies, seed: seed &+ 99)

        // Reflection: the skyline flipped about the waterline and slightly squashed, then cut
        // into thin horizontal ripples that drift sideways.
        let flip = SkylineCache.flip(about: water)
        ctx.drawLayer { layer in
            var ripples = Path()
            var y = water + 0.6
            var row = 0
            while y < water + 60 {
                let depth = (y - water) / 60
                let shift = CGFloat(sin(time * 0.9 + Double(row) * 0.7)) * (0.6 + 2.2 * depth)
                let h: CGFloat = max(0.5, 1.4 - depth * 0.6)
                ripples.addRect(CGRect(x: shift - 4, y: y, width: w + 8, height: h))
                y += h + 0.5 + depth * 1.4
                row += 1
            }
            layer.clip(to: ripples)
            layer.addFilter(.blur(radius: 0.5))
            layer.opacity = 0.55
            layer.fill(layers.reflection, with: .color(building.mix(surface, 0.25).color))
            if night > 0 {
                // Each window becomes a short vertical smear of light.
                var smears = Path()
                windows.applying(flip).forEach { el in
                    if case .move(to: let pt) = el { smears.addRect(CGRect(x: pt.x - 0.2, y: pt.y - 2.2, width: 1.4, height: 2.6)) }
                }
                layer.fill(smears, with: .color(lamp.opacity(0.7 * night)))
            }
            for (p, on) in waking {
                var smears = Path()
                p.applying(flip).forEach { el in
                    if case .move(to: let pt) = el { smears.addRect(CGRect(x: pt.x - 0.2, y: pt.y - 2.2, width: 1.4, height: 2.6)) }
                }
                layer.fill(smears, with: .color(lamp.opacity(0.8 * on)))
            }
        }

        // Glints: the sun (or moon) lays a fading column of light across the water.
        if let ox = orbX {
            let color = orbAbove ? palette.glow : RGB(0xDDE4FF)
            let strength = orbAbove ? 0.6 : 0.35 * max(0.4, night)
            var glints = Path()
            var gy = water + 2
            var i = 0
            while gy < water + 34 {
                let depth = (gy - water) / 34
                let half = (2.5 + 9 * depth) * CGFloat(0.55 + 0.45 * sin(time * 1.6 + Double(i) * 1.3))
                let dx = CGFloat(sin(time * 0.8 + Double(i))) * 1.5
                glints.addRect(CGRect(x: ox - half + dx, y: gy, width: half * 2, height: 0.9))
                gy += 2.2 + depth * 2
                i += 1
            }
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 0.6))
                layer.fill(glints, with: .linearGradient(
                    Gradient(colors: [color.color.opacity(strength), color.color.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: water), endPoint: CGPoint(x: 0, y: water + 34)))
            }
        }

        // A fine bright line where the water meets the sky.
        ctx.fill(Path(CGRect(x: 0, y: water - 0.25, width: w, height: 0.5)),
                 with: .color(palette.glowColor.opacity(0.22)))

        // The hills behind, then the skyline itself, crisp, with its windows.
        drawHills(&ctx, layers, depth: depth, ground: water, night: night)
        // The far side of the city, so there's depth here too.
        ctx.fill(layers.far.path, with: .color(depth.at(Depth.far).color))
        ctx.fill(skyline.path, with: .color(building.color))
        if night > 0 { fillWindows(&ctx, lit, clip: skyline.path, alpha: 0.9 * night, time: still ? nil : time) }
        for (p, on) in waking { ctx.fill(p, with: .color(lamp.opacity(0.95 * on))) }
    }
}

/// A city's lit windows, in groups that twinkle out of step.
struct LitWindows {
    static let groups = 12
    let groups: [Path]
    let all: Path
    static let empty = LitWindows(groups: [], all: Path())

    /// 0 most of the time, easing up to 1 and back once a `period`: a smooth dip that takes
    /// a little over a third of it, so a light fades down and comes back.
    static func dip(_ t: Double, period: Double, phase: Double) -> Double {
        let wave = 0.5 + 0.5 * sin(t * 2 * .pi / period + phase)
        let x = max(0, wave - 0.7) / 0.3
        return x * x * (3 - 2 * x)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var store: [String: LitWindows] = [:]
    static func cached(_ key: String, _ make: () -> LitWindows) -> LitWindows {
        lock.lock(); if let hit = store[key] { lock.unlock(); return hit }; lock.unlock()
        let made = make()
        lock.lock(); if store.count > 24 { store.removeAll() }; store[key] = made; lock.unlock()
        return made
    }
}

/// Mosques, minarets and domes the city skylines and landmarks are built from.
enum Skyline {
    static func mosque(_ p: inout Path, cx: CGFloat, ground: CGFloat, scale s: CGFloat,
                               rng: inout SeededRandom, lights: inout [CGPoint]) {
        let hallW = CGFloat(rng.range(34, 52)) * s
        let hallH = CGFloat(rng.range(9, 13)) * s
        p.addRect(CGRect(x: cx - hallW / 2, y: ground - hallH, width: hallW, height: hallH + 2))

        // Drum and main dome; onion-shaped some days, round others.
        let drumW = hallW * CGFloat(rng.range(0.38, 0.5))
        let drumH = CGFloat(rng.range(3, 6)) * s
        let drumTop = ground - hallH - drumH
        p.addRect(CGRect(x: cx - drumW / 2, y: drumTop, width: drumW, height: drumH + 1))
        let r = drumW * 0.56
        let pointed = rng.chance(0.5)
        if pointed { onion(&p, cx: cx, base: drumTop, r: r) } else { dome(&p, cx: cx, base: drumTop, r: r) }
        // Finial.
        let tip = drumTop - r * (pointed ? 1.25 : 0.95)
        p.addRect(CGRect(x: cx - 0.5, y: tip - 4 * s, width: 1, height: 4 * s + 1))
        p.addEllipse(in: CGRect(x: cx - 1.3, y: tip - 6 * s, width: 2.6, height: 2.6))

        // Side domes.
        if rng.chance(0.7) {
            let sr = r * 0.45
            dome(&p, cx: cx - hallW * 0.32, base: ground - hallH, r: sr)
            dome(&p, cx: cx + hallW * 0.32, base: ground - hallH, r: sr)
        }

        // Minarets: one or two, sometimes pointed, sometimes domed.
        let mh = CGFloat(rng.range(30, 46)) * s
        let mw = CGFloat(rng.range(3, 4.2)) * s
        let both = rng.chance(0.65)
        minaret(&p, x: cx - hallW / 2 - mw * 0.2, ground: ground, height: mh, width: mw, rng: &rng)
        if both { minaret(&p, x: cx + hallW / 2 + mw * 0.2, ground: ground, height: mh, width: mw, rng: &rng) }

        // Arched windows glow at night.
        let windows = Int(rng.range(2, 5))
        for i in 0..<windows {
            let fx = (CGFloat(i) + 0.5) / CGFloat(windows)
            lights.append(CGPoint(x: cx - hallW * 0.4 + hallW * 0.8 * fx, y: ground - hallH * 0.45))
        }
    }

    static func minaret(_ p: inout Path, x: CGFloat, ground: CGFloat, height h: CGFloat, width w: CGFloat,
                                rng: inout SeededRandom) {
        let top = ground - h
        p.addRect(CGRect(x: x - w / 2, y: top, width: w, height: h + 2))
        // Balcony.
        let by = top + h * CGFloat(rng.range(0.22, 0.32))
        p.addRect(CGRect(x: x - w * 0.9, y: by, width: w * 1.8, height: 1.6))
        // Cap.
        if rng.chance(0.55) {
            var cone = Path()
            cone.move(to: CGPoint(x: x - w * 0.6, y: top))
            cone.addLine(to: CGPoint(x: x, y: top - w * 2.4))
            cone.addLine(to: CGPoint(x: x + w * 0.6, y: top))
            cone.closeSubpath()
            p.addPath(cone)
        } else {
            dome(&p, cx: x, base: top, r: w * 0.62)
            p.addRect(CGRect(x: x - 0.4, y: top - w * 0.62 - 3, width: 0.8, height: 3))
        }
    }

    static func dome(_ p: inout Path, cx: CGFloat, base: CGFloat, r: CGFloat) {
        var d = Path()
        d.move(to: CGPoint(x: cx - r, y: base + 0.5))
        d.addArc(center: CGPoint(x: cx, y: base + 0.5), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        d.closeSubpath()
        p.addPath(d)
    }

    static func onion(_ p: inout Path, cx: CGFloat, base: CGFloat, r: CGFloat) {
        var d = Path()
        d.move(to: CGPoint(x: cx - r * 0.85, y: base + 0.5))
        d.addCurve(to: CGPoint(x: cx, y: base - r * 1.3),
                   control1: CGPoint(x: cx - r * 1.35, y: base - r * 0.7),
                   control2: CGPoint(x: cx - r * 0.2, y: base - r * 0.95))
        d.addCurve(to: CGPoint(x: cx + r * 0.85, y: base + 0.5),
                   control1: CGPoint(x: cx + r * 0.2, y: base - r * 0.95),
                   control2: CGPoint(x: cx + r * 1.35, y: base - r * 0.7))
        d.closeSubpath()
        p.addPath(d)
    }
}

/// Skylines are generated once per day/city/width and reused; the scene redraws often
/// (scrubbing changes the colours every frame) but the shapes never change within a day.
enum SkylineCache {
    struct Layers {
        let hills, closeHills: Path; let snow: [(Path, CGFloat)]; let far, mid, near: SkylineDrawing
        /// The main skyline mirrored in the water, worked out once instead of every frame.
        let reflection: Path
    }

    /// The reflection: flipped about the waterline and slightly squashed.
    static func flip(about water: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: 0, y: water).scaledBy(x: 1, y: -0.72).translatedBy(x: 0, y: -water)
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var store: [String: Layers] = [:]

    static func layers(seed: UInt64, city: City?, width w: CGFloat, ground g: CGFloat) -> Layers {
        // Away from the known cities the skyline is one place, not a new one each day.
        // Mixed with the city, so the far haze and near roofs differ from city to city too.
        let seed = city == nil ? 7 : seed ^ (city?.id.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 } ?? 0)
        let key = "\(seed)|\(city?.id ?? "-")|\(Int(w))|\(Int(g))"
        lock.lock(); defer { lock.unlock() }
        if let hit = store[key] { return hit }
        var rng = SeededRandom(seed: seed)
        var farRng = SeededRandom(seed: seed &+ 911)
        var nearRng = SeededRandom(seed: seed &+ 4242)
        let mid = CitySkyline.build(city: city, rng: &rng, width: w, ground: g)
        let ranges = CitySkyline.mountains(city: city, width: w, ground: g)
        let flatMid = flat(mid)
        let layers = Layers(hills: flat(ranges.far), closeHills: flat(ranges.close),
                            snow: ranges.snow.map { (flat($0.0), $0.1) },
                            far: flat(CitySkyline.backdrop(city: city, rng: &farRng, width: w, ground: g - 2)),
                            mid: flatMid,
                            near: flat(CitySkyline.foreground(city: city, rng: &nearRng, width: w, ground: g + 9, water: mid.water)),
                            reflection: flatMid.path.applying(flip(about: g)))
        if store.count > 8 { store.removeAll() }
        store[key] = layers
        return layers
    }

    /// The skylines are built with path unions, subtractions and intersections, which SwiftUI
    /// keeps as a recipe and works out again (a polygon clip) every time the path is drawn,
    /// measured or clipped to: 24 times a second while open, most of Halo's CPU. Walking the
    /// elements once turns the recipe into a plain outline that draws as is.
    private static func flat(_ path: Path) -> Path {
        var out = Path()
        path.forEach { e in
            switch e {
            case .move(let p): out.move(to: p)
            case .line(let p): out.addLine(to: p)
            case .quadCurve(let p, let c): out.addQuadCurve(to: p, control: c)
            case .curve(let p, let c1, let c2): out.addCurve(to: p, control1: c1, control2: c2)
            case .closeSubpath: out.closeSubpath()
            }
        }
        return out
    }

    private static func flat(_ d: SkylineDrawing) -> SkylineDrawing {
        var d = d
        d.path = flat(d.path)
        return d
    }
}
