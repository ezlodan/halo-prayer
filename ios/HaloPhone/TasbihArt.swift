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

    /// A line of why, and where it's from, shown quietly under the count.
    var note: (text: String, source: String) {
        switch self {
        case .water, .frosted: ("Sins forgiven, though they be like the foam of the sea.", "Muslim 597")
        case .ember: ("Light upon light.", "Quran 24:35")
        case .olive: ("A blessed olive tree, neither of the east nor of the west.", "Quran 24:35")
        case .palm: ("SubhanAllahi wa bihamdihi plants a palm in Paradise.", "Tirmidhi 3464")
        case .sidr: ("By the lote tree of the utmost boundary.", "Quran 53:14")
        case .wheat: ("A seed sends up its shoot, and it stands firm on its stem.", "Quran 48:29")
        case .moon: ("And the moon, We have determined for it phases.", "Quran 36:39")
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

}

private func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }

/// Where the plants stand. Each rises from one point at the foot of the screen, dims as it passes
/// behind the count, and has the space between the title and the count to itself.
private enum PlantStage {
    static func root(_ size: CGSize) -> CGPoint { CGPoint(x: size.width / 2, y: size.height + 10) }
    /// Height above the foot where the count ends and the plant is in the clear.
    static func clear(_ size: CGSize) -> CGFloat { size.height * 0.39 }
    static var fade: LinearGradient {
        LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.56),
                               .init(color: .white.opacity(0.16), location: 0.64), .init(color: .white.opacity(0.16), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Branches

/// One branch, large, rising from the foot of the screen: an olive or a lote with broad shaded
/// leaves, or a palm's trunk under big fronds. It grows with the hundred, and every count lets
/// one leaf go, which drifts down past the count.
struct TreeLayer: View {
    let model: TasbihModel
    let style: TasbihStyle
    let t: Double
    let colour: RGB
    let glow: RGB

    private struct Leaf { let light: RGB, dark: RGB, length: CGFloat, width: CGFloat, belly: CGFloat }

    private var leaf: Leaf {
        switch style {
        case .olive: Leaf(light: RGB(0xD5E2C4), dark: RGB(0x5F7D58), length: 104, width: 25, belly: 0.45)
        case .sidr: Leaf(light: RGB(0xBFE39A), dark: RGB(0x3E7B3C), length: 82, width: 50, belly: 0.38)
        default: Leaf(light: RGB(0xC9E29A), dark: RGB(0x46763A), length: 120, width: 30, belly: 0.4)
        }
    }

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let g = ease(model.growth(at: t)) * 0.4 + model.growth(at: t) * 0.6
                // A soft light behind the crown, so it stands off the black.
                let c = CGPoint(x: size.width / 2, y: size.height * 0.36)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 260, y: c.y - 260, width: 520, height: 520)),
                         with: .radialGradient(Gradient(colors: [leaf.dark.color.opacity(0.26), leaf.dark.color.opacity(0)]),
                                               center: c, startRadius: 0, endRadius: 260))
                if style == .palm { palm(ctx, size, g) } else { sprig(ctx, size, g) }
            }
            .mask(PlantStage.fade)
            Canvas { ctx, size in falling(ctx, size) }
        }
        .allowsHitTesting(false)
    }

    // MARK: Olive and lote

    /// The branch's centre line at `s` points above the foot.
    private func stem(_ s: CGFloat, _ size: CGSize) -> CGPoint {
        let root = PlantStage.root(size), u = Double(s / size.height)
        let sway = sin(t * 0.55) * 5 * u * u
        return CGPoint(x: root.x + CGFloat(sin(u * 6.2) * 15 * u + sway), y: root.y - s)
    }

    private func sprig(_ ctx: GraphicsContext, _ size: CGSize, _ g: Double) {
        let grown = lerp(size.height * 0.53, size.height * 0.755, g)
        // The wood: a tapering body, lit from the left.
        var left: [CGPoint] = [], right: [CGPoint] = []
        var s: CGFloat = 0
        while s <= grown {
            let p = stem(s, size), half = max(0.9, 5.5 * (1 - s / grown * 0.86))
            left.append(CGPoint(x: p.x - half, y: p.y)); right.append(CGPoint(x: p.x + half, y: p.y))
            s += 6
        }
        var wood = Path()
        wood.addLines(left + right.reversed())
        wood.closeSubpath()
        ctx.fill(wood, with: .linearGradient(Gradient(colors: [RGB(0xC9B490).color, RGB(0x6E5A3E).color]),
                                             startPoint: CGPoint(x: size.width / 2 - 14, y: 0), endPoint: CGPoint(x: size.width / 2 + 16, y: 0)))
        // Leaves in pairs (olive) or turn about (lote), each opening as the branch passes it.
        let pairs = style == .olive
        let gap: CGFloat = pairs ? 44 : 33
        var i = 0
        var at = PlantStage.clear(size) + 8
        while at < grown - 6 {
            let open = ease(Double((grown - at) / 110))
            let sides: [CGFloat] = pairs ? [-1, 1] : [i % 2 == 0 ? -1 : 1]
            for side in sides {
                let breath = sin(t * 0.8 + Double(i) * 0.9 + Double(side)) * 0.035
                let angle = Double(side) * (1.12 - 0.35 * Double(at / size.height)) + breath
                drawLeaf(ctx, at: stem(at, size), angle: angle, scale: CGFloat(0.35 + 0.65 * open))
            }
            let ripe = ease((g - 0.55 - 0.03 * Double(i)) / 0.2)
            if ripe > 0, i % 2 == 1 { fruit(ctx, at: stem(at, size), side: i % 4 == 1 ? 1 : -1, scale: CGFloat(ripe)) }
            at += gap; i += 1
        }
        // The newest leaf, at the tip.
        drawLeaf(ctx, at: stem(grown - 3, size), angle: sin(t * 0.7) * 0.06 + 0.08, scale: 0.6)
    }

    private func fruit(_ ctx: GraphicsContext, at p: CGPoint, side: CGFloat, scale: CGFloat) {
        let olive = style == .olive
        let w = (olive ? 15 : 17) * scale, h = (olive ? 21 : 17) * scale
        let c = CGPoint(x: p.x + side * 15, y: p.y + 22)
        var twig = Path()
        twig.move(to: p)
        twig.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h / 2), control: CGPoint(x: c.x, y: p.y + 2))
        ctx.stroke(twig, with: .color(RGB(0x9A8560).color), lineWidth: 1.4)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)),
                 with: .radialGradient(Gradient(colors: olive ? [RGB(0xC7D08A).color, RGB(0x6F7F36).color, RGB(0x3A4420).color]
                                                              : [RGB(0xFFD59A).color, RGB(0xD9803A).color, RGB(0x8A4218).color]),
                                       center: CGPoint(x: c.x - w * 0.2, y: c.y - h * 0.22), startRadius: 0, endRadius: h * 0.75))
    }

    /// One leaf, pointing up from `p` then turned: two halves either side of the midrib, the lit
    /// one lighter, so it reads as a folded blade.
    private func drawLeaf(_ ctx: GraphicsContext, at p: CGPoint, angle: Double, scale: CGFloat, alpha: Double = 1) {
        let l = leaf, L = l.length * scale, W = l.width * scale / 2
        var c = ctx
        c.opacity = alpha
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .radians(angle))
        for side in [-1.0, 1.0] as [CGFloat] {
            var half = Path()
            half.move(to: .zero)
            half.addCurve(to: CGPoint(x: 0, y: -L), control1: CGPoint(x: side * W * 1.5, y: -L * l.belly * 0.55),
                          control2: CGPoint(x: side * W * 1.15, y: -L * (l.belly + 0.36)))
            half.closeSubpath()
            let lit = side < 0
            c.fill(half, with: .linearGradient(
                Gradient(colors: lit ? [l.dark.mix(l.light, 0.35).color, l.light.color] : [l.dark.mix(RGB(0x000000), 0.35).color, l.dark.mix(l.light, 0.35).color]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: -L)))
        }
        var rib = Path()
        rib.move(to: .zero); rib.addLine(to: CGPoint(x: 0, y: -L * 0.94))
        c.stroke(rib, with: .color(l.light.mix(RGB(0xFFFFFF), 0.4).color.opacity(0.55)), lineWidth: max(0.5, scale))
    }

    // MARK: Palm

    private func crown(_ size: CGSize, _ g: Double) -> CGPoint {
        CGPoint(x: size.width / 2 + CGFloat(sin(t * 0.5)) * 3, y: lerp(size.height * 0.44, size.height * 0.37, g))
    }

    private func palm(_ ctx: GraphicsContext, _ size: CGSize, _ g: Double) {
        let top = crown(size, g), root = PlantStage.root(size)
        let wide = lerp(15, 20, g), narrow = lerp(9, 12, g)
        var trunk = Path()
        trunk.move(to: CGPoint(x: root.x - wide, y: root.y))
        trunk.addCurve(to: CGPoint(x: top.x - narrow, y: top.y), control1: CGPoint(x: root.x - narrow, y: root.y - 180),
                       control2: CGPoint(x: top.x - narrow, y: top.y + 120))
        trunk.addLine(to: CGPoint(x: top.x + narrow, y: top.y))
        trunk.addCurve(to: CGPoint(x: root.x + wide, y: root.y), control1: CGPoint(x: top.x + narrow, y: top.y + 120),
                       control2: CGPoint(x: root.x + narrow, y: root.y - 180))
        trunk.closeSubpath()
        ctx.fill(trunk, with: .linearGradient(Gradient(colors: [RGB(0xD2B587).color, RGB(0x8A6A43).color, RGB(0x453420).color]),
                                              startPoint: CGPoint(x: top.x - narrow, y: 0), endPoint: CGPoint(x: top.x + narrow, y: 0)))
        // The old frond scars, as soft bands.
        var bands = ctx
        bands.clip(to: trunk)
        var y = top.y + 16
        while y < root.y {
            var band = Path()
            band.move(to: CGPoint(x: root.x - 30, y: y - 5))
            band.addQuadCurve(to: CGPoint(x: root.x + 30, y: y - 5), control: CGPoint(x: root.x, y: y + 9))
            bands.stroke(band, with: .color(RGB(0x2E2114).color.opacity(0.45)), lineWidth: 2)
            y += 17
        }
        // Fronds, the far ones first; the crown fills out as it grows.
        let reach = lerp(118, 178, g)
        for (i, a) in [-1.95, 1.95, -1.5, 1.5, -1.02, 1.02, -0.44, 0.44].enumerated() {
            let age = 1 - abs(a) / 1.9
            let open = ease((g + 0.55 - 0.5 * (abs(a) / 1.9)) / 0.5)
            guard open > 0 else { continue }
            let breath = sin(t * 0.7 + Double(i) * 1.1) * 0.03
            frond(ctx, from: top, angle: a + breath, length: reach * CGFloat(0.4 + 0.6 * open), shade: 0.25 + 0.75 * age)
        }
        let ripe = ease((g - 0.6) / 0.3)
        if ripe > 0 {
            for i in 0..<14 {
                let side: CGFloat = i % 2 == 0 ? -1 : 1
                let row = CGFloat(i / 2), r = 5.5 * CGFloat(ripe)
                let c = CGPoint(x: top.x + side * (9 + row.truncatingRemainder(dividingBy: 3) * 6), y: top.y + 10 + row * 7)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.8, y: c.y - r, width: r * 1.6, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [RGB(0xFFC987).color, RGB(0xB5621F).color, RGB(0x6A3010).color]),
                                               center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.5))
            }
        }
    }

    /// One frond: a rib that rises and bows over, with long tapering leaflets along both sides.
    private func frond(_ ctx: GraphicsContext, from p: CGPoint, angle: Double, length: CGFloat, shade: Double, alpha: Double = 1) {
        let l = leaf
        let dir = CGPoint(x: sin(angle), y: -cos(angle))
        let droop = length * CGFloat(0.22 + 0.34 * abs(sin(angle)))
        let end = CGPoint(x: p.x + dir.x * length, y: p.y + dir.y * length + droop)
        let ctrl = CGPoint(x: p.x + dir.x * length * 0.55, y: p.y + dir.y * length * 0.75 - length * 0.12)
        func at(_ u: CGFloat) -> CGPoint {
            let v = 1 - u
            return CGPoint(x: v * v * p.x + 2 * v * u * ctrl.x + u * u * end.x, y: v * v * p.y + 2 * v * u * ctrl.y + u * u * end.y)
        }
        func heading(_ u: CGFloat) -> Double {
            let dx = 2 * (1 - u) * (ctrl.x - p.x) + 2 * u * (end.x - ctrl.x)
            let dy = 2 * (1 - u) * (ctrl.y - p.y) + 2 * u * (end.y - ctrl.y)
            return atan2(Double(dx), Double(-dy))
        }
        var c = ctx
        c.opacity = alpha
        let base = l.dark.mix(RGB(0x000000), 0.45 * (1 - shade))
        let tip = l.dark.mix(l.light, 0.25 + 0.75 * shade)
        var leaflets = Path()
        let n = 17
        for i in 1...n {
            let u = CGFloat(i) / CGFloat(n)
            let q = at(u), h = heading(u)
            let len = length * 0.34 * CGFloat(sin(Double(u) * 2.3 + 0.65))
            for side in [-1.0, 1.0] {
                let a = h + side * (0.95 - 0.45 * Double(u))
                let e = CGPoint(x: q.x + CGFloat(sin(a)) * len, y: q.y - CGFloat(cos(a)) * len + len * 0.16)
                let nx = CGFloat(cos(a)) * 3.4, ny = CGFloat(sin(a)) * 3.4
                let m = CGPoint(x: q.x + (e.x - q.x) * 0.4, y: q.y + (e.y - q.y) * 0.4)
                leaflets.move(to: q)
                leaflets.addQuadCurve(to: e, control: CGPoint(x: m.x + nx, y: m.y + ny))
                leaflets.addQuadCurve(to: q, control: CGPoint(x: m.x - nx, y: m.y - ny))
            }
        }
        c.fill(leaflets, with: .linearGradient(Gradient(colors: [base.color, tip.color]), startPoint: p, endPoint: end))
        var rib = Path()
        rib.move(to: p); rib.addQuadCurve(to: end, control: ctrl)
        c.stroke(rib, with: .color(l.light.color.opacity(0.35 + 0.4 * shade)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    // MARK: The leaf that falls

    /// With each count one leaf lets go of the crown and drifts down, turning: the sins that fall
    /// away like leaves from a dry branch.
    private func falling(_ ctx: GraphicsContext, _ size: CGSize) {
        let life = 2.6
        for d in model.drops {
            let a = (t - d.tapped) / life
            guard a > 0, a < 1 else { continue }
            let way: CGFloat = d.id % 2 == 0 ? -1 : 1
            let spread = CGFloat((d.id * 37) % 50)
            let from = CGPoint(x: size.width / 2 + way * (34 + spread), y: size.height * (0.36 + 0.02 * CGFloat(d.id % 4)))
            let drop = CGFloat(0.35 * a + 0.65 * a * a) * size.height * 0.5
            let swing = CGFloat(sin(a * 7 + Double(d.id)) * 26 * a)
            let p = CGPoint(x: from.x + way * 46 * CGFloat(a) + swing, y: from.y + drop)
            let turn = Double(way) * (0.9 + a * 1.9) + sin(a * 7 + Double(d.id)) * 0.4
            let alpha = min(1, a * 12) * (1 - ease((a - 0.62) / 0.38))
            if style == .palm { frond(ctx, from: p, angle: turn, length: 104, shade: 1, alpha: alpha) }
            else { drawLeaf(ctx, at: p, angle: turn, scale: 0.95, alpha: alpha) }
        }
    }
}

// MARK: - Moon

/// The moon waxing across the hundred, as Weather draws it: a smooth sphere, a crisp terminator,
/// the seas barely there, over a still sky. Each count brightens it for a breath.
struct MoonLayer: View {
    let model: TasbihModel
    let t: Double

    var body: some View {
        let g = model.growth(at: t)
        let phase = 0.06 + 0.44 * g
        let pulse = model.drops.reduce(0.0) { sum, d in
            let a = t - d.lands
            return a > 0 && a < 1.4 ? max(sum, sin(min(1, a / 0.25) * .pi / 2) * (1 - ease((a - 0.25) / 1.15))) : sum
        }
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) * 0.33
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.39)
            ZStack {
                Canvas { ctx, size in
                    var rng = SeededRandom(seed: 3)
                    for _ in 0..<110 {
                        let p = CGPoint(x: CGFloat(rng.next()) * size.width, y: CGFloat(rng.next()) * size.height)
                        let s = CGFloat(rng.range(0.5, 1.5)), a = rng.range(0.12, 0.6)
                        guard hypot(p.x - c.x, p.y - c.y) > r + 8 else { continue }
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)), with: .color(.white.opacity(a)))
                    }
                    // Moonlight in the air around it.
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 2.2, y: c.y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                             with: .radialGradient(Gradient(stops: [.init(color: RGB(0xBFCBE6).color.opacity(0.05 + 0.09 * g + 0.07 * pulse), location: 0.42),
                                                                    .init(color: RGB(0xBFCBE6).color.opacity(0), location: 1)]),
                                                   center: c, startRadius: 0, endRadius: r * 2.2))
                }
                ZStack {
                    Circle().fill(.black)
                    MoonFace(radius: r).opacity(0.055)                // earthshine
                    MoonFace(radius: r)
                        .brightness(0.04 * pulse)
                        .mask(MoonLitShape(phase: phase).blur(radius: r * 0.014))
                }
                .frame(width: r * 2, height: r * 2)
                .position(c)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The full face: a smooth sphere that darkens to its limb, the seas a faint cool shade on it.
