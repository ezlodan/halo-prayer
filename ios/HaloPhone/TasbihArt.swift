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
        var g: Double
        let level = level(at: t).level
        switch mode {
        case .afterSalah:
            let before = Dhikr.allCases.prefix(round).reduce(0) { $0 + $1.target }
            g = finished && level >= 1 ? 1 : min(1, (Double(before) + level * Double(target)) / 100)
        case .free: g = level
        }
        if let s = shrinks { g = max(g, s.from * (1 - ease((t - s.at) / 1.4))) }
        return g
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

/// The plants are cut from one sheet of light: flat white shapes, parted where they overlap by a
/// fine gap the glow shows through. No shading and no outlines; depth is a second, dimmer white.
private enum Cut {
    static let white = Color.white
    static let far = Color.white.opacity(0.42)

    static func draw(_ path: Path, in ctx: GraphicsContext, _ colour: Color = white, line: CGFloat = 2.4) {
        var gap = ctx
        gap.blendMode = .destinationOut
        gap.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: line, lineJoin: .round))
        gap.fill(path, with: .color(.black))
        ctx.fill(path, with: .color(colour))
    }
}

private extension View {
    func cutGlow() -> some View { shadow(color: Color(hex: 0xCFE2FF).opacity(0.5), radius: 16) }
}

// MARK: - Branches

/// One branch, large, rising from the foot of the screen: an olive or a lote, or a palm's trunk
/// under big fronds. Each count takes a leaf from where it grew: it lets go, turns and falls out
/// of the picture, and a new one grows in its place while the branch climbs and puts out shoots,
/// so it ends far fuller than it began.
struct TreeLayer: View {
    let model: TasbihModel
    let style: TasbihStyle
    let t: Double

    /// One leaf's place on the branch: where it joins, which way it points, its size.
    private struct Slot { let id: Int; let at: CGPoint; let angle: Double; let scale: CGFloat; let far: Bool }

    var body: some View {
        Canvas { ctx, size in
            let g = model.growth(at: t)
            let slots = slots(g, t, size)
            // Which leaves have gone lately, and from where.
            var gone: [Int: Double] = [:]
            var falling: [(Slot, Double, Int)] = []
            for d in model.drops.suffix(40) {
                let age = t - d.tapped
                guard age >= 0, age < 5, let s = taken(by: d, size) else { continue }
                gone[s.id] = min(gone[s.id] ?? .infinity, age)
                falling.append((s, age, d.id))
            }
            func shown(_ s: Slot) -> CGFloat { gone[s.id].map { s.scale * CGFloat(ease(($0 - 0.1) / 1.5)) } ?? s.scale }
            for s in slots where s.far { leaf(ctx, s, scale: shown(s)) }
            if style == .palm { trunk(ctx, size, g) } else { wood(ctx, size, g) }
            for s in slots where !s.far { leaf(ctx, s, scale: shown(s)) }
            fruit(ctx, size, g)
            for (s, age, id) in falling { fall(ctx, s, age: age, id: id, size: size) }
        }
        .cutGlow()
        .mask(PlantStage.fade)
        .allowsHitTesting(false)
    }

    // MARK: Where leaves grow

    private func slots(_ g: Double, _ t: Double, _ size: CGSize) -> [Slot] {
        style == .palm ? fronds(g, t, size) : leaves(g, t, size)
    }

    /// The leaf a count takes: one already open, a different one each time.
    private func taken(by d: TasbihModel.Drop, _ size: CGSize) -> Slot? {
        let open = slots(Double(d.n) / 100, d.tapped, size).filter { $0.scale > (style == .palm ? 0.6 : 0.5) }
        return open.isEmpty ? nil : open[(d.n * 7 + 3) % open.count]
    }

    private func grown(_ g: Double, _ size: CGSize) -> CGFloat { lerp(size.height * 0.57, size.height * 0.765, g) }

