import SwiftUI

/// Everything the tasbih can be: liquid that fills, a tree that grows, or the moon waxing.
enum TasbihStyle: String, CaseIterable, Identifiable {
    case water, frosted, ember, olive, palm, sidr, wheat, moon
    var id: String { rawValue }

    var title: String {
        switch self {
        case .water: "Water"
        case .frosted: "Glass"
        case .ember: "Ember"
        case .olive: "Olive"
        case .palm: "Date palm"
        case .sidr: "Sidr"
        case .wheat: "Wheat"
        case .moon: "Moon"
        }
    }

    var symbol: String {
        switch self {
        case .water: "drop.fill"
        case .frosted: "drop.halffull"
        case .ember: "flame.fill"
        case .olive, .sidr: "tree.fill"
        case .palm: "leaf.fill"
        case .wheat: "camera.macro"
        case .moon: "moon.fill"
        }
    }

    /// A line of why, shown quietly under the count.
    var note: String {
        switch self {
        case .water, .frosted: "Sins forgiven, though they be like the foam of the sea. · Muslim 597"
        case .ember: "Light upon light. · Quran 24:35"
        case .olive: "A blessed olive tree, neither of the east nor of the west. · Quran 24:35"
        case .palm: "SubhanAllahi wa bihamdihi plants a palm in Paradise. · Tirmidhi 3464"
        case .sidr: "By the lote tree of the utmost boundary. · Quran 53:14"
        case .wheat: "Seven ears, in each a hundred grains. · Quran 2:261"
        case .moon: "And the moon, We have determined for it phases. · Quran 36:39"
        }
    }

    var isLiquid: Bool { self == .water || self == .frosted || self == .ember }
    var fluid: FluidStyle { self == .ember ? .ember : self == .frosted ? .frosted : .water }
}

extension TasbihModel {
    /// How far through the hundred, counting drops as they settle: after salah, the three
    /// rounds make one whole; a free count grows across each hundred.
    func growth(at t: Double) -> Double {
        let level = level(at: t).level
        switch mode {
        case .afterSalah:
            if finished { return 1 }
            let before = Dhikr.allCases.prefix(round).reduce(0) { $0 + $1.target }
            return min(1, (Double(before) + level * Double(target)) / 100)
        case .free: return level
        }
    }

    /// Light rising from each tap to `to`, for the tree and the moon.
    func motes(at t: Double, to target: CGPoint) -> [(CGPoint, Double)] {
        drops.compactMap { d in
            let a = (t - d.tapped) / max(0.2, d.lands - d.tapped)
            guard a > 0, a < 1 else { return nil }
            let e = a * a * (3 - 2 * a)
            let x = d.x + (target.x - d.x) * CGFloat(e) + CGFloat(sin(a * .pi) * 18 * (Double(d.id % 3) - 1))
            let y = d.y0 + 60 + (target.y - d.y0 - 60) * CGFloat(e)
            return (CGPoint(x: x, y: y), sin(a * .pi))
        }
    }
}

private func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

// MARK: - Trees

/// A tree drawn in light: trunk and branches as glowing strokes, leaves as small marks of the
/// hour's colour, fruit as brighter beads. It grows from a sapling as the count fills, and
/// sways a little in a breeze.
struct TreeLayer: View {
    let model: TasbihModel
    let style: TasbihStyle
    let t: Double
    let colour: RGB
    let glow: RGB

    var body: some View {
        Canvas { ctx, size in
            // Never empty: at zero it is already a sapling with its first leaves.
            let g = 0.16 + 0.84 * pow(model.growth(at: t), 0.7)
            let base = CGPoint(x: size.width / 2, y: size.height - 92)
            drawGround(&ctx, size: size, y: base.y)
            if style == .palm { drawPalm(&ctx, base: base, size: size, g: g) }
            else { drawBranching(&ctx, base: base, size: size, g: g) }
            ctx.blendMode = .plusLighter
            for (p, a) in model.motes(at: t, to: CGPoint(x: base.x, y: base.y - size.height * 0.3 * CGFloat(0.4 + 0.6 * g))) {
                spark(&ctx, at: p, alpha: a)
            }
        }
        .allowsHitTesting(false)
    }