struct MoonFace: View {
    let radius: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let d = size.width
            let disc = Path(ellipseIn: CGRect(origin: .zero, size: size))
            ctx.clip(to: disc)
            ctx.fill(disc, with: .radialGradient(Gradient(stops: [
                .init(color: RGB(0xFBFBFC).color, location: 0), .init(color: RGB(0xE6E8ED).color, location: 0.55),
                .init(color: RGB(0xBCC1CC).color, location: 0.86), .init(color: RGB(0x858B99).color, location: 1)]),
                center: CGPoint(x: d * 0.5, y: d * 0.47), startRadius: 0, endRadius: d * 0.53))
            // Procellarum and Imbrium running into Serenitatis, Tranquillitatis and Fecunditatis, as
            // one connected shade; Crisium and Nubium apart.
            var sea = Path()
            for (x, y, w, h) in [(0.36, 0.30, 0.30, 0.24), (0.24, 0.46, 0.22, 0.34), (0.55, 0.32, 0.19, 0.17), (0.64, 0.45, 0.23, 0.17),
                                 (0.73, 0.58, 0.13, 0.19), (0.40, 0.66, 0.24, 0.16), (0.80, 0.34, 0.11, 0.09)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                sea.addEllipse(in: CGRect(x: (x - w / 2) * d, y: (y - h / 2) * d, width: w * d, height: h * d))
            }
            ctx.drawLayer { l in
                l.opacity = 0.13
                l.addFilter(.blur(radius: d * 0.034))
                l.fill(sea, with: .color(RGB(0x4A5468).color))
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }
}