    /// The branch's centre line at `s` points above the foot.
    private func stem(_ s: CGFloat, _ t: Double, _ size: CGSize) -> CGPoint {
        let root = PlantStage.root(size), u = Double(s / size.height)
        return CGPoint(x: root.x + CGFloat(sin(u * 6.2) * 13 * u + sin(t * 0.55) * 5 * u * u), y: root.y - s)
    }

    /// Shoots off the branch: where each leaves it, to which side, and how long it is by now.
    private func shoots(_ g: Double, _ size: CGSize) -> [(s: CGFloat, side: CGFloat, length: CGFloat)] {
        (0..<5).compactMap { k in
            let open = ease((g - 0.08 - 0.14 * Double(k)) / 0.4)
            guard open > 0 else { return nil }
            return (PlantStage.clear(size) + 30 + CGFloat(k) * 52, k % 2 == 0 ? 1 : -1, (126 - CGFloat(k) * 10) * CGFloat(open))
        }
    }

    private func shootPoint(_ p: CGPoint, side: CGFloat, length: CGFloat, _ u: CGFloat) -> CGPoint {
        CGPoint(x: p.x + side * length * u * (1 - 0.18 * u), y: p.y - length * (0.5 * u + 0.36 * u * u))
    }

    private func leaves(_ g: Double, _ t: Double, _ size: CGSize) -> [Slot] {
        var out: [Slot] = []
        let top = grown(g, size), pairs = style == .olive
        // On the shoots, behind.
        for (k, sh) in shoots(g, size).enumerated() {
            let p = stem(sh.s, t, size)
            let n = pairs ? 5 : 4
            for i in 1...n {
                let reach = CGFloat(i) * 26
                let open = ease(Double((sh.length - reach + 22) / 40))
                guard open > 0, sh.length > 0 else { continue }
                let u = min(1, reach / sh.length)
                let over: Double = i % 2 == 0 ? 0.15 : 1.25
                let angle = Double(sh.side) * (i == n ? 0.75 : over) + sin(t * 0.8 + Double(i + k * 3)) * 0.04
                out.append(Slot(id: 100 + k * 10 + i, at: shootPoint(p, side: sh.side, length: sh.length, u), angle: angle, scale: 0.62 * CGFloat(open), far: true))
            }
        }
        // On the branch itself, in pairs (olive) or turn about (lote).
        let gap: CGFloat = pairs ? 40 : 31
        var i = 0, s = PlantStage.clear(size) + 12
        while s < top - 4 {
            let open = ease(Double((top - s) / 80))
            for side in pairs ? [-1.0, 1.0] : [i % 2 == 0 ? -1.0 : 1.0] {
                let angle = side * (1.14 - 0.42 * Double(s / size.height)) + sin(t * 0.8 + Double(i) * 0.9 + side) * 0.035
                out.append(Slot(id: i * 2 + (side > 0 ? 1 : 0), at: stem(s, t, size), angle: angle, scale: CGFloat(open), far: false))
            }
            s += gap; i += 1
        }
        // The newest, at the tip, never falls (it's always under half size).
        out.append(Slot(id: 99, at: stem(top - 4, t, size), angle: sin(t * 0.7) * 0.06 + 0.06, scale: 0.49, far: false))
        return out
    }