    private func drawGround(_ ctx: inout GraphicsContext, size: CGSize, y: CGFloat) {
        var line = Path()
        line.move(to: CGPoint(x: 24, y: y))
        line.addLine(to: CGPoint(x: size.width - 24, y: y))
        ctx.stroke(line, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.4), .clear]),
                                               startPoint: CGPoint(x: 24, y: y), endPoint: CGPoint(x: size.width - 24, y: y)),
                   lineWidth: 0.75)
        ctx.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 70, y: y - 6, width: 140, height: 12)),
                 with: .radialGradient(Gradient(colors: [glow.color.opacity(0.25), .clear]), center: CGPoint(x: size.width / 2, y: y),
                                       startRadius: 0, endRadius: 70))
    }

    private struct Branch { let a, b: CGPoint; let width: CGFloat; let birth: Double; let tip: Bool; let depth: Int; let seed: UInt64 }

    private struct Spec { let depth: Int; let spread: Double; let decay: Double; let trunk: Double; let lean: Double }

    private var spec: Spec {
        switch style {
        case .olive: Spec(depth: 5, spread: 0.62, decay: 0.74, trunk: 0.17, lean: 0.1)
        default: Spec(depth: 6, spread: 0.72, decay: 0.7, trunk: 0.15, lean: 0.0)
        }
    }

    /// The tree's shape, the same every time for its kind: seeded.
    private func branches(height: CGFloat) -> [Branch] {
        let s = spec
        var rng = SeededRandom(seed: style == .olive ? 23 : 57)
        var out: [Branch] = []
        func grow(_ from: CGPoint, _ angle: Double, _ length: CGFloat, _ width: CGFloat, _ depth: Int, _ birth: Double) {
            let to = CGPoint(x: from.x + length * CGFloat(sin(angle)), y: from.y - length * CGFloat(cos(angle)))
            let tip = depth == s.depth
            out.append(Branch(a: from, b: to, width: width, birth: birth, tip: tip, depth: depth, seed: UInt64(out.count) &* 977))
            guard !tip else { return }
            let kids = depth == 0 ? 3 : (rng.chance(0.35) ? 3 : 2)
            for k in 0..<kids {
                let side = kids == 1 ? 0 : Double(k) / Double(kids - 1) * 2 - 1
                let a = angle * 0.55 + side * s.spread * rng.range(0.7, 1.15) + rng.range(-0.12, 0.12)
                let l = length * CGFloat(s.decay * rng.range(0.82, 1.08))
                grow(to, a, l, width * 0.66, depth + 1, birth + 0.45 / Double(s.depth) + rng.range(0, 0.02))
            }
        }
        grow(.zero, s.lean, height * CGFloat(s.trunk), 7, 0, 0)
        return out
    }

    private func drawBranching(_ ctx: inout GraphicsContext, base: CGPoint, size: CGSize, g: Double) {
        let scale = CGFloat(0.42 + 0.58 * ease(g / 0.85))
        let all = branches(height: size.height)
        let sway = sin(t * 0.7) * 0.012 + sin(t * 1.3) * 0.006
        func place(_ p: CGPoint, depth: Int) -> CGPoint {
            // Higher up, the breeze moves it more.
            let lift = -p.y * scale
            let dx = CGFloat(sway) * lift * CGFloat(depth) * 0.25
            return CGPoint(x: base.x + p.x * scale + dx, y: base.y + p.y * scale)
        }
        // Branches: a soft glow, then the bright line.
        var wood = Path(), thin = Path()
        var tips: [(CGPoint, Double, UInt64)] = []
        for br in all {
            let f = ease((g - br.birth) / 0.16)
            guard f > 0 else { continue }
            let a = place(br.a, depth: br.depth), b0 = place(br.b, depth: br.depth + 1)
            let b = CGPoint(x: a.x + (b0.x - a.x) * CGFloat(f), y: a.y + (b0.y - a.y) * CGFloat(f))
            var p = Path()
            p.move(to: a)
            // A gentle bend, so the olive's wood twists.
            let bend = CGFloat(style == .olive ? 0.18 : 0.08) * (br.depth % 2 == 0 ? 1 : -1)
            let mid = CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * bend, y: (a.y + b.y) / 2 - (b.x - a.x) * bend)
            p.addQuadCurve(to: b, control: mid)
            if br.depth < 2 { wood.addPath(p) } else { thin.addPath(p) }
            if br.depth >= spec.depth - 2 { tips.append((b, f, br.seed)) }
        }
        let woodColour = RGB(0xFFF4E6).mix(colour, 0.25).color
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 5))
            l.stroke(wood, with: .color(glow.color.opacity(0.5)), lineWidth: 7 * scale)
            l.stroke(thin, with: .color(glow.color.opacity(0.35)), lineWidth: 3)
        }
        ctx.stroke(wood, with: .color(woodColour.opacity(0.85)), style: StrokeStyle(lineWidth: max(1.2, 3.4 * scale), lineCap: .round))
        if style == .olive {
            // The olive's trunk is several strands twisted together.
            ctx.stroke(wood.offsetBy(dx: 2 * scale, dy: 0), with: .color(woodColour.opacity(0.4)),
                       style: StrokeStyle(lineWidth: max(0.8, 1.4 * scale), lineCap: .round))
        }
        ctx.stroke(thin, with: .color(woodColour.opacity(0.7)), style: StrokeStyle(lineWidth: 1, lineCap: .round))

        // Leaves: each tip grows a cluster as its branch arrives; the canopy fills with the count.
        let leafColour = style == .olive ? colour.mix(RGB(0xE8F0F2), 0.45) : colour.mix(RGB(0xFFFFFF), 0.15)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: glow.color.opacity(0.8), radius: 4))
            for (p, f, seed) in tips {
                var rng = SeededRandom(seed: seed &+ 5)
                let count = style == .olive ? 7 : 6
                for k in 0..<count {
                    let born = Double(k) / Double(count) * 0.5
                    let lf = ease((f - born) / 0.4)
                    guard lf > 0 else { continue }
                    let ang = rng.range(0, 2 * .pi)
                    let dist = CGFloat(rng.range(2, style == .olive ? 11 : 9))
                    let c = CGPoint(x: p.x + cos(ang) * dist + CGFloat(sin(t * 1.4 + Double(k))) * 0.8,
                                    y: p.y + sin(ang) * dist * 0.8)
                    let flutter = sin(t * 2.1 + Double(seed % 13) + Double(k)) * 0.15
                    if style == .olive {
                        // Narrow, silvered leaves.
                        let len = CGFloat(5.5 * lf), wid = CGFloat(1.6 * lf)
                        let rect = CGRect(x: -len / 2, y: -wid / 2, width: len, height: wid)
                        var leaf = Path(ellipseIn: rect)
                        leaf = leaf.applying(CGAffineTransform(rotationAngle: CGFloat(ang + flutter)))
                            .applying(CGAffineTransform(translationX: c.x, y: c.y))
                        l.fill(leaf, with: .color(leafColour.color.opacity(0.85)))
                    } else {
                        // Sidr: small round leaves, dense.
                        let r = CGFloat(1.35 * lf)
                        l.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                               with: .color(leafColour.color.opacity(0.55)))
                    }
                }
                // Fruit late in the count: dark olives, or the sidr's small golden nabq.
                let fruit = ease((g - 0.72) / 0.2)
                if fruit > 0, seed % 3 == 0 {
                    let r = CGFloat((style == .olive ? 2.1 : 1.9) * fruit)
                    let c = CGPoint(x: p.x + CGFloat(seed % 7) - 3, y: p.y + 5)
                    let fc = style == .olive ? RGB(0x6A5A8C).mix(colour, 0.3) : RGB(0xFFC46B)
                    l.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 1.2, width: r * 2, height: r * 2.4)),
                           with: .color(fc.color))
                    l.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.4, y: c.y - r * 0.8, width: r * 0.6, height: r * 0.6)),
                           with: .color(.white.opacity(0.7)))
                }
            }
        }
        drawFalling(&ctx, canopy: tips.map(\.0), ground: base.y)
    }

    /// With each count, one leaf of light lets go and drifts down: the sins that fall away
    /// with dhikr like leaves from a tree in winter (Tirmidhi 3533).
    private func drawFalling(_ ctx: inout GraphicsContext, canopy: [CGPoint], ground: CGFloat) {
        guard !canopy.isEmpty else { return }
        let leafColour = style == .olive ? colour.mix(RGB(0xE8F0F2), 0.45) : colour.mix(RGB(0xFFFFFF), 0.15)
        for d in model.drops {
            let a = t - d.lands
            guard a > 0, a < 3.6 else { continue }
            let from = canopy[(d.id * 7) % canopy.count]
            let q = a / 3.6
            let y = from.y + (ground - from.y) * CGFloat(q)
            let x = from.x + CGFloat(sin(a * 2.2 + Double(d.id)) * 14 * q) + CGFloat(q * 10 * (d.id % 2 == 0 ? 1 : -1))
            let alpha = min(1, a * 4) * (1 - pow(q, 3)) * 0.85
            let spin = CGFloat(a * 2.6 + Double(d.id))
            var leaf = Path(ellipseIn: CGRect(x: -3, y: -1, width: 6, height: 2))
            leaf = leaf.applying(CGAffineTransform(rotationAngle: spin)).applying(CGAffineTransform(translationX: x, y: y))
            ctx.fill(leaf, with: .color(leafColour.color.opacity(alpha)))
        }
    }

    private func drawPalm(_ ctx: inout GraphicsContext, base: CGPoint, size: CGSize, g: Double) {
        let height = size.height * 0.42 * CGFloat(0.2 + 0.8 * ease(g / 0.8))
        let sway = CGFloat(sin(t * 0.6) * 3 + sin(t * 1.1) * 1.2)
        // Young, it is a short straight shoot; the trunk's curve comes with height.
        let bend = min(1, height / 120)
        let top = CGPoint(x: base.x + (14 + sway) * bend, y: base.y - height)
        let control = CGPoint(x: base.x - 10 * bend, y: base.y - height * 0.55)
        var trunk = Path()
        trunk.move(to: base)
        trunk.addQuadCurve(to: top, control: control)
        let woodColour = RGB(0xFFF4E6).mix(colour, 0.25).color
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 5))
            l.stroke(trunk, with: .color(glow.color.opacity(0.5)), lineWidth: 8)
        }
        ctx.stroke(trunk, with: .color(woodColour.opacity(0.85)), style: StrokeStyle(lineWidth: 1.4 + 1.8 * bend, lineCap: .round))
        // The trunk's rings, where old fronds fell.
        let rings = Int(height / 7)
        for i in 1..<max(2, rings) {
            let q = CGFloat(i) / CGFloat(max(2, rings))
            let p = CGPoint(x: (1 - q) * (1 - q) * base.x + 2 * (1 - q) * q * control.x + q * q * top.x,
                            y: (1 - q) * (1 - q) * base.y + 2 * (1 - q) * q * control.y + q * q * top.y)
            var r = Path()
            r.move(to: CGPoint(x: p.x - 3.2, y: p.y + 1))
            r.addLine(to: CGPoint(x: p.x + 3.2, y: p.y - 1))
            ctx.stroke(r, with: .color(woodColour.opacity(0.45)), lineWidth: 0.8)
        }
        // Fronds: each arches out from the crown and droops, its leaflets drawn as fine lines.
        let fronds = 11
        let leafColour = colour.mix(RGB(0xFFFFFF), 0.15)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: glow.color.opacity(0.8), radius: 4))
            for i in 0..<fronds {
                // The first two fronds are there from the start.
                let born = i < 2 ? -0.2 : Double(i) / Double(fronds) * 0.75
                let f = ease((g - born) / 0.22)
                guard f > 0 else { continue }
                let side: Double = i % 2 == 0 ? 1 : -1
                let spread = (Double(i / 2) / Double(fronds / 2)) * 1.5 + 0.15
                let angle = side * spread + sin(t * 0.9 + Double(i)) * 0.03
                let length = CGFloat(30 + 30 * f) * CGFloat(0.6 + 0.4 * ease(g))
                let tip = CGPoint(x: top.x + CGFloat(sin(angle)) * length,
                                  y: top.y - CGFloat(cos(angle)) * length * 0.55 + length * 0.45 * CGFloat(abs(sin(angle))))
                let mid = CGPoint(x: top.x + CGFloat(sin(angle)) * length * 0.55, y: top.y - length * 0.42)
                var rib = Path()
                rib.move(to: top)
                rib.addQuadCurve(to: tip, control: mid)
                l.stroke(rib, with: .color(leafColour.color.opacity(0.9)), lineWidth: 1.1)
                for k in 1..<10 {
                    let q = CGFloat(k) / 10
                    let p = CGPoint(x: (1 - q) * (1 - q) * top.x + 2 * (1 - q) * q * mid.x + q * q * tip.x,
                                    y: (1 - q) * (1 - q) * top.y + 2 * (1 - q) * q * mid.y + q * q * tip.y)
                    let len = CGFloat(7 * (1 - Double(q) * 0.6) * f)
                    for s in [-1.0, 1.0] {
                        var leaflet = Path()
                        leaflet.move(to: p)
                        leaflet.addLine(to: CGPoint(x: p.x + CGFloat(s) * len * 0.5, y: p.y + len))
                        l.stroke(leaflet, with: .color(leafColour.color.opacity(0.6)), lineWidth: 0.7)
                    }
                }
            }
            // Dates hang in amber clusters once it's grown.
            let fruit = ease((g - 0.75) / 0.2)
            if fruit > 0 {
                var rng = SeededRandom(seed: 9)
                for c in [-1.0, 1.0] {
                    for _ in 0..<9 {
                        let r = CGFloat(1.8 * fruit)
                        let p = CGPoint(x: top.x + CGFloat(c) * CGFloat(rng.range(3, 10)), y: top.y + CGFloat(rng.range(4, 14)))
                        l.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r * 1.3, width: r * 2, height: r * 2.6)),
                               with: .color(RGB(0xFFB45A).color))
                    }
                }
            }
        }
    }

    private func spark(_ ctx: inout GraphicsContext, at p: CGPoint, alpha: Double) {
        let r: CGFloat = 7
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(Gradient(colors: [glow.color.opacity(0.6 * alpha), .clear]), center: p, startRadius: 0, endRadius: r))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.2, y: p.y - 1.2, width: 2.4, height: 2.4)), with: .color(.white.opacity(alpha)))
    }
}

