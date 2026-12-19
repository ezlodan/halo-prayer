import SwiftUI

/// The scenery under the sun path. By default, the city in depth: a hazy far city, the main
/// skyline with its landmarks and mosques, and low dark rooftops in front, all on flat
/// ground. The Waterfront style instead stands the skyline on water:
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
    var waterfront = false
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
            if waterfront && still {
                Canvas { ctx, size in draw(&ctx, size: size, time: 0) }
            } else if waterfront {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { tl in
                    let time = tl.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        draw(&ctx, size: size, time: time)
                    }
                }
            } else {
                Canvas { ctx, size in
                    drawCity(&ctx, size: size)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func litWindows(_ bodies: [CGRect], seed: UInt64, chance: Double) -> Path {
        var windows = Path()
        var wr = SeededRandom(seed: seed)
        for body in bodies {
            var y = body.minY + 2.2
            while y < body.maxY - 3 {
                var x = body.minX + 1.4
                while x < body.maxX - 1.6 {
                    if wr.chance(chance) { windows.addRect(CGRect(x: x, y: y, width: 1, height: 1.3)) }
                    x += 2.4
                }
                y += 3
            }
        }
        return windows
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

    /// City in depth: three layers of architecture, each a step closer and darker.
    private func drawCity(_ ctx: inout GraphicsContext, size: CGSize) {
        let w = size.width
        let g = horizon + 2
        let night = min(1, max(0, (palette.stars - 0.15) / 0.6)) * (1 - wakeAlpha)
        let lamp = Color(hex: 0xFFD08A)

        // Ground under everything.
        let groundTop = palette.hills[1].mix(palette.haze, 0.3)
        ctx.fill(Path(CGRect(x: 0, y: g, width: w, height: size.height - g)),
                 with: .linearGradient(Gradient(colors: [groundTop.color, palette.hills[3].color]),
                                       startPoint: CGPoint(x: 0, y: g), endPoint: CGPoint(x: 0, y: g + 40)))

        // 1. Far city in the haze, slightly raised so it shows behind the skyline.
        let layers = SkylineCache.layers(seed: seed, city: city, width: w, ground: g)
        let far = layers.far
        let farColor = palette.hills[0].mix(palette.haze, 0.6)
        risen(&ctx, by: rise.far, alpha: rise.farAlpha, above: g + 1, width: w) { c in
            if !layers.hills.isEmpty {
                c.fill(layers.hills, with: .linearGradient(Gradient(colors: [palette.hills[0].mix(palette.haze, 0.78).color, palette.haze.color]),
                                                           startPoint: CGPoint(x: 0, y: g - 40), endPoint: CGPoint(x: 0, y: g)))
            }
            c.fill(far.path, with: .linearGradient(Gradient(colors: [farColor.color, palette.haze.color]),
                                                   startPoint: CGPoint(x: 0, y: g - 40), endPoint: CGPoint(x: 0, y: g)))
            if night > 0 { c.fill(litWindows(far.bodies, seed: seed &+ 31, chance: 0.12), with: .color(lamp.opacity(0.4 * night))) }
        }

        // 2. The skyline: landmarks, towers, mosques and minarets.
        let mid = layers.mid
        let midColor = palette.hills[1].mix(palette.haze, 0.12)
        risen(&ctx, by: rise.mid, alpha: rise.midAlpha, above: g + 2, width: w) { c in
            c.fill(mid.path, with: .color(midColor.color))
            if night > 0 {
                // Moonlight catches the landmarks' edges, so at night they still lead the skyline
                // instead of sinking behind the lit streets.
                moonlight(&c, mid.landmarks, body: midColor, ground: g, night: night)
                c.fill(litWindows(mid.bodies, seed: seed &+ 77, chance: 0.22), with: .color(lamp.opacity(0.85 * night)))
            }
            for (p, on) in wakingWindows(mid.bodies, seed: seed &+ 99) { c.fill(p, with: .color(lamp.opacity(0.95 * on))) }
        }

        // The river under a bridge, widening towards the near bank.
        for r in mid.water {
            var river = Path()
            river.move(to: CGPoint(x: r.lowerBound, y: g - 0.5))
            river.addLine(to: CGPoint(x: r.upperBound, y: g - 0.5))
            river.addQuadCurve(to: CGPoint(x: r.upperBound + 6, y: g + 10), control: CGPoint(x: r.upperBound + 1, y: g + 6))
            river.addLine(to: CGPoint(x: r.lowerBound - 6, y: g + 10))
            river.addQuadCurve(to: CGPoint(x: r.lowerBound, y: g - 0.5), control: CGPoint(x: r.lowerBound - 1, y: g + 6))
            let sky = palette.skyBottom.mix(palette.haze, 0.35)
            ctx.fill(river, with: .linearGradient(Gradient(colors: [sky.mix(palette.hills[1], 0.12).color, sky.mix(palette.hills[2], 0.5).color]),
                                                  startPoint: CGPoint(x: 0, y: g), endPoint: CGPoint(x: 0, y: g + 10)))
            var ripples = Path()
            let span = r.upperBound - r.lowerBound
            for (u, dy, l) in [(0.16, 2.2, 0.2), (0.6, 3.4, 0.26), (0.3, 5.4, 0.3), (0.74, 7, 0.22)] as [(CGFloat, CGFloat, CGFloat)] {
                ripples.addRect(CGRect(x: r.lowerBound + span * u, y: g + dy, width: span * l, height: 0.6))
            }
            ctx.fill(ripples, with: .color(midColor.color.opacity(0.35)))
        }

        // A soft band of haze at street level separates the skyline from the rooftops.
        ctx.fill(Path(CGRect(x: 0, y: g - 6, width: w, height: 14)),
                 with: .linearGradient(Gradient(colors: [palette.haze.color.opacity(0), palette.haze.color.opacity(0.35),
                                                         palette.haze.color.opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: g - 6), endPoint: CGPoint(x: 0, y: g + 8)))

        // 3. Near rooftops, darkest, a little lower.
        let near = layers.near
        risen(&ctx, by: rise.near, alpha: rise.nearAlpha, above: g + 11, width: w) { c in
            c.fill(near.path, with: .color(palette.hills[2].mix(palette.hills[3], 0.4).color))
        }
        ctx.fill(Path(CGRect(x: 0, y: g + 9, width: w, height: size.height - g - 9)),
                 with: .linearGradient(Gradient(colors: [palette.hills[2].mix(palette.hills[3], 0.4).color, palette.hills[3].color]),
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

    /// At night the landmarks stay in front of the lit streets: a touch lighter than the
    /// buildings around them, with a faint moonlit edge above the ground line.
    private func moonlight(_ ctx: inout GraphicsContext, _ landmarks: Path, body: RGB, ground: CGFloat, night: Double) {
        guard !landmarks.isEmpty else { return }
        let moon = palette.haze.mix(RGB(0xFFFFFF), 0.55)
        ctx.fill(landmarks, with: .color(body.mix(moon, 0.16).color.opacity(night)))
        var edge = ctx
        edge.clip(to: Path(CGRect(x: -10, y: -200, width: 4000, height: ground - 1.5 + 200)))
        edge.clip(to: landmarks)
        // Drawn inside the silhouette only, so a spire never gets wider than itself.
        edge.stroke(landmarks, with: .color(moon.color.opacity(0.45 * night)), lineWidth: 1)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, time: Double) {
        let w = size.width
        let water = horizon + 1
        let night = min(1, max(0, (palette.stars - 0.15) / 0.6)) * (1 - wakeAlpha)

        // Water: the low sky's colour at the waterline, deepening below.
        let surface = palette.skyBottom.mix(palette.hills[2], 0.45)
        let deep = palette.hills[3].mix(palette.skyTop, 0.25)
        ctx.fill(Path(CGRect(x: 0, y: water, width: w, height: size.height - water)),
                 with: .linearGradient(Gradient(colors: [surface.color, deep.color]),
                                       startPoint: CGPoint(x: 0, y: water),
                                       endPoint: CGPoint(x: 0, y: water + 46)))

        let layers = SkylineCache.layers(seed: seed, city: city, width: w, ground: water)
        let skyline = layers.mid
        let building = palette.hills[1].mix(palette.haze, 0.12)

        // Lit windows: a sparse, seeded grid on each building (same every frame).
        var windows = Path()
        if night > 0 {
            var wr = SeededRandom(seed: seed &+ 77)
            for body in skyline.bodies {
                var y = body.minY + 2.2
                while y < body.maxY - 3 {
                    var x = body.minX + 1.4
                    while x < body.maxX - 1.6 {
                        if wr.chance(0.22) { windows.addRect(CGRect(x: x, y: y, width: 1, height: 1.3)) }
                        x += 2.4
                    }
                    y += 3
                }
            }
        }
        let lamp = Color(hex: 0xFFD08A)
        let waking = wakingWindows(skyline.bodies, seed: seed &+ 99)

        // Reflection: the skyline flipped about the waterline and slightly squashed, then cut
        // into thin horizontal ripples that drift sideways.
        let flip = CGAffineTransform(translationX: 0, y: water)
            .scaledBy(x: 1, y: -0.72)
            .translatedBy(x: 0, y: -water)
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
            layer.fill(skyline.path.applying(flip), with: .color(building.mix(surface, 0.25).color))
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
        if !layers.hills.isEmpty {
            ctx.fill(layers.hills, with: .linearGradient(Gradient(colors: [palette.hills[0].mix(palette.haze, 0.7).color, palette.haze.color]),
                                                         startPoint: CGPoint(x: 0, y: water - 40), endPoint: CGPoint(x: 0, y: water)))
        }
        // The far side of the city, so there's depth here too.
        ctx.fill(layers.far.path, with: .linearGradient(Gradient(colors: [palette.hills[0].mix(palette.haze, 0.6).color, palette.haze.color]),
                                                        startPoint: CGPoint(x: 0, y: water - 40), endPoint: CGPoint(x: 0, y: water)))
        ctx.fill(skyline.path, with: .color(building.color))
        if night > 0 {
            moonlight(&ctx, skyline.landmarks, body: building, ground: water, night: night)
            ctx.fill(windows, with: .color(lamp.opacity(0.85 * night)))
        }
        for (p, on) in waking { ctx.fill(p, with: .color(lamp.opacity(0.95 * on))) }
    }
}

/// Generates a skyline of domes, minarets and low houses. Same seed, same skyline.
enum Skyline {
    static func build(rng: inout SeededRandom, width: CGFloat, ground: CGFloat, lights: inout [CGPoint]) -> Path {
        var p = Path()

        // Low houses scattered along the hill.
        var x = CGFloat(rng.range(0, 20))
        while x < width {
            if rng.chance(0.55) {
                let w = CGFloat(rng.range(7, 16)), h = CGFloat(rng.range(4, 10))
                p.addRect(CGRect(x: x, y: ground - h, width: w, height: h + 2))
                if rng.chance(0.3) { dome(&p, cx: x + w / 2, base: ground - h, r: w * 0.32) }
                if rng.chance(0.5) { lights.append(CGPoint(x: x + w * CGFloat(rng.range(0.25, 0.75)), y: ground - h * 0.5)) }
            }
            x += CGFloat(rng.range(10, 26))
        }

        // One or two mosques, kept away from the very edges.
        let count = rng.chance(0.45) ? 2 : 1
        var used: [CGFloat] = []
        for _ in 0..<count {
            var cx = CGFloat(rng.range(0.14, 0.86)) * width
            if let other = used.first, abs(other - cx) < 90 { cx = other < width / 2 ? other + 110 : other - 110 }
            used.append(cx)
            mosque(&p, cx: cx, ground: ground, scale: CGFloat(rng.range(0.75, 1.15)), rng: &rng, lights: &lights)
        }

        // Sometimes a lone tower or minaret on its own.
        if rng.chance(0.5) {
            let tx = CGFloat(rng.range(0.05, 0.95)) * width
            minaret(&p, x: tx, ground: ground, height: CGFloat(rng.range(20, 32)), width: 3.2, rng: &rng)
        }
        return p
    }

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
    struct Layers { let hills: Path; let far, mid, near: SkylineDrawing }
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
        let layers = Layers(hills: CitySkyline.hills(city: city, width: w, ground: g),
                            far: CitySkyline.backdrop(city: city, rng: &farRng, width: w, ground: g - 2),
                            mid: mid,
                            near: CitySkyline.foreground(city: city, rng: &nearRng, width: w, ground: g + 9, water: mid.water))
        if store.count > 8 { store.removeAll() }
        store[key] = layers
        return layers
    }
}