    private func crown(_ g: Double, _ t: Double, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + CGFloat(sin(t * 0.5)) * 3, y: lerp(size.height * 0.43, size.height * 0.365, g))
    }

    private func fronds(_ g: Double, _ t: Double, _ size: CGSize) -> [Slot] {
        let top = crown(g, t, size)
        // The near ones are there from the start; the far ones fill in between as it grows.
        let near: [Double] = [-1.85, 1.85, -1.22, 1.22, -0.6, 0.6, 0.02]
        let far: [Double] = [-1.54, 1.54, -0.92, 0.92, -0.3, 0.32, -2.1, 2.1]
        var out: [Slot] = []
        for (i, a) in far.enumerated() {
            let open = ease((g - 0.06 - 0.09 * Double(i)) / 0.3)
            if open > 0 { out.append(Slot(id: 50 + i, at: top, angle: a + sin(t * 0.6 + Double(i) * 1.7) * 0.025, scale: CGFloat(open * (0.8 + 0.2 * g)), far: true)) }
        }
        for (i, a) in near.enumerated() {
            out.append(Slot(id: i, at: top, angle: a + sin(t * 0.7 + Double(i) * 1.1) * 0.03, scale: CGFloat(0.72 + 0.28 * g), far: false))
        }
        return out
    }

    // MARK: Drawing

    private func leaf(_ ctx: GraphicsContext, _ s: Slot, scale: CGFloat) {
        guard scale > 0.02 else { return }
        Cut.draw(blade(s, scale: scale), in: ctx, s.far ? Cut.far : Cut.white)
    }

    /// The leaf's shape where it grows.
    private func blade(_ s: Slot, scale: CGFloat) -> Path {
        if style == .palm { return frond(from: s.at, angle: s.angle, length: 172 * scale) }
        let (length, width, belly): (CGFloat, CGFloat, CGFloat) = style == .olive ? (100, 24, 0.45) : (80, 48, 0.38)
        let L = length * scale, W = width * scale / 2
        var p = Path()
        p.move(to: .zero)
        p.addCurve(to: CGPoint(x: 0, y: -L), control1: CGPoint(x: W * 1.5, y: -L * belly * 0.55), control2: CGPoint(x: W * 1.15, y: -L * (belly + 0.36)))
        p.addCurve(to: .zero, control1: CGPoint(x: -W * 1.15, y: -L * (belly + 0.36)), control2: CGPoint(x: -W * 1.5, y: -L * belly * 0.55))
        p.closeSubpath()
        let place = CGAffineTransform(translationX: s.at.x, y: s.at.y).rotated(by: CGFloat(s.angle))
        return p.applying(place)
    }

    /// One frond: a rib that rises and bows over, with long tapering leaflets along both sides.
    private func frond(from p: CGPoint, angle: Double, length: CGFloat) -> Path {
        let dir = CGPoint(x: sin(angle), y: -cos(angle))
        let droop = length * CGFloat(0.06 + 0.46 * sin(angle) * sin(angle))
        let end = CGPoint(x: p.x + dir.x * length, y: p.y + dir.y * length + droop)
        let ctrl = CGPoint(x: p.x + dir.x * length * 0.5, y: p.y + dir.y * length * 0.6 - length * 0.1)
        var shape = Path(), rib = Path()
        // Leaflets sit at even distances along the rib: by the curve's own parameter they'd bunch
        // at the tip, where a steep frond turns over.
        let n = 15, steps = 40
        var along: [CGFloat] = [0], last = p
        for k in 1...steps {
            let u = CGFloat(k) / CGFloat(steps), v = 1 - u
            let q = CGPoint(x: v * v * p.x + 2 * v * u * ctrl.x + u * u * end.x, y: v * v * p.y + 2 * v * u * ctrl.y + u * u * end.y)
            along.append(along[k - 1] + hypot(q.x - last.x, q.y - last.y)); last = q
        }
        var k = 1
        for i in 1...n {
            let f = CGFloat(i) / CGFloat(n), want = along[steps] * f
            while k < steps, along[k] < want { k += 1 }
            let u = min(1, (CGFloat(k - 1) + (want - along[k - 1]) / max(0.001, along[k] - along[k - 1])) / CGFloat(steps)), v = 1 - u
            let q = CGPoint(x: v * v * p.x + 2 * v * u * ctrl.x + u * u * end.x, y: v * v * p.y + 2 * v * u * ctrl.y + u * u * end.y)
            let h = atan2(Double(2 * v * (ctrl.x - p.x) + 2 * u * (end.x - ctrl.x)), Double(-2 * v * (ctrl.y - p.y) - 2 * u * (end.y - ctrl.y)))
            let len = length * 0.33 * CGFloat(sin(Double(f) * 2.36 + 0.65))
            for side in [-1.0, 1.0] {
                let a = h + side * (0.95 - 0.6 * Double(f))
                let e = CGPoint(x: q.x + CGFloat(sin(a)) * len, y: q.y - CGFloat(cos(a)) * len + len * 0.16)
                let k = length * 0.026, nx = CGFloat(cos(a)) * k, ny = CGFloat(sin(a)) * k
                let m = CGPoint(x: q.x + (e.x - q.x) * 0.4, y: q.y + (e.y - q.y) * 0.4)
                shape.move(to: q)
                shape.addQuadCurve(to: e, control: CGPoint(x: m.x + nx, y: m.y + ny))
                shape.addQuadCurve(to: q, control: CGPoint(x: m.x - nx, y: m.y - ny))
            }
        }
        rib.move(to: p); rib.addQuadCurve(to: end, control: ctrl)
        shape.addPath(rib.strokedPath(StrokeStyle(lineWidth: max(1, 3.4 * length / 172), lineCap: .round)))
        return shape
    }

    private func wood(_ ctx: GraphicsContext, _ size: CGSize, _ g: Double) {
        for sh in shoots(g, size) {
            let p = stem(sh.s, t, size)
            var line = Path()
            line.move(to: p)
            for i in 1...8 { line.addLine(to: shootPoint(p, side: sh.side, length: sh.length, CGFloat(i) / 8)) }
            Cut.draw(line.strokedPath(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)), in: ctx, Cut.far)
        }
        let top = grown(g, size), foot = lerp(5, 7, g)
        var left: [CGPoint] = [], right: [CGPoint] = []
        var s: CGFloat = 0
        while s <= top {
            let p = stem(s, t, size), half = max(0.9, foot * (1 - s / top * 0.84))
            left.append(CGPoint(x: p.x - half, y: p.y)); right.append(CGPoint(x: p.x + half, y: p.y))
            s += 6
        }
        var body = Path()
        body.addLines(left + right.reversed())
        body.closeSubpath()
        Cut.draw(body, in: ctx)
    }

    private func trunk(_ ctx: GraphicsContext, _ size: CGSize, _ g: Double) {
        let top = crown(g, t, size), root = PlantStage.root(size)
        // Rings stacked up the trunk, each flaring to its upper edge, with a fine gap between.
        let ring: CGFloat = 17
        var y = top.y + 2
        while y < root.y {
            let u = (y - top.y) / (root.y - top.y)
            let half = lerp(8, 10, g) + lerp(5, 8, g) * u * u
            let x = top.x + (root.x - top.x) * u
            var r = Path()
            r.move(to: CGPoint(x: x - half - 1.8, y: y))
            r.addQuadCurve(to: CGPoint(x: x + half + 1.8, y: y), control: CGPoint(x: x, y: y + 5))
            r.addLine(to: CGPoint(x: x + half - 0.6, y: y + ring - 2.4))
            r.addQuadCurve(to: CGPoint(x: x - half + 0.6, y: y + ring - 2.4), control: CGPoint(x: x, y: y + ring + 2.6))
            r.closeSubpath()
            ctx.fill(r, with: .color(Cut.white))
            y += ring
        }
    }

    /// Olives, lote fruit or dates, swelling late in the hundred.
    private func fruit(_ ctx: GraphicsContext, _ size: CGSize, _ g: Double) {
        if style == .palm {
            let ripe = ease((g - 0.6) / 0.35), top = crown(g, t, size)
            guard ripe > 0 else { return }
            for i in 0..<14 {
                let side: CGFloat = i % 2 == 0 ? -1 : 1, row = CGFloat(i / 2)
                let r = 5.2 * CGFloat(ripe)
                let c = CGPoint(x: top.x + side * (15 + row.truncatingRemainder(dividingBy: 3) * 6), y: top.y + 14 + row * 7.5)
                Cut.draw(Path(ellipseIn: CGRect(x: c.x - r * 0.75, y: c.y - r, width: r * 1.5, height: r * 2)), in: ctx, line: 3)
            }
            return
        }
        let olive = style == .olive, gap: CGFloat = olive ? 40 : 31
        for k in 0..<4 {
            let ripe = CGFloat(ease((g - 0.5 - 0.1 * Double(k)) / 0.2))
            guard ripe > 0 else { continue }
            let p = stem(PlantStage.clear(size) + 12 + CGFloat(k * 2 + 1) * gap, t, size), side: CGFloat = k % 2 == 0 ? 1 : -1
            let w = (olive ? 14 : 17) * ripe, h = (olive ? 20 : 17) * ripe
            let c = CGPoint(x: p.x + side * 15, y: p.y + 10 + 12 * ripe)
            var twig = Path()
            twig.move(to: p)
            twig.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h / 2), control: CGPoint(x: c.x, y: p.y + 2))
            Cut.draw(twig.strokedPath(StrokeStyle(lineWidth: 1.6, lineCap: .round)), in: ctx)
            Cut.draw(Path(ellipseIn: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)), in: ctx, line: 4)
        }
    }

    // MARK: The leaf that falls

    /// From the very place it grew: it tips off its stem, then rocks and turns on its way down, out
    /// past the foot of the screen.
    private func fall(_ ctx: GraphicsContext, _ s: Slot, age: Double, id: Int, size: CGSize) {
        let way: Double = s.angle < 0 ? -1 : 1
        let shape = blade(s, scale: s.scale)
        let box = shape.boundingRect, mid = CGPoint(x: box.midX, y: box.midY)
        // Gravity against the air: it gathers pace for a third of a second, then holds it.
        let k = 0.4, down = CGFloat(290 * (age - k * (1 - exp(-age / k))))
        let loose = ease(age / 0.9), rock = sin(age * 3.4 + Double(id)) - sin(Double(id))
        let across = CGFloat(way * 34 * age * loose + 20 * rock * loose)
        guard mid.y + down < size.height + 140 else { return }
        let turn = way * 0.75 * age * loose + 0.4 * rock * loose
        let face = CGFloat(1 - 0.45 * loose * (0.5 - 0.5 * cos(age * 4.2)))    // turning edge-on and back
        let move = CGAffineTransform(translationX: mid.x + across, y: mid.y + down).rotated(by: CGFloat(turn))
            .rotated(by: CGFloat(s.angle)).scaledBy(x: face, y: 1).rotated(by: CGFloat(-s.angle))
            .translatedBy(x: -mid.x, y: -mid.y)
        Cut.draw(shape.applying(move), in: ctx)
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
                .init(color: RGB(0xECEEF2).color, location: 0), .init(color: RGB(0xE4E7EC).color, location: 0.55),
                .init(color: RGB(0xBCC1CC).color, location: 0.86), .init(color: RGB(0x858B99).color, location: 1)]),
                center: CGPoint(x: d * 0.5, y: d * 0.47), startRadius: 0, endRadius: d * 0.53))
            // The seas as one soft shade across the upper face, with no gaps between patches that
            // would read as glowing spots.
            var sea = Path()
            for (x, y, w, h) in [(0.34, 0.36, 0.34, 0.34), (0.52, 0.36, 0.34, 0.24), (0.68, 0.44, 0.26, 0.24)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                sea.addEllipse(in: CGRect(x: (x - w / 2) * d, y: (y - h / 2) * d, width: w * d, height: h * d))
            }
            ctx.drawLayer { l in
                l.opacity = 0.1
                l.addFilter(.blur(radius: d * 0.05))
                l.fill(sea, with: .color(RGB(0x4A5468).color))
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }
}