// MARK: - Moon

/// The moon waxing across the hundred, drawn the way Apple draws space: deep black, fine
/// stars, and a moon shaded by its own light. Grey highlands, the darker seas in their real
/// places, the limb darkening toward the edge, a soft terminator, and the unlit side faintly
/// there by earthshine.
struct MoonLayer: View {
    let model: TasbihModel
    let t: Double

    var body: some View {
        let g = model.growth(at: t)
        let phase = 0.06 + 0.44 * g
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) * 0.3
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.46)
            ZStack {
                Canvas { ctx, size in
                    var rng = SeededRandom(seed: 3)
                    for _ in 0..<90 {
                        let p = CGPoint(x: CGFloat(rng.next()) * size.width, y: CGFloat(rng.next()) * size.height)
                        let s = CGFloat(rng.range(0.4, 1.3))
                        let a = rng.range(0.15, 0.7) * (0.85 + 0.15 * sin(t * rng.range(0.4, 1.2) + rng.next() * 6))
                        guard hypot(p.x - c.x, p.y - c.y) > r + 6 else { continue }
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)), with: .color(.white.opacity(a)))
                    }
                    ctx.blendMode = .plusLighter
                    for (p, a) in model.motes(at: t, to: c) {
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.1, y: p.y - 1.1, width: 2.2, height: 2.2)), with: .color(.white.opacity(a)))
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)),
                                 with: .radialGradient(Gradient(colors: [.white.opacity(0.25 * a), .clear]), center: p,
                                                       startRadius: 0, endRadius: 6))
                    }
                }
                ZStack {
                    // The unlit side, by earthshine.
                    MoonFace(radius: r).opacity(0.07)
                    // The lit side, its edge softened like a real terminator.
                    MoonFace(radius: r)
                        .mask(MoonLitShape(phase: phase).blur(radius: r * 0.035))
                }
                .frame(width: r * 2, height: r * 2)
                .shadow(color: .white.opacity(0.06 + 0.1 * g), radius: 18)
                .position(c)
                .animation(Motion.slow, value: phase)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The full face of the moon: highlands, seas and a few bright craters, all soft gradients.