// MARK: - Wheat

/// One stalk of wheat, large, rising from the foot of the screen. Its ear is thirty-three
/// grains: each count ripens the next, from the bottom up, so the ear is full when the round is.
struct WheatLayer: View {
    let model: TasbihModel
    let t: Double
    let colour: RGB
    let glow: RGB

    private static let grains = 33
    private let gold = RGB(0xF2C56B), pale = RGB(0xFFEBB8), deep = RGB(0x9A6420), straw = RGB(0xC9A662)

    var body: some View {
        Canvas { ctx, size in
            let root = PlantStage.root(size)
            let filled = model.level(at: t).shown * Double(Self.grains)
            let g = model.growth(at: t)
            let tall = lerp(size.height * 0.755, size.height * 0.785, g)      // the ear's top
            let rows = Self.grains / 2
            let step: CGFloat = 17
            let foot = tall - CGFloat(rows) * step - 20                        // the ear's foot
            func stem(_ s: CGFloat) -> CGPoint {
                let u = Double(s / size.height)
                return CGPoint(x: root.x + CGFloat((sin(t * 0.6) * 7 + sin(t * 1.3) * 2) * u * u), y: root.y - s)
            }
            // Light behind the ear, warming as it ripens.
            let c = stem((tall + foot) / 2)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 220, y: c.y - 220, width: 440, height: 440)),
                     with: .radialGradient(Gradient(colors: [gold.color.opacity(0.1 + 0.16 * filled / Double(Self.grains)), gold.color.opacity(0)]),
                                           center: c, startRadius: 0, endRadius: 220))
            // The stalk and its two long blades.
            var stalk = Path()
            stalk.move(to: root)
            var s: CGFloat = 0
            while s <= tall - 10 { stalk.addLine(to: stem(s)); s += 8 }
            ctx.stroke(stalk, with: .linearGradient(Gradient(colors: [pale.mix(straw, 0.5).color, deep.mix(straw, 0.4).color]),
                                                    startPoint: CGPoint(x: root.x - 3, y: 0), endPoint: CGPoint(x: root.x + 3, y: 0)),
                       style: StrokeStyle(lineWidth: 5, lineCap: .round))
            for (at, side, len) in [(0.37, -1.0, 132.0), (0.40, 1.0, 112.0)] as [(CGFloat, CGFloat, CGFloat)] {
                let p = stem(size.height * at)
                let e = CGPoint(x: p.x + side * len, y: p.y - len * 0.42 + CGFloat(sin(t * 0.7 + Double(side))) * 4)
                var blade = Path()
                blade.move(to: p)
                blade.addQuadCurve(to: e, control: CGPoint(x: p.x + side * len * 0.34, y: p.y - len * 0.86))
                blade.addQuadCurve(to: p, control: CGPoint(x: p.x + side * len * 0.36, y: p.y - len * 0.62))
                ctx.fill(blade, with: .linearGradient(Gradient(colors: [deep.mix(straw, 0.5).color, pale.mix(straw, 0.4).color]),
                                                      startPoint: p, endPoint: e))
            }
            // Awns first, behind the grains.
            for k in 0..<Self.grains where k < Self.grains - 1 {
                let side: CGFloat = k % 2 == 0 ? -1 : 1
                let p = stem(foot + CGFloat(k / 2) * step + 22)
                let ripe = ease(filled - Double(k))
                var awn = Path()
                awn.move(to: CGPoint(x: p.x + side * 14, y: p.y))
                awn.addQuadCurve(to: CGPoint(x: p.x + side * 46, y: p.y - 78), control: CGPoint(x: p.x + side * 22, y: p.y - 40))
                ctx.stroke(awn, with: .linearGradient(Gradient(colors: [pale.color.opacity(0.22 + 0.4 * ripe), pale.color.opacity(0)]),
                                                      startPoint: CGPoint(x: p.x, y: p.y), endPoint: CGPoint(x: p.x + side * 46, y: p.y - 78)), lineWidth: 1)
            }
            // The grains, from the top down so each tucks under the one above.
            for k in (0..<Self.grains).reversed() {
                let last = k == Self.grains - 1
                let side: CGFloat = last ? 0 : k % 2 == 0 ? -1 : 1
                let p = stem(foot + CGFloat(k / 2) * step)
                let ripe = ease(filled - Double(k))
                let taper = 1 - 0.28 * CGFloat(k / 2) / CGFloat(rows)
                grain(ctx, at: CGPoint(x: p.x + side * 4, y: p.y), angle: Double(side) * 0.42, scale: taper, ripe: ripe)
            }
        }
        .mask(PlantStage.fade)
        .allowsHitTesting(false)
    }

    private func grain(_ ctx: GraphicsContext, at p: CGPoint, angle: Double, scale: CGFloat, ripe: Double) {
        let L = 38 * scale, W = 11 * scale
        var c = ctx
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .radians(angle))
        var body = Path()
        body.move(to: .zero)
        body.addCurve(to: CGPoint(x: 0, y: -L), control1: CGPoint(x: W * 1.25, y: -L * 0.2), control2: CGPoint(x: W * 0.95, y: -L * 0.8))
        body.addCurve(to: .zero, control1: CGPoint(x: -W * 0.95, y: -L * 0.8), control2: CGPoint(x: -W * 1.25, y: -L * 0.2))
        let dim = RGB(0x3A3020)
        c.fill(body, with: .radialGradient(Gradient(colors: [dim.mix(pale, ripe).color, dim.mix(RGB(0x1C170F), 0.4).mix(gold, ripe).color,
                                                             RGB(0x15110A).mix(deep, ripe).color]),
                                           center: CGPoint(x: -W * 0.3, y: -L * 0.62), startRadius: 0, endRadius: L * 0.78))
        c.stroke(body, with: .color(RGB(0x6B5836).mix(RGB(0x5A3810), ripe).color.opacity(0.7)), lineWidth: 0.75)
    }
}