// MARK: - Wheat

/// One stalk of wheat, large, rising from the foot of the screen, cut from the same white as the
/// branches. Its ear is thirty-three husks, drawn as outlines: each count fills the next with its
/// grain, from the bottom up, so the ear is whole when the round is.
struct WheatLayer: View {
    let model: TasbihModel
    let t: Double

    private static let grains = 33

    var body: some View {
        Canvas { ctx, size in
            let root = PlantStage.root(size)
            let filled = model.level(at: t).shown * Double(Self.grains)
            let tall = lerp(size.height * 0.755, size.height * 0.785, model.growth(at: t))      // the ear's top
            let rows = Self.grains / 2
            let step: CGFloat = 17
            let foot = tall - CGFloat(rows) * step - 20                        // the ear's foot
            func stem(_ s: CGFloat) -> CGPoint {
                let u = Double(s / size.height)
                return CGPoint(x: root.x + CGFloat((sin(t * 0.6) * 7 + sin(t * 1.3) * 2) * u * u), y: root.y - s)
            }
            var stalk = Path()
            stalk.move(to: root)
            var s: CGFloat = 0
            while s <= foot + 10 { stalk.addLine(to: stem(s)); s += 8 }
            ctx.stroke(stalk, with: .color(Cut.white), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            for (at, side, len) in [(0.37, -1.0, 132.0), (0.40, 1.0, 112.0)] as [(CGFloat, CGFloat, CGFloat)] {
                let p = stem(size.height * at)
                let e = CGPoint(x: p.x + side * len, y: p.y - len * 0.42 + CGFloat(sin(t * 0.7 + Double(side))) * 4)
                var blade = Path()
                blade.move(to: p)
                blade.addQuadCurve(to: e, control: CGPoint(x: p.x + side * len * 0.34, y: p.y - len * 0.86))
                blade.addQuadCurve(to: p, control: CGPoint(x: p.x + side * len * 0.36, y: p.y - len * 0.62))
                Cut.draw(blade, in: ctx)
            }
            // The beard, fine lines from each husk.
            for k in 0..<Self.grains - 1 {
                let side: CGFloat = k % 2 == 0 ? -1 : 1
                let p = stem(foot + CGFloat(k / 2) * step + 26)
                var awn = Path()
                awn.move(to: CGPoint(x: p.x + side * 12, y: p.y))
                awn.addQuadCurve(to: CGPoint(x: p.x + side * 40, y: p.y - 74), control: CGPoint(x: p.x + side * 22, y: p.y - 30))
                ctx.stroke(awn, with: .color(Cut.far), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
            }
            for k in (0..<Self.grains).reversed() {
                let side: CGFloat = k == Self.grains - 1 ? 0 : k % 2 == 0 ? -1 : 1
                let p = stem(foot + CGFloat(k / 2) * step)
                let taper = 1 - 0.28 * CGFloat(k / 2) / CGFloat(rows)
                husk(ctx, at: CGPoint(x: p.x + side * 4, y: p.y), angle: Double(side) * 0.42, scale: taper, full: ease(filled - Double(k)))
            }
        }
        .cutGlow()
        .mask(PlantStage.fade)
        .allowsHitTesting(false)
    }

    /// An empty husk, and the grain that swells from its foot until it fills it.
    private func husk(_ ctx: GraphicsContext, at p: CGPoint, angle: Double, scale: CGFloat, full: Double) {
        let L = 38 * scale, W = 11 * scale
        var body = Path()
        body.move(to: .zero)
        body.addCurve(to: CGPoint(x: 0, y: -L), control1: CGPoint(x: W * 1.25, y: -L * 0.2), control2: CGPoint(x: W * 0.95, y: -L * 0.8))
        body.addCurve(to: .zero, control1: CGPoint(x: -W * 0.95, y: -L * 0.8), control2: CGPoint(x: -W * 1.25, y: -L * 0.2))
        let place = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: CGFloat(angle))
        let outline = body.applying(place)
        Cut.draw(outline, in: ctx, .clear, line: 4)
        ctx.stroke(outline, with: .color(Cut.far), lineWidth: 1)
        if full > 0 { ctx.fill(body.applying(place.scaledBy(x: CGFloat(full), y: CGFloat(full))), with: .color(Cut.white)) }
    }
}