struct MoonFace: View {
    let radius: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let d = size.width, rect = CGRect(origin: .zero, size: size)
            let disc = Path(ellipseIn: rect)
            ctx.clip(to: disc)
            // Highlands, lit from the front, darkening to the limb.
            ctx.fill(disc, with: .radialGradient(Gradient(stops: [
                .init(color: Color(hex: 0xEEEFF1), location: 0), .init(color: Color(hex: 0xD3D5DA), location: 0.6),
                .init(color: Color(hex: 0x9A9DA6), location: 1)]),
                center: CGPoint(x: d * 0.46, y: d * 0.44), startRadius: 0, endRadius: d * 0.56))
            // The seas, where they are: Imbrium, Serenitatis, Tranquillitatis, Crisium,
            // Procellarum, Nubium, Fecunditatis.
            let seas: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
                (0.38, 0.30, 0.17, 0.13, 0.55), (0.56, 0.32, 0.09, 0.08, 0.5), (0.63, 0.44, 0.11, 0.08, 0.5),
                (0.80, 0.36, 0.06, 0.05, 0.55), (0.22, 0.50, 0.13, 0.22, 0.42), (0.42, 0.66, 0.10, 0.07, 0.38),
                (0.72, 0.58, 0.07, 0.09, 0.4), (0.50, 0.48, 0.06, 0.05, 0.35)]
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: d * 0.025))
                for s in seas {
                    let e = CGRect(x: (s.0 - s.2) * d, y: (s.1 - s.3) * d, width: s.2 * 2 * d, height: s.3 * 2 * d)
                    l.fill(Path(ellipseIn: e), with: .radialGradient(
                        Gradient(colors: [Color(hex: 0x7C808B).opacity(s.4), Color(hex: 0x8A8E98).opacity(s.4 * 0.5), .clear]),
                        center: CGPoint(x: e.midX, y: e.midY), startRadius: 0, endRadius: max(e.width, e.height) * 0.6))
                }
            }
            // Tycho and Copernicus: small bright craters with a faint ray of light.
            for (x, y, k) in [(0.44, 0.82, 1.0), (0.33, 0.47, 0.7), (0.24, 0.40, 0.5)] as [(CGFloat, CGFloat, Double)] {
                let p = CGPoint(x: x * d, y: y * d), rr = d * 0.018
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - rr * 3, y: p.y - rr * 3, width: rr * 6, height: rr * 6)),
                         with: .radialGradient(Gradient(colors: [.white.opacity(0.25 * k), .clear]), center: p, startRadius: 0, endRadius: rr * 3))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)),
                         with: .radialGradient(Gradient(colors: [.white.opacity(0.8 * k), Color(hex: 0xBFC2C9).opacity(0.4)]),
                                               center: p, startRadius: 0, endRadius: rr))
            }
            // The limb: a last soft darkening at the very edge.
            ctx.stroke(disc, with: .color(.black.opacity(0.18)), lineWidth: d * 0.02)
        }
        .frame(width: radius * 2, height: radius * 2)
    }
}

// MARK: - Wheat

/// One grain sprouting seven ears (Quran 2:261): a fan of stalks rises from a single seed, and
/// each ear fills with grains as the count grows. It moves in the wind like a field.
struct WheatLayer: View {
    let model: TasbihModel
    let t: Double
    let colour: RGB
    let glow: RGB

    var body: some View {
        Canvas { ctx, size in
            // At zero the first shoots are already up.
            let g = 0.2 + 0.8 * pow(model.growth(at: t), 0.6)
            let seed = CGPoint(x: size.width / 2, y: size.height - 92)
            // The ground and the seed.
            var line = Path()
            line.move(to: CGPoint(x: 24, y: seed.y))
            line.addLine(to: CGPoint(x: size.width - 24, y: seed.y))
            ctx.stroke(line, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.4), .clear]),
                                                   startPoint: CGPoint(x: 24, y: seed.y),
                                                   endPoint: CGPoint(x: size.width - 24, y: seed.y)), lineWidth: 0.75)
            ctx.fill(Path(ellipseIn: CGRect(x: seed.x - 3, y: seed.y - 2, width: 6, height: 4)), with: .color(colour.color))

            let stem = RGB(0xFFF4E6).mix(colour, 0.3).color
            let grainColour = colour.mix(RGB(0xFFFFFF), 0.25).color
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: glow.color.opacity(0.8), radius: 4))
                for i in 0..<7 {
                    let born = Double(i) / 7 * 0.35
                    let f = ease((g - born) / 0.35)
                    guard f > 0 else { continue }
                    let side = Double(i) / 6 * 2 - 1
                    let wind = sin(t * 0.8 + Double(i) * 0.5) * 0.05 + sin(t * 1.7 + Double(i)) * 0.02
                    let angle = side * 0.42 + wind
                    let height = CGFloat(125 + 85 * (1 - abs(side) * 0.4)) * CGFloat(0.35 + 0.65 * f)
                    let top = CGPoint(x: seed.x + CGFloat(sin(angle)) * height, y: seed.y - CGFloat(cos(angle)) * height)
                    let ctrl = CGPoint(x: seed.x + CGFloat(sin(angle * 0.4)) * height * 0.5, y: seed.y - height * 0.55)
                    var stalk = Path()
                    stalk.move(to: seed)
                    stalk.addQuadCurve(to: top, control: ctrl)
                    l.stroke(stalk, with: .color(stem.opacity(0.75)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    // A blade of leaf low on the stalk.
                    var blade = Path()
                    let lb = CGPoint(x: (seed.x + ctrl.x) / 2, y: (seed.y + ctrl.y) / 2)
                    blade.move(to: lb)
                    blade.addQuadCurve(to: CGPoint(x: lb.x + CGFloat(side >= 0 ? 16 : -16) * CGFloat(f), y: lb.y - 14 * CGFloat(f)),
                                       control: CGPoint(x: lb.x + CGFloat(side >= 0 ? 4 : -4), y: lb.y - 12))
                    l.stroke(blade, with: .color(stem.opacity(0.45)), lineWidth: 0.9)
                    // The ear: grains along the top, filling with the count.
                    let ear = ease((g - 0.15 - born) / 0.7)
                    guard ear > 0 else { continue }
                    let grains = Int((20 * ear).rounded())
                    let dir = CGPoint(x: CGFloat(sin(angle)), y: -CGFloat(cos(angle)))
                    for k in 0..<grains {
                        let along = CGFloat(k / 2) * 4.6
                        let s: CGFloat = k % 2 == 0 ? 1 : -1
                        let c = CGPoint(x: top.x - dir.x * along + dir.y * s * 2.8, y: top.y - dir.y * along - dir.x * s * 2.8 * -1)
                        let rot = CGFloat(angle) + s * 0.45
                        var grain = Path(ellipseIn: CGRect(x: -1.8, y: -3.4, width: 3.6, height: 6.8))
                        grain = grain.applying(CGAffineTransform(rotationAngle: rot)).applying(CGAffineTransform(translationX: c.x, y: c.y))
                        l.fill(grain, with: .color(grainColour.opacity(0.9)))
                    }
                    // Awns, fine as hair, once the ear is full.
                    if ear > 0.7 {
                        for k in 0..<5 {
                            let along = CGFloat(k) * 4
                            let base = CGPoint(x: top.x - dir.x * along, y: top.y - dir.y * along)
                            var awn = Path()
                            awn.move(to: base)
                            awn.addLine(to: CGPoint(x: base.x + dir.x * 12 + CGFloat(k % 2 == 0 ? 3 : -3), y: base.y + dir.y * 12))
                            l.stroke(awn, with: .color(stem.opacity(0.35 * (ear - 0.7) / 0.3)), lineWidth: 0.5)
                        }
                    }
                }
            }
            ctx.blendMode = .plusLighter
            for (p, a) in model.motes(at: t, to: CGPoint(x: seed.x, y: seed.y - 90)) {
                let r: CGFloat = 7
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [glow.color.opacity(0.6 * a), .clear]), center: p,
                                               startRadius: 0, endRadius: r))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.2, y: p.y - 1.2, width: 2.4, height: 2.4)), with: .color(.white.opacity(a)))
            }
        }
        .allowsHitTesting(false)
    }
}
